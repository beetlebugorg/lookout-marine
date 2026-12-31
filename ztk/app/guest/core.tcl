# What the core does for a plugin: its values and ships, its alarms, its connections, and
# its own data. Each plugin with one of these rights has a place in the core
# (`src/plugin/guest.zig`), which checks each call once more.
#
#   guest::Place ID          gives the plugin its place, with the rights of now
#   guest::Leave ID FAULT    it ended (0), or it had a fault: it starts again by itself (1),
#                            or a person must start it (2)
#   guest::News              the events of all connections, after <<LookoutGuests>>
#
# A connection is a watch of the kind `net`, so `end` ends it, and its thread gets one
# event after the other. Its `news` are the events that still wait: {KIND STATUS BYTES}.

namespace eval guest {
    # A right -> the name of the core
    variable grants {
        write-boat vessel.publish write-ships ais.publish alarm alerts.raise store storage
        tcp net.tcp-client udp net.udp http net.http web-socket net.ws
    }
    # ID -> `ready`, or what runs when its own data are here
    variable places {}
    # ID,NUMBER -> the handle of a connection
    variable conns
    array set conns {}
    # ID -> KEY -> BYTES: its own data
    variable stores {}
    # ID -> SOURCE -> the number of the source in the core
    variable sources {}
    # ID -> KEY -> the key of the alarm in the core
    variable alarms {}
    # ID -> KEY -> {NUMBER TEXT} of an alarm that the core did not take yet, and the number
    # of the last one
    variable rings {}
    variable rung 0
    # ID -> MMSI METERS SECONDS STATE for each ship, as `ships-judge` gave it
    variable judged {}
    # {FIELDS NAMES} of the last <<LookoutShips>>
    variable ships {{} {}}
    # What may wait for a plugin that does not keep up
    variable most_news 4000000
}

# ---- Its place

# The rights of the core that the person allowed
proc guest::Granted {id} {
    variable all
    variable grants
    return [lmap right [dict get $all $id rights] { if {![dict exists $grants $right] || ![Allowed $id $right]} continue; set right }]
}

# Gives 1 when the plugin can start. Its own data come a moment later, and then this runs
# THEN and gives 0 now.
proc guest::Place {id then} {
    variable all
    variable grants
    variable places
    variable stores
    set rights [Granted $id]
    if {$rights eq ""} { return 1 }
    if {[dict exists $places $id]} {
        if {[dict get $places $id] eq "ready"} { return 1 }
        dict set places $id [list {*}[dict get $places $id] $then]
        return 0
    }
    # The core is not there yet. `Moved` runs when it is.
    if {[::lookout::guest cores] == 0} { dict set places $id [list $then]; return 0 }
    set hosts [dict merge {tcp {} udp {} http {} web-socket {}} [dict getdef [dict get $all $id] hosts {}]]
    set texts {{list} { join [lmap x $list { guest::Quote $x }] , }}
    set json "{\"name\":[Quote [Name $id]],\"caps\":\[[apply $texts [lmap r $rights { dict get $grants $r }]]\]"
    foreach {right name} {tcp tcp http http web-socket ws} { append json ",\"$name\":\[[apply $texts [dict get $hosts $right]]\]" }
    append json ",\"udp\":\[[join [lmap p [dict get $hosts udp] { expr {int($p)} }] ,]\]}"
    ::lookout::guest open $id $json
    dict set stores $id {}
    if {"store" ni $rights} { dict set places $id ready; return 1 }
    dict set places $id [list $then]
    ::lookout::guest call $id load 0 "" "" -command [list guest::Stored $id]
    return 0
}

proc guest::Leave {id fault} {
    variable places
    variable conns
    if {![dict exists $places $id]} return
    ::lookout::guest close $id $fault
    array unset conns $id,*
    # The panel can still be open, and it hears that its connections are gone.
    if {[dict exists $::guest::watches $id]} {
        dict for {handle w} [dict get $::guest::watches $id] {
            if {[dict get $w kind] ne "net" || [dict get $w part] ne "panel"} continue
            dict set ::guest::watches $id $handle number ""
            after 0 [list guest::Lost $id $handle]
        }
    }
    foreach v {places stores sources alarms rings judged} { dict unset ::guest::$v $id }
}

proc guest::Lost {id handle} { if {[dict exists $::guest::watches $id $handle]} { Hear $id $handle closed 0 "it was switched off" } }

# Another chart starts the core again, with no plugin in it.
proc guest::Moved {} {
    variable places
    variable works
    dict for {id waits} $places {
        if {$waits eq "ready"} { set waits [expr {[dict exists $works $id] ? [list [list guest::Work $id]] : {{list}}}] }
        Rest $id
        foreach then $waits { if {[Place $id $then]} { {*}$then } }
    }
}

# ---- Its own data

# All that it kept, as the core gives it: SIZE and the bytes of each key and value. The
# part in the thread starts with it.
proc guest::Stored {id status value args} {
    variable places
    variable stores
    # It ended, or it began again and asked once more.
    if {![dict exists $places $id] || [dict get $places $id] eq "ready"} return
    set all {}
    if {$status eq "ok"} {
        set at 0
        while {$at < [string length $value]} {
            binary scan $value @${at}iuiu k v
            incr at 8
            binary scan $value @${at}a${k}a$v key bytes
            dict set all [encoding convertfrom utf-8 $key] $bytes
            incr at [expr {$k + $v}]
        }
    }
    dict set stores $id $all
    set waits [dict get $places $id]
    dict set places $id ready
    foreach then $waits { {*}$then }
}
proc guest::do::store-get {id key} { return [dict getdef $::guest::stores $id $key ""] }
proc guest::do::store-set {id key bytes} {
    variable ::guest::stores
    if {![regexp {^[!-~]{1,128}$} $key]} { return -code error "a key has 1 to 128 letters, digits, and signs, and no space" }
    if {[string length $bytes] > 65536} { return -code error "a value has 65536 bytes at most" }
    set size [string length $bytes]
    if {[dict exists $stores $id]} { dict for {k v} [dict get $stores $id] { if {$k ne $key} { incr size [expr {[string length $k] + [string length $v]}] } } }
    if {$size > 1000000} { return -code error "a plugin keeps 1000000 bytes at most" }
    if {$bytes eq ""} { dict unset stores $id $key } else { dict set stores $id $key $bytes }
    ::lookout::guest call $id save 0 $key $bytes
    return 1
}

# ---- Values and ships

# The core takes the first source with a good value. An item of a list of settings is a
# source, in the order of the person, and each other one comes after these.
proc guest::Source {id source} {
    variable all
    variable sources
    if {$source eq ""} { return 0 }
    foreach s [dict get $all $id settings] {
        if {[dict get $s kind] ne "list"} continue
        set at [lsearch -exact [lmap i [Chosen $id [dict get $s key]] { dict get $i id }] $source]
        if {$at >= 0 && $at < 12} { return [expr {$at + 1}] }
    }
    if {![dict exists $sources $id $source]} {
        set n [expr {[dict exists $sources $id] ? [dict size [dict get $sources $id]] : 0}]
        if {$n >= 4} { return -code error "a plugin has 4 sources at most that are no setting" }
        dict set sources $id $source [expr {13 + $n}]
    }
    return [dict get $sources $id $source]
}
proc guest::Since {age} { return [expr {[clock milliseconds] - round(($age == $age ? max(0, $age) : 0) * 1000)}] }
proc guest::Path {path} { if {![regexp {^[A-Za-z0-9_.-]{1,120}$} $path]} { return -code error "$path is no path" } }

proc guest::Publish {id source age pairs} {
    set at [Since $age]
    ::lookout::guest call $id publish 0 "{\"source\":[Source $id $source],\"updates\":\[[join [lmap {path value} $pairs { string cat "{\"path\":\"$path\",\"value\":$value,\"ts\":$at}" }] ,]\]}" ""
    return 1
}
proc guest::do::publish {id source paths values age} {
    if {[llength $paths] != [llength $values]} { return -code error "each path needs one value" }
    set pairs {}
    foreach path $paths value $values {
        guest::Path $path
        if {$value in {Inf -Inf}} { return -code error "$path is not finite" }
        lappend pairs $path [expr {$value == $value ? $value : "null"}]
    }
    return [guest::Publish $id $source $age $pairs]
}
proc guest::do::publish-position {id source lat lon age} {
    set value null
    if {$lat == $lat && $lon == $lon} { set value "{\"lat\":[guest::Within $lat -90 90],\"lon\":[guest::Within $lon -180 180]}" }
    return [guest::Publish $id $source $age [list navigation.position $value]]
}
proc guest::do::ship-publish {id source name fields} {
    if {[llength $fields] != 13} { return -code error "a ship has 13 fields" }
    lassign $fields mmsi lat lon speed course heading age kind aid virtual off distress test
    if {!($mmsi >= 1 && $mmsi <= 999999999)} { return -code error "an MMSI has nine digits at most" }
    set json "\"mmsi\":[expr {int($mmsi)}],\"ts\":[guest::Since $age]"
    foreach {key value} [list lat $lat lon $lon sog $speed cog $course heading $heading] {
        if {$value == $value && $value ni {Inf -Inf}} { append json ",\"$key\":$value" }
        # The ship has none now, which is not the same as a report that leaves it out.
        if {$value eq "Inf" && $key in {sog cog heading}} { append json ",\"$key\":null" }
    }
    foreach {key value} [list aton $aid virtual $virtual off_position $off under_test $test] {
        if {$value == $value} { append json ",\"$key\":[expr {$value != 0 ? "true" : "false"}]" }
    }
    if {$kind == $kind && $kind >= 0} { append json ",\"aton_type\":[expr {int($kind)}]" }
    if {$name ne ""} { append json ",\"name\":[guest::Quote $name]" }
    ::lookout::guest call $id ships 0 "{\"source\":[guest::Source $id $source],\"targets\":\[{$json}\]}" ""
    return 1
}

proc guest::do::ships {id} { return [lindex $::guest::ships 0] }
proc guest::do::ships-named {id} { return $::guest::ships }
proc guest::do::ship-name {id mmsi} { return [dict getdef [lindex $::guest::ships 1] [expr {$mmsi == $mmsi ? int($mmsi) : 0}] ""] }
proc guest::do::ships-watch {id callback} { guest::Ships; guest::Watch $id ships $callback }
proc guest::Ships {} { variable ships [::lookout::guest ships]; Tell ships }

# ---- Alarms

proc guest::do::alarm {id key level title text mmsi} {
    if {$key eq "" || [string trim $title] eq ""} { return -code error "an alarm has a key and a title" }
    # The core finds the ship of an alarm by the end of its key.
    set full $key
    if {$mmsi >= 1 && $mmsi <= 999999999} { append full :[expr {int($mmsi)}] }
    dict set ::guest::alarms $id $key $full
    guest::Ring $id $key "{\"key\":[guest::Quote $full],\"severity\":\"$level\",\"title\":[guest::Quote $title],\"body\":[guest::Quote [guest::Signs $id $text]]}"
    return 1
}
# Who raises an alarm that is not of the app: a person must know whom to believe. The id
# is there too, as a plugin chooses its own name.
proc guest::Signs {id text} {
    variable all
    set p [dict get $all $id]
    if {[dict get $p origin] eq "bundled"} { return $text }
    return [string trimright "Plugin [dict get $p name] ($id): $text" ": "]
}
# The core has room for so many alarms, and it can refuse one while nobody answers the ones
# before. No alarm may get lost, so this one tries again until its reason is over.
# Each try has a number. The words of two alarms can be the same, and a late answer to the
# first one says nothing about the second.
proc guest::Ring {id key json} {
    variable rung
    dict set ::guest::rings $id $key [list [incr rung] $json]
    ::lookout::guest call $id alarm 0 $json "" -command [list guest::Rang $id $key $rung]
}
proc guest::Rang {id key number status args} {
    variable rings
    if {[lindex [dict getdef [dict getdef $rings $id {}] $key {}] 0] ne $number} return
    if {$status eq "ok"} { dict unset rings $id $key; return }
    after 5000 [list guest::Rerun $id $key $number]
}
proc guest::Rerun {id key number} {
    variable rings
    lassign [dict getdef [dict getdef $rings $id {}] $key {}] now json
    if {$now eq $number} { Ring $id $key $json }
}
proc guest::do::alarm-over {id key text} {
    if {![dict exists $::guest::alarms $id $key]} return
    ::lookout::guest call $id alarm-over 0 "{\"key\":[guest::Quote [dict get $::guest::alarms $id $key]],\"body\":[guest::Quote [expr {$text eq "" ? "" : [guest::Signs $id $text]}]]}" ""
    dict unset ::guest::alarms $id $key
    dict unset ::guest::rings $id $key
}

# What a plugin found out about the ships, for the page "Ships around you"
proc guest::do::ships-judge {id fields} {
    if {[llength $fields] % 4} { return -code error "a ship has 4 fields here" }
    dict set ::guest::judged $id $fields
}

# ---- Connections

proc guest::do::tcp {id host port callback} { guest::Connect $id tcp $host:$port $host $port $callback }
proc guest::do::udp {id port callback} { guest::Connect $id udp $port $port "" $callback }
proc guest::do::web-socket {id url callback} { guest::Connect $id web-socket [guest::Host $url] "{\"url\":[guest::Quote $url]}" "" $callback }
proc guest::do::http-get {id url callback} { guest::Connect $id http [guest::Host $url] "{\"url\":[guest::Quote $url]}" "" $callback }

# The server of a URL, for the record. The rest of a URL can have a password.
proc guest::Host {url} { return [expr {[regexp {^[a-z]+://(?:[^/@]*@)?([^/?#]+)} $url - host] ? $host : "?"}] }

# The host or port of the manifest that covers WHERE, or "". The core decides. This is for
# the record only, so a name that the plugin made up does not fill it.
proc guest::Server {id how where} {
    variable all
    set host [string tolower [regsub {^\[(.*)\]$} [regsub {:\d+$} $where ""] {\1}]]
    foreach one [dict getdef [dict getdef [dict get $all $id] hosts {}] $how {}] {
        if {[string tolower $one] eq $host} { return $one }
        if {$one eq "local" && [regexp {^localhost$|\.local$|^(10|127)(\.\d+){3}$|^192\.168(\.\d+){2}$|^172\.(1[6-9]|2\d|3[01])(\.\d+){2}$|^169\.254(\.\d+){2}$|^::1$|^f[cd]..:|^fe[89ab].:} $host]} { return local }
    }
}
proc guest::Connect {id how where text more callback} {
    set server [Server $id $how $where]
    if {$server eq ""} { record::did $id refused $how "" } else { record::did $id tried $how $where }
    set handle [Watch $id net $callback]
    dict set ::guest::watches $id $handle [dict merge [dict get $::guest::watches $id $handle] [list how $how where $where server $server number "" news {} size 0]]
    ::lookout::guest call $id $how 0 $text $more -command [list guest::Opens $id $handle]
    return $handle
}

# The core has a number for the connection, or refused it.
proc guest::Opens {id handle status value args} {
    variable watches
    variable conns
    if {![dict exists $watches $id $handle]} {
        if {$status eq "ok"} { ::lookout::guest call $id end $value "" "" }
        return
    }
    if {$status ne "ok"} { Hear $id $handle closed 0 $value; return }
    dict set watches $id $handle number $value
    set conns($id,$value) $handle
    # A URL carries data out, also to a server that never answers.
    set w [dict get $watches $id $handle]
    if {[dict get $w how] in {http web-socket}} { record::reached $id [dict get $w how] [dict get $w server] tried }
    # A port of UDP has nothing to wait for.
    if {[dict get $watches $id $handle how] eq "udp"} { Hear $id $handle opened 0 "" }
}

proc guest::News {} {
    variable conns
    foreach event [::lookout::guest take] {
        lassign $event id number kind status bytes
        # The plugin ended it, and this came before.
        if {[info exists conns($id,$number)]} { Hear $id $conns($id,$number) $kind $status $bytes }
    }
}

proc guest::Hear {id handle kind status bytes} {
    variable watches
    variable most_news
    set w [dict get $watches $id $handle]
    # The answer over HTTP comes in one piece, with the end.
    set answer [expr {$kind eq "closed" && [dict get $w how] eq "http" && $status > 0}]
    if {$kind eq "opened" || $answer} {
        record::reached $id [dict get $w how] [dict get $w server]
        record::did $id did [dict get $w how] [dict get $w where]
    }
    if {$kind eq "data" || $answer} { record::more $id did [dict get $w how] [dict get $w where] [string length $bytes] }
    set news [dict get $w news]
    # Pieces of one stream become one, so a slow plugin catches up. `guests/lookout.wit`
    # says how long a piece is at most.
    if {$kind eq "data" && [dict get $w how] eq "tcp" && [lindex $news end 0] eq "data"
        && [string length [lindex $news end 2]] + [string length $bytes] <= 65536} {
        lset news end 2 [lindex $news end 2]$bytes
    } else { lappend news [list $kind $status $bytes] }
    dict set watches $id $handle news $news
    set size [expr {[dict get $w size] + [string length $bytes]}]
    dict set watches $id $handle size $size
    if {$size > $most_news} { Fault $id "it does not keep up with its connection"; return }
    Hands $id $handle
}

# Gives the next event of a connection to the plugin, if it is ready for one.
proc guest::Hands {id handle} {
    variable watches
    if {![dict exists $watches $id $handle]} return
    set w [dict get $watches $id $handle]
    if {[dict get $w busy] || [dict get $w news] eq ""} return
    set event [lindex [dict get $w news] 0]
    dict set watches $id $handle news [lrange [dict get $w news] 1 end]
    dict set watches $id $handle size [expr {[dict get $w size] - [string length [lindex $event 2]]}]
    # After its end the plugin has no use for the handle.
    if {[lindex $event 0] eq "closed"} { dict set watches $id $handle again closed }
    Deliver $id $handle [lindex $event 2] [lrange $event 0 1]
    if {[dict get $w part] eq "panel"} { Handed $id $handle }
}
proc guest::Handed {id handle} {
    variable watches
    if {![dict exists $watches $id $handle]} return
    if {[dict get $watches $id $handle again] eq "closed"} { do::end $id $handle } else { Hands $id $handle }
}

proc guest::do::send {id handle bytes} {
    variable ::guest::watches
    if {![dict exists $watches $id $handle number] || [dict get $watches $id $handle number] eq ""} { return -code error "this connection is not open" }
    ::lookout::guest call $id send [dict get $watches $id $handle number] $bytes ""
    return 1
}
# The connection of a watch goes with it.
proc guest::Hangs {id handle} {
    variable watches
    variable conns
    if {![dict exists $watches $id $handle number]} return
    set number [dict get $watches $id $handle number]
    if {$number eq ""} return
    unset -nocomplain conns($id,$number)
    ::lookout::guest call $id end $number "" ""
}
proc guest::do::event-net {id} { return [lindex $::guest::event 0] }
proc guest::do::event-status {id} { return [lindex $::guest::event 1] }

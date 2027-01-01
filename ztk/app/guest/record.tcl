# What the plugins did: a record that nobody can change without a trace.
#
#   record::start FOLDER            the record goes into FOLDER/plugin-record
#   record::did ID WHAT RIGHT ABOUT     a plugin did something. WHAT is one of
#       starts stops        its start and its end. ABOUT is the version, or the fault
#       allowed forbidden   the person switched a right
#       did refused         it used a right, or wanted one that it does not have
#       tried               it wants a connection. `did` comes when there is one
#   record::reached ID RIGHT SERVER ?WHAT?   the first time that it got to a server of its
#                                   manifest, or with `tried` that it asked it
#   record::more ID WHAT RIGHT ABOUT BYTES   and so many more bytes came
#   record::sums ?ID?               writes how many times it did each thing until now
#   record::Page ID                 the page "What it did"
#
# A plugin does nothing past `guest::Call`, so all that it does goes through here. The
# plugin itself has no way to this folder.
#
# Each plugin has a folder of its own with two files, so none can push out the lines of
# another one:
#
#   first.jsonl   each answer of the person, and the first time of each version, of each
#                 server of the manifest, and of each function that the app refused. It
#                 never gets old
#   now.jsonl     all the rest. With a megabyte it gets old, and four older ones stay
#
# A line is one JSON object: `prev` has the SHA-256 of the line before it in its file, and
# `sig`, the last key, the Ed25519 signature of the line with no `sig`. So a line that
# somebody changed, added, or took out shows. The key is in plugin-record/key, which only
# the user can read. Who owns the computer can still throw the whole record away, or cut
# its end off.
#
# The first time that a plugin does a thing in a day gives a line at once. Each next time
# only counts, and one line has the sum each hour. So weeks at sea stay a small file. A
# value is never in here, only its name: no position, and nothing that a person typed.

package require ztcl::crypto
namespace eval record {
    # The folder, and the key pair
    variable folder ""
    variable seed ""
    variable key ""
    # ID,FILE -> the number and the hash of the last line, and the size of the file then
    variable ends
    array set ends {}
    # Why it cannot write, or ""
    variable fault ""
    # ID -> {WHAT RIGHT ABOUT} -> {TIMES BYTES}, what no line has yet
    variable counts {}
    variable summed 0
    # ID -> what `first` has, and ID -> {DAY THINGS}, what had a line today
    variable known {}
    variable today {}
    variable most 1000000
    variable old 4
    # A plugin chooses its names. So many of them have lines of their own each day, and the
    # rest counts with no name.
    variable things 300
    # What the check of the lines found: {STATE LINES WHERE WHY}, and the lines
    variable found {}
    variable lines {}
    variable turn 0
}

proc record::start {where} {
    variable folder
    variable seed
    variable key
    variable fault ""
    if {[catch {
        set folder [file join $where plugin-record]
        file mkdir $folder
        set at [file join $folder key]
        if {![file exists $at]} {
            set f [open $at {WRONLY CREAT EXCL} 0o600]
            puts $f [binary encode hex [Random 32]]
            close $f
        }
        set seed [binary decode hex [string trim [guest::Read $at]]]
        if {[string length $seed] != 32} { error "the key in $at is not whole" }
        set key [binary encode hex [ztcl::crypto pubkey ed25519 $seed]]
    } why]} { set folder ""; Fails $why }
    Hour
}
proc record::Random {count} { ztcl::crypto random $count }
proc record::Hash {line} { binary encode hex [ztcl::crypto hash sha256 [encoding convertto utf-8 $line]] }

# A disk that is full does not stop a plugin: the boat needs its position. The page says it.
proc record::Fails {why} { variable fault; if {$fault eq ""} { puts stderr "the record of the plugins: $why" }; set fault $why }

# One of the two files of a plugin. K counts the older ones.
proc record::File {id name {k 0}} {
    variable folder
    if {[string trim $id .] eq ""} { error "an ID has a letter" }
    return [file join $folder $id $name[expr {$k ? "-$k" : ""}].jsonl]
}

# The end of a file: the next line is tied to it. The power can go in the middle of a
# line, and such a piece goes away. A line that is not right gets no line tied to it, so
# no signature of the app covers it.
proc record::Last {id name} {
    variable ends
    variable known
    set file [File $id $name]
    set n 0
    set prev [string repeat 0 64]
    if {$name eq "first"} { dict set known $id {} }
    if {![file exists $file]} { file mkdir [file dirname $file]; set ends($id,$name) [list 0 $prev 0]; return }
    set text [guest::Read $file]
    if {[string index $text end] ni {"" \n}} {
        set text [string range $text 0 [string last \n $text]]
        set f [open $file.new {WRONLY CREAT TRUNC} 0o600]
        fconfigure $f -encoding utf-8 -translation lf
        puts -nonewline $f $text
        close $f
        file rename -force $file.new $file
    }
    set all [split [string trimright $text \n] \n]
    set line [lindex $all end]
    if {$line ne ""} {
        if {[catch { dict get [Signed $line] n } n]} { set n [llength $all] } else { set prev [Hash $line] }
        if {$name eq "first"} { foreach one $all { catch { set r [ztcl::json parse $one]; dict set known $id [list [dict get $r what] [dict get $r right] [dict get $r about]] 1 } } }
    }
    set ends($id,$name) [list $n $prev [file size $file]]
}

proc record::did {id what right about} {
    variable counts
    variable things
    variable today
    set thing [list $what $right [string range $about 0 200]]
    if {[dict exists $counts $id $thing]} {
        lassign [dict get $counts $id $thing] times all
        dict set counts $id $thing [list [incr times] $all]
        return
    }
    set counted [expr {$what in {did refused tried}}]
    if {$what in {allowed forbidden}} { Write $id first {*}$thing 1 0; return }
    if {$what in {starts refused} && [First $id $thing 1]} { if {$counted} { dict set counts $id $thing {0 0} }; return }
    if {!$counted} { Write $id now {*}$thing 1 0; return }
    set day [clock format [clock seconds] -format %F]
    lassign [dict getdef $today $id {}] was seen
    if {$was ne $day} { set seen {} }
    if {[dict exists $seen $thing]} { dict set counts $id $thing {1 0}; return }
    if {[dict size $seen] >= $things && [lindex $thing 2] ne ""} { did $id $what $right ""; return }
    dict set seen $thing 1
    dict set today $id [list $day $seen]
    Write $id now {*}$thing 1 0
    dict set counts $id $thing {0 0}
}
# Gives THING a line in `first`, which never gets old, and 1 when it is new there. Nothing
# comes here with a name that the plugin made up, or it could fill the file.
proc record::First {id thing times} {
    variable known
    variable folder
    variable things
    if {$folder eq ""} { return 0 }
    if {![dict exists $known $id] && [catch { Last $id first } why]} { Fails $why; return 0 }
    set have [dict get $known $id]
    if {[dict exists $have $thing] || [dict size $have] >= $things} { return 0 }
    Write $id first {*}$thing $times 0
    dict set known $id $thing 1
    return 1
}
# The line in `now` has the address and counts, so this one has no times.
proc record::reached {id right server {what did}} { First $id [list $what $right $server] 0 }
proc record::more {id what right about bytes} {
    variable counts
    set thing [list $what $right [string range $about 0 200]]
    if {![dict exists $counts $id $thing]} { set thing [list $what $right ""] }
    lassign [dict getdef [dict getdef $counts $id {}] $thing {0 0}] times all
    dict set counts $id $thing [list $times [incr all $bytes]]
}

# The sums. What did not happen since the last one is forgotten.
proc record::sums {{only ""}} {
    variable counts
    foreach id [expr {$only eq "" ? [dict keys $counts] : [list $only]}] {
        dict for {thing sum} [dict getdef $counts $id {}] {
            if {$sum ne {0 0}} { Write $id now {*}$thing {*}$sum; dict set counts $id $thing {0 0} } else { dict unset counts $id $thing }
        }
    }
}
proc record::Hour {} {
    variable summed
    after cancel record::Hour
    set now [clock seconds]
    if {$now - $summed >= 3600} { set summed $now; sums }
    after 60000 record::Hour
}

proc record::Write {id name what right about times bytes} {
    variable folder
    variable key
    variable seed
    variable ends
    variable most
    variable fault
    if {$folder eq ""} return
    if {[catch {
        set file [File $id $name]
        # Another window of the app wrote here (LOOKOUT_MULTI=1), or it is the first line.
        if {![info exists ends($id,$name)] || ([file exists $file] ? [file size $file] : 0) != [lindex $ends($id,$name) 2]} { Last $id $name }
        if {$name eq "now" && [lindex $ends($id,$name) 2] > $most} { Turn $id }
        lassign $ends($id,$name) n prev
        set line "\{\"n\":[incr n],\"file\":\"$name\",\"at\":[clock milliseconds],\"plugin\":[guest::Quote $id],\"files\":\"[Files $id]\""
        append line ",\"what\":\"$what\",\"right\":[guest::Quote $right],\"about\":[guest::Quote $about]"
        append line ",\"times\":$times,\"bytes\":$bytes,\"prev\":\"$prev\",\"key\":\"$key\"\}"
        set line "[string range $line 0 end-1],\"sig\":\"[binary encode hex [ztcl::crypto sign ed25519 $seed [encoding convertto utf-8 $line]]]\"\}"
        set f [open $file {WRONLY CREAT APPEND} 0o600]
        fconfigure $f -encoding utf-8 -translation lf
        try { puts $f $line } finally { close $f }
        set ends($id,$name) [list $n [Hash $line] [file size $file]]
        set fault ""
    } why]} { Fails $why }
}

# The hash of the files of the plugin, so a line says which code did it: the manifest with
# the module or with main.tcl, as `package::Files` has it. A plugin of the app has the hash
# of its module.
proc record::Files {id} {
    variable files
    if {![info exists files($id)]} {
        set plugin [dict getdef $::guest::all $id {}]
        set files($id) [expr {[dict exists $plugin hash] ? [dict get $plugin hash] : [binary encode hex [ztcl::crypto hash sha256 [dict getdef $plugin module ""]]]}]
    }
    return $files($id)
}

# Another version of the plugin has other files.
proc record::forget {id} { variable files; unset -nocomplain files($id) }

proc record::Turn {id} {
    variable old
    for {set k $old} {$k > 0} {incr k -1} { if {[file exists [File $id now [expr {$k - 1}]]]} { file rename -force [File $id now [expr {$k - 1}]] [File $id now $k] } }
}

# ---- The check

# Reads the record of a plugin and checks each line, a few at a time, so the window stays
# quick. Then it runs THEN.
proc record::check {id then} {
    variable old
    variable folder
    variable turn
    variable lines {}
    variable found {}
    sums $id
    set all {}
    if {$folder ne "" && [catch {
        if {[file exists [File $id first]]} { foreach line [Lines [File $id first]] { lappend all [list first $line] } }
        for {set k $old} {$k >= 0} {incr k -1} { if {[file exists [File $id now $k]]} { foreach line [Lines [File $id now $k]] { lappend all [list now $line] } } }
        # With five files the oldest lines are gone, as they should.
        set full [file exists [File $id now $old]]
    } why]} { Fails $why; set full 0 }
    if {$all eq ""} { set full 0 }
    Some [incr turn] $id $all $full 0 {} $then
}
proc record::Lines {file} { split [string trimright [guest::Read $file] \n] \n }
# WAS is {FILE NUMBER HASH} of the line before.
proc record::Some {mine id all full at was then} {
    variable turn
    variable lines
    variable found
    if {$mine != $turn} return
    set end [expr {[clock milliseconds] + 8}]
    foreach one [lrange $all $at end] {
        lassign $one name line
        if {[lindex $was 0] ne $name} { set was [list $name [expr {$name eq "now" && $full ? "" : 0}] [string repeat 0 64]] }
        if {[catch { Follows $line $id {*}$was } record]} { set found [list wrong [llength $all] [expr {$at + 1}] $record]; break }
        lappend lines $record
        set was [list $name [dict get $record n] [Hash $line]]
        incr at
        if {[clock milliseconds] > $end} break
    }
    if {$found eq "" && $at < [llength $all]} { after 1 [list record::Some $mine $id $all $full $at $was $then]; return }
    if {$found eq ""} { set found [list whole [llength $all] "" ""] }
    {*}$then
}
# The record in LINE, or an error that says why it is not right. Nothing stands behind the
# signature, as JSON takes the last one of two keys with the same name.
proc record::Signed {line} {
    variable key
    if {![regexp {^(.*),"sig":"([0-9a-f]{128})"\}$} $line - text sig] || [catch { ztcl::json parse $line } record] || ![dict exists $record key]} { error "it is no line of a record" }
    if {[catch { ztcl::crypto verify ed25519 [binary decode hex [dict get $record key]] [encoding convertto utf-8 "$text\}"] [binary decode hex $sig] } good] || !$good} { error "its text is not the one that was signed" }
    if {[dict get $record key] ne $key} { error "another device signed it" }
    return $record
}
# The same for a line of the plugin ID in the file NAME, after the line NUMBER with the
# hash WAS. No number means that older lines went away.
proc record::Follows {line id name number was} {
    set record [Signed $line]
    if {[dict get $record plugin] ne $id || [dict get $record file] ne $name} { error "it belongs to another record" }
    if {$number eq ""} { return $record }
    if {[dict get $record n] != $number + 1 || [dict get $record prev] ne $was} { error [expr {$number ? "a line before it is gone" : "the lines before it are gone"}] }
    return $record
}

# ---- The page

page::define Record record::Page {record::Title}
proc record::Title {id} { return "What it did" }

# Opens the page, and checks the record first
proc record::look {id} { page::go Record $id; check $id [list page::refresh Record] }

proc record::Page {id} {
    variable found
    variable lines
    variable fault
    lassign $found state count where why
    switch $state {
        whole {
            set since [expr {$count ? " since [string trim [clock format [expr {[tcl::mathfunc::min {*}[lmap r $lines { dict get $r at }]] / 1000}] -format {%e %B}]]" : ""}]
            page::state "The record is whole" "This device signed each of the [Times $count line]$since, and each one is tied to the one before." OK good
        }
        wrong { page::state "Somebody changed the record" "Line $where of $count is wrong: $why. What stands below comes before it." Wrong bad }
        default { page::state "The app checks the record" "" "" none }
    }
    if {$fault ne ""} { page::state "The app cannot write the record" $fault Stopped bad }
    # {WHAT RIGHT ABOUT} -> {TIMES BYTES LAST}
    set all {}
    foreach record $lines {
        dict with record {}
        if {$what eq "refused"} { set about "" }
        lassign [dict getdef $all [list $what $right $about] {0 0 0}] was size last
        dict set all [list $what $right $about] [list [expr {$was + $times}] [expr {$size + $bytes}] [expr {max($last, $at)}]]
    }
    if {$state ne "" && $all eq ""} { page::say "It did nothing yet that needs your yes." }
    foreach {title kinds} {"It wanted this, and the app said no" refused "What it did" {did tried} "Starts, stops, and your answers" {starts stops allowed forbidden}} {
        set some [lsort -decreasing -integer -index {1 2} [lmap {thing sum} $all { if {[lindex $thing 0] ni $kinds} continue; list $thing $sum }]]
        if {$some eq ""} continue
        page::head $title
        foreach one [lrange $some 0 59] {
            lassign $one thing sum
            lassign $sum times bytes at
            set sub "[expr {$bytes ? "[Size $bytes], " : ""}][expr {$times || $bytes ? "[Times $times time], last" : "First"}] [When $at]"
            page::state [Words {*}$thing] $sub "" none
        }
        if {[llength $some] > 60} { page::say "And [expr {[llength $some] - 60}] more. The whole record is in [file nativename [file join $::record::folder $id]]." }
    }
}
proc record::Times {n word} { return "$n $word[expr {$n == 1 ? "" : "s"}]" }
proc record::When {at} {
    set at [expr {$at / 1000}]
    return [clock format $at -format [expr {[clock format $at -format %F] eq [clock format [clock seconds] -format %F] ? "%H:%M" : "%e %B, %H:%M"}]]
}
proc record::Size {bytes} { expr {$bytes < 1000 ? "$bytes bytes" : $bytes < 1000000 ? [format "%.0f KB" [expr {$bytes / 1e3}]] : [format "%.1f MB" [expr {$bytes / 1e6}]]} }
# environment.depth.belowTransducer -> depth, below transducer
proc record::Path {path} {
    set parts [split $path .]
    if {[llength $parts] > 1 && [lindex $parts 0] in {navigation environment}} { set parts [lrange $parts 1 end] }
    return [string tolower [regsub -all {([a-z0-9])([A-Z])} [join $parts ", "] {\1 \2}]]
}
# What it wanted. The rights of a connection have a place in the words of the page, which
# has no meaning here.
proc record::Wanted {right} {
    return [dict getdef {tcp "Connect to instruments" udp "Hear what comes on the network" http "Get data from a server" web-socket "Get a stream from a server"} $right [guest::Words $right]]
}
proc record::Words {what right about} {
    switch $what {
        starts { return "Started[expr {$about eq "" ? "" : ", version $about"}]" }
        stops { return [expr {$about eq "" ? "Ended" : "Stopped: $about"}] }
        allowed { return "You allowed: [string tolower [guest::Words $right] 0 0]" }
        refused { return [Wanted $right] }
        forbidden { return "You switched off: [string tolower [guest::Words $right] 0 0]" }
    }
    set words [dict getdef {
        read-boat "Read:" write-boat "Gave the boat:" read-ships "Read the ships around you" write-ships "Added ships"
        draw "Drew on the chart" panel "Showed in the bar" alarm "Alarm:" store "Kept its own data:"
        tcp "Connected to" udp "Listened on port" http "Got data from" web-socket "Got a stream from"
    } $right $right]
    if {$about eq "local" && $right in {tcp http web-socket}} { set about "the network of your boat" }
    if {$what eq "tried"} { return "Asked for a connection to $about" }
    if {$right in {read-boat write-boat}} { set about [Path $about] }
    return [string trimright "$words $about" " :"]
}

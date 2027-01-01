# The panel of a plugin: a page of the app, with the drawing of the plugin in it.
#
#   guest::offer PLUGIN MODULE     a plugin with a panel. PLUGIN is its NAME.json as a
#                                  dict, and MODULE the bytes of its WebAssembly module
#   guest::open ID                 opens its page. The first time it asks for its rights
#   guest::allow ID RIGHT ?BOOL?   what the person said about a right
#   guest::bar ID                  what the plugin gave the bar: {NAME WORDS HEALTH}
#
# The app writes the name of the plugin at the top of the page, and the plugin has only
# the frame below. A plugin has two parts, of one module, and each has a memory of its own:
#
#   panel    runs in an interpreter of its own, while its page is open. The sandbox of ztk
#            leaves it the widgets and the functions of `guests/lookout.wit`
#   work     runs in a thread of its own, from the yes of the person on. It has no widget,
#            and it cannot hold up the window
#
# Each function is a proc guest::do::NAME here, and `rights` says which right it needs.
# The procs in `near` run in the thread too, so a value costs the window nothing.

namespace eval guest {
    variable home [file dirname [file normalize [info script]]]
    # ID -> {name wit ...}: the plugins, and what the person allows each one
    variable all {}
    variable allowed {}
    # ID -> the hash of the files of an installed plugin that the person said yes to
    variable agreed {}
    # ID -> the name of an installed plugin, for when its file does not say it any more
    variable named {}
    # ID -> the interpreter of its panel, and ID -> the thread of its work
    variable running {}
    variable works {}
    # ID -> HANDLE -> what calls the plugin back: `part` and `callback`, and
    #   kind   boat, look, view, ships, settings, told, timer, net, once
    #   paths  the values of the boat
    #   seen   these values at the last call   at     the time of the last call
    #   due    the `after` of the next call    busy   1 while the thread has one
    #   again  1 when something changed meanwhile
    # One of a connection has more (`guest/core.tcl`).
    variable watches {}
    # The part that calls a function now, and for the event of the panel: the values that
    # stay the same in it, and its bytes
    variable part panel
    variable held {}
    variable data {}
    variable event {}
    # ID,PART -> the messages of `tell` that this part has not read yet
    variable owed
    array set owed {}
    # ID -> the messages of the panel to a thread that still starts
    variable early {}
    # ID -> SOURCE -> {STATE TEXT}
    variable statuses {}
    variable next 0
    # The next look at the page "Boat data"
    variable later ""
    # The plugins that raise alarms and had a fault: nobody watches for them until they
    # work again
    variable silent {}
    # What each plugin gave the bar, and why one stopped
    variable bars {}
    variable stopped {}
    # The same with the value in the unit of the boat: another unit makes other words
    variable given {}
    # Each function, with the right that it needs, or `none`. One that is not here does
    # not run, so nobody can add a function and forget its right.
    variable rights
    foreach {right names} {
        read-boat {value age health-of watch position reading}
        draw {
            layer-line layer-area layer-symbol layer-text item-coords-set item-old item-turn item-color item-follow item-ship item-bind
            item-card item-delete view view-watch
        }
        panel bar
        write-boat {publish publish-position}
        read-ships {ships ship-name ships-watch ships-named}
        write-ships ship-publish
        alarm {alarm alarm-over ships-judge}
        tcp tcp
        udp udp
        web-socket web-socket
        http http-get
        store {store-get store-set}
        none {
            color-of look-watch in-words setting setting-items settings-watch tell told event-data event-net event-status
            send timer end now clock status log script
        }
    } { foreach name $names { dict set rights $name $right } }
    # The numbers of the boat itself: a plugin cannot give one of its own such a name.
    variable reserved {
        boat position latitude longitude lat lon speed sog stw boatspeed speedoverground speedthroughwater
        course cog courseoverground heading hdg depth depthbelowkeel alarm alarms
    }
    # ID -> the values that it reads, as the keys of a dict
    variable read {}
    # What the person reads for each right
    variable words {
        read-boat "Read your instruments: position, heading, depth, wind"
        write-boat "Give the boat its values, such as the position"
        read-ships "Read the ships around you"
        write-ships "Add ships"
        draw "Draw on the chart"
        panel "Show its own panel, and a number in the bar"
        alarm "Raise alarms"
        store "Keep its own data"
    }
    # The same for a right that the manifest gives hosts or ports
    variable reach {
        tcp "Connect to instruments on" udp "Hear what comes on" http "Get data from" web-socket "Get a stream from"
    }
    # How much one call of the module may work in the work part, which has a thread of its
    # own. All ships of a busy harbor need up to 5,000,000. A panel holds the
    # window, so it has a limit of time (`longest`). Its count is for a clock that goes back
    # in the middle of a call, and is about half a second on a computer of a desk.
    variable compute 50000000
    variable compute_panel 200000000
    # A panel works in the thread of the window, so while it works nothing else does: no
    # alarm and no finger. One call has 250 ms, and all calls together a quarter of the
    # time. What a panel does not use it saves, up to one second, as its start needs more.
    variable longest 250
    variable saved 1000
    variable share .25
    # ID -> the milliseconds that its panel still has, since when, and how deep it is in calls
    variable time {}
    # The last good position of the boat: when it came, its longitude, and its latitude
    variable place ""
    # The interpreters of the panels that are over a limit
    variable over {}
    # ID -> the timer that shows its new state
    variable shows {}
    # The most that the panel holds, in bytes, and its most widgets: the app lays them out
    # and draws them in time of its own.
    variable room 16000000
    # One in Tcl: to read tcl.wasm takes 48 MB at this time.
    variable room_script 64000000
    # ID -> the last thing that a plugin in Tcl wrote: after an error, this is the error
    variable wrote {}
    variable parts 2000
    # ID -> how many times a plugin stopped with a fault, and when the last time was
    variable tries {}
    # How long it waits before it starts again, in milliseconds
    variable pauses {1000 5000 30000}
    # NAME of a unit: the factor from the unit of the boat, the format, and the words
    variable units {
        none {1 %.1f ""} meters {1 %.1f " m"} meters-per-second {1.9438445 %.1f " kn"}
        degrees {1 %03.0f "°"} kelvin {1 %.1f " °C"} seconds {1 %.0f " s"} percent {1 %.0f " %"}
    }
    # The colors of guests/lookout.wit, and those of theme.css, by day and by night
    variable shades {
        card {--card} ink {--ink} soft {--soft} line {--line} accent {--go} warn {--warn} bad {--badtext}
    }
}

page::define Panel guest::Page guest::Name
page::define Allow guest::Question guest::Name

proc guest::offer {plugin module} {
    variable all
    set id [dict get $plugin id]
    if {![regexp {^[A-Za-z0-9._-]{1,100}$} $id]} { return -code error "an ID has only letters, digits, and . - _" }
    dict set all $id [dict merge {rights {} settings {} version "" origin bundled} $plugin [list module $module]]
}
# A plugin of the app has its rights from the start, and the person can take one away.
proc guest::Allowed {id right} {
    variable all
    variable allowed
    return [dict getdef $allowed $id $right [expr {[dict get $all $id origin] eq "bundled"}]]
}
proc guest::open {id} { page::open [Where $id] $id }
proc guest::allow {id right {on 1}} { variable allowed; dict set allowed $id $right $on }
proc guest::bar {id} { variable bars; if {[dict exists $bars $id]} { dict get $bars $id } }
proc guest::Name {id} { variable all; dict get $all $id name }

# ---- What it may do

# What the plugin says about itself: first of a source that does not run.
proc guest::Says {id} {
    variable statuses
    variable stopped
    if {[dict exists $stopped $id]} { return "It had a fault" }
    if {![dict exists $statuses $id]} return
    set all [dict values [dict get $statuses $id]]
    foreach s $all { if {[lindex $s 0] ne "running"} { return [lindex $s 1] } }
    return [lindex $all 0 1]
}

# The page of a plugin: its panel, or the question when the person did not answer for
# each right that it wants. A new version can want one more.
proc guest::Where {id} {
    variable all
    if {[Asks $id]} { return Allow }
    # A plugin with no panel has only the page of its switches and settings.
    return [expr {[dict exists $all $id panel] ? "Panel" : "Plugin"}]
}
proc guest::Asks {id} {
    variable all
    variable allowed
    if {[dict get $all $id origin] eq "bundled"} { return 0 }
    foreach right [dict get $all $id rights] { if {![dict exists $allowed $id $right]} { return 1 } }
    return 0
}

# PLUGIN is one that the app does not have yet.
proc guest::Words {right {id ""} {plugin ""}} {
    variable words
    variable reach
    variable all
    if {[dict exists $words $right]} { return [dict get $words $right] }
    if {[dict exists $reach $right]} {
        if {$id ne ""} { set plugin [dict get $all $id] }
        set hosts [dict getdef $plugin hosts $right ""]
        if {$right eq "udp"} { set hosts [lmap h $hosts { string cat "port $h" }] }
        return "[dict get $reach $right] [join [lmap h $hosts { expr {$h eq "local" ? "the network of your boat" : $h} }] {, }]"
    }
    return "Something that this version of the app does not know: $right"
}

proc guest::Question {id} {
    variable all
    page::head "It wants to"
    if {[dict get $all $id rights] eq ""} { page::say "None needed." }
    foreach right [dict get $all $id rights] { page::state [Words $right $id] "" "" none }
    page::say "It cannot read your files, and it reaches no other app. You can switch each of these off later."
    page::buttons [list {Cancel page::back} [list Allow [list guest::Answer $id] main]]
}
proc guest::Answer {id} {
    variable all
    foreach right [dict get $all $id rights] { allow $id $right; record::did $id allowed $right "" }
    Keep
    Work $id
    page::back
    page::go [Where $id] $id
}

proc guest::Switch {id right on} {
    allow $id $right $on
    record::did $id [expr {$on ? "allowed" : "forbidden"}] $right ""
    Keep
    # The part in the thread starts again, so it holds nothing that it may not have.
    Rest $id
    Work $id
}

proc guest::Keep {} { variable allowed; variable chosen; variable agreed; variable named; ::lookout::setup guests [dict create rights $allowed settings $chosen files $agreed names $named] }

# ---- The page

proc guest::Page {id} {
    variable all
    variable stopped
    if {[Stopped $id]} return
    lassign [page::own [list panel $id]] w new
    if {[dict get $all $id rights] ne "" || [dict get $all $id settings] ne ""} { page::to "Settings, and what it may do" "" "" [list plugin::Look $id] }
    if {!$new} return
    frame $w.in -container 1 -height [dict get $all $id panel height]
    grid $w.in -sticky ew -padx 12
    grid columnconfigure $w 0 -weight 1
    bind $w.in <Destroy> [list guest::Stop $id]
    # The frame needs its size first, as the plugin draws into it.
    after idle [list guest::Start $id $w.in]
}

# Says so when the plugin had a fault, and gives 1.
proc guest::Stopped {id} {
    variable stopped
    if {![dict exists $stopped $id]} { return 0 }
    page::state "[Name $id] had a fault" "It stopped, and the rest of the app goes on." Off bad
    # Its author reads the error. For others it is only an error in its script.
    variable all
    if {[dict exists $all $id] && [dict get $all $id origin] eq "developer"} { page::say [dict get $stopped $id] }
    page::buttons [list [list "Start it again" [list guest::Again $id] main]]
    return 1
}
proc guest::Again {id} { variable stopped; variable tries; dict unset stopped $id; dict unset tries $id; Work $id; page::refresh [page::at] }

# ---- The plugin

proc guest::Start {id w} {
    variable all
    variable running
    variable watches
    variable compute_panel
    variable next
    if {![winfo exists $w] || [dict exists $running $id] || ![Place $id [list guest::Start $id $w]]} return
    set p guest[incr next]
    interp create $p
    dict set running $id $p
    record::did $id starts "" [dict get $all $id version]
    if {[catch {
        interp bgerror $p [list guest::Fault $id]
        interp alias $p guest::Fault {} guest::Fault
        $p eval [list set argv [list -use [winfo id $w]]]
        load {} Tk $p
        # The page goes on under the plugin.
        $p eval [list ztk::style add "$::guest::theme\n:root, :root.night { background: var(--card); }"]
        Look $id
        interp alias $p lookout {} guest::Call $id panel
        interp alias $p guest::Enter {} guest::Enter $id $p
        interp alias $p guest::Left {} guest::Left $id $p
        # Nothing runs in the panel after a limit, so its error comes from here.
        interp limit $p memory -value [expr {[dict exists $all $id script] ? $::guest::room_script : $::guest::room}] -command [list guest::Over $id $p "memory limit exceeded"]
        interp alias $p guest::Tick {} guest::Tick $id $p
        # ztk brings its commands with the first module, and this one is none. After it,
        # `Narrow` takes away what a plugin must not have.
        $p eval { catch {ztk::wasm::run -data ""} }
        $p eval $::guest::Narrow
        Enter $id $p $::guest::saved
        $p eval [list ztk::wasm::run -sandbox 1 -compute $compute_panel -interface [list [Wit] lookout] -data [dict get $all $id module]]
        Left $id $p
        # Each event of the panel goes through this one: a tap, a key, a timer
        $p eval { trace add execution ztk::wasm::Call enter {guest::Enter ;#}; trace add execution ztk::wasm::Call leave {guest::Left ;#} }
    } why]} { Fault $id $why {} }
}

# What is different for a plugin in the commands of ztk that a module calls:
# - `call` runs any command of Tcl. With it a plugin could stop the clock of `Enter`.
# - `-textvariable` as a text names any variable, also one of ztk. `set-var` is the way.
# - A text has 2,000 bytes, and one piece of a text widget 100,000. The app lays out a
#   text in time that is not counted, and a long one took minutes.
# - After 10,000 bytes of texts the layout comes at once, so its time counts for the plugin.
# ztk counts each call of the module in `calls`, so a trace there reads the clock.
variable guest::Narrow {
    namespace eval ::ztk::wasm {
        variable calls 0
        variable fresh 0
        # The native screens of a phone are no part of the interface, and they are gone in here.
        variable native_imports {}
        proc tk::call {words} { return -code error "a plugin cannot run Tcl" }
        rename tk::set_str tk::Set_str
        proc tk::set_str {w o value} {
            if {$o in {-textvariable -variable}} { return -code error "$o takes a variable of the plugin: use set-var" }
            Set_str $w $o $value
        }
        rename str Str
        proc str {ptr len} {
            variable fresh
            set who [lindex [info level -1] 0]
            if {[string match *wasm::glue::* $who]} {
                set most [expr {[string match *::text_insert $who] ? 100000 : 2000}]
                if {$len > $most} { return -code error "a text has $most bytes at most" }
                if {[incr fresh $len] > 10000} { set fresh 0; ::update idletasks }
            }
            Str $ptr $len
        }
        proc Short {name i op} { upvar #0 ::ztk::wasm::var($i) v; if {[string length $v] > 2000} { set v [string range $v 0 1999] } }
        trace add variable ::ztk::wasm::var write ::ztk::wasm::Short
        trace add variable ::ztk::wasm::calls write {guest::Tick ;#}
    }
}

# The panel is over a limit. `Left` keeps the limit then, so nothing more runs in there.
proc guest::Over {id p why} {
    dict set ::guest::over $p 1
    after idle [list guest::Ended $id $p $why]
}
proc guest::Ended {id p why} { if {[dict getdef $::guest::running $id ""] eq $p} { Fault $id $why } }

# A call of a panel begins, and ends. One that goes on for too long gets an error that the
# plugin cannot catch, and with it the panel is gone (`Fault`), so nothing counts to its end.
# The interpreter of the panel stops at that time, also in the middle of the module. One
# command of the app can go on past it, so the clock gets read at each such call (`Tick`).
proc guest::Enter {id p {most ""}} {
    variable time
    variable saved
    variable share
    if {![dict exists $time $id]} { dict set time $id [list $saved [::clock clicks -milliseconds] 0 0] }
    lassign [dict get $time $id] left since deep end
    if {!$deep} {
        set now [::clock clicks -milliseconds]
        set left [expr {min($saved, $left + ($now - $since) * $share)}]
        set since $now
        set most [expr {round(max(0, min($left, $most eq "" ? $::guest::longest : $most)))}]
        set end [expr {$now + $most}]
        set at [expr {[::clock milliseconds] + $most}]
        interp limit $p time -seconds [expr {$at / 1000}] -milliseconds [expr {$at % 1000}] -command [list guest::Over $id $p "time limit exceeded"]
    }
    dict set time $id [list $left $since [incr deep] $end]
    Tick $id $p
}
proc guest::Tick {id p args} {
    variable time
    if {![dict exists $time $id]} return
    lassign [dict get $time $id] left since deep end
    if {!$deep || [::clock clicks -milliseconds] <= $end} return
    # It ended long ago, so nothing more runs in there.
    interp limit $p time -seconds 1
    Over $id $p "time limit exceeded"
}
proc guest::Left {id p} {
    variable time
    if {![dict exists $time $id]} return
    lassign [dict get $time $id] left since deep
    if {![incr deep -1]} {
        # The layout of what the call drew is a part of its time.
        if {[interp exists $p]} { catch { $p eval {update idletasks} } }
        if {[interp exists $p] && ![catch { $p eval {llength [info commands .?*]} } n] && $n > $::guest::parts} { Over $id $p "it has more than $::guest::parts widgets" }
        set now [::clock clicks -milliseconds]
        if {[interp exists $p] && ![dict exists $::guest::over $p]} { interp limit $p time -seconds {} }
        set left [expr {$left - ($now - $since)}]
        set since $now
    }
    dict set time $id [list $left $since $deep 0]
}

proc guest::Stop {id} {
    variable running
    if {![dict exists $running $id]} return
    set p [dict get $running $id]
    dict unset running $id
    dict unset ::guest::time $id
    dict unset ::guest::over $p
    Forget $id panel
    if {![dict exists $::guest::works $id]} { Leave $id 0 }
    # The plugin can be in the middle of a call when its page goes.
    after idle [list interp delete $p]
}

# Ends all that calls this part of a plugin back.
proc guest::Forget {id part} {
    Erase $id $part
    variable watches
    variable owed
    unset -nocomplain owed($id,$part)
    if {![dict exists $watches $id]} return
    dict for {handle w} [dict get $watches $id] { if {[dict get $w part] eq $part} { do::end $id $handle } }
}

# WHY for the record, which stays: words of the app or of ztcl. Each other text can have a
# value in it.
proc guest::Cause {why} {
    if {$why in {"an error in its script" "it took too much time" "it took too much memory" "it does not keep up with its connection"}} { return $why }
    if {[regexp {^wasm trap: [a-z -]{1,60}$} $why]} { return $why }
    return "it had a fault"
}

# An error that the plugin did not catch, such as an endless loop. The app goes on.
proc guest::Fault {id why {options ""}} {
    variable stopped
    # What `Rest` ended is no fault.
    if {[dict exists $stopped $id] || $why eq "eval unwound"} return
    # ztcl puts the name of what the module did last before these.
    foreach what {time memory} { if {[string match "*$what limit exceeded" $why]} { set why "it took too much $what" } }
    # A module that has no room for its first pages
    if {$why eq "not enough memory"} { set why "it took too much memory" }
    if {[string match "*compute limit reached" $why]} { set why "it took too much time" }
    variable wrote
    variable all
    if {[dict exists $all $id script] && $why eq "wasm trap: unreachable"} {
        # The error of a script can have a position in it, and what the plugin likes. Only its
        # author reads it on the page.
        set text [dict getdef $wrote $id $why]
        dict unset wrote $id
        set why [expr {$text eq "OutOfMemory" ? "it took too much memory" : "an error in its script"}]
        puts stderr "plugin $id: $text"
        dict set stopped $id [expr {[dict get $all $id origin] eq "developer" ? $text : $why}]
    } else {
        puts stderr "plugin $id: $why"
        dict set stopped $id $why
    }
    record::sums $id
    record::did $id stops "" [Cause $why]
    Rest $id [expr {[Mend $id] ? 1 : 2}]
    if {[dict getdef [dict get $all $id] work 0] && "alarm" in [dict get $all $id rights] && [Allowed $id alarm]} { Silent $id 1 }
    after idle [list guest::Refresh $id]
}

# The line at the top of the chart says it at once, and until the plugin says that it works
# again. One that says nothing about itself has ten seconds.
proc guest::Silent {id on} {
    variable silent
    if {$on == [dict exists $silent $id]} return
    if {$on} { dict set silent $id 1 } else { dict unset silent $id }
    after cancel plugin::Hear
    after idle plugin::Hear
}
# The words for the plugins that should raise alarms and can not, or "": first the one
# that stopped last, then one that did not start, then one whose file changed.
proc guest::Silence {} {
    variable silent
    variable allowed
    set mute {}
    # `silent` has the newest one at its end.
    foreach id [lreverse [dict keys $silent]] { dict set mute $id [list [Name $id] stopped " now"] }
    dict for {id about} $::package::lost { if {[dict getdef $allowed $id alarm 0] && ![dict exists $mute $id]} { dict set mute $id [list [lindex $about 0] "does not run" ""] } }
    # The app gave each file the ID for a name.
    dict for {path name} $::package::changed {
        set id [file rootname [file tail $path]]
        if {[dict getdef $allowed $id alarm 0] && ![dict exists $mute $id]} { dict set mute $id [list $name "does not run" ""] }
    }
    if {$mute eq ""} return
    lassign [lindex [dict values $mute] 0] name how now
    set more [expr {[dict size $mute] - 1}]
    set text [expr {$more ? "$how, and $more more: no alarm from them" : "$how: no alarm from it$now"}]
    # A phone has room for some 54 letters, and the end must not be what goes.
    set room [expr {max(8, 53 - [string length $text])}]
    if {[string length $name] > $room} { set name "[string trimright [string range $name 0 $room-2]]…" }
    return "$name $text"
}

# The boat needs its position and its alarms, so a plugin that works with no panel starts
# again by itself: after 1, 5, and 30 seconds. One that then stops once more has a fault that
# does not go away, and the person hears of it. Five good minutes count as a new start.
# Gives 1 when it starts again.
proc guest::Mend {id} {
    variable all
    variable tries
    variable pauses
    if {![dict getdef [dict get $all $id] work 0]} { return 0 }
    set now [::clock milliseconds]
    lassign [dict getdef $tries $id {0 0}] n at
    if {$now - $at > 300000} { set n 0 }
    dict set tries $id [list [expr {$n + 1}] $now]
    # Its open panel says so already, and a message would cover that.
    set seen [expr {[page::at] eq "Panel" && [dict exists $::guest::running $id]}]
    # Who writes the plugin hears of each fault, in place of "started again".
    set own [expr {[dict get $all $id origin] eq "developer"}]
    if {$own} { screen::note [expr {$seen ? "" : "[Name $id] had a fault. Its page says why."}] }
    if {$n < [llength $pauses]} { after [lindex $pauses $n] [list guest::Return $id]; return 1 }
    if {$own || $seen} { return 0 }
    screen::note "[Name $id] stopped and does not start again. You can start it on the page \"Plugins\"." 1
    return 0
}
proc guest::Return {id} {
    variable all
    variable stopped
    if {![dict exists $all $id] || ![dict exists $stopped $id]} return
    dict unset stopped $id
    Work $id
    after 10000 [list guest::Works $id]
    Refresh $id
}
proc guest::Works {id} { if {![dict exists $::guest::stopped $id]} { Silent $id 0 } }

# The page of this plugin, if it is open, and the list
proc guest::Refresh {id} { if {[page::at] in {Panel Plugins Plugin "Boat data"}} { plugin::Ask; page::refresh [page::at] } }

# ---- The part that works with no panel

# Starts it, when the plugin has one and the person answered.
proc guest::Work {id} {
    variable early
    variable all
    variable works
    variable stopped
    variable worker
    variable near
    variable compute
    set plugin [dict get $all $id]
    if {![dict exists $plugin work] || ![dict get $plugin work] || [dict exists $works $id] || [dict exists $stopped $id] || [Asks $id]} return
    if {![Place $id [list guest::Work $id]]} return
    set script "[ztk::wasm::worker]\n[list set id $id]\n[list set window [thread::id]]\n$worker"
    foreach name $near { append script [Copy do::$name] }
    foreach name $::guest::drawing { append script [Copy $name] }
    foreach name {tokens symbols most_items most_points} { append script [list set guest::$name [set ::guest::$name]] \n }
    append script [list proc guest::Name id [list return [Name $id]]] \n [list set guest::card [Shade card]] \n [list set guest::refused [Refused $id]]
    if {[catch { thread::create -memory 64000000 "$script\nthread::wait" } thread]} { Fault $id $thread; return }
    dict set works $id $thread
    dict set early $id {}
    thread::errorproc guest::Broke
    thread::send -async $thread [list Begin [list -start work_init -compute $compute -interface [list [Wit] lookout] -data [dict get $plugin module]]]
    record::did $id starts "" [dict get $plugin version]
}

# A proc as a script that makes it again
proc guest::Copy {name} { return "[list proc guest::$name [info args $name] [info body $name]]\n" }

# FUNCTION -> the right that it lacks
proc guest::Refused {id} {
    variable rights
    variable all
    set refused {}
    dict for {name right} $rights { if {$right ne "none" && ($right ni [dict get $all $id rights] || ![Allowed $id $right])} { dict set refused $name $right } }
    return $refused
}

# What the thread runs beside the host of ztk. A value of the boat that came with the
# event is here already. Each other function goes to the window.
set guest::worker {
    namespace eval guest {
        variable held {}
        variable data {}
        variable event {}
        # The names of the ships of the last `ships`
        variable names {}
        # Its items on the chart, and N -> 1 for what this event changed
        variable items {}
        variable changed
        array set changed {}
        # N -> {CALLBACK SHIP}, as the window has it, and when the last batch went
        variable told {}
        variable drew 0
        variable waits 0
        variable part work
        # The panel counts from 1.
        variable item_next 1000000000
        namespace eval do {}
    }
    proc Window {what args} { thread::send $::window [list guest::Asked $::id [thread::id] $what {*}$args] }
    proc lookout {what args} {
        if {[dict exists $guest::refused $what]} {
            if {![dict exists $guest::held !$what]} { dict set guest::held !$what 1; Tell guest::Denied $::id $what }
            return -code error "it has no right to [dict get $guest::refused $what]"
        }
        if {[info procs ::guest::do::$what] ne ""} { return [guest::do::$what $::id {*}$args] }
        return [Window $what {*}$args]
    }
    proc guest::Value {id path} {
        variable held
        if {![dict exists $held $path]} { dict set held $path [::Window reading $path] }
        return [dict get $held $path]
    }
    proc guest::do::ships {id} { lassign [::Window ships-named] fields ::guest::names; return $fields }
    proc guest::do::ship-name {id mmsi} { dict getdef $::guest::names [expr {$mmsi == $mmsi ? int($mmsi) : 0}] "" }
    proc Tell {what id args} { thread::send -async $::window [list guest::Told $id [thread::id] $what {*}$args] }
    proc guest::Changes {id item} { variable changed; set changed($item) 1 }
    proc guest::Shade {shade} { variable card; return $card }
    # Gives the window what is new on the chart (`guest::Drawn`): what one event draws comes
    # in one frame, and 30 times each second at most.
    proc Draw {} {
        upvar #0 guest::changed changed guest::items items guest::told told guest::drew drew
        if {![array size changed]} return
        set wait [expr {$drew + 33 - [clock milliseconds]}]
        if {$wait > 0} {
            # The clock of the window wakes this thread, which has no `after`.
            if {!$guest::waits} { set guest::waits 1; Tell guest::Soon $::id [thread::id] $wait }
            return
        }
        set drew [clock milliseconds]
        set set {}
        set del {}
        set news {}
        set gone {}
        foreach n [lsort -integer [array names changed]] {
            if {![dict exists $items $::id $n]} {
                if {[dict exists $told $n]} { dict unset told $n; lappend gone $n; lappend del "\"$n\"" }
                continue
            }
            set item [dict get $items $::id $n]
            lappend set [guest::Json $::id $n $item]
            set names [list [dict get $item callback] [dict get $item ship]]
            if {![dict exists $told $n] || [dict get $told $n] ne $names} { dict set told $n $names; lappend news $n {*}$names }
        }
        array unset changed
        if {$set ne "" || $del ne ""} { Tell guest::Drawn $::id [thread::id] "{\"set\":\[[join $set ,]\],\"del\":\[[join $del ,]\]}" $news $gone }
    }
    # The end of the event draws, if there is one.
    proc Later {} { set guest::waits 0; if {!$::busy} Draw }
    proc Redraw {card} {
        set guest::card $card
        foreach n [dict keys [dict getdef $guest::items $::id {}]] { guest::Changes $::id $n }
        Later
    }
    # A thread that waits for the window also takes its next messages, so an event can come
    # in the middle of another one. It waits here: a plugin does one thing at a time.
    set line {}
    set busy 1
    proc Begin {options} {
        if {[catch { ztk::wasm::run {*}$options } why]} { Tell guest::Fault $::id $why; return }
        Draw
        Tell guest::Begun $::id
        Go
    }
    proc Event {args} { lappend ::line $args; if {!$::busy} Go }
    proc Go {} {
        variable ::line
        set ::busy 1
        while {$line ne ""} { set line [lassign $line event]; Do {*}$event }
        set ::busy 0
    }
    proc Do {handle callback held data event} {
        set ::guest::held $held
        set ::guest::event $event
        set ::guest::data $data
        if {[catch { ztk::wasm::event $callback } why]} { Tell guest::Fault $::id $why; return }
        set ::guest::held {}
        Draw
        Tell guest::Done $::id $handle
    }
}
# The thread is ready, so it gets what the panel said before that.
proc guest::Begun {id} {
    variable early
    variable part panel
    if {![dict exists $early $id]} return
    set messages [dict get $early $id]
    dict unset early $id
    foreach m $messages { do::tell $id $m }
}

set guest::near {
    value age health-of position event-data event-net event-status now clock
    layer-line layer-area layer-symbol layer-text item-coords-set item-old item-turn item-color item-follow item-ship item-bind item-card item-delete
}

# Ends it. A thread in a loop stops at its next step.
# FAULT is 1 when it starts again by itself, and 2 when a person must start it.
proc guest::Rest {id {fault 0}} {
    variable works
    variable statuses
    variable bars
    Leave $id $fault
    if {![dict exists $works $id]} return
    set thread [dict get $works $id]
    dict unset works $id
    dict unset ::guest::early $id
    dict unset statuses $id
    dict unset bars $id
    dict unset ::guest::given $id
    hud::other $id
    Forget $id work
    catch { thread::cancel -unwind $thread }
    catch { thread::release $thread }
}

# A thread that ended with an error, such as no more memory.
proc guest::Broke {thread why} {
    variable works
    dict for {id t} $works { if {$t eq $thread} { Fault $id [lindex [split $why \n] 0]; return } }
    # What Rest ended says so.
    if {$why ne "eval unwound"} { puts stderr "a thread: $why" }
}

# The text of the interface. It is one file, for this app and for who writes a plugin.
proc guest::Wit {} {
    variable wit
    if {![info exists wit]} { set wit [Read [file join $::guest::home guests lookout.wit]] }
    return $wit
}
proc guest::Read {path} { set f [::open $path]; fconfigure $f -encoding utf-8; set text [read $f]; close $f; return $text }

# ---- What a plugin asks

# One call of a function of lookout.wit. An error goes back to the plugin, which gets it
# from `last-error`.
proc guest::Call {id part name args} {
    variable rights
    variable all
    if {![dict exists $rights $name]} { return -code error "this version of the app has no $name" }
    set right [dict get $rights $name]
    if {$right ne "none"} {
        if {$right ni [dict get $all $id rights] || ![Allowed $id $right]} { Denied $id $name; return -code error "it has no right to $right" }
    }
    set ::guest::part $part
    if {$part eq "panel" && [dict exists $::guest::running $id]} { Tick $id [dict get $::guest::running $id] }
    set result [do::$name $id {*}$args]
    if {$right ne "none"} { foreach about [About $name $args] { record::did $id did $right $about } }
    return $result
}

# What a thread asks and says. Its last words can come after its end, when the plugin
# already runs again in another thread, and they are not the words of that one.
proc guest::Asked {id thread name args} {
    if {[dict getdef $::guest::works $id ""] ne $thread} { return -code error "this part of the plugin ended" }
    return [Call $id work $name {*}$args]
}
proc guest::Told {id thread what args} { if {[dict getdef $::guest::works $id ""] eq $thread} { $what $id {*}$args } }

proc guest::Denied {id name} { variable rights; record::did $id refused [dict get $rights $name] $name }

# What one call is about, for the record: the name of a value and never the value. One
# word for each line, or nothing. A connection writes its own lines (`guest::Connect`).
proc guest::About {name arguments} {
    switch $name {
        value - age - health-of - reading { return [lrange $arguments 0 0] }
        position { return navigation.position }
        watch { return [lindex $arguments 0] }
        publish { return [lindex $arguments 1] }
        publish-position { return navigation.position }
        alarm { return [list [lindex $arguments 2]] }
        store-get - store-set { return [lrange $arguments 0 0] }
        bar { return [lrange $arguments 0 0] }
        tcp - udp - web-socket - http-get - alarm-over - ships-judge - view - view-watch { return {} }
    }
    return {{}}
}
namespace eval guest::do {}

proc guest::do::value {id path} {
    set v [guest::Value $id $path]
    if {[dict exists $v value]} { return [dict get $v value] }
    return NaN
}
proc guest::do::age {id path} {
    set v [guest::Value $id $path]
    if {[dict exists $v age]} { return [dict get $v age] }
    return NaN
}
proc guest::do::health-of {id path} { dict get {live good lost old none none} [dict get [guest::Value $id $path] state] }
# One reading of the boat. In an event of the panel the value stays the same.
proc guest::Value {id path} {
    variable held
    if {[dict exists $held $path]} { return [dict get $held $path] }
    return [Reading $id $path]
}
proc guest::do::reading {id path} { guest::Reading $id $path }

# The app has 128 places for the values that somebody reads, and it gives none back.
# So one plugin gets 32 of them.
proc guest::Reading {id path} {
    variable read
    # It has two numbers of one source, and the app knows it always.
    if {$path eq "navigation.position"} { return [Place_of_boat] }
    if {![dict exists $read $id $path]} {
        if {[dict exists $read $id] && [dict size [dict get $read $id]] >= 32} { return -code error "a plugin reads 32 values at most" }
        dict set read $id $path 1
    }
    return [lindex [::lookout::boat value $path] 0]
}

# `lookout::boat` gives no numbers of a lost position, so that no screen shows an old place as
# the boat. A plugin gets the last one with its age, as it can need longer than 5 seconds.
proc guest::Place_of_boat {} {
    variable place
    set p [dict merge [lindex [::lookout::boat value navigation.position] 0] [::lookout::boat position]]
    if {![dict exists $p age]} { return $p }
    # When this report came, so the age of one never goes with the place of another
    set at [expr {[::clock milliseconds] - 1000 * [dict get $p age]}]
    if {[dict exists $p lat]} {
        set place [list $at [dict get $p lon] [dict get $p lat]]
    } elseif {[dict get $p state] eq "lost" && $place ne "" && abs([lindex $place 0] - $at) <= 1000} {
        dict set p lon [lindex $place 1]
        dict set p lat [lindex $place 2]
    }
    return $p
}

proc guest::do::position {id} {
    set p [guest::Value $id navigation.position]
    # An old one too, as `value` gives: the plugin decides with `age` or `health-of`.
    if {[dict get $p state] ni {live lost} || ![dict exists $p lat]} { return -code error "the boat has no position" }
    return [list [dict get $p lat] [dict get $p lon]]
}

# ---- What calls a plugin back

proc guest::do::watch {id paths callback} { guest::Watch $id boat $callback $paths }
proc guest::do::look-watch {id callback} { guest::Watch $id look $callback }
proc guest::do::told {id callback} { guest::Watch $id told $callback }
proc guest::do::timer {id seconds again callback} {
    if {!($seconds >= .02 && $seconds < 1e6)} { return -code error "a timer waits 0.02 seconds or more" }
    set handle [guest::Watch $id timer $callback]
    guest::Wait $id $handle [expr {round($seconds * 1000)}] $again
    return $handle
}
proc guest::do::end {id handle} {
    variable ::guest::watches
    if {![dict exists $watches $id $handle]} return
    after cancel [dict get $watches $id $handle due]
    guest::Hangs $id $handle
    dict unset watches $id $handle
}

proc guest::Watch {id kind callback {paths ""}} {
    variable watches
    variable next
    variable part
    if {[dict exists $watches $id] && [dict size [dict get $watches $id]] >= 200} { return -code error "a plugin has 200 watches and timers at most" }
    # The first question for a path starts it in the core.
    set readings [Readings $id $paths]
    dict set watches $id [incr next] [dict create part $part kind $kind callback $callback paths $paths seen [Seen $readings] at 0 due "" busy 0 again 0]
    return $next
}

proc guest::Readings {id paths} {
    set all {}
    foreach path $paths { dict set all $path [Reading $id $path] }
    return $all
}
# Without the age, which grows with nothing new.
proc guest::Seen {readings} { lmap r [dict values $readings] { dict remove $r age } }

# Something of this kind happened.
proc guest::Tell {kind} {
    variable watches
    dict for {id all} $watches { dict for {handle w} $all { if {[dict get $w kind] eq $kind} { Changed $id $handle } } }
}

# Calls back 10 times each second at most, always with the newest values, and never while
# the thread still works on the last call.
proc guest::Changed {id handle} {
    variable watches
    # A callback before this one can have ended it.
    if {![dict exists $watches $id $handle]} return
    set w [dict get $watches $id $handle]
    if {[dict get $w busy]} { dict set watches $id $handle again 1; return }
    if {[dict get $w due] ne ""} return
    if {[dict get $w kind] eq "boat" && [Seen [Readings $id [dict get $w paths]]] eq [dict get $w seen]} return
    set wait [expr {[dict get $w at] + 100 - [clock milliseconds]}]
    if {$wait > 0} { dict set watches $id $handle due [after $wait [list guest::Deliver $id $handle]] } else { Deliver $id $handle }
}

proc guest::Wait {id handle ms again} {
    variable watches
    dict set watches $id $handle due [after $ms [list guest::Rings $id $handle $ms $again]]
}
proc guest::Rings {id handle ms again} {
    variable watches
    if {$again} { Wait $id $handle $ms 1 }
    # A thread that did not finish the last one misses this one.
    if {![dict get $watches $id $handle busy]} { Deliver $id $handle }
    if {!$again && [dict exists $watches $id $handle] && ![dict get $watches $id $handle busy]} { do::end $id $handle }
}

# Calls this part one time.
proc guest::Once {id to callback} {
    variable watches
    variable part $to
    set handle [Watch $id once $callback]
    Deliver $id $handle
    if {$to eq "panel" && [dict exists $watches $id $handle]} { do::end $id $handle }
}

proc guest::Deliver {id handle {bytes ""} {what ""}} {
    variable watches
    variable running
    variable works
    variable held
    variable data
    variable event
    set w [dict get $watches $id $handle]
    # A last call of a thread that ended came after its end.
    if {[dict get $w part] eq "work" && ![dict exists $works $id]} { do::end $id $handle; return }
    set readings [Readings $id [dict get $w paths]]
    dict set watches $id $handle seen [Seen $readings]
    dict set watches $id $handle at [clock milliseconds]
    if {[dict get $w kind] ne "timer"} { dict set watches $id $handle due "" }
    if {[dict get $w part] eq "work"} {
        dict set watches $id $handle busy 1
        thread::send -async [dict get $works $id] [list Event $handle [dict get $w callback] $readings $bytes $what]
        return
    }
    set held $readings
    set data $bytes
    set event $what
    set p [dict get $running $id]
    Enter $id $p
    set bad [catch { $p eval [list ztk::wasm::event [dict get $w callback]] } why]
    Left $id $p
    set held {}
    if {$bad} { Fault $id $why }
}

# The thread did one event.
proc guest::Done {id handle} {
    variable watches
    variable owed
    if {![dict exists $watches $id $handle]} return
    set w [dict get $watches $id $handle]
    dict set watches $id $handle busy 0
    switch [dict get $w kind] {
        told { incr owed($id,work) -1 }
        once { do::end $id $handle }
        net { Handed $id $handle }
        timer { if {[dict get $w due] ni [after info]} { do::end $id $handle } }
        default { if {[dict get $w again]} { dict set watches $id $handle again 0; Changed $id $handle } }
    }
}

# From one part of a plugin to the other. With no panel open, nobody hears it.
proc guest::do::tell {id bytes} {
    set to [expr {$::guest::part eq "work" ? "panel" : "work"}]
    if {$to eq "work" && [dict exists $::guest::early $id]} {
        if {[llength [dict get $::guest::early $id]] >= 100} { return -code error "the other part does not keep up" }
        dict lappend ::guest::early $id $bytes
        return
    }
    if {![dict exists $::guest::watches $id]} return
    dict for {handle w} [dict get $::guest::watches $id] {
        if {[dict get $w kind] ne "told" || [dict get $w part] ne $to} continue
        if {[incr ::guest::owed($id,$to)] > 100} { incr ::guest::owed($id,$to) -1; return -code error "the other part does not keep up" }
        # Never inside of the call that this one is a part of
        if {$to eq "work"} { guest::Deliver $id $handle $bytes } else { after 0 [list guest::Hears $id $handle $bytes] }
    }
}
proc guest::Hears {id handle bytes} {
    variable watches
    variable owed
    if {![dict exists $watches $id $handle]} return
    incr owed($id,panel) -1
    Deliver $id $handle $bytes
}
proc guest::do::event-data {id} { return $::guest::data }

proc guest::do::now {id} { expr {[::clock microseconds] / 1e6} }
proc guest::do::clock {id} { expr {[::clock clicks -microseconds] / 1e6} }

proc guest::do::status {id source state text} {
    dict set ::guest::statuses $id $source [list $state [string range $text 0 200]]
    if {$state ne "starting"} { guest::Silent $id 0 }
    # Five times each second at most: a plugin that never ends to call this left the window
    # no time for anything else.
    variable ::guest::shows
    if {[dict exists $shows $id]} return
    dict set shows $id [after 200 [list apply {{id} { dict unset ::guest::shows $id; guest::Refresh $id }} $id]]
}
# A plugin in Tcl reads its own text with it, and for each other one it is empty.
proc guest::do::script {id} { dict getdef [dict get $::guest::all $id] script "" }
proc guest::do::log {id text} {
    if {[dict exists $::guest::all $id script]} { dict set ::guest::wrote $id [lindex [split $text \n] 0] }
    puts stderr "plugin $id: [string range $text 0 1000]"
}

proc guest::do::bar {id name value unit health} {
    variable ::guest::bars
    variable ::guest::given
    # Most calls bring the name of the last one again.
    if {![dict exists $given $id] || [lindex [dict get $given $id] 0] ne $name} { guest::Named $name }
    dict set given $id [list $name $value $unit $health]
    set new [list $name [expr {$health eq "none" ? "" : [in-words $id $value $unit]}] $health]
    # Most calls bring the same words again.
    if {[dict exists $bars $id] && [dict get $bars $id] eq $new} return
    dict set bars $id $new
    hud::other $id {*}$new
    # The page with all numbers follows two times each second.
    variable ::guest::later
    if {[page::at] eq "Boat data" && $later eq ""} {
        set later [after 500 { set guest::later ""; if {[page::at] eq "Boat data"} { page::refresh "Boat data" } }]
    }
}
# A person must not read the number of a plugin as one of the boat.
proc guest::Named {name} {
    variable reserved
    if {[string trim $name] eq "" || [string length $name] > 24} { return -code error "the name of a number has 1 to 24 letters" }
    set why [package::Hides $name]
    if {$why ne ""} { return -code error "the name of the number $why" }
    if {[string tolower [regsub -all {[^[:alpha:]]} $name ""]] in $reserved} { return -code error "$name is a number of the boat" }
}
# The numbers of the plugins, for the page "Boat data". The bar of a phone has none, and
# that of a wide window not all.
proc guest::Numbers {} {
    set all [hud::given]
    if {$all eq ""} return
    page::head "From the plugins"
    dict for {id number} $all {
        lassign $number name words health
        if {$words eq ""} { set words "– –" } elseif {$health eq "old"} { append words ", old" }
        page::to [hud::Owned $id $name] "" $words [list guest::open $id]
    }
}

proc guest::do::in-words {id value unit} {
    if {$value != $value} { return "" }
    lassign [dict get $::guest::units $unit] factor format words
    if {$unit eq "meters" && [::lookout::mariner get depth-unit] eq "feet"} { set factor [expr {1 / 0.3048}]; set words " ft" }
    if {$unit eq "degrees"} { set value [expr {round($value) % 360}] }
    if {$unit eq "kelvin"} { set value [expr {$value - 273.15}] }
    return [format $format [expr {$value * $factor}]]$words
}

proc guest::do::color-of {id shade} {
    scan [guest::Shade $shade] #%2x%2x%2x r g b
    # The module has 32 bits with a sign.
    set n [expr {$r << 24 | $g << 16 | $b << 8 | 255}]
    return [expr {$n >= 1 << 31 ? $n - (1 << 32) : $n}]
}

# ---- The look

set guest::theme [guest::Read [file join $guest::home theme.css]]

# The token of a shade, from the part of theme.css for the day or the night.
proc guest::Shade {shade} {
    variable theme
    variable shades
    set token [dict get $shades $shade]
    set from [expr {$::screen::night ? [string first ":root.night \{" $theme] : 0}]
    if {![regexp -start $from -- "$token: (#\[0-9a-f\]{6})" $theme -> color]} { return -code error "theme.css has no $token" }
    return $color
}

# A plugin at night is dark too: its window has the class of the window of the app.
proc guest::Look {id} {
    variable running
    [dict get $running $id] eval [list ztk::class . [expr {$::screen::night ? "add" : "remove"}] night]
}
proc guest::Looks {} { variable running; foreach id [dict keys $running] { Look $id }; Tell look }

# The start: NAME.json and NAME.wasm in the folder `guests` are a plugin with a panel.
proc guest::Begin {} {
    variable home
    variable allowed
    variable chosen
    variable agreed
    variable named
    # A text of another version: the person answers again.
    set text [::lookout::setup guests]
    if {![string is dict $text]} { set text "" }
    set allowed [dict getdef $text rights ""]
    set chosen [dict getdef $text settings ""]
    set agreed [dict getdef $text files ""]
    set named [dict getdef $text names ""]
    foreach file [lsort [glob -nocomplain -directory [file join $home guests] *.json]] {
        if {[catch {
            set plugin [ztcl::json parse [Read $file]]
            set f [::open [file rootname $file].wasm rb]
            set module [read $f]
            close $f
            offer $plugin $module
            Inherit [dict get $plugin id]
            Work [dict get $plugin id]
        } why]} { puts stderr "plugin [file tail $file]: $why" }
    }
    Listen
}

proc guest::Listen {} {
    app::on . <<LookoutBoat>> {guest::Tell boat}
    app::on . <<LookoutMariner>> { guest::Looks; guest::Bars; guest::Redraw }
    app::on . <<LookoutView>> {guest::Tell view}
    app::on . <<LookoutChart>> guest::Charts
    app::on . <<LookoutGuests>> guest::News
    app::on . <<LookoutShips>> guest::Ships
}
proc guest::Bars {} { variable given; dict for {id all} $given { do::bar $id {*}$all } }

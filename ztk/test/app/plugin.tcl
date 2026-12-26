# What the tests of the plugins share (guest.test, alarm.test, source.test): a plugin of the app that runs
# in its thread, the boat and the ships that it hears of, and what it asked the core.

# Waits until SCRIPT gives WANT, 10 seconds at most, and gives what it gave last. The part
# of a plugin in the thread needs real time, and an `after` of the headless backend takes
# none.
proc soon {want script} {
    set until [expr {[clock milliseconds] + 10000}]
    while {[clock milliseconds] < $until} {
        if {[set got [uplevel 1 $script]] eq $want} break
        after 10
        update
    }
    return $got
}

# The last batch that a plugin drew, or "" with none
proc drawn {} { lindex [lindex [core::calls {chart draw *}] end] 3 }

# What a plugin asked the core with this word, without its ID
proc asked {what} { lmap c [core::calls [list guest call * $what *]] { lrange $c 4 6 } }

# The same for each plugin that is a source. WAY is how it connects.
proc source_on {name key item way} {
    core::screen
    set ::source org.beetlebug.$name
    set ::way $way
    foreach id [dict keys $::guest::works] { guest::Rest $id }
    foreach v {watches stopped statuses places stores chosen allowed sources} { set ::guest::$v {} }
    set f [open [file join $::root app/guests/$name.json]]; fconfigure $f -encoding utf-8
    set plugin [ztcl::json parse [read $f]]; close $f
    if {$item ne ""} { dict set ::guest::chosen $::source $key [list $item] }
    guest::offer $plugin [module $name]
    set ::core::calls {}
    guest::Work $::source
    if {$item ne ""} { set ::link [dialed 1] }
}

# The handle of the connection after the plugin dialed COUNT times
proc dialed {count} {
    soon $count { llength [asked $::way] }
    soon 1 { expr {[link] ne ""} }
    return [link]
}

proc link {} {
    dict for {h w} [dict getdef $::guest::watches $::source {}] { if {[dict get $w kind] eq "net"} { return $h } }
}

proc unplug {} { guest::Rest $::source; dict unset ::guest::all $::source; foreach v {statuses chosen watches places sources} { set ::guest::$v {} } }

# What the app drew for the plugin: kind, color, and the points or the sign and its turn
proc scene {} {
    set all {}
    foreach c [core::calls {chart draw *}] {
        set batch [ztcl::json parse [lindex $c 3]]
        foreach id [dict get $batch del] { dict unset all $id }
        foreach o [dict get $batch set] { dict set all [dict get $o id] $o }
    }
    return [lsort [lmap o [dict values $all] {
        set kind [dict get $o kind]
        list $kind [dict getdef $o anchor fixed] [switch $kind {
            polyline { list [dict get $o color] [dict get $o width_pt] [llength [dict get $o pts]] }
            symbol { list [dict get $o sym] [dict get $o rot_deg] }
            canvas { dict get $o at }
        }]
    }]]
}

proc boat {place args} {
    set ::core::fix $place
    foreach path {headingTrue headingMagnetic courseOverGroundTrue speedOverGround} { dict set ::core::values navigation.$path {state none} }
    foreach {path value} $args { dict set ::core::values navigation.$path [list value $value age 0 state live] }
    core::tell Boat
}

# The ships that the core has: {MMSI NAME LAT LON SPEED COURSE HEADING AGE ?FIELD VALUE ...?}
proc hear_ships {args} {
    set fields {}
    set names {}
    foreach ship $args {
        set more [lassign $ship mmsi name lat lon speed course heading age]
        set f [dict merge {kind -1 aid 0 virtual 0 off NaN distress 0 test NaN} $more]
        lappend fields $mmsi $lat $lon $speed $course $heading $age {*}[lmap k {kind aid virtual off distress test} { dict get $f $k }]
        dict set names $mmsi $name
    }
    set ::core::ships [list $fields $names]
    core::tell Ships
}

proc rang {} { lmap c [asked alarm] { set a [ztcl::json parse [lindex $c 1]]; list [dict get $a key] [dict get $a severity] [dict get $a body] } }

proc found {} { lmap {mmsi cpa tcpa state} [dict getdef $::guest::judged org.beetlebug.ais {}] { list [expr {int($mmsi)}] [expr {int($state)}] } }

proc says_ships {} { guest::Says org.beetlebug.ais }

# The boat goes north with 5 m/s.
proc under_way {} { boat {state live age 0 lon -76 lat 39} speedOverGround 5 courseOverGroundTrue 0 }

# Comes from the north, and will hit the boat in 3 minutes
set ::comes {899000001 ANNE 39.02 -76 5 180 180 1}

# From here on, `passes SECONDS` moves the clock of the plugin, which is in its thread.
proc own_clock {} {
    thread::send -async [dict get $::guest::works $::source] {
        set ahead 0
        proc guest::do::clock {id} { expr {([::clock clicks -microseconds] + $::ahead) / 1e6} }
    }
}
proc passes {seconds} { thread::send -async [dict get $::guest::works $::source] [list incr ::ahead [expr {round($seconds * 1e6)}]] }

# ---- Sources

# The app with the true plugin and one source: the handle of its connection is `$link`.
proc gateway {{fields {}}} {
    source_on nmea0183 connections [dict merge {id a name "" host 10.0.0.5 port 10110 mmsi "" enabled 1} $fields] tcp
}
proc hears {kind {bytes ""}} { guest::Hear $::source $::link $kind 0 $bytes; update }
proc nmea {args} {
    return [join [lmap s $args {
        set sum 0
        foreach c [split [string range $s 1 end] ""] { set sum [expr {$sum ^ [scan $c %c]}] }
        format "%s*%02X\r\n" $s $sum
    }] ""]
}
proc stated {source} { dict getdef $::guest::statuses $::source $source "" }

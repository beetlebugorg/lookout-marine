# What the boat of a demo sends fits the chart and its own way: the depth, the
# heading, the course, and the speed. It needs a display, as demo.tcl does:
#
#   xvfb-run -a zig-out/bin/lookout test/core/demo-numbers.tcl DEMO CHART ...
#
# It plays DEMO once and listens as an app does. Then it goes to each place where the
# boat was, looks at the chart there from near, and compares. So it finds a wrong
# number on a new way, too. A demo with no boat of its own has nothing to compare.
#
# A deep area can go from 18 to 91 meters. So the number has to fit the printed depths
# near the boat, too: a person sees them beside it.
#
# The boat of a demo has no tide. A real one has some, so the chart may be up to a
# meter less than the number, and never more.

set here [file dirname [file normalize [info script]]]
set argv [lassign $argv demo]
set argv [list $demo -mouse {*}$argv]
source [file join $here ../../demo/play.tcl]
wm geometry . 1280x800

# The boat has some meters for its answer, and so long may the number be the one of
# the place before or after.
set beside 25
set tide 1.0
set failed 0
proc check {what ok} { puts "[expr {$ok ? "ok" : "FAILED"}] $what"; if {!$ok} { set ::failed 1 } }
proc until {script {seconds 20}} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {![uplevel #0 [list expr $script]] && [clock milliseconds] < $end} { after 20 {set ::tick 1}; vwait ::tick }
    uplevel #0 [list expr $script]
}
if {[lsearch -exact -index 2 $demo::steps boat] < 0} { puts "ok [file tail $demo] has no boat of its own"; exit 0 }

proc degrees {v side} {
    regexp {^(\d+)(\d\d\.\d+)$} $v - whole minutes
    expr {([scan $whole %d] + $minutes / 60.0) * ($side in {S W} ? -1 : 1)}
}
# {NORTH EAST} from one place to another, in meters
proc between {lat lon lat1 lon1} {
    list [expr {($lat1 - $lat) * 111120}] [expr {($lon1 - $lon) * 111320 * cos($lat * acos(-1) / 180)}]
}
proc far {args} { lassign [between {*}$args] north east; expr {hypot($north, $east)} }
proc turn {a b} { expr {abs(fmod($a - $b + 540, 360) - 180)} }

# ---- What it sends: MS LAT LON KNOTS COURSE HEADING DEPTH of each time

set sent {}
set now {}
proc hear {line} {
    global sent now
    set words [split [lindex [split $line *] 0] ,]
    switch -glob [lindex $words 0] {
        *RMC {
            if {$now ne ""} { lappend sent $now }
            lassign $words - - - lat ns lon ew knots course
            set now [list [clock milliseconds] [degrees $lat $ns] [degrees $lon $ew] $knots $course "" ""]
        }
        *HDT { if {$now ne ""} { lset now 5 [lindex $words 1] } }
        *DPT { if {$now ne ""} { lset now 6 [lindex $words 1] } }
    }
}
check "the boat sails" [until {$demo::server ne ""} 60]
set c [socket 127.0.0.1 10110]
fconfigure $c -blocking 0 -buffering line
fileevent $c readable { while {[gets $c line] >= 0} { hear [string trim $line] }; if {[eof $c]} { close $c } }
check "the demo comes to its end" [until {!$demo::playing} 240]
check "the boat sent its place, [llength $sent] times" [expr {[llength $sent] > 20}]

# ---- The way: heading, course, and speed fit the places

set wrong {}

foreach at $sent {
    lassign $at ms lat lon knots course heading
    if {$heading eq "" || [turn $heading $course] > .2} { lappend wrong "heading $heading, course $course at $lat $lon" }
}
check "the heading is the course: [lindex $wrong 0]" [expr {$wrong eq ""}]
set wrong {}
set fast {}
foreach at $sent {
    # From two seconds before to two seconds after
    lassign $at ms lat lon knots course
    set a [lsearch -bisect -integer -index 0 $sent [expr {$ms - 2000}]]
    set b [lsearch -bisect -integer -index 0 $sent [expr {$ms + 2000}]]
    if {$a < 0 || $b >= [llength $sent] - 1} continue
    lassign [lindex $sent $a] from lat0 lon0
    lassign [lindex $sent $b] to lat1 lon1
    lassign [between $lat0 $lon0 $lat1 $lon1] north east
    set meters [expr {hypot($north, $east)}]
    set went [expr {$meters / ($to - $from) * 3600 / 1.852}]
    if {abs($went - $knots) > .5} { lappend fast "[format %.1f $went] kn and it says $knots at $lat $lon" }
    if {$meters < 4} continue
    set true [expr {fmod(atan2($east, $north) * 180 / acos(-1) + 360, 360)}]
    if {[turn $true $course] > 12} { lappend wrong "it goes [format %.0f $true] and says $course at $lat $lon" }
}
check "it goes where its bow points: [llength $wrong] wrong, [lindex $wrong 0]" [expr {$wrong eq ""}]
check "its speed is the one that it says: [llength $fast] wrong, [lindex $fast 0]" [expr {$fast eq ""}]

# ---- The depths that a chart file prints: {LAT LON METERS ...}

# A press on the chart does not answer with them, so they come out of the file.
proc printed {file} {
    set f [open $file rb]
    set all [read $f]
    close $f
    set out {}
    set scale 1e7
    set tenth 10.0
    for {set at 0} {$at + 24 < [string length $all]} {incr at $long} {
        set head [string range $all $at $at+23]
        scan [string range $head 0 4] %d long
        scan [string range $head 12 16] %d base
        lassign [split [string range $head 20 23] ""] a b - t
        # The first record only describes the others.
        if {[string index $head 6] eq "L"} continue
        for {set i [expr {$at + 24}]} {[string index $all $i] ne "\x1e"} {incr i [expr {$t + $a + $b}]} {
            set tag [string range $all $i [expr {$i + $t - 1}]]
            if {$tag ni {DSPM SG3D}} continue
            scan [string range $all [expr {$i + $t}] [expr {$i + $t + $a - 1}]] %d size
            scan [string range $all [expr {$i + $t + $a}] [expr {$i + $t + $a + $b - 1}]] %d from
            set field [string range $all [expr {$at + $base + $from}] [expr {$at + $base + $from + $size - 2}]]
            if {$tag eq "DSPM"} {
                # COMF and SOMF, by which the whole numbers are divided
                binary scan $field @16iuiu scale tenth
                continue
            }
            binary scan $field i* numbers
            foreach {y x z} $numbers { lappend out [expr {$y / double($scale)}] [expr {$x / double($scale)}] [expr {$z / double($tenth)}] }
        }
    }
    return $out
}
set soundings {}
foreach file $argv { if {[string match *.000 $file]} { lappend soundings {*}[printed $file] } }

# ---- The chart: the depth fits the water under the boat

# Each depth area and each printed depth at a place: {{LOW HIGH} ...}. A shoal beside the
# place is in the answer, too, and it counts: the chart is asked from near.
proc water {lat lon} {
    variable answer ""
    ::lookout::pick at $lon $lat -command {apply {{status value args} { set ::answer [list $status $value] }}}
    until {$::answer ne ""} 5
    lassign $::answer status value
    if {$status ne "ok"} { return }
    set out {}
    foreach thing $value {
        if {[dict get $thing class] ni {DEPARE DRGARE}} continue
        lassign [demo::Depth [list $thing]] low high
        if {$low ne ""} { lappend out [list $low $high] }
    }
    return $out
}
::lookout::chart follow 0
::lookout::chart glide 0
set wrong {}
set none 0
set odd {}
set compared 0
set asked 0
set last ""
foreach at $sent {
    lassign $at ms lat lon knots course - depth
    if {$last ne "" && [far {*}$last $lat $lon] < 10} continue
    set last [list $lat $lon]
    # The app needs some seconds for the first number.
    if {$ms - [lindex $sent 0 0] < 5000} continue
    ::lookout::chart go $lon $lat -zoom 16 -rotation 0 -ease 0
    until 0 .3
    until {![::lookout::chart building] && ![chart::Waits]} 20
    set all {}
    foreach back [list 0 -$beside $beside] {
        set r [expr {$course * acos(-1) / 180}]
        set y [expr {$lat + $back * cos($r) / 111120}]
        set x [expr {$lon + $back * sin($r) / 111320 / cos($lat * acos(-1) / 180)}]
        lappend all {*}[water $y $x]
    }
    if {$all eq ""} continue
    incr asked
    if {$depth eq ""} { incr none; continue }
    set fits 0
    foreach area $all { lassign $area low high; if {$depth >= $low - .1 && $depth <= $high + $tide} { set fits 1 } }
    if {!$fits} { lappend wrong "$depth m at [format "%.5f %.5f" $lat $lon], the chart has [join [lmap a [lsort -unique $all] { join $a – }] {, }]" }
    # A person compares it with the printed depths around the boat. Between them the
    # bottom goes up and down a little.
    set near {}
    foreach {y x z} $soundings {
        if {abs($y - $lat) < .002 && abs($x - $lon) < .003 && [far $lat $lon $y $x] <= 120} { lappend near $z }
    }
    if {$near ne ""} {
        incr compared
        set near [lsort -real $near]
        if {$depth < [lindex $near 0] * .8 - .5 || $depth > [lindex $near end] * 1.2 + $tide} {
            lappend odd "$depth m at [format "%.5f %.5f" $lat $lon], and the chart prints $near there"
        }
    }
    puts "  [format "%.1f s %.5f %.5f" [expr {($ms - [lindex $sent 0 0]) / 1000.0}] $lat $lon] sent $depth chart [lsort -unique $all] printed $near"
}
check "the chart has water at the places of the boat: $asked" [expr {$asked > 0}]
check "each place has a depth: $none without" [expr {$none == 0}]
foreach line $wrong { puts "  $line" }
check "the depth fits the chart: [llength $wrong] of $asked wrong" [expr {$wrong eq ""}]
foreach line $odd { puts "  $line" }
check "the depth fits the printed ones near the boat: [llength $odd] of $compared wrong" [expr {$odd eq ""}]
exit $failed

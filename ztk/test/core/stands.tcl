# A symbol under the pointer stands still while a person zooms, with the real core:
#
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/stands.tcl CHART
#
# CHART has the wreck at 38.9441714 N, 76.4311120 W (US5MD1MC). It
# stands alone, so nothing else is under the pointer.
set lon -76.4311120
set lat 38.9441714
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]

set failed 0
proc check {what ok} { puts "[expr {$ok ? "ok" : "FAILED"}] $what"; if {!$ok} { set ::failed 1 } }
proc W {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::q 1}; vwait ::q } }
proc until {script {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { if {[uplevel #0 [list expr $script]]} { return 1 }; W 10 }
    return 0
}
start::close
check "the chart opens" [until {[lindex [lookout::chart state] 0] eq "open"}]
W 2000

# Where the true place of the wreck is on the screen
proc spot {} { lrange [lindex [lookout::chart pins] 1] 0 1 }
proc off {a b} { expr {hypot([lindex $a 0] - [lindex $b 0], [lindex $a 1] - [lindex $b 1])} }
proc begin {scale} {
    lookout::chart go $::lon $::lat -scale $scale -ease 0
    # Not in the middle, as a zoom about the middle keeps that anyway
    W 300
    lookout::chart pan 120 80
    lookout::chart pin wreck $::lon $::lat
    until {![lookout::chart building]}
    W 1500
}
# Zooms by STEPS of a quarter at a point beside the true place, and gives how far that
# place went.
proc zoomed {dx dy steps args} {
    set from [spot]
    lassign $from x y
    for {set i 0} {$i < abs($steps)} {incr i} {
        lookout::chart zoom [expr {$steps > 0 ? .25 : -.25}] -at [list [expr {$x + $dx}] [expr {$y + $dy}]] {*}$args
        W 30
    }
    W 1500
    off $from [spot]
}

#: test chart.zoom-20 {from 1:80,000 to 1:5,000 the symbol under the pointer moves less than one point}
begin 80000
set gone [zoomed 0 -5 16 -symbol 1]
check "from 1:80,000 to 1:[expr {round([lookout::chart scale])}] the wreck moves [format %.2f $gone] points" [expr {$gone < 1 && abs([lookout::chart scale] / 5000 - 1) < .02}]
set gone [zoomed 0 -5 -16 -symbol 1]
check "and back it moves [format %.2f $gone] points" [expr {$gone < 1}]

#: test chart.zoom-21 {with a pinch of a touchpad too}
begin 40000
set gone [zoomed 2 -5 8 -symbol 1 -ease 0]
check "with no ease it moves [format %.2f $gone] points" [expr {$gone < 1}]

#: test chart.zoom-22 {beside a symbol the point under the pointer stays, as before}
begin 40000
set gone [zoomed 60 45 4 -symbol 1]
check "75 points beside the wreck it goes away by [format %.1f $gone] points" [expr {abs($gone - 75) < 1}]
begin 40000
set gone [zoomed 0 -5 8]
check "without the option it goes away by [format %.1f $gone] points" [expr {abs($gone - 15) < 1}]
exit $failed

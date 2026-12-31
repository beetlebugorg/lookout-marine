# The chart follows a boat that moves, and turns with it, with the real core and
# the real plugins:
#     MOVE=1 QUIET=16 test/core/boat.sh zig-out/bin/lookout test/core/follow.tcl
set argv ""
# The app has the plugins, and its first page goes away.
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + 12000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [lookout::boat position], [lookout::chart view], [lookout::chart follow] [lookout::chart courseup], pin [lookout::chart pins]"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
proc view {i} { lindex [lookout::chart view] $i }
proc boat {what} { set p [lookout::boat position]; expr {[dict exists $p $what] ? [dict get $p $what] : 0} }
proc course {} { set d [lindex [lookout::boat value navigation.courseOverGroundTrue] 0]; expr {[dict exists $d value] ? [dict get $d value] : 0} }
# The angle between two directions, 0 to 180
proc apart {a b} { set d [expr {fmod(abs($a - $b), 360)}]; expr {min($d, 360 - $d)} }
# Where the boat is on the chart now, in parts of the width and the height
proc at {} {
    lookout::chart pin boat [boat lon] [boat lat]
    wait 60
    set p [lookout::chart pins]
    if {![dict exists $p boat]} { return {-1 -1} }
    lassign [dict get $p boat] x y
    list [expr {double($x) / $::width}] [expr {double($y) / $::height}]
}

check "a boat" {[dict get [lookout::boat position] state] eq "live"}
set width [winfo width .chart]
set height [winfo height .chart]
lookout::chart go -76.4767 38.9763 -scale 20000
lookout::chart follow 1
check "the chart follows" {[lookout::chart follow] eq "on"}
set from [view 0]
#: test chart.follow-3 {the chart moves with the boat, and keeps it in one place}
check "the chart goes east with the boat" {[view 0] - $from > 0.001}
check "the boat is in the middle, and there is more water before it" {[lassign [at] x y; expr {abs($x - .5) < .03 && $y > .6 && $y < .9}]}
#: test chart.course-up-1 {the course of the boat points up, and the chart turns when it changes}
lookout::chart courseup 1
check "the course of 90 degrees points up" {[lookout::chart courseup] eq "on" && min([apart [view 3] 90], [apart [view 3] 270]) < 2}
set first [view 3]
check "the boat turned to 180 degrees" {abs([course] - 180) < 1}
check "the chart turned with it, by 90 degrees" {[apart [view 3] 180] < 2 && abs([apart [view 3] $first] - 90) < 3}
check "the boat is still in its place" {[lassign [at] x y; expr {abs($x - .5) < .03 && $y > .6 && $y < .9}]}
# The place of the water before the boat: south of it, and up on the screen
lookout::chart pin before [boat lon] [expr {[boat lat] - .005}]
check "the water before it is above it" {[dict exists [lookout::chart pins] before] && [lindex [dict get [lookout::chart pins] before] 1] < [lindex [dict get [lookout::chart pins] boat] 1] - 50}
lookout::chart courseup 0
lookout::chart northup
check "north is up again" {[lookout::chart courseup] eq "off" && [apart [view 3] 0] < .1}
#: test chart.follow-4 {a drag by hand ends it, and the next position moves nothing}
lookout::chart pan 200 0
check "a drag ends it" {[lookout::chart follow] eq "off"}
wait 400
set still [lookout::chart view]
set was [boat lat]
check "the boat goes on" {[boat lat] < $was - .0005}
check "and the chart stays" {[lookout::chart view] eq $still}
exit

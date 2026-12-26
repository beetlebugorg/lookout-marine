# The warning of a danger ahead of the boat. ahead.sh starts it.
lassign $argv chart sending
set argv ""
set here [file dirname [file normalize [info script]]]
set faults 0
proc bgerror {text} { puts "FAILED with an error: $text"; incr ::faults }
source [file join $here ../../app/main.tcl]

proc nap {ms} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick }
}
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok $what" } else { puts "FAILED $what: [warnings]"; incr ::faults }
}
proc warnings {} {
    lmap a [::lookout::alert list] { if {![string match "* ahead" [dict get $a title]]} continue; set a }
}
# The boat goes north or south at 6 knots from the place of now, until the condition is
# true, and for SECONDS at most.
set lat 38.9782
proc sail {course seconds condition} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {[clock milliseconds] < $end && ![uplevel #0 [list expr $condition]]} {
        set ::lat [expr {$::lat + ($course ? -1 : 1) * 3.09 * 0.5 / 111320}]
        set f [open $::sending.new w]
        puts -nonewline $f [list [format "GPRMC,@T,A,38%07.4f,N,07625.7780,W,6.0,%.1f,@D,,,A" [expr {($::lat - 38) * 60}] $course]]
        close $f
        file rename -force $::sending.new $::sending
        nap 500
    }
}

start::close
lookout::chart open [list $chart]
lookout::mariner set safety-contour 1.8
sail 0 20 {[lookout::chart state] eq "open"}
check "the chart opens" {[lookout::chart state] eq "open"}
sail 0 10 0
check "far from the shoal nothing sounds" {[warnings] eq ""}
sail 0 90 {[warnings] ne ""}
check "shallow water ahead" {[dict getdef [lindex [warnings] 0] title ""] eq "Shallow water ahead"}
puts [set first [lindex [warnings] 0]]
check "its words have the time and the way" {[regexp {^About [123]0 seconds, [5-9]0 m\. } [dict get $first body]]}
sail 180 30 {[dict getdef [lindex [warnings] 0] ended 0]}
check "the boat turned away" {[dict getdef [lindex [warnings] 0] ended 0] && [llength [warnings]] == 1}
puts [expr {$faults ? "FAILED $faults" : "ok all"}]
exit [expr {$faults > 0}]

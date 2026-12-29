# The memory of the app while a boat sails for two minutes, with the real core:
#
#   ZTK_HEADLESS= QUIET=300 MOVE=1 xvfb-run -a -s "-screen 0 1400x1000x24 -noreset" \
#       test/core/boat.sh zig-out/bin/lookout test/core/memory.tcl CHART
#
# It needs a display. Without one the clock of ztk does not run, the screen never rests,
# and the memory of the pictures grows in a good app too.
# A thing that is made for each position, and goes only when the screen rests, fills the
# memory of a small computer in half an hour. Only Linux says what a program holds.
lassign $argv file
set argv [list $file]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set faults 0
proc bgerror {text} { puts "FAILED with an error: $text"; incr ::faults }
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok $what" } else { puts "FAILED $what"; incr ::faults }
}
# The loop of the app itself runs, and no `vwait` in a script: the memory of an event can
# go only after the script that got it.
proc wait {condition ms} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        after 50 [info coroutine]
        yield
    }
    return 1
}
# Megabytes that the program holds for itself, with no file and no library
proc held {} {
    set f [open /proc/self/status]
    try { set text [read $f] } finally { close $f }
    regexp {RssAnon:\s+(\d+)} $text - k
    return [expr {$k / 1024.0}]
}
# The least of SECONDS, so a short peak does not count
proc least {seconds} {
    set all {}
    for {set i 0} {$i < $seconds} {incr i} { wait 0 1000; lappend all [held] }
    return [tcl::mathfunc::min {*}$all]
}
if {![file readable /proc/self/status]} { puts "not run: only Linux says how much memory a program holds"; exit }

proc sail {} {
    splash::done
    catch {start::over}
    check "the chart is open" {[wait {[lookout::chart state] eq "open" && ![lookout::chart building]} 60000]}
    check "the boat is there" {[wait {[dict get [lookout::boat position] state] eq "live"} 20000]}
    lookout::chart go -76.4767 38.9763 -scale 40000
    lookout::chart follow 1
    # A library with all charts of NOAA: those that are not near wait for their turn.
    for {set i 0} {$i < 7000} {incr i} { dict set ::chart::far /charts/noaa/US5XX$i/US5XX$i.pmtiles 1 }
    set ::from [lookout::chart view]

    wait 0 25000
    set ::before [least 15]
    wait 0 55000
    set ::after [least 15]
    puts [format "   %.0f MB, and %.0f MB 70 seconds later" $::before $::after]
    check "the boat still sails, and the chart goes with it" {[dict get [lookout::boat position] state] eq "live" && abs([lindex [lookout::chart view] 1] - [lindex $from 1]) > 0.01}
    check "the charts still wait" {[dict size $chart::far] > 6900}
    check "the memory does not grow" {$after - $before < 20}
    exit $::faults
}
coroutine sailing sail

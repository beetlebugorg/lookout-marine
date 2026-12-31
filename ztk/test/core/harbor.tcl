# A busy harbor: 250 vessels around the boat, with the real core and the real plugins.
# The window stays quick, and the vessel that comes has its alarm.
#     FLEET=250 QUIET=60 ZTK_HEADLESS= xvfb-run test/core/boat.sh zig-out/bin/lookout test/core/harbor.tcl 250 ?LIMIT?
# LIMIT is the longest time in ms that one script of the window may take, for 99 of 100.
lassign $argv fleet limit
if {$limit eq ""} { set limit 16 }
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what seconds condition} {
    set end [expr {[clock milliseconds] + 1000 * $seconds}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [dict size [dict getdef $::guest::judged org.beetlebug.ais {}]] [guest::Says org.beetlebug.ais]"; exit 1 }
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
start::close
page::close
lookout::chart go -76.4767 38.9663 -scale 40000
check "all vessels are there" 30 {[llength [lookout::guest ships]] && [llength [lindex [lookout::guest ships] 0]] / 13 >= $fleet}
after 3000 {set ::tick 1}; vwait ::tick
# How late a clock of 1 ms is: the time that the window was not free
set late {}
set last [clock microseconds]
proc Beat {} {
    set now [clock microseconds]
    lappend ::late [expr {($now - $::last) / 1000.0}]
    set ::last $now
    set ::timer [after 1 Beat]
}
Beat
after 8000 {set ::tick 1}; vwait ::tick
after cancel $timer
set sorted [lsort -real $late]
proc At {part} { lindex $::sorted [expr {int(([llength $::sorted] - 1) * $part)}] }
puts [format "   the window waits: middle %.1f ms, 99 of 100 %.1f ms, longest %.1f ms" [At 0.5] [At 0.99] [At 1]]
check "the window stays quick" 0 {[At 0.99] < $limit}
check "the vessel that comes has its alarm" 5 {[string match *899000001* [lookout::alert list]]}
exit 0

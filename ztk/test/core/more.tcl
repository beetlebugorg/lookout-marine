# New charts come while a boat sails with an alarm: the plugins go on, so the alarm
# and its answer, the vessel, and the position stay at each moment.
#
#   QUIET=60 test/core/boat.sh zig-out/bin/lookout test/core/more.tcl CHART OTHER
#
# CHART and OTHER are two prepared charts (.pmtiles).
lassign $argv chart other
set argv ""
# The app has the plugins, and its first page goes away.
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
proc wait {ms} { after $ms {set ::tick 1}; vwait ::tick }
proc until {what script} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $script]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [lookout::alert list] [lookout::chart state]"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
proc alarm {} {
    set all [lookout::alert list]
    expr {[llength $all] == 1 ? [list [dict get [lindex $all 0] id] [dict get [lindex $all 0] acknowledged]] : [llength $all]}
}

# Looks at the alarm and the boat while OPENS happens, and for 3 seconds after it.
proc during {what paths same} {
    set before [alarm]
    set lost 0
    set looks 0
    lookout::chart open $paths
    set end 0
    while {!$end || [clock milliseconds] < $end} {
        wait 10
        incr looks
        if {[alarm] ne $before || [dict get [lookout::boat position] state] ne "live"} { incr lost }
        if {!$end && [lookout::chart state] ne "opening"} { set end [expr {[clock milliseconds] + 3000}] }
    }
    if {($lost == 0) != $same} { puts "FAILED $what: gone in $lost of $looks looks"; exit 1 }
    puts "ok $what: gone in $lost of $looks looks"
}

until "an alarm" {[llength [alarm]] == 2}
lookout::alert ack [lindex [alarm] 0]
until "its answer" {[lindex [alarm] 1] == 1}
during "the first chart" [list $chart] 1
until "it draws" {![lookout::chart building]}
lookout::chart fit -ease 0
until "it is in view" {[lookout::chart scale] < 1e6}
set view [lookout::chart view]
during "one more" [list $other $chart] 1
until "the place stays" {[lookout::chart view] eq $view}
during "one less opens as a new chart" [list $chart] 0
exit

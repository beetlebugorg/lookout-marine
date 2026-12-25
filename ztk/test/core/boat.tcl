# The boat, its numbers, and its alarms, with the real core and the real
# plugins. test/core/boat.sh starts it.
set argv ""
# The app has the plugins, and its first page goes away.
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
set events {}
foreach e {LookoutBoat LookoutAlerts} { bind . <<$e>> [list lappend events $e] }

proc check {what script} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} {
            puts "FAILED $what: [uplevel #0 {list [lookout::boat position] [lookout::boat value {*}$::paths] [lookout::alert list]}]"
            exit 1
        }
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set paths {navigation.speedOverGround navigation.courseOverGroundTrue environment.depth.belowTransducer}
proc number {i key} { set d [lindex [lookout::boat value {*}$::paths] $i]; if {[dict exists $d $key]} {dict get $d $key} }

check "no boat yet" {expr {[lookout::boat position] eq "state none"}}
check "a position" {expr {[dict get [lookout::boat position] state] eq "live"}}
check "its place" {set p [lookout::boat position]; expr {abs([dict get $p lon] + 76.4767) < 0.001 && abs([dict get $p lat] - 38.9763) < 0.001}}
check "speed in m/s" {expr {[number 0 state] eq "live" && abs([number 0 value] - 3.087) < 0.01}}
check "course in degrees" {expr {[number 1 value] == 45}}
check "depth in metres" {expr {[number 2 value] == 4.2}}
check "a young number" {expr {[number 0 age] < 2}}
check "follow has a boat" {lookout::chart follow on; expr {[lookout::chart follow] eq "on"}}
check "an alarm" {expr {[llength [lookout::alert list]] == 1 && [dict get [lindex [lookout::alert list] 0] severity] eq "alarm"}}
puts "   [lindex [lookout::alert list] 0]"

# The vessel is on the chart, and a tap finds it.
lookout::chart go -76.4767 38.9763 -scale 20000
lookout::chart pin v [expr {-76.4767 + 0.0129}] 38.9863
check "the pin of the vessel" {expr {[dict exists [lookout::chart pins] v] && [lindex [dict get [lookout::chart pins] v] 0] > 512}}
set hit {}
proc hit {status value} { set ::hit $value }
check "a tap on the vessel" {lookout::pick symbol {*}[dict get [lookout::chart pins] v] -command hit; expr {$::hit ne ""}}
puts "   $hit"
set id [dict get $hit id]; set hit {}
check "the card of the vessel" {lookout::pick symbol -id $id -command hit; expr {$::hit ne "" && [dict get $::hit id] eq $id}}

lookout::alert ack [dict get [lindex [lookout::alert list] 0] id]
check "the ack" {expr {[llength [lookout::alert list]] == 1 && [dict get [lindex [lookout::alert list] 0] acknowledged]}}
check "events came" {expr {"LookoutBoat" in $::events && "LookoutAlerts" in $::events}}
check "the boat is lost" {expr {[lookout::boat position] eq "state lost" && [number 0 state] eq "lost" && [number 0 value] > 3 && [number 0 age] > 4}}
exit

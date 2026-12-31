# The boat from a Signal K server on this device, with the real app, its core, and the
# plugin of the app. test/core/signalk.sh starts it.
lassign $argv step port
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set id org.beetlebug.signalk

proc check {what script} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} {
            puts "FAILED $what: [lookout::boat position], [plugin]"
            exit 1
        }
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
proc plugin {} { foreach p [guest::Listed] { if {[dict get $p id] eq $::id} { return $p } } }
proc server {} { set i [lindex [dict get [plugin] items] 0]; if {$i ne ""} { dict get $i state } }

start::close
if {$step eq "choose"} {
    check "the app has the plugin" {expr {[dict get [plugin] name] eq "Signal K"}}
    check "it has no server" {expr {[guest::Chosen $id servers] eq "" && [string match "*no server yet" [dict get [plugin] detail]]}}
    guest::Choose $id servers [list [list id local name {This device} host localhost port $port websocket 1 mmsi "" enabled 1]]
}
check "a position ($step)" {expr {[dict get [lookout::boat position] state] eq "live"}}
check "its place" {set p [lookout::boat position]; expr {abs([dict get $p lon] + 76.4767) < 0.001 && abs([dict get $p lat] - 38.9763) < 0.001}}
check "speed in m/s" {set v [lindex [lookout::boat value navigation.speedOverGround] 0]; expr {[dict get $v state] eq "live" && [dict get $v value] == 2.5}}
check "the plugin says connected" {expr {[server] eq "connected"}}
if {$step eq "again"} {
    set s [lindex [guest::Chosen $id servers] 0]
    dict set s enabled 0
    guest::Choose $id servers [list $s]
    check "off ends the connection" {expr {[server] ne "connected"}}
    puts "   [dict get [plugin] state]: [dict get [plugin] detail]"
}
exit

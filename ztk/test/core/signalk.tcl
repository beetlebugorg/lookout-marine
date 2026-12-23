# The boat from a Signal K server on this device, with the real core and the
# real plugin. test/core/signalk.py starts it.
set id org.beetlebug.signalk
lassign $argv step port

proc check {what script} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} {
            puts "FAILED $what: [lookout::boat position], $::got"
            exit 1
        }
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set got {}
proc ask {args} { set ::got {}; lookout::plugin {*}$args -command answer; while {$::got eq ""} { vwait ::got }; return $::got }
proc answer {args} { set ::got $args }
proc server {} { set i [lindex [dict get [plugin] items] 0]; if {$i ne ""} { dict get $i state } }
proc plugin {} { foreach p [lindex [ask list] 1] { if {[dict get $p id] eq $::id} { return $p } } }

lookout::chart open {}
if {$step eq "choose"} {
    check "the app has the plugin" {expr {[dict get [plugin] name] eq "Signal K"}}
    check "it has no server" {expr {[lindex [ask config $id] 1] eq "servers {}"}}
    set answer [ask config $id [list servers [list [list id local name {This device} host localhost port $port websocket 1 enabled 1]]]]
    check "it takes one" {expr {[lindex $answer 0] eq "ok" && [dict get [lindex [dict get [lindex $answer 1] servers] 0] port] == $port}}
}
check "a position ($step)" {expr {[dict get [lookout::boat position] state] eq "live"}}
check "its place" {set p [lookout::boat position]; expr {abs([dict get $p lon] + 76.4767) < 0.001 && abs([dict get $p lat] - 38.9763) < 0.001}}
check "speed in m/s" {set v [lindex [lookout::boat value navigation.speedOverGround] 0]; expr {[dict get $v state] eq "live" && [dict get $v value] == 2.5}}
check "the plugin says connected" {expr {[server] eq "connected"}}
if {$step eq "again"} {
    set s [lindex [dict get [lindex [ask config $id] 1] servers] 0]
    dict set s enabled 0
    ask config $id [list servers [list $s]]
    check "off ends the connection" {expr {[server] ne "connected"}}
    puts "   [dict get [plugin] state]: [dict get [plugin] detail]"
}
exit

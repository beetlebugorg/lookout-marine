# "Boat data" with the real core, the real plugin, and a Signal K server:
#     test/core/signalk.py zig-out/bin/lookout test/core/source.screen.tcl
lassign $argv step number
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 15000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [.source.state cget -text] $::boat::items $::boat::states"; exit 1 }
        # With no display the timers run at once, so this waits by the clock.
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
start::close
boat::open
if {$step eq "choose"} {
    check "the first choice is this computer" {$boat::filled && $boat::host eq "localhost" && $boat::port eq "3000" && [.source.state cget -text] eq "Not connected."}
    set boat::port 1
    .source.go invoke
    check "no server says so" {[string match "No answer yet from localhost, port 1.*" [.source.state cget -text]]}
    set boat::port $number
    boat::State
    check "another port gives the button Connect" {[.source.go cget -text] eq "Connect"}
    .source.go invoke
}
check "connected ($step)" {[.source.state cget -text] eq "Connected. The boat is on the chart." && [.source.go cget -text] eq "Disconnect"}
check "the numbers are there" {[.bar.numbers.speed.value cget -text] eq "4.9" && [.bar.numbers.depth.value cget -text] eq "4.2"}
if {$step eq "again"} {
    .source.go invoke
    check "Disconnect ends it" {[.source.state cget -text] eq "Not connected."}
}
exit

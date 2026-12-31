# "Boat data" with the real core, the real plugin, and a Signal K server:
#     test/core/signalk.sh zig-out/bin/lookout test/core/source.screen.tcl
lassign $argv step number
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
# The words on the open page
proc words {} {
    set out {}
    set todo .page
    while {$todo ne ""} {
        set todo [lassign $todo w]
        lappend todo {*}[winfo children $w]
        if {[winfo class $w] in {Label Button} && [winfo ismapped $w]} { lappend out [$w cget -text] }
    }
    return $out
}
proc says {pattern} { expr {[lsearch -glob [words] $pattern] >= 0} }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 15000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [words]\n[guest::Listed]"; exit 1 }
        # With no display the timers run at once, so this waits by the clock.
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set id org.beetlebug.signalk
proc servers {} { set s [plugin::Setting $::id servers]; if {$s ne ""} { dict get $s value } }
start::close
page::open "Boat data"
if {$step eq "choose"} {
    check "the empty list has the button for this device" {[says "Signal K on this device"] && [says "No servers yet."]}
    plugin::Edit $id servers ""
    foreach {key value} {name "" host 127.0.0.1 port 1 websocket 1} { plugin::Draft $key $value }
    plugin::Save $id servers ""
    check "no server says so" {[says "Not connected. The app tries*"] || [says "No answer.*"]}
    plugin::Edit $id servers [dict get [lindex [servers] 0] id]
    plugin::Draft port $number
    plugin::Save $id servers [dict get [lindex [servers] 0] id]
}
check "connected ($step)" {[says "Connected*"]}
check "the numbers are there" {[.bar.numbers.speed.value cget -text] eq "4.9" && [.bar.numbers.depth.value cget -text] eq "4.2"}
if {$step eq "again"} {
    plugin::Switch $id servers [dict get [lindex [servers] 0] id] 0
    check "the switch ends it" {[says Off] && ![says "Connected*"]}
    plugin::Set org.beetlebug.ais cpa_limit 1852
    check "the core keeps a value of another page" {[dict get [plugin::Setting org.beetlebug.ais cpa_limit] value] == 1852}
}
exit

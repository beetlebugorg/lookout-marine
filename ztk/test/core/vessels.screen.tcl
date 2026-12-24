# The list of the vessels with the real core, the real plugin, and a boat:
#     test/core/boat.py zig-out/bin/lookout test/core/vessels.screen.tcl
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc rows {} { lmap w [winfo children .page.view.rows] { if {![winfo exists $w.sub] || [$w.sub cget -text] eq ""} continue; list [$w.name cget -text] [$w.sub cget -text] [$w.c cget -text] } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [page::at] $::table::all $::table::rows"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
start::close
table::open
check "the vessel is on the list, and its alarm" {[string match {*367000001* Alarm} [lindex [rows] 0]]}
puts "   [lindex [rows] 0]"
check "it has its speed and its distance" {[string match "*nm away, at 0*8.0 kn*" [lindex [rows] 0 1]]}
set row [lindex $table::rows 0]
set place [dict get $row at]
[lindex [winfo children .page.view.rows] end].c invoke
check "a press takes the chart to it" {[lindex [lookout::chart view] 0] ne "" && abs([lindex [lookout::chart view] 0] - [lindex $place 0]) < 0.001}
#: test ais.locate-3 {the card of the row, from the real plugin}
check "the card of this vessel opens, in the words of a sailor" {[pick::shown] && $pick::symbol eq "org.beetlebug.ais/[dict get $::row id]" && [string match "MMSI\n367000001\nSpeed\n8.0 kn\nCourse\n*" [.report.rows get 1.0 end]]}
puts "   [.report.title cget -text]: [string map {\n { }} [.report.rows get 1.0 end-1c]]"
#: test overlay.pin-5 {the card follows the vessel of the real plugin}
set from $pick::place
check "the card goes with the vessel" {$pick::place ne $from && [dict exists [lookout::chart pins] report]}
if {[info exists env(PICTURE)]} { after 300 {set ::tick 1}; vwait ::tick; update; set f [open $env(PICTURE) wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f }
set at [dict get [lookout::chart pins] report]
pick::close
screen::Tap {*}$at mouse
check "a click on the vessel opens it again" {[pick::shown]}
screen::Tap 5 [expr {[winfo height .chart] / 2}] mouse
check "a click on open water closes it" {![pick::shown]}
page::close
table::open
check "the list is back" {[string match {*367000001* Alarm} [lindex [rows] 0]]}
lookout::chart open {}
# The chart thread works in order, so the new plugins answer what is asked after
# the open. The old rows go here: the plugins can be back before the next ask.
set table::rows {}
table::Ask
check "a new chart: the plugins start again, and the list fills" {[string match {*367000001*} [lindex $table::rows 0]]}
page::close
table::Ask
check "the page asks no more" {$table::at eq "" && $table::next eq ""}
exit

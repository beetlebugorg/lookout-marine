# The list of the vessels with the real core, the real plugin, and a boat:
#     ZTK_HEADLESS= QUIET=60 xvfb-run test/core/boat.sh zig-out/bin/lookout test/core/vessels.screen.tcl ?FILE.png?
# With no screen the clock jumps, and the card asks three times before the
# engine has one answer. FILE.png gets the window with the card.
set picture [lindex $argv 0]
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc rows {} { lmap w [winfo children .page.view.rows] { if {![winfo exists $w.sub] || ![winfo exists $w.c] || [$w.sub cget -text] eq ""} continue; list [$w.name cget -text] [$w.sub cget -text] [$w.c cget -text] } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [page::at] $::table::rows [guest::Says org.beetlebug.ais]"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
start::close
table::open
check "the vessel is on the list, and its alarm" {[string match {*899000001* Alarm} [lindex [rows] 0]]}
puts "   [lindex [rows] 0]"
check "it has its speed and its distance" {[string match "*nm away, at 0*8.0 kn*" [lindex [rows] 0 1]]}
# The chart flies to its first place, and the plugin draws the vessel.
set drawn 0
proc drawn {status value args} { set ::drawn [expr {$status eq "ok" && $value ne ""}] }
set view {}
check "the start is over, and the vessel is on the chart" {[apply {{} {
    set old $::view
    after 500 {set ::tick 1}; vwait ::tick
    set ::view [lookout::chart view]
    lookout::pick symbol -id [guest::Ship 899000001] -command drawn
    expr {$old eq $::view && $::drawn}
}}]}
# With no chart open, the view is of the whole world, and a pixel is a mile.
lookout::chart go -76.4767 38.9763 -scale 20000
after 500 {set ::tick 1}; vwait ::tick
set row [lindex $table::rows 0]
set place [dict get $row at]
[lindex [winfo children .page.view.rows] end].c invoke
check "a press takes the chart to it" {[lindex [lookout::chart view] 0] ne "" && abs([lindex [lookout::chart view] 0] - [lindex $place 0]) < 0.001}
#: test ais.locate-3 {the card of the row, from the real plugin}
check "the card of this vessel opens, in the words of a sailor" {[pick::shown] && $pick::symbol eq [guest::Ship [dict get $::row id]] && [string match "Passes at\t*\nPasses in\t*\nSpeed\t8.0 kn\nCourse\t*" [.report.rows get 1.0 end]]}
puts "   [.report.title cget -text]: [string map {\n { }} [.report.rows get 1.0 end-1c]]"
#: test overlay.pin-6 {the card follows the vessel of the real plugin}
set from $pick::place
check "the card goes with the vessel" {$pick::place ne $from && [dict exists [lookout::chart pins] report]}
if {$picture ne ""} { after 300 {set ::tick 1}; vwait ::tick; update; set f [open $picture wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f }
set at [dict get [lookout::chart pins] report]
pick::close
screen::Tap {*}$at mouse
check "a click on the vessel opens it again" {[pick::shown]}
screen::Tap 5 [expr {[winfo height .chart] / 2}] mouse
check "a click on open water closes it" {![pick::shown]}
page::close
table::open
check "the list is back" {[string match {*899000001* Alarm} [lindex [rows] 0]]}
lookout::chart open {}
set table::rows {}
check "a new core: the plugins start again, and the list fills" {[string match {*899000001* Alarm} [lindex $table::rows 0]]}
page::close
table::Ask
check "the page asks no more" {$table::next eq ""}
exit

# The ships in the bar of the real app, with the real plugin and a boat:
#     QUIET=60 test/core/boat.sh zig-out/bin/lookout test/core/ships.tcl
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 30000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: $::ships::now, [ships::Reports], $::ships::rows"; exit 1 }
        # Real time: with no display the clock of ztk does not run.
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
start::close
set seen {}
trace add variable ::ships::now write {apply {args { if {$::ships::now ni [list "" [lindex $::seen end]]} { lappend ::seen $::ships::now } }}}
check "the core has the age of the last report" {[dict get [ships::Reports] state] eq "live" && [dict get [ships::Reports] age] < 5}
check "the ship has its pass, and its alarm" {[lindex $ships::now 0] eq "alarm" && [string match "Pass *" [lindex $ships::now 2]] && [lindex $ships::now 4] == 1}
puts "   $ships::now"
check "the bar shows it" {[winfo manager .bar.ships] ne "" && [.bar.ships.text cget -text] eq [lindex $ships::now 2]}
check "it never said that there is no ship" {[lsearch -index 0 $seen none] < 0}
ships::Pressed
check "a press opens the list" {[page::at] eq "Table" && [string match *899000001* $table::rows]}
page::close
set looks 0
trace add execution ships::Look enter {apply {args { incr ::looks }}}
check "the part goes on when the list is closed" {$::looks > 3 && [lindex $ships::now 0] eq "alarm"}
exit

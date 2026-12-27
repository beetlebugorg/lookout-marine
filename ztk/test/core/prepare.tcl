# Makes a chart from a cell, as the page "Charts" does, for a test that takes a .pmtiles:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/prepare.tcl CELL.000 OUT.pmtiles
lassign $argv cell out
set argv {}
lookout::library prepare [file normalize $cell]
set end [expr {[clock seconds] + 120}]
while {[clock seconds] < $end} {
    # One look, as the core works on between two.
    set now [lookout::library progress]
    if {[dict get $now state] in {done failed} && [dict get $now path] ne ""} break
    after 100 {set tick 1}
    vwait tick
}
set made [lindex [lookout::library charts] 0]
if {$made eq ""} { puts "FAILED  $cell is not prepared: $now"; exit 1 }
file copy -force $made $out
exit

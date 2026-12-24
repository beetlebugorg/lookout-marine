# With no chart and no settings, the setup is there and the world is behind it.
# The home of the person must be empty:
#     env HOME=$(mktemp -d) ZTK_HEADLESS=1 zig-out/bin/lookout test/core/nocharts.tcl ?PICTURE.png?
#: test library.no-charts-1 {a start with nothing shows the setup, and the coast of the world behind it}
lassign $argv picture
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc pass {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick } }
wm geometry . 1024x700
splash::done
set end [expr {[clock milliseconds] + 20000}]
# The colors of the chart that cover more than a hundredth of the window
proc colors {} {
    image create photo shot -data [ztk::snapshot .chart]
    foreach row [shot data] { foreach p $row { incr n($p) } }
    image delete shot
    lsort [lmap {color count} [array get n] { if {$count < 7000 || $color eq "#ffffff"} continue; set color }]
}
while {([::lookout::chart building] || [llength [colors]] < 2) && [clock milliseconds] < $end} { pass 100 }
pass 1000
set seen [colors]
if {$picture ne ""} { set f [open $picture wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f }
puts "$seen at [::lookout::chart view]"
puts [expr {[llength $seen] >= 2 ? "ok the coast of the world is there" : "FAILED the window is empty"}]
puts [expr {[winfo exists .start] && [winfo ismapped .start] && [::lookout::library list] eq "" ? "ok the setup is there, and no chart" : "FAILED no setup"}]
puts [expr {[lrange [::lookout::chart view] 0 1] eq {-72.0 36.0} ? "ok the view begins at the Atlantic, and not in the Arctic" : "FAILED it begins at [::lookout::chart view]"}]
exit

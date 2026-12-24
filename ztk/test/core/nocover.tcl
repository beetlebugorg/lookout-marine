# A chart that says nothing about its coverage still shows when a person opens it
# alone:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/nocover.tcl CHART.pmtiles
# tile57 makes no composition of such a chart, so the core gives the renderer the
# file itself. The test makes the chart: a copy with no `coverage` in its metadata.
wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }

# The place and the length of the metadata are at the bytes 24 and 32, and byte 97
# is 1 for metadata with no compression.
set f [open [lindex $argv 0] rb]
set bytes [read $f]
close $f
binary scan $bytes @24wuwu at length
binary scan $bytes @97cu packed
if {$packed != 1} { puts "FAILED the metadata of this chart is compressed"; exit 1 }
set meta [string range $bytes $at [expr {$at + $length - 1}]]
if {![regsub {"coverage":} $meta {"coverXXX":} meta]} { puts "FAILED this chart had no coverage before"; exit 1 }
set f [file tempfile chart .pmtiles]
fconfigure $f -translation binary
puts -nonewline $f [string replace $bytes $at [expr {$at + $length - 1}] $meta]
close $f

lookout::chart open [list $chart]
wait 500
lookout::chart fit
set colors 0
set end [expr {[clock milliseconds] + 15000}]
while {$colors < 50 && [clock milliseconds] < $end} {
    wait 200
    image create photo shot -data [ztk::snapshot .chart]
    set colors [llength [lsort -unique [concat {*}[shot data]]]]
    image delete shot
}
file delete $chart
if {$colors < 50} { puts "FAILED the chart does not show: $colors colors, state [lookout::chart state]"; exit 1 }
puts "ok a chart with no coverage shows alone, with $colors colors"
exit

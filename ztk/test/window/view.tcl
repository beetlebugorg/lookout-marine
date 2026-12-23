# The chart of the real core in a real window, under the widgets of ztk:
#
#     xvfb-run zig-out/bin/lookout test/window/view.tcl CHART.pmtiles OTHER.pmtiles
#
# It looks at the pixels with ztk::snapshot, so on a GPU renderer it needs
# LOOKOUT_COPY=1: a snapshot has a hole for a texture.

lassign $argv file other
set failed 0
proc until {name script} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $script]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $name"; incr ::failed; return }
        after 20 {incr ::tick}
        vwait ::tick
    }
    puts "ok $name"
}
# The color at a point of the window, and how many colors its picture has.
proc look {} {
    image create photo shot -data [ztk::snapshot .] -format png
}
proc color {x y} { look; shot get $x $y }
proc colors {} {
    look
    set seen {}
    for {set x 5} {$x < [image width shot]} {incr x 23} { for {set y 5} {$y < [image height shot]} {incr y 23} { dict set seen [shot get $x $y] 1 } }
    dict size $seen
}

wm geometry . 700x500
lookout::view .chart -background #ff00ff
pack .chart -fill both -expand 1
button .b -text "Above"
place .b -x 20 -y 20
update
puts "background [color 350 250]"
lookout::chart open [list $file]
until "the chart opens" {[lookout::chart state] eq "open"}
lookout::chart fit
until "the chart shows" {![lookout::chart building] && [colors] > 3 && [color 350 250] ne {255 0 255}}
until "to the edge" {[color 697 497] ne {255 0 255} && [color 2 497] ne {255 0 255}}

set before [lookout::chart view]
lookout::chart place 350 250 -command {lappend ::middle}
until "the middle of the widget is the place of the view" {[info exists middle] && abs([lindex $middle 1 0] - [lindex $before 0]) < 1e-6}

wm geometry . 1000x640
until "a larger window has the chart to its edge" {[winfo width .chart] == 1000 && [color 996 636] ne {255 0 255}}
set was [colors]
# 100 moves: each frame goes through both threads.
for {set i 0} {$i < 100} {incr i} { lookout::chart pan [expr {$i < 50 ? 7 : -7}] 3; update; after 5 {incr ::tick}; vwait ::tick }
until "a drag" {![lookout::chart building] && [color 996 636] ne {255 0 255}}
puts "one more: [catch {lookout::view .second} m] $m"
lookout::chart open [list $other]
until "another chart in place of the first" {[lookout::chart state] eq "open" && ![lookout::chart building] && [color 500 320] ne {255 0 255}}
destroy .chart
until "the widget is gone" {[color 500 320] ne {255 0 255}}
lookout::view .again -background #ff00ff
pack .again -fill both -expand 1
until "a new widget shows the chart that is still open" {[color 500 320] ne {255 0 255} && [color 996 636] ne {255 0 255} && [colors] > 1}
lookout::chart close
puts [expr {$failed ? "FAILED" : "ok"}]
exit $failed

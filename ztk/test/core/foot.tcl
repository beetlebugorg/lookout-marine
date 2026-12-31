# The sign of an area is not under the bar:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/foot.tcl US5MD1MC.pmtiles
# The core puts a sign into the part of an area that is in view. The bar lies over the foot
# of the chart, and a sign there was hidden, also when the area had room above the bar. At
# the place of this test the signs of two areas for caution are there, north up and turned.
wm geometry . 640x420
lookout::view .chart
pack .chart -fill both -expand 1
set bar 100

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
# The points of the signs above the bar and under it, once the picture is the same for a while
proc signs {} {
    set last ""
    set same 0
    set end [expr {[clock milliseconds] + 60000}]
    while {$same < 50} {
        if {[clock milliseconds] > $end} { puts "FAILED the chart did not get still"; exit 1 }
        wait 20
        set new [ztk::snapshot .chart]
        if {$new eq $last && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    image create photo shot -data $last
    set rows [shot data]
    image delete shot
    set cut [expr {int([llength $rows] * (420 - $::bar) / 420.0)}]
    lmap part [list [lrange $rows 0 $cut-1] [lrange $rows $cut end]] { llength [lsearch -all -exact [concat {*}$part] #cba9f9] }
}

lookout::chart open [list [lindex $argv 0]]
set end [expr {[clock milliseconds] + 30000}]
while {[lookout::chart state] ne "open"} { if {[clock milliseconds] > $end} { puts "FAILED no chart"; exit 1 }; wait 50 }
wait 500
set bad 0
foreach turn {0 37} {
    lookout::chart foot 0
    lookout::chart go -76.4975 38.965 -scale 20000 -rotation $turn -ease 0
    lassign [signs] above under
    lookout::chart foot $bar
    lassign [signs] above2 under2
    set ok [expr {$under > 40 && $under2 == 0 && $above2 > $above + 40}]
    puts "[expr {$ok ? "ok" : "FAILED"}] turned by $turn: with no bar $above points of the signs above its edge and $under under it, with the bar $above2 and $under2"
    incr bad [expr {!$ok}]
}
exit $bad

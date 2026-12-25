# A view of the corner of an area has the sign of the area:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/corner.tcl US5MD1MC.pmtiles
# The tiles of the chart have it only near the middle of the area. Here a zone with
# no anchoring in the Severn River has its middle out of the view.
wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
proc until {condition what} {
    set end [expr {[clock milliseconds] + 30000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what"; exit 1 }
        wait 50
    }
    puts "ok $what"
}
# The pixels in the color of the sign, in a square of 60 points around X Y
proc sign {x y} {
    image create photo shot -data [ztk::snapshot .chart]
    set n 0
    foreach row [shot data -from [expr {$x - 30}] [expr {$y - 30}] [expr {$x + 30}] [expr {$y + 30}]] {
        foreach p $row { lassign [winfo rgb . $p] r g b; if {$r / 257 in {201 202 203 204 205} && $b / 257 > 240} { incr n } }
    }
    image delete shot
    return $n
}

lookout::chart open [list [lindex $argv 0]]
until {[lookout::chart state] eq "open"} "the chart is open"
# The app can go to the place of its last start first.
wait 1000
lookout::chart go -76.45 38.985 -zoom 15.5 -rotation 0 -ease 0
until {[sign 128 470] > 40} "the zone has its sign in a view of its corner"
# 40 points to the east and to the south: the sign goes with the ground.
set way [expr {40 / (2 ** 15.5 * 256) * 360}]
lookout::chart go [expr {-76.45 + $way}] 38.985 -zoom 15.5 -rotation 0 -ease 0
until {[sign 88 470] > 40} "it stays on its place when the view moves a little"
wait 1500
if {[sign 88 470] <= 40} { puts "FAILED it moved after a rest"; exit 1 }
puts "ok it is there after a rest too"
exit

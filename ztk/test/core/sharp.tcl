# The place of a point, and the point of a place, on a sharp screen:
#     test/core/sharp.py zig-out/bin/lookout test/core/sharp.tcl
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/sharp.tcl 1
#
# A copied position was up to 2.4 miles wrong on a screen with two pixels for each
# point. So each place is worked out here from the view, with no help of the core:
# a pin and a place can be wrong together, and then they agree. The points are far
# from the middle, as the fault is small there. The word 1 is the density.
set density [expr {$argv eq "" ? 2 : [lindex $argv 0]}]
wm geometry . 800x600
# The core hears of the density only through the widget.
lookout::view .chart
pack .chart -fill both -expand 1
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 10000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: place $::got, by hand $::hand, pins [lookout::chart pins], view [lookout::chart view]"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
proc answer {status value args} { set ::got $value }
proc near {a b by} { expr {[llength $a] == 2 && abs([lindex $a 0] - [lindex $b 0]) < $by && abs([lindex $a 1] - [lindex $b 1]) < $by} }

# The place of the point X Y, in the projection of the chart. A positive turn of
# the core turns the chart clockwise.
proc hand {x y} {
    lassign [lookout::chart view] lon lat zoom turn
    set pi [expr {acos(-1)}]
    set a [expr {-$turn * $pi / 180}]
    set dx [expr {$x - 400}]
    set dy [expr {$y - 300}]
    lassign [list [expr {$dx * cos($a) - $dy * sin($a)}] [expr {$dx * sin($a) + $dy * cos($a)}]] dx dy
    set world [expr {256 * 2 ** $zoom}]
    set up [expr {log(tan($pi / 4 + $lat * $pi / 360)) - $dy * 2 * $pi / $world}]
    list [expr {$lon + $dx * 360. / $world}] [expr {atan(sinh($up)) * 180 / $pi}]
}

set got {}
set hand {}
lookout::chart open {}
check "the chart is open" {[lookout::chart state] eq "open" && ![lookout::chart building]}
image create photo shot -data [ztk::snapshot .]
check "the screen has $density pixels for each point" {[image width shot] == 800 * $density}
foreach turn {0 30} {
    lookout::chart go -76.4767 38.9763 -zoom 12 -rotation $turn
    check "the view, turned by $turn" {abs([lindex [lookout::chart view] 2] - 12) < 1e-6 && abs([lindex [lookout::chart view] 3] - $turn) < 1e-3}
    foreach {x y} {40 30 760 570 400 30 30 300 700 90} {
        set hand [hand $x $y]
        set got {}
        #: test menu.copy-position-3 {the place of a point is right on a sharp screen}
        lookout::chart place $x $y -command answer
        check "the place of $x $y, within 2 metres" {[near $::got $::hand 2e-5]}
        #: test chart.pan-20 {a pin stands at its point on a sharp screen}
        lookout::chart pin me {*}$hand
        check "a pin at $x $y" {[dict exists [lookout::chart pins] me] && [near [dict get [lookout::chart pins] me] "$x $y" .5]}
        lookout::chart unpin me
    }
}
lookout::chart go -76.4767 38.9763 -zoom 12 -rotation 0
#: test marker.drop-3 {a marker is at the point of the press on a sharp screen, by two witnesses}
set hand [hand 700 90]
lookout::marker add {*}$hand -command answer
wait 300
lookout::marker at 700 90 -command answer
check "a marker at 700 90 answers a press there" {[dict exists $::got name]}
lookout::marker remove [dict get $got id] -command answer
wait 100
puts "ok all"
exit

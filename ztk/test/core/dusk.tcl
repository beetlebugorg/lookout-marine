# No wrong signs while the colors change:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/dusk.tcl CHART.pmtiles
# The core gave the new sheet of signs to the GPU before the chart that fits it
# was built. For up to a second giant and wrong signs lay over the chart. Now
# each picture on the way is the old one or the new one. A sign that the core
# still draws, such as a depth, can be missing for a moment, but none is wrong.
# Off Annapolis these are 4 % of the points, and the fault had 18 %.
wm geometry . 360x640
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick } }
proc still {} {
    set last ""
    set same 0
    set end [expr {[clock milliseconds] + 60000}]
    while {$same < 25} {
        if {[clock milliseconds] > $end} { puts "FAILED the chart did not get still"; exit 1 }
        wait 20
        set new [ztk::snapshot .chart]
        if {$new eq $last && [lookout::chart state] eq "open" && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    return $last
}
proc points {png} { image create photo shot -data $png; set out [shot data]; image delete shot; return $out }
# How many points of A are other than in B, from each fourth row
proc other {a b} {
    set n 0
    set row 0
    foreach x $a y $b {
        if {[incr row] % 4 || $x eq $y} continue
        foreach p $x q $y { if {$p ne $q} { incr n 4 } }
    }
    return $n
}

lookout::chart open $argv
wait 300
lookout::chart go -76.4645 38.9764 -zoom 14
set was [still]
set worst 0
foreach scheme {night day dusk day} {
    lookout::mariner set scheme $scheme
    # Each new picture on the way
    set shots {}
    set last ""
    set end [expr {[clock milliseconds] + 3000}]
    while {[clock milliseconds] < $end} {
        wait 5
        set new [ztk::snapshot .chart]
        if {$new ne $last} { lappend shots $new }
        set last $new
    }
    set is [still]
    set far {}
    foreach shot $shots {
        if {$shot eq $was || $shot eq $is} { lappend far 0; continue }
        set p [points $shot]
        lappend far [expr {min([other $p [points $was]], [other $p [points $is]])}]
    }
    puts "   $scheme: [llength $shots] pictures, points that are in neither: $far"
    foreach n $far { set worst [expr {max($worst, $n)}] }
    set was $is
    set all [points $is]
}
if {$worst > 0.08 * [llength $all] * [llength [lindex $all 0]]} { puts "FAILED wrong signs on the way: $worst points"; exit 1 }
puts "ok each picture is the old one or the new one"
exit

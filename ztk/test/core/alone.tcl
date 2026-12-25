# One chart alone has the same picture as in a set:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/alone.tcl CHART.pmtiles
# The core dropped most of the signs on the edge of a restricted area when a
# person opened a single chart. The set here is the chart and a copy of it: the
# core leaves the twin out, so both must look the same. The chart needs a line
# with signs in its middle.
wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
proc until {condition {script {}}} {
    set end [expr {[clock milliseconds] + 30000}]
    while {![expr $condition]} {
        if {[clock milliseconds] > $end} { puts "FAILED did not come: $condition"; exit 1 }
        eval $script
        wait 100
    }
}
# The picture, after it was the same for a while, as red, green, and blue
proc picture {paths} {
    # From the open sea, so that the way to the chart shows
    lookout::chart go 0 0 -ease 0
    until {[lookout::chart view] ne "" && [lindex [lookout::chart view] 0] == 0}
    lookout::chart open $paths
    until {[lookout::chart state] eq "open"}
    lookout::chart northup
    # A first start makes its signs before it goes anywhere.
    until {[lindex [lookout::chart view] 0] != 0} { lookout::chart fit -ease 0 }
    wait 500
    # The app can go to the place of its last start in between.
    lookout::chart fit -ease 0
    wait 500
    # At the scale of the whole chart the core has no room for the signs.
    lookout::chart go {*}[lrange [lookout::chart view] 0 1] -scale 20000
    set last ""
    set same 0
    set end [expr {[clock milliseconds] + 60000}]
    while {$same < 50} {
        if {[clock milliseconds] > $end} { puts "FAILED the chart did not get still"; exit 1 }
        wait 20
        set new [ztk::snapshot .chart]
        if {$new eq $last && [lookout::chart state] eq "open" && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    image create photo shot -data $last
    set out [shot data]
    image delete shot
    return $out
}
proc different {a b} {
    set n 0
    foreach x $a y $b { foreach p $x q $y { if {$p ne $q} { incr n } } }
    return $n
}

set chart [lindex $argv 0]
close [file tempfile copy .pmtiles]
file copy -force $chart $copy
# The edges of lines round by the place that the chart had before. So one picture
# goes first and does not count, and the two others begin at the same place.
picture [list $chart]
set alone [picture [list $chart]]
set both [picture [list $chart $copy]]
file delete $copy
set colors [llength [lsort -unique [concat {*}$alone]]]
if {$colors < 50} { puts "FAILED the picture is empty: $colors colors"; exit 1 }
puts "ok the chart is there, with $colors colors"
set n [different $alone $both]
# The place of a pixel can differ at the edge of a letter.
if {$n > 200} { puts "FAILED $n pixels differ"; exit 1 }
puts "ok alone it looks as in a set ($n pixels differ)"
exit

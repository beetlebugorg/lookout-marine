# The chart goes to another place, with a real chart and with no sign for "no
# chart here" on the way:
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/jump.tcl US5MD1MC.pmtiles
#: test chart.follow-5 {the last picture stays until the chart of the new place is made, and no part of it looks like no chart}

wm geometry . 390x844
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::tick 1}; vwait ::tick } }
wait 500
lookout::chart open $argv
set end [expr {[clock milliseconds] + 30000}]
while {[clock milliseconds] < $end && ([lookout::chart state] ne "open" || [lookout::chart building])} { wait 50 }
lookout::chart go -76.4625 38.975 -zoom 16
wait 1500
set ground [scan [lookout::mariner color NODTA] #%2x%2x%2x]

# How many of 100 points have the color of no chart
proc gray {png} {
    image create photo shot -data $png
    set n 0
    set all 0
    for {set y 4} {$y < [image height shot]} {incr y 24} {
        foreach p [lindex [shot data -from 0 $y [image width shot] [expr {$y + 1}]] 0] {
            incr all
            set far 0
            foreach a [scan $p #%2x%2x%2x] b $::ground { set far [expr {max($far, abs($a - $b))}] }
            if {$far < 4} { incr n }
        }
    }
    image delete shot
    return [expr {100 * $n / $all}]
}
set bad 0
if {[gray [ztk::snapshot .chart]] > 3} { puts "FAILED the chart is not there at the start"; incr bad }
foreach {name seconds} {jump 0 glide 0.4} {
    foreach lat {38.965 38.985 38.95} {
        lookout::chart glide $seconds
        set t0 [clock milliseconds]
        lookout::chart go -76.4625 $lat -zoom 16
        set most 0
        set last ""
        while {[clock milliseconds] - $t0 < 1200} {
            set new [ztk::snapshot .chart]
            if {$new ne $last} { set most [expr {max($most, [gray $new])}] }
            set last $new
            wait 5
        }
        set view [lookout::chart view]
        if {$most > 3} { puts "FAILED $name to $lat: $most of 100 points look like no chart"; incr bad }
        if {abs([lindex $view 1] - $lat) > 0.0001} { puts "FAILED $name to $lat: the view is at $view"; incr bad }
    }
}
if {$bad} { exit 1 }
puts "ok the chart of the new place comes with no gray"
exit

# A tap names the chart that is on the screen, where a fine chart lies over a wide one:
#     test/core/level.sh zig-out/bin/lookout
#
# The fine chart has a scale of 1:12,000. It begins at its smallest scale, 1:22,000, and
# not at a level of the tiles (tile57, docs/concepts/scales.md). Both charts have an arrow
# of a current, at two places. The arrow of the wide one is on the screen as long as the
# wide one is, so the pixels show which chart it is, and not a rule of the engine.
lassign $argv folder
set argv {}
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close

set failed 0
proc real {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 10 {set ::tick 1}; vwait ::tick } }
proc until {condition {ms 40000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} { if {[clock milliseconds] > $end} { return 0 }; real 20 }
    return 1
}
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok      $what" } else { puts "FAILED  $what"; set ::failed 1 }
}
# The picture, after it stayed the same for a second
proc still {} {
    set last ""
    set since [clock milliseconds]
    set end [expr {$since + 40000}]
    while {[clock milliseconds] - $since < 1000 && [clock milliseconds] < $end} {
        real 50
        set new [ztk::snapshot .chart]
        if {$new ne $last || [lookout::chart building]} { set since [clock milliseconds]; set last $new }
    }
    return $last
}
proc pixels {} {
    image create photo shot -data [still]
    set by [expr {[image width shot] / double([winfo width .chart])}]
    set x [expr {round([winfo width .chart] / 2. * $by)}]
    set y [expr {round([winfo height .chart] / 2. * $by)}]
    set r [expr {round(8 * $by)}]
    set out [shot data -from [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}]]
    image delete shot
    concat {*}$out
}
# How many pixels in the middle of the chart belong to the arrow. It is in the
# category "Other", so the picture without that category is all but the arrow.
proc drawn {} {
    lookout::mariner set category standard
    set without [pixels]
    lookout::mariner set category other
    set n 0
    foreach a $without b [pixels] { if {$a ne $b} { incr n } }
    return $n
}
# The charts that a report about the middle of the chart names.
proc report {} {
    pick::close
    set pick::things none
    pick::ask [expr {[winfo width .chart] / 2.}] [expr {[winfo height .chart] / 2.}]
    if {![until {$pick::things ne "none"}]} { return "no answer" }
    set out [lmap t $pick::things { dict getdef $t cell "" }]
    pick::close
    return [lsort -unique $out]
}

set opened 0
trace add execution lookout::chart leave {apply {{call args} { if {[lindex $call 1] eq "open"} { set ::opened [llength [lindex $call 2]] } }}}
ready::prepare $folder
check "both cells are ready" {[until {[llength [lookout::library charts]] == 2}]}
check "the charts open" {[until {[lookout::chart state] eq "open" && $opened == 2 && ![lookout::chart building]}]}
set seen {}
#: test pick.open-22 {a tap names the chart on the screen, where a fine chart takes the place of a wide one}
foreach scale {64000 42000 32000 26000 22300 21700 18000 12000 9000 21700 22300 32000} {
    lookout::chart go -81.443314 23.8837207 -scale $scale -ease false
    check "1:$scale is there" {[until {abs([lookout::chart scale] / $::scale - 1) < 1e-4} 20000]}
    set pixels [drawn]
    set chart [expr {$pixels > 10 ? "US3CU1EF" : "US5CU1EF"}]
    set named [report]
    if {$chart ni $seen} { lappend seen $chart }
    check "1:$scale has the chart of its scale" {$chart eq ($scale > 22000 ? "US3CU1EF" : "US5CU1EF")}
    check "1:$scale: the screen has $chart ($pixels pixels), and the tap names $named" {$named eq $chart}
}
#: test hud.overscale-3 {the words name the better chart as long as it waits, and they change one time on the way in and one time on the way out}
# The words, each time that they change, on a way in small steps
proc way {from to} {
    lookout::chart go -81.443314 23.8837207 -scale $from -ease false
    set ::from $from
    until {abs([lookout::chart scale] / $::from - 1) < 1e-4 && ![lookout::chart building]}
    real 300
    set out [list [words]]
    for {set i 1} {$i <= 60} {incr i} {
        lookout::chart go -81.443314 23.8837207 -scale [expr {$from * ($to / double($from)) ** ($i / 60.)}] -ease false
        real 40
        if {[words] ne [lindex $out end]} { lappend out [words] }
    }
    real 1500
    if {[words] ne [lindex $out end]} { lappend out [words] }
    return $out
}
proc words {} { expr {[string match "Zoomed in *" $hud::over] ? "past" : $hud::over eq "" ? "none" : $hud::over} }
set sign "Zoom in for a more detailed chart"
set in [way 32000 14000]
check "on the way in the words change one time: $in" {$in eq [list $sign none]}
set out [way 14000 32000]
check "and on the way out: $out" {$out eq [list none $sign]}
set zoom [lookout::chart finer]
lookout::chart go -81.443314 23.8837207 -zoom [expr {$zoom + 0.01}] -ease false
# The zoom is right to a thousandth: the scale is not the same at the top of the view.
check "the zoom that the app names brings that chart" {$zoom > 0 && [until {[lookout::chart finer] == 0 && $hud::over eq ""}] && [report] eq "US5CU1EF"}
lookout::chart go -81.443314 23.8837207 -scale 9000 -ease false
check "closer than each survey, the old words are there" {[until {[words] eq "past"}]}
check "the test saw both charts" {$seen eq "US3CU1EF US5CU1EF"}
exit $failed

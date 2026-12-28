# The app and the chart change their colors in one picture, with a real chart:
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/night.tcl CHART.pmtiles
#: test hud.night-1 {the buttons get dark with the chart, and never one before the other}

set files $argv
set argv {}
source [file join [file dirname [info script]] .. .. app main.tcl]
proc wait {ms} { set t [clock milliseconds]; while {[clock milliseconds] - $t < $ms} { update; after 5 } }
wait 500
lookout::chart open $files
wait 300
lookout::chart go -76.4645 38.9764 -zoom 14
set end [expr {[clock milliseconds] + 30000}]
while {[clock milliseconds] < $end && ([lookout::chart state] ne "open" || [lookout::chart building])} { wait 50 }
wait 1000

# How bright a part of the window is, 0 to 255
proc bright {picture x y w h} {
    set sum 0
    set n 0
    foreach row [$picture data -from $x $y [expr {$x + $w}] [expr {$y + $h}]] {
        foreach p $row { scan $p #%2x%2x%2x r g b; incr sum [expr {$r + $g + $b}]; incr n 3 }
    }
    return [expr {$sum / $n}]
}
set bad 0
foreach scheme {night day dusk day} {
    set steps {}
    screen::scheme $scheme
    # Pictures alone do not show it when the app needs long for its new styles.
    set early [expr {$::screen::night != ([lookout::mariner shown] ne "day")}]
    set want [expr {$scheme eq "day" ? "bright bright" : "dark dark"}]
    set last [expr {[clock milliseconds] + 20000}]
    set end [expr {[clock milliseconds] + 3000}]
    # On a busy computer the new colors come later. A second more shows that they stay.
    while {[clock milliseconds] < min($end, $last)} {
        # The first look is before the chart could know it.
        set all [image create photo -data [ztk::snapshot .]]
        set s [image width $all]
        set f [expr {double($s) / [winfo width .]}]
        lassign [list [winfo rootx .bar.turn] [winfo rooty .bar.turn]] x y
        incr x [expr {-[winfo rootx .]}]
        incr y [expr {-[winfo rooty .]}]
        set button [bright $all [expr {int(($x + 6) * $f)}] [expr {int(($y + 4) * $f)}] 6 3]
        set chart [bright $all [expr {int([winfo width .] * 0.4 * $f)}] [expr {int([winfo height .] * 0.4 * $f)}] 60 60]
        image delete $all
        set step [list [expr {$chart < 100 ? "dark" : "bright"}] [expr {$button < 128 ? "dark" : "bright"}]]
        if {$step ne [lindex $steps end 0]} { lappend steps [list $step [clock milliseconds] "$chart $button"] }
        if {$step ne $want} { set end [expr {max($end, [clock milliseconds] + 1000)}] }
        update
        after 5
    }
    set t0 [lindex $steps 0 1]
    puts "   $scheme: [lmap s $steps { list {*}[lindex $s 0] after [expr {[lindex $s 1] - $t0}] ms, [lindex $s 2] }]"
    set mixed 0
    foreach s $steps { if {[lindex $s 0 0] ne [lindex $s 0 1]} { incr mixed } }
    if {[lindex $steps end 0] ne $want} { puts "FAILED $scheme: ends with [lindex $steps end 0]"; incr bad }
    if {$early} { puts "FAILED $scheme: the app was before the chart"; incr bad }
    if {$mixed} { puts "FAILED $scheme: $mixed steps with one half"; incr bad }
}
if {$bad} { exit 1 }
puts "ok the app and the chart change in one picture"
exit

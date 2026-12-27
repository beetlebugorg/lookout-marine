# A click right after the chart goes a long way, with the real core and a real chart:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/away.tcl US5MD1MC.pmtiles
#
# The core has the new view at once, and the screen shows the old one until the new
# picture is there. A click in that time got a place of the new view, 24 km from the
# one under the pointer.
#: test chart.away-4 {a click right after a long jump names no place that the screen does not show}
foreach f {app.tcl chart/gestures.tcl} { source [file join [file dirname [info script]] ../../app $f] }
wm geometry . 800x600
pack [lookout::view .chart] -fill both -expand 1
update
chart::gestures .chart
set chart::glides 1

# With no display the timers run at once, so this waits by the clock.
proc spin {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 1 {set ::tick 1}; vwait ::tick } }
proc until {script} { set end [expr {[clock milliseconds] + 30000}]; while {![uplevel #0 [list expr $script]] && [clock milliseconds] < $end} { spin 20 } }
proc go {at args} { lookout::chart go {*}$at -scale 15000 {*}$args }
set old {-76.47 38.97}
set new {-76.30 38.80}
proc rest {} { until {[lookout::chart trip] ne "away" && ![lookout::chart building]}; spin 300 }
proc near {p q} { expr {hypot([lindex $p 0] - [lindex $q 0], [lindex $p 1] - [lindex $q 1]) < 0.02} }
proc click {} {
    set ::got {}
    event generate .chart <Button-1> -x 400 -y 300
    spin 5
    event generate .chart <ButtonRelease-1> -x 400 -y 300
    spin 500
    lindex $::got 0 1
}
bind .chart <<ChartTap>> { lookout::chart place %x %y -command {apply {{args} { lappend ::got $args }}} }

until {[lookout::chart state] ne "opening"}
lookout::chart open $argv
until {[lookout::chart state] eq "open" && ![lookout::chart building]}
lookout::chart glide 0.45
set bad 0
foreach ms {0 5 20 50 150 300} {
    go $old -ease 0
    rest
    go $new
    if {$ms} { spin $ms }
    set trip [lookout::chart trip]
    set p [click]
    # The job of the way can be so new that the core did not take it. Then the old
    # view is on the screen, and its place is right too.
    if {$p eq ""} { puts "ok a click after $ms ms gets no place" } else { puts "FAILED a click after $ms ms got $p, with trip $trip"; incr bad }
}
rest
set p [click]
if {[near $p $new]} { puts "ok a click after the way gets the new place" } else { puts "FAILED a click after the way got $p"; incr bad }
exit [expr {$bad > 0}]

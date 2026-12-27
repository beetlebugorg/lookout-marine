# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
# The demo of the board: it plays the chart by itself, again and again.
#
# It moves the chart, looks closer, opens a report, and shows the night. There is no
# boat in it, as this build has none. A finger stops it, and it begins again when
# nobody touched the screen for a minute.

namespace eval tour {
    variable next ""
    variable steps {}
    # The places are in the water of Annapolis, which the prepared charts cover.
    variable all {
        {go -76.4767 38.9763 13}
        {wait 2500}
        {to -76.4553 38.9576 4500}
        {zoom 1}
        {wait 1200}
        {cross}
        {wait 2000}
        {report}
        {wait 4500}
        {close}
        {to -76.4760 38.9700 5000}
        {zoom 1}
        {wait 1500}
        {to -76.4700 38.9650 4500}
        {cross}
        {wait 2500}
        {scheme night}
        {wait 1500}
        {to -76.4600 38.9620 5000}
        {wait 2500}
        {scheme day}
        {zoom -1}
        {wait 1500}
        {to -76.4767 38.9763 4500}
        {zoom -1}
        {wait 2500}
    }
}

proc tour::Sign {on} {
    if {![winfo exists .demo]} {
        label .demo -text Demo
        ztk::class .demo add card small
    }
    if {$on} { place .demo -relx 1 -x -8 -y 8 -anchor ne; raise .demo } else { place forget .demo }
}

proc tour::play {} {
    variable steps {}
    start::close
    Sign 1
    Next
}

proc tour::Next {} {
    variable steps
    variable all
    variable next
    if {![llength $steps]} { set steps $all }
    set steps [lassign $steps step]
    set next [after [Do {*}$step] tour::Next]
}

# Does a step, and gives the milliseconds until the next one
proc tour::Do {what args} {
    lassign $args a b c
    switch $what {
        go { ::lookout::chart go $a $b -zoom $c }
        wait { return $a }
        zoom { ::lookout::chart zoom $a; return 900 }
        to {
            lassign [cards::Point $a $b] x y
            Move [expr {[winfo width .chart] / 2.0 - $x}] [expr {[winfo height .chart] / 2.0 - $y}] $c [clock milliseconds] 0 0
            return [expr {$c + 100}]
        }
        cross { event generate .chart <<ChartMoved>> -data touch }
        report { if {[winfo ismapped .what]} { .what.name invoke } }
        close { pick::close }
        scheme { screen::scheme $a }
    }
    return 100
}

# Slow at both ends, by the clock, so a late frame does not make the way longer
proc tour::Move {x y ms start gx gy} {
    variable glide
    set t [expr {min(1.0, double([clock milliseconds] - $start) / $ms)}]
    set part [expr {$t * $t * (3 - 2 * $t)}]
    set tx [expr {round($x * $part)}]
    set ty [expr {round($y * $part)}]
    if {$tx != $gx || $ty != $gy} { ::lookout::chart pan [expr {$tx - $gx}] [expr {$ty - $gy}] }
    if {$t < 1} { set glide [after 8 [list tour::Move $x $y $ms $start $tx $ty]] }
}

# A person touched the screen: the demo leaves it, and comes back later.
proc tour::person {} {
    variable next
    variable glide
    variable steps {}
    after cancel $next
    if {[info exists glide]} { after cancel $glide }
    Sign 0
    set next [after 60000 { catch {screen::scheme day}; pick::close; goto::close; tour::play }]
}

bind all <ButtonPress> {+tour::person}

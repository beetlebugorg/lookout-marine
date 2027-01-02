# The cursor of a mouse on the chart: a small cross with an open middle, as the cursor
# CURSRB01 of S-52, so the place itself stays free to see.
#
#   pointer::open        makes it on .chart
#   pointer::long ?ON?   1 when its lines go to the edges of the chart. `lookout::setup
#                        lines` keeps it.
#
# The toolkit has no cursor from a picture, so the pointer of the system is hidden over the
# chart, and these parts go with the mouse. They are children of the chart: each panel lies
# above them, and the edges of the chart cut them. The chart draws nothing new for them.
#
# While a button drags the chart there is a closed hand and no cross. A finger has none.

namespace eval pointer {
    variable shown 0
    variable at {0 0}
    # From the middle to the first point of a line, and the length of a short one
    variable hole 5
    # 1 while a button drags the chart
    variable drags 0
    variable short 12
}

proc pointer::open {} {
    variable shown 0
    # The halo is below all four lines.
    foreach {kind class} {halo crosshalo line crossline} {
        foreach side {w e n s} {
            set f [frame .chart.p$kind$side]
            foreach c [list $class crossed] { ztk::class $f add $c }
            chart::over $f
        }
    }
    ztk::class .chart add crossed
    bind .chart <<ChartHover>> {+pointer::Move %x %y}
    bind .chart <<ChartMoved>> {+pointer::Moved %x %y %d}
    bind .chart <<ChartTouch>> {+if {"%d" eq "touch"} pointer::Hide}
    bind .chart <Leave> {+pointer::Left %d}
    bind .chart <Configure> {+pointer::Again}
    bind LookoutChart <B1-Motion> {+pointer::Drag}
    bind LookoutChart <ButtonRelease-1> {+pointer::Drop %W %x %y}
}

proc pointer::long {args} {
    if {[llength $args]} { ::lookout::setup lines [lindex $args 0]; Again }
    ::lookout::setup lines
}

proc pointer::Move {x y} {
    variable at
    variable shown
    variable hole
    variable short
    set at [list $x $y]
    set shown 1
    set long [long]
    foreach {side dx dy} {w -1 0 e 1 0 n 0 -1 s 0 1} {
        # The room from the middle to the edge of the chart
        set room [expr {$dx < 0 ? $x : $dy < 0 ? $y : $dx > 0 ? [winfo width .chart] - $x : [winfo height .chart] - $y}]
        set size [expr {max(1, $long ? $room - $hole : $short)}]
        foreach {kind wide more} {halo 3 1 line 1 0} {
            set half [expr {$wide / 2}]
            set from [expr {$hole - $more}]
            set all [expr {$size + 2 * $more}]
            if {$dx} {
                place .chart.p$kind$side -x [expr {$dx > 0 ? $x + $from : $x - $from - $all + 1}] -y [expr {$y - $half}] -width $all -height $wide
            } else {
                place .chart.p$kind$side -x [expr {$x - $half}] -y [expr {$dy > 0 ? $y + $from : $y - $from - $all + 1}] -width $wide -height $all
            }
        }
    }
}

proc pointer::Hide {} {
    variable shown
    if {!$shown} return
    set shown 0
    foreach kind {halo line} { foreach side {w e n s} { place forget .chart.p$kind$side } }
}
# From the chart into one of its own parts is no way out of it.
proc pointer::Left {detail} { if {$detail ne "NotifyInferior"} Hide }
proc pointer::Again {} { variable shown; variable at; if {$shown} { Move {*}$at } }

# A wheel says that a hand moves the chart, too, and the cross stays then.
proc pointer::Moved {x y kind} { if {$kind eq "touch"} Hide }
# The class has the closed hand: Tk has no name for it on all systems.
proc pointer::Hand {on} { variable drags $on; ztk::class .chart [expr {$on ? "add" : "remove"}] dragged }
proc pointer::Drag {} {
    variable drags
    if {$::chart::touch || $::chart::mode ni {drag spin} || $drags} return
    Hide
    Hand 1
}
proc pointer::Drop {w x y} {
    variable drags
    if {!$drags} return
    Hand 0
    lassign [chart::At $w $x $y] x y
    if {$x >= 0 && $y >= 0 && [string match .chart* [winfo containing [expr {[winfo rootx .chart] + round($x)}] [expr {[winfo rooty .chart] + round($y)}]]]} { Move [expr {round($x)}] [expr {round($y)}] }
}

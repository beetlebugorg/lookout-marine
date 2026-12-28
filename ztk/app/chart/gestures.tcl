# The fingers, the mouse, and the touchpad on the chart.
#
#   chart::gestures CHART        the chart widget takes them
#   chart::over WIDGET           a widget above the chart that lets them through,
#                                such as the cross
#
# They move the chart with lookout::chart. The screens get five events on the
# chart widget, with %x %y in it, and %d as "touch" or "mouse":
#
#   <<ChartTap>>      a tap or a click, and no second one came
#   <<ChartMenu>>     a long press, or the right button
#   <<ChartHover>>    the pointer of a mouse moved. A finger gives none
#   <<ChartTouch>>    a finger or the button of a mouse comes down, the first one
#   <<ChartMoved>>    a hand starts to move, zoom, or turn the chart
#
# The report opens on a tap with %d "touch", and not on a click.
#
# A mouse is one more finger here, with the name "mouse". The first finger of a
# touch screen also gives the events of a mouse, after its own events. ztk says
# with them what is a tap (the press comes after the lift) and what is a long
# press (button 3). A touch that the system takes away gives neither.

namespace eval chart {
    # Logical pixels. The one for a finger is the same as in ztk.
    variable slop 10
    variable mouseslop 4
    # Two fingers do nothing before they are this much nearer or farther, or
    # their middle is this far from its start.
    variable spread 8
    variable drift 10
    # Milliseconds and pixels between the two taps of a double tap.
    variable double 300
    variable near 48
    variable twotap 300
    # A twist turns the chart after so many degrees, because each pinch has a
    # small twist. A gesture that zoomed by `lock` first never turns. Between
    # two near fingers the angle is noise.
    variable dead 18.0
    variable lock 1.25
    variable minspan 96
    # The speed of a finger comes from its last `recent` milliseconds. Below
    # `slowest` pixels in each second the chart does not glide. A hand that stood still
    # for `still` milliseconds before it let go throws nothing. When its places come
    # further apart, as while the chart draws slowly, it is one and a half such gaps.
    variable recent 100
    variable slowest 120
    variable still 40
    # A finger rolls a little while it lifts, and that is fast. A hand that was never
    # this far from where it came down throws nothing.
    variable throw 30
    variable farthest 0
    # When the event of now happened, by the clock of the system, or 0 when it has no time
    variable when 0
    # The glide of the core: it loses its speed with this time, and ends at 12
    # pixels in each second.
    variable glide 320.0

    variable widget ""
    variable fingers {}
    # none, wait, drag, spin (Shift and a mouse), two, pinch, rest (one finger
    # is left of two), or held (a long press)
    variable mode none
    variable touch 0
    variable start {0 0}
    variable last {0 0}
    variable since 0
    variable trail {}
    variable coast 0
    # 1 when a new place is a glide and no jump. app/motion.tcl sets it.
    variable glides 0
    variable caught 0
    # The view that was on the screen when the first finger came down (lookout::chart trip)
    variable trip 0
    variable tap {}
    variable timer ""
    variable second 0
    variable turning 0
    variable locked 0
    variable twist 0.0
    variable first {}
    variable prev {}
    variable pad 1.0
    # What gives the point {X Y} that a pinch keeps in its place, or nothing for
    # the middle of the fingers. app/hud/cross.tcl sets it.
    variable keep ""
}

proc chart::gestures {w} {
    variable widget $w
    variable fingers {}
    variable mode none
    variable touch 0
    variable tap {}
    variable second 0
    variable coast 0
    variable timer
    after cancel $timer
    over $w
}

proc chart::over {w} {
    if {"LookoutChart" ni [bindtags $w]} { bindtags $w [linsert [bindtags $w] 1 LookoutChart] }
}

bind LookoutChart <<TouchBegan>> { chart::Finger Down %W %x %y %d %t }
bind LookoutChart <<TouchMoved>> { chart::Finger Move %W %x %y %d %t }
bind LookoutChart <<TouchEnded>> { chart::Finger Up %W %x %y %d %t }
bind LookoutChart <Button-1> { chart::Press %W %x %y 0 }
bind LookoutChart <Shift-Button-1> { chart::Press %W %x %y 1 }
bind LookoutChart <Double-Button-1> { chart::Press %W %x %y 0 }
bind LookoutChart <B1-Motion> { chart::Mouse Move %W %x %y %t }
bind LookoutChart <ButtonRelease-1> { chart::Mouse Up %W %x %y %t }
bind LookoutChart <Button-3> { chart::Menu %W %x %y }
bind LookoutChart <Motion> { chart::Hover %W %x %y }
bind LookoutChart <MouseWheel> { chart::Wheel %W %x %y [expr {%D / 480.0}] }
bind LookoutChart <TouchpadScroll> { chart::Wheel %W %x %y [expr {[lindex [tk::PreciseScrollDeltas %D] 1] * 0.01}] }
bind LookoutChart <<PinchBegan>> { set ::chart::pad 1.0 }
bind LookoutChart <<PinchMoved>> { chart::Pad %W %x %y %d }

# ---- What comes in

proc chart::Now {} { clock milliseconds }

# The time of the event of now. An event can wait while the chart draws, so the time at
# which the app gets it says little about how fast a hand moved.
proc chart::When {} {
    variable when
    expr {$when ? $when : [Now]}
}

# X Y of W, in the chart widget.
proc chart::At {w x y} {
    variable widget
    if {$w eq $widget} { return [list $x $y] }
    list [expr {$x + [winfo rootx $w] - [winfo rootx $widget]}] [expr {$y + [winfo rooty $w] - [winfo rooty $widget]}]
}

proc chart::Finger {what w x y id {t 0}} {
    variable touch 1
    variable when $t
    variable fingers
    after cancel chart::Lifted
    $what $id {*}[At $w $x $y]
    # The events of a mouse that this finger gives come before the event loop
    # runs again.
    if {![dict size $fingers]} { after 0 chart::Lifted }
}
proc chart::Lifted {} { variable touch 0 }

proc chart::Press {w x y shift} {
    variable touch
    variable fingers
    variable mode
    lassign [At $w $x $y] x y
    if {!$touch} {
        Down mouse $x $y
        if {$shift && $mode eq "wait"} { set mode spin; Moved }
    } elseif {![dict size $fingers]} {
        Tap $x $y touch
    }
}

proc chart::Mouse {what w x y {t 0}} {
    variable touch
    variable when $t
    if {!$touch} { $what mouse {*}[At $w $x $y] }
}

proc chart::Menu {w x y} {
    variable touch
    variable mode
    variable trip
    set now [::lookout::chart trip]
    if {$touch} {
        if {$mode ne "wait"} return
        set mode held
        if {$now ne $trip} { Forget; return }
    }
    Forget
    if {$now eq "away"} return
    Say ChartMenu {*}[At $w $x $y] [expr {$touch ? "touch" : "mouse"}]
}

proc chart::Hover {w x y} {
    variable touch
    if {!$touch} { Say ChartHover {*}[At $w $x $y] mouse }
}

proc chart::Wheel {w x y steps} {
    if {$steps == 0} return
    Say ChartMoved {*}[At $w $x $y] mouse
    ::lookout::chart zoom $steps -at [At $w $x $y]
}

# The pinch of a touchpad. Two fingers of a touch screen give it too, but
# their own events say more.
proc chart::Pad {w x y scale} {
    variable touch
    variable pad
    if {$touch || $scale <= 0} return
    Say ChartMoved {*}[At $w $x $y] mouse
    ::lookout::chart zoom [expr {log($scale / $pad) / log(2)}] -at [At $w $x $y] -ease 0
    set pad $scale
}

proc chart::Say {event x y kind} {
    variable widget
    event generate $widget <<$event>> -x [expr {round($x)}] -y [expr {round($y)}] -data $kind
}

# A hand moves the chart from here.
proc chart::Moved {} {
    variable last
    variable touch
    variable second 0
    Say ChartMoved {*}$last [expr {$touch ? "touch" : "mouse"}]
}

# ---- One finger, or the mouse

proc chart::Down {id x y} {
    variable fingers
    variable mode
    variable start
    variable last
    variable since
    variable trail
    variable coast
    variable caught
    variable trip
    dict set fingers $id [list $x $y]
    switch [dict size $fingers] {
        1 {
            set mode wait
            set start [list $x $y]
            set last $start
            set trail {}
            variable farthest 0
            # A finger that stops a glide is no tap. On a long way to another place
            # the screen still shows the old one, so it is none there either.
            set trip [::lookout::chart trip]
            set caught [expr {[Now] < $coast || $trip eq "away"}]
            # The chart can also be on its way to another place, after a button.
            variable glides
            if {$coast || $glides} { ::lookout::chart fling 0 0; set coast 0 }
            Second $x $y
            Say ChartTouch $x $y [expr {$id eq "mouse" ? "mouse" : "touch"}]
        }
        2 {
            Forget
            if {$mode eq "held"} return
            # A second finger during a drag is often the palm, and no tap.
            set since [expr {$mode eq "wait" ? [Now] : 0}]
            set mode two
            Two
        }
        default {
            # Three fingers are no tap of two.
            set since 0
        }
    }
}

proc chart::Move {id x y} {
    variable fingers
    variable mode
    variable start
    variable last
    variable slop
    variable mouseslop
    if {![dict exists $fingers $id]} return
    dict set fingers $id [list $x $y]
    switch $mode {
        wait - rest {
            lassign $start x0 y0
            if {hypot($x - $x0, $y - $y0) <= ($id eq "mouse" ? $mouseslop : $slop)} return
            set mode drag
            Moved
            # The chart starts where the finger left the slop. With the way since the
            # touch, it would jump by the slop at once. The slop of a mouse is too
            # small to see, and its arrow stays on its place of the chart.
            if {$id ne "mouse"} {
                set k [expr {$slop / hypot($x - $x0, $y - $y0)}]
                set last [list [expr {$x0 + ($x - $x0) * $k}] [expr {$y0 + ($y - $y0) * $k}]]
            }
            Drag $x $y
        }
        drag { Drag $x $y }
        spin {
            ::lookout::chart rotate {*}$last $x $y
            set last [list $x $y]
        }
        two - pinch { Pinch }
    }
}

proc chart::Drag {x y} {
    variable last
    variable trail
    variable start
    variable farthest
    lassign $start x0 y0
    set farthest [expr {max($farthest, hypot($x - $x0, $y - $y0))}]
    lassign $last x0 y0
    ::lookout::chart pan [expr {$x - $x0}] [expr {$y - $y0}]
    set last [list $x $y]
    lappend trail [When] $x $y
    if {[llength $trail] > 60} { set trail [lrange $trail end-59 end] }
}

proc chart::Up {id x y} {
    variable fingers
    variable mode
    variable start
    variable last
    variable trail
    variable since
    variable twotap
    variable first
    if {![dict exists $fingers $id]} return
    dict unset fingers $id
    set left [dict size $fingers]
    if {$left} {
        if {$mode ni {two pinch}} return
        if {$mode eq "pinch"} { set since 0 }
        if {$left > 1} { Two; return }
        # The other finger must move again before it drags, so the lift of two
        # fingers moves nothing.
        set mode rest
        set start [lindex [dict values $fingers] 0]
        set last $start
        set trail {}
        return
    }
    set was $mode
    set mode none
    switch $was {
        wait { if {$id eq "mouse"} { Tap $x $y mouse } }
        drag { Fling $x $y }
        rest {
            # Both fingers of a tap of two are up.
            if {[Now] - $since < $twotap} { ::lookout::chart zoom -1 -at [lrange $first 0 1] }
        }
    }
}

proc chart::Fling {x y} {
    variable trail
    variable recent
    variable slowest
    variable glide
    variable coast
    variable still
    variable throw
    variable farthest
    if {$trail eq "" || $farthest < $throw} return
    set now [When]
    # The places come one after the other while a hand moves, and stop with it.
    set end [lindex $trail end-2]
    set limit $still
    set before ""
    foreach {t x0 y0} $trail {
        if {$before ne "" && $end - $before <= $recent} { set limit [expr {max($limit, 1.5 * ($t - $before))}] }
        set before $t
    }
    if {$now - $end > $limit} return
    foreach {t x0 y0} $trail {
        if {$now - $t <= $recent} break
    }
    # A finger that rested before the lift, or with one place only, has no speed.
    if {$now - $t > $recent || $now - $t < 8} return
    set k [expr {1000.0 / ($now - $t)}]
    set vx [expr {($x - $x0) * $k}]
    set vy [expr {($y - $y0) * $k}]
    set v [expr {hypot($vx, $vy)}]
    if {$v < $slowest} return
    ::lookout::chart fling $vx $vy
    set coast [expr {[Now] + round($glide * log($v / 12))}]
}

# ---- Taps

# The first tap waits, because a double tap zooms and must not open a report.
proc chart::Tap {x y kind} {
    variable caught
    variable second
    variable tap
    variable timer
    variable double
    variable trip
    if {$caught} return
    if {$second} {
        set second 0
        ::lookout::chart zoom 1 -at [list $x $y]
        return
    }
    set tap [list $x $y $kind $trip]
    set timer [after $double chart::Single]
}

proc chart::Single {} {
    variable tap
    set t $tap
    Forget
    # The chart can go to another place between the finger and now. The number is of
    # this tap: a second finger that is down already has its own in `trip`.
    if {$t ne "" && [::lookout::chart trip] eq [lindex $t 3]} { Say ChartTap {*}[lrange $t 0 2] }
}

# A finger comes down again while a tap waits: near it is the second tap, and
# elsewhere the first one is done.
proc chart::Second {x y} {
    variable tap
    variable near
    variable second 0
    if {$tap eq ""} return
    lassign $tap x0 y0
    if {hypot($x - $x0, $y - $y0) > $near} { Single; return }
    Forget
    set second 1
}

proc chart::Forget {} {
    variable tap {}
    variable timer
    variable second 0
    after cancel $timer
}

# ---- Two fingers

# The middle, the distance, and the angle in degrees of the first two fingers.
proc chart::Shape {} {
    variable fingers
    lassign [dict values $fingers] a b
    lassign $a ax ay
    lassign $b bx by
    set dx [expr {$bx - $ax}]
    set dy [expr {$by - $ay}]
    list [expr {($ax + $bx) / 2.0}] [expr {($ay + $by) / 2.0}] [expr {max(1.0, hypot($dx, $dy))}] \
        [expr {$dx == 0 && $dy == 0 ? 0.0 : atan2($dy, $dx) * 180 / acos(-1)}]
}

proc chart::Two {} {
    variable first [Shape]
    variable prev $first
    variable turning 0
    variable locked 0
    variable twist 0.0
}

proc chart::Pinch {} {
    variable mode
    variable first
    variable prev
    variable last
    variable spread
    variable drift
    variable keep
    set shape [Shape]
    lassign $shape x y span angle
    lassign $prev x0 y0 span0 angle0
    set turn [Twist $span [expr {fmod($angle - $angle0 + 540, 360) - 180}]]
    if {$mode eq "two"} {
        lassign $first fx fy fspan
        if {abs($span - $fspan) <= $spread && hypot($x - $fx, $y - $fy) <= $drift && $turn == 0} {
            lset prev 3 $angle
            return
        }
        set mode pinch
        set last [list $x $y]
        Moved
    }
    set prev $shape
    # With the cross on, two fingers zoom and turn about it, and move nothing.
    if {$keep ne "" && [set about [{*}$keep]] ne ""} {
        lassign $about x y
        lassign $about x0 y0
    }
    # The place between the fingers stays there: the chart turns about the
    # middle of the widget, so a pan brings the place back. A chart that
    # follows the boat keeps the boat in its place, and a pan would end that.
    variable widget
    set cx [expr {[winfo width $widget] / 2.0}]
    set cy [expr {[winfo height $widget] / 2.0}]
    set a [expr {$turn * acos(-1) / 180}]
    if {$turn != 0} {
        ::lookout::chart rotate [expr {$cx + 100}] $cy [expr {$cx + 100 * cos($a)}] [expr {$cy + 100 * sin($a)}]
    }
    if {[::lookout::chart follow] eq "off"} {
        set px [expr {$x0 - $cx}]
        set py [expr {$y0 - $cy}]
        set dx [expr {$x - $cx - ($px * cos($a) - $py * sin($a))}]
        set dy [expr {$y - $cy - ($px * sin($a) + $py * cos($a))}]
        if {abs($dx) > 0.01 || abs($dy) > 0.01} { ::lookout::chart pan $dx $dy }
    }
    if {$span != $span0} {
        ::lookout::chart zoom [expr {log($span / $span0) / log(2)}] -at [list $x $y] -ease 0
    }
}

# The degrees that the chart turns for D more degrees of the fingers.
proc chart::Twist {span d} {
    variable turning
    variable locked
    variable twist
    variable dead
    variable lock
    variable minspan
    variable first
    if {$span < $minspan} { return 0 }
    if {$turning} { return $d }
    set ratio [expr {$span / [lindex $first 2]}]
    if {$locked || $ratio > $lock || $ratio < 1 / $lock} { set locked 1; return 0 }
    set twist [expr {$twist + $d}]
    if {abs($twist) <= $dead} { return 0 }
    set turning 1
    expr {$twist > 0 ? $twist - $dead : $twist + $dead}
}

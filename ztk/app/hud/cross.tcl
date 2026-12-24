# The cross on a touch screen: the place that the numbers are about.
#
#   hud::cross CHART ?-top N? ?-bottom N?
#
# It is in the middle of the part of the chart that no panel covers: N points at
# the top and at the bottom are covered. A second call changes them.
#
# It shows when a finger moved the chart, and goes when the chart follows the
# boat again or when a mouse is in use. A mouse has its own place to read.
#
# The position of the cross stands in the bar at the foot (hud/fix.tcl), with the
# distance and the true direction from the boat. With no live position of the
# boat it has only the position: a distance from an old place would look like a
# true one. The name of what lies under the cross stands in the bar too, so over
# the chart there is only the cross.
#
#   hud::what W COMMAND          the line for the name, a button that runs COMMAND.
#                                It is a frame of one height, with a name or not
#   hud::named NAME ABOUT HOLD   the thing under the cross. With HOLD the cross
#                                stays for it
#
#   hud::where                   {POSITION WAY}, or nothing with no cross. With
#                                a new one comes the event <<HudCross>>
#
# The name goes one time when a hand moves the chart away from the thing, and
# comes back one time when the fingers are up and the chart stands still. A rest
# in the middle of a drag does not count. As long as the cross is within `near`
# points of the place that it asked for, the same thing is under it, and the name
# stays. An old name never stands at a new place.
#
# Each time the chart stands still, it calls hud::names with {lon lat} and the
# point X Y. It calls it with nothing when the cross goes (pick/aim.tcl).

namespace eval hud {
    variable chart ""
    variable covered {-top 0 -bottom 0}
    # 1 after a finger moved the chart
    variable hand 0
    variable shown 0
    # The milliseconds after which a still cross goes, or 0
    variable still 0
    variable stop ""
    # 1 while other parts lie on the chart, so the cross does not
    variable busy 0
    # Who says what lies under the cross, and the milliseconds before the question
    variable names ""
    variable calm 250
    variable soon ""
    variable hold 0
    variable near 12
    # The line with the name, the place that the name is for, and 1 while it shows
    variable what ""
    variable named {}
    variable carded 0
    variable fade 150
    # What runs when the cross comes or goes
    variable changed ""
    # The place under the cross as {lon lat}, or nothing before the first answer
    variable at {}
    variable where {}
    # 1 while a question for the place is on its way, 2 when the chart moved
    # after it
    variable asked 0
    variable parts {}
}

proc hud::cross {w args} {
    variable chart
    variable covered
    variable hand
    variable parts
    set new [dict merge $covered $args]
    if {[dict size $new] != 2} { error "bad option in \"$args\": must be -top or -bottom" }
    set moved [expr {$new ne $covered}]
    set covered $new
    if {$chart ne $w || ![winfo exists $w.crossline1]} {
        set chart $w
        set hand 0
        Make
    }
    Layout
    Show
    # A panel that came or went moved the cross to another place of the chart.
    if {$moved} Ask
}

proc hud::Make {} {
    variable chart
    variable parts {}
    variable shown 0
    variable asked 0
    variable at {}
    variable where {}
    variable named {}
    variable carded 0
    # Four lines with a hole in the middle, so the place itself stays free. The
    # halo is below all of them.
    foreach {kind wide} {crosshalo 6 crossline 2} {
        set n 0
        foreach {dx dy} {-1 0 1 0 0 -1 0 1} {
            set f $chart.$kind[incr n]
            frame $f
            ztk::class $f add $kind
            chart::over $f
            set long [expr {19 + $wide}]
            set half [expr {$wide / 2}]
            lappend parts $f [expr {$dx ? $dx * 16.5 - $long / 2.0 : -$half}] [expr {$dy ? $dy * 16.5 - $long / 2.0 : -$half}] \
                [expr {$dx ? $long : $wide}] [expr {$dy ? $long : $wide}]
        }
    }
    set f $chart.crossline1
    bind $chart <<ChartMoved>> {+hud::Hand %d}
    bind $chart <<ChartHover>> {+hud::Hand %d}
    bind $chart <Configure> {+hud::Resized}
    app::on $f <<LookoutView>> hud::Ask
    app::on $f <<LookoutFollow>> hud::Show
    app::on $f <<LookoutBoat>> hud::Text
}

# The middle of the part that no panel covers.
proc hud::Middle {} {
    variable chart
    variable covered
    list [expr {[winfo width $chart] / 2}] \
        [expr {([dict get $covered -top] + [winfo height $chart] - [dict get $covered -bottom]) / 2}]
}

proc hud::Hand {kind} {
    variable hand
    set now [expr {$kind eq "touch"}]
    Wait $now
    if {$now == $hand} return
    set hand $now
    Show
}

# The cross goes when the chart stands still for a while and nothing is under it.
proc hud::Wait {on} {
    variable still
    variable stop
    after cancel $stop
    if {$on && $still} { set stop [after $still hud::Tired] }
}

proc hud::Tired {} {
    variable hand
    variable hold
    variable busy
    if {$hold || $busy || [dict size $::chart::fingers]} { Wait 1; return }
    set hand 0
    Show
}

proc hud::Resized {} {
    Layout
    Ask
}

proc hud::Show {} {
    variable hand
    variable shown
    variable at
    variable busy
    variable changed
    set want [expr {$hand && [::lookout::chart follow] eq "off" && !$busy}]
    if {$want == $shown} return
    set shown $want
    # The old position must not show when the cross comes back.
    set at {}
    Leave
    Text
    Layout
    # The line for the name comes and goes with the cross.
    if {$changed ne ""} { {*}$changed }
    Ask
}

proc hud::Look {} {
    variable names
    variable at
    variable soon
    variable named
    after cancel $soon
    # A finger that rests, and a chart that still glides, are not at their end.
    if {[dict size $::chart::fingers] || [chart::Now] < $::chart::coast} { set soon [after 100 hud::Look]; return }
    set named $at
    if {$names ne ""} { {*}$names $at {*}[Middle] }
}

# Nothing has a name now, and no late answer brings one.
proc hud::Leave {} {
    variable names
    variable soon
    variable named {}
    after cancel $soon
    if {$names ne ""} { {*}$names {} {*}[Middle] }
    named "" "" 0
}

# 1 when the cross is still at the place that it asked for, or almost
proc hud::Near {} {
    variable at
    variable named
    variable near
    variable point
    if {$named eq "" || $at eq ""} { return 0 }
    if {$named eq $at} { return 1 }
    set scale [::lookout::chart scale]
    expr {$scale > 0 && [lindex [Range {*}$named {*}$at] 0] <= $near * $scale * $point}
}

proc hud::what {w command} {
    variable what $w
    variable carded 0
    frame $w -height 40 -width 1
    ztk::class $w add clear
    button $w.name -anchor w -justify left -command $command
    ztk::class $w.name add what
    ztk::accessible $w.name -name "Nothing under the cross"
    place $w.name -x 0 -y 0 -relwidth 1 -relheight 1
    # The arrow has its own place, so a long name ends with "…" before it.
    label $w.go -image icon-next
    ztk::class $w.go add whatgo
    bind $w.go <ButtonRelease-1> $command
    place $w.go -relx 1 -rely .5 -x -13 -anchor e
}

proc hud::named {name about holds} {
    variable hold $holds
    variable what
    variable carded
    variable fade
    if {![winfo exists $what]} return
    set b $what.name
    after cancel hud::Unname
    if {$name eq ""} {
        # The text fades out.
        if {$carded} { ztk::class $b remove shown; ztk::class $what.go remove shown; ztk::accessible $b -name "Nothing under the cross" }
        set carded 0
        after $fade hud::Unname
        return
    }
    set text $name[expr {$about eq "" ? "" : " · $about"}]
    if {$carded && $text eq [$b cget -text]} return
    set carded 1
    $b configure -text $text
    ztk::class $b add shown
    ztk::class $what.go add shown
    ztk::accessible $b -name "Open the report: $name"
}
proc hud::Unname {} {
    variable what
    if {[winfo exists $what]} { $what.name configure -text "" }
}

proc hud::Layout {} {
    variable chart
    variable parts
    variable shown
    variable at
    lassign [Middle] x y
    foreach {f dx dy w h} $parts {
        if {$shown} { place $f -x [expr {$x + $dx}] -y [expr {$y + $dy}] -width $w -height $h } else { place forget $f }
    }
}

# The position comes from the core as an answer. One question is on its way at
# most: a view that moved again asks one time more after the answer.
proc hud::Ask {} {
    variable shown
    variable asked
    if {!$shown} return
    if {$asked} { set asked 2; return }
    set asked 1
    lassign [Middle] x y
    ::lookout::chart place $x $y -command hud::Answer
}

proc hud::Answer {status value args} {
    variable asked
    variable at
    set again [expr {$asked == 2}]
    set asked 0
    variable soon
    variable calm
    variable shown
    variable named
    set was $at
    set at [expr {$status eq "ok" ? $value : ""}]
    if {$at ne $was} { Wait $shown }
    # Another thing can be under the cross now. No name is better than a wrong one.
    if {$named ne "" && ![Near]} Leave
    after cancel $soon
    if {$shown} { set soon [after $calm hud::Look] }
    Text
    Layout
    if {$again} Ask
}

proc hud::Text {} {
    variable chart
    variable at
    variable shown
    variable where
    set new {}
    if {$shown && $at ne ""} {
        set new [list [::lookout::format position {*}$at -short 1] ""]
        set boat [::lookout::boat position]
        if {[dict get $boat state] eq "live"} {
            lassign [Range [dict get $boat lon] [dict get $boat lat] {*}$at] meters degrees
            lset new 1 "[Miles $meters], [expr {round($degrees) % 360}]°"
        }
    }
    if {$new eq $where} return
    set where $new
    event generate . <<HudCross>>
}

# The meters and the true direction at the start of the shortest way from the
# first place to the second. The earth is a ball here, which is wrong by 0.6 %
# at most.
proc hud::Range {lon0 lat0 lon1 lat1} {
    set r [expr {acos(-1) / 180}]
    set a [expr {$lat0 * $r}]
    set b [expr {$lat1 * $r}]
    set d [expr {($lon1 - $lon0) * $r}]
    set h [expr {sin(($b - $a) / 2) ** 2 + cos($a) * cos($b) * sin($d / 2) ** 2}]
    set y [expr {sin($d) * cos($b)}]
    set x [expr {cos($a) * sin($b) - sin($a) * cos($b) * cos($d)}]
    list [expr {2 * 6371008.8 * asin(sqrt(min(1.0, $h)))}] \
        [expr {$h == 0 ? 0.0 : fmod(atan2($y, $x) / $r + 360, 360)}]
}

proc hud::Miles {meters} {
    set n [expr {$meters / 1852.0}]
    format "%.*f nm" [expr {$n < 9.995 ? 2 : $n < 99.95 ? 1 : 0}] $n
}

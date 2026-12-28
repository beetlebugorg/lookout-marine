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
# true one. The name of what lies under the cross stands in the line at the top
# (hud/what.tcl).
#
#   hud::where                   {POSITION WAY}, or nothing with no cross. With
#                                a new one comes the event <<HudCross>>
#
# At each new place it calls hud::names with {lon lat} and the point X Y. It calls
# it with nothing when the cross goes (pick/aim.tcl).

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
    # 1 while its report is there, so the position and the words stay. The place when
    # the cross comes back to it from there
    variable keeps 0
    # The last place of the cross, for the distance while a report keeps the words
    variable kept ""
    variable back ""
    # Who says what lies under the cross
    variable names ""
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
    variable back ""
    variable names
    if {$names ne ""} { {*}$names {} 0 0 }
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
    set ::chart::keep hud::Held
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

# The point that a pinch keeps in its place: a person looks at the cross.
proc hud::Held {} {
    variable shown
    expr {$shown ? [Middle] : ""}
}

# A zoom with a button or a key. The place under the cross stays under it, as with a
# pinch, and with no cross the core chooses the point.
proc hud::Zoom {steps} {
    set at [Held]
    ::lookout::chart zoom $steps {*}[expr {$at eq "" ? "" : [list -at $at]}]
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
    variable names
    set want [expr {$hand && [::lookout::chart follow] eq "off" && !$busy}]
    if {$want == $shown} return
    set shown $want
    variable keeps
    variable back
    if {$want && [llength $back] == 2} {
        set at $back
        if {$names ne ""} { {*}$names $at {*}[Middle] }
    } else {
        # The old position must not show when the cross comes back.
        set at {}
        if {$names ne ""} { {*}$names [expr {!$want && $keeps ? "pause" : ""}] {*}[Middle] }
    }
    set back ""
    Text
    Say
    Layout
    # The line for the name comes and goes with the cross.
    if {$changed ne ""} { {*}$changed }
    Ask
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
    variable shown
    variable names
    set was $at
    set at [expr {$status eq "ok" ? $value : ""}]
    if {$at ne $was} {
        Wait $shown
        if {$shown && $names ne ""} { {*}$names $at {*}[Middle] }
    }
    Text
    Layout
    if {$again} Ask
}

# How far and in which direction the place AT is from the boat, or "" when the
# position of the boat is not live
proc hud::Far {at} {
    set boat [::lookout::boat position]
    if {[dict get $boat state] ne "live"} { return "" }
    lassign [Range [dict get $boat lon] [dict get $boat lat] {*}$at] meters degrees
    return "[Miles $meters], [expr {round($degrees) % 360}]°"
}

proc hud::Text {} {
    variable chart
    variable at
    variable shown
    variable where
    variable keeps
    variable kept
    # The report of the place under the cross keeps the place in the words at the
    # foot. The distance to the boat is of now all the same: the boat moves on, and a
    # boat with no position has no distance.
    if {!$shown && $keeps} {
        if {$where eq "" || $kept eq ""} return
        set new [list [lindex $where 0] [Far $kept]]
    } else {
        set new {}
        if {$shown && $at ne ""} {
            set kept $at
            set new [list [::lookout::format position {*}$at] [Far $at]]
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

# A distance on the water. Under a tenth of a mile it is in meters: "0.00 nm" says nothing.
proc hud::Miles {meters} {
    set n [expr {$meters / 1852.0}]
    if {$n < 0.0995} { return "[expr {round($meters)}] m" }
    format "%.*f nm" [expr {$n < 9.995 ? 2 : $n < 99.95 ? 1 : 0}] $n
}

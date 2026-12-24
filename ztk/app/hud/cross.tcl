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
# The card says the position, and the distance and the true direction from the
# boat. With no live position of the boat it says only the position: a distance
# from an old place would look like a true one.

namespace eval hud {
    variable chart ""
    variable covered {-top 0 -bottom 0}
    # 1 after a finger moved the chart
    variable hand 0
    variable shown 0
    # The milliseconds after which a still cross goes, or 0
    variable still 0
    variable stop ""
    # 1 while other parts lie on the chart, so the cross and its card do not
    variable busy 0
    # The place under the cross as {lon lat}, or nothing before the first answer
    variable at {}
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
    set covered $new
    if {$chart ne $w || ![winfo exists $w.crosscard]} {
        set chart $w
        set hand 0
        Make
    }
    Layout
    Show
}

proc hud::Make {} {
    variable chart
    variable parts {}
    variable shown 0
    variable asked 0
    variable at {}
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
    set card $chart.crosscard
    frame $card
    ztk::class $card add crosscard
    label $card.text -justify center
    ztk::class $card.text add crosstext
    pack $card.text -padx 14 -pady 7
    foreach f [list $card $card.text] { chart::over $f }
    bind $chart <<ChartMoved>> {+hud::Hand %d}
    bind $chart <<ChartHover>> {+hud::Hand %d}
    bind $chart <Configure> {+hud::Resized}
    app::on $card <<LookoutView>> hud::Ask
    app::on $card <<LookoutFollow>> hud::Show
    app::on $card <<LookoutBoat>> hud::Text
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
    variable still
    variable stop
    set now [expr {$kind eq "touch"}]
    after cancel $stop
    if {$now && $still} { set stop [after $still {set ::hud::hand 0; hud::Show}] }
    if {$now == $hand} return
    set hand $now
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
    set want [expr {$hand && [::lookout::chart follow] eq "off" && !$busy}]
    if {$want == $shown} return
    set shown $want
    # The old position must not show when the cross comes back.
    set at {}
    Layout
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
    # No card before there is a position to say.
    if {$shown && $at ne ""} { place $chart.crosscard -x $x -y [expr {$y + 40}] -anchor n } else { place forget $chart.crosscard }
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
    set at [expr {$status eq "ok" ? $value : ""}]
    Text
    Layout
    if {$again} Ask
}

proc hud::Text {} {
    variable chart
    variable at
    variable shown
    if {!$shown || $at eq ""} return
    set text [::lookout::format position {*}$at -short 1]
    set boat [::lookout::boat position]
    if {[dict get $boat state] eq "live"} {
        lassign [Range [dict get $boat lon] [dict get $boat lat] {*}$at] meters degrees
        append text "\n[Miles $meters] from the boat, [expr {round($degrees) % 360}]°"
    }
    # A still number draws nothing.
    if {[$chart.crosscard.text cget -text] ne $text} { $chart.crosscard.text configure -text $text }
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

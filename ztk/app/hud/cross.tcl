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
# true one. The card at the cross has only the name of the thing under it.
#
#   hud::named NAME ABOUT HOLD   the thing under the cross, on the card.
#                                With HOLD the cross stays for it
#   hud::oncard X Y              1 when this point of the chart is on the card
#
#   hud::where                   {POSITION WAY}, or nothing with no cross. With
#                                a new one comes the event <<HudCross>>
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
    # 1 while other parts lie on the chart, so the cross and its card do not
    variable busy 0
    # Who says what lies under the cross, and the milliseconds before the question
    variable names ""
    variable calm 250
    variable soon ""
    variable hold 0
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
    if {$chart ne $w || ![winfo exists $w.crosscard]} {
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
    foreach part {name about} {
        label $card.$part -justify left -anchor w -wraplength 240
        ztk::class $card.$part add crosstext
    }
    ztk::class $card.name add crossname
    ztk::class $card.about add crossabout
    label $card.go -image icon-next
    ztk::class $card.go add crosstext
    foreach f [list $card {*}[winfo children $card]] { chart::over $f }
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
    if {$hold || $busy} { Wait 1; return }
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
    set want [expr {$hand && [::lookout::chart follow] eq "off" && !$busy}]
    if {$want == $shown} return
    set shown $want
    # The old position must not show when the cross comes back.
    set at {}
    named "" "" 0
    Text
    Look
    Layout
    Ask
}

proc hud::Look {} {
    variable names
    variable at
    variable soon
    after cancel $soon
    if {$names ne ""} { {*}$names $at {*}[Middle] }
}

proc hud::named {name about holds} {
    variable chart
    variable hold $holds
    set card $chart.crosscard
    if {$name eq [$card.name cget -text] && $about eq [$card.about cget -text]} return
    $card.name configure -text $name
    Layout
    $card.about configure -text $about
    if {$name eq ""} { grid remove $card.name $card.about $card.go } else {
        grid $card.name -row 0 -column 0 -sticky w -padx {14 6} -pady [list 8 [expr {$about eq "" ? 8 : 0}]]
        if {$about eq ""} { grid remove $card.about } else { grid $card.about -row 1 -column 0 -sticky w -padx {14 6} -pady {0 8} }
        grid $card.go -row 0 -column 1 -rowspan 2 -padx {0 10}
    }
    ztk::accessible $card -role button -name [expr {$name eq "" ? "What is here" : "Open the report: $name"}]
}

proc hud::oncard {x y} {
    variable chart
    set card $chart.crosscard
    if {![winfo exists $card] || [winfo manager $card] eq ""} { return 0 }
    # A press near its edge is one on the card too.
    set x [expr {$x - [winfo rootx $card] + [winfo rootx $chart] + 6}]
    set y [expr {$y - [winfo rooty $card] + [winfo rooty $chart] + 6}]
    expr {$x >= 0 && $y >= 0 && $x < [winfo width $card] + 12 && $y < [winfo height $card] + 12}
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
    # Over plain water there is no card.
    if {$shown && [$chart.crosscard.name cget -text] ne ""} { place $chart.crosscard -x $x -y [expr {$y + 40}] -anchor n } else { place forget $chart.crosscard }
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
    set was $at
    set at [expr {$status eq "ok" ? $value : ""}]
    # The name of the thing before goes at once: it is no longer under the cross.
    if {$at ne $was} { named "" "" 0; Wait $shown }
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

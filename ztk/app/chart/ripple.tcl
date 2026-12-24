# A finger on the water makes a small ripple, which is gone in a second.
#
#   ripple::touch X Y      a finger came down at this point of the chart
#   ripple::stop           no ripple from now on
#
# It stays at its place of the water while the chart moves: a pin of the chart
# says where that is in each picture.
#
# It is only light: soft bands of light and shade that lie on the water. No sign
# and no number moves. The core says how far the water goes in 48 directions, so
# the shore ends the ripple, and a touch on land has none. The question is one for
# each touch, and the chart does not wait for it.
#
# With less motion in the system there is none.

namespace eval ripple {
    # The largest radius, in points. The core takes 64 at the most.
    variable reach 60
    variable ms 950
    # From one crest to the next
    variable wave 17.0
    # Light and shade, and how strong they are, for each set of colors
    variable look {day {ffffff 0.50 0b3f6b 0.24} dusk {d8e6ee 0.22 000000 0.26} night {9a7440 0.16 000000 0.30}}
    variable colors {}
    variable on 1
    variable at {}
    variable far {}
    variable since 0
    # Which touch it is, for an answer that comes late
    variable turn 0
    variable next ""
    # The directions, first up and then clockwise
    variable ways {}
    for {set i 0} {$i < 48} {incr i} { lappend ways [expr {sin($i * acos(-1) / 24)}] [expr {-cos($i * acos(-1) / 24)}] }
}

proc ripple::Now {} { clock milliseconds }

proc ripple::touch {x y} {
    variable reach
    variable on
    variable at
    variable turn
    stop
    if {!$on || [motion::less]} return
    set at [list $x $y]
    incr turn
    ::lookout::chart place $x $y -command [list ripple::Pin $turn]
    # STAND-IN for a film: open water everywhere, also over land. Never on a boat.
    if {[catch { ::lookout::chart water $x $y $reach -command [list ripple::Water $turn] }]} { Water $turn ok [lrepeat 48 $reach] }
}

proc ripple::Pin {of status {place {}}} {
    variable turn
    variable at
    if {$of == $turn && $at ne "" && $status eq "ok" && $place ne ""} { ::lookout::chart pin ripple {*}$place }
}

# The answer can come late: then the finger is elsewhere, or a new one is down.
proc ripple::Water {of status {lengths {}}} {
    variable turn
    variable at
    variable far
    variable since
    if {$of != $turn || $at eq "" || $status ne "ok" || [tcl::mathfunc::max 0 {*}$lengths] < 6} return
    variable look
    variable colors [dict get $look [::lookout::mariner get scheme]]
    set far $lengths
    set since [Now]
    Make
    Draw
}

proc ripple::Make {} {
    variable reach
    if {[winfo exists .ripple]} return
    set size [expr {2 * $reach + 4}]
    canvas .ripple -width $size -height $size -highlightthickness 0 -borderwidth 0
    ztk::class .ripple add ripple
    # A press on it is one on the chart.
    bindtags .ripple {LookoutChart all}
    .ripple paint create water -type radial -center [list [expr {$reach + 2}] [expr {$reach + 2}]] -radius $reach -units canvas -stops {0 #ffffff00 1 #ffffff00}
    .ripple create polygon {0 0 0 0 0 0} -outline "" -fills {{paint water}} -tags water
}

proc ripple::stop {} {
    variable at
    variable next
    after cancel $next
    if {$at eq ""} return
    set at {}
    ::lookout::chart unpin ripple
    if {[winfo exists .ripple]} { place forget .ripple }
}

proc ripple::Draw {} {
    variable at
    variable since
    variable ms
    variable next
    variable reach
    set p [expr {([Now] - $since) / double($ms)}]
    if {$p >= 1 || $at eq ""} { stop; return }
    lassign [Shape $p] stops shape
    .ripple paint configure water -stops $stops
    .ripple coords water $shape
    set pins [::lookout::chart pins]
    if {[dict exists $pins ripple]} { set at [dict get $pins ripple] }
    lassign $at x y
    place .ripple -x [expr {round($x) - $reach - 2}] -y [expr {round($y) - $reach - 2}]
    # Above the chart, and below all else
    lower .ripple
    raise .ripple .chart
    set next [after 16 ripple::Draw]
}

# The stops of the light and the outline of the water at the part P of the time.
# The water runs fast at first and then slower, as each wave gets weaker.
proc ripple::Shape {p} {
    variable reach
    variable wave
    variable far
    variable ways
    variable colors
    lassign $colors light strong dark deep
    set front [expr {6 + ($reach - 6) * (1 - (1 - $p) ** 1.8)}]
    set all [expr {min(1, $p * 8) * (1 - $p) ** 1.2}]
    set list {}
    # From the front to the middle: two crests with a trough between them
    foreach {back color alpha} [list 0 $light 0 0.35 $light $strong 0.8 $dark $deep 1.3 $light [expr {$strong * 0.55}] 1.75 $dark [expr {$deep * 0.5}] 2.3 $dark 0] {
        set r [expr {$front - $back * $wave}]
        # A wave behind the middle is not there yet.
        if {$r < 0} { set alpha 0; set r 0 }
        set list [list [expr {$r / $reach}] #$color[format %02x [expr {round(255 * $alpha * $all)}]] {*}$list]
    }
    set c [expr {$reach + 2}]
    set shape {}
    foreach {sx sy} $ways r $far {
        set r [expr {min($r, $front)}]
        lappend shape [expr {$c + $r * $sx}] [expr {$c + $r * $sy}]
    }
    list $list $shape
}

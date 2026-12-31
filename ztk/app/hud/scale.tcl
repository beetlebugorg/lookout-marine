# The scale of the chart, as if it were printed on the map: a thin line of a round
# distance and the distance beside it, just above the bar at its left, with no card.
#
#   hud::scale W         makes it. The screen gives it its place.
#   hud::said PART       distance, number, or band: what the scale says now, or ""
#
# It is always there and always readable, and it is quiet while the chart rests. Each
# change of the scale makes it clear, with the number and the name of the band, for two
# seconds. It stays clear while the chart is larger than its survey allows, and that
# warning is in the words of the bar (hud/strip.tcl). A press goes through to the chart.

namespace eval hud {
    # The meters of a point at 1:1, as in the core
    variable point 0.0002645
    variable longest 70
    variable scale ""
    # The words of the warning, or ""
    variable over ""
    variable says {distance "" number "" band ""}
    variable drawn ""
    # The scale of the last zoom
    variable from 0
    variable clear 0
    variable calms ""
    variable soon ""
    variable patience 1000
    # The ink, how much of it stands at rest, and the fine edge that holds it off the
    # chart. At rest the letters have a contrast of 4.5 on each water and on land.
    variable inks {day {#14212b d8 #ffffff} dusk {#d8d2c4 c8 #05080a} night {#a9a08f d0 #05080a}}
}

proc hud::scale {w} {
    variable scale $w
    variable over ""
    variable drawn ""
    variable from 0
    variable clear 0
    variable says {distance "" number "" band ""}
    canvas $w -width 10 -height 10 -highlightthickness 0 -borderwidth 0
    foreach class {onchart quiet} { ztk::class $w add $class }
    bindtags $w {LookoutChart all}
    app::on $w <<LookoutView>> hud::Scale
    app::on $w <<LookoutMariner>> hud::Scale
    Scale
}
proc hud::said {part} { variable says; dict get $says $part }

# The largest of 1, 2, and 5 with zeros that fits. LONGEST points are N meters.
proc hud::Round {n} {
    set ten [expr {10.0 ** floor(log10($n))}]
    foreach k {5 2 1} { if {$k * $ten <= $n} { return [expr {$k * $ten}] } }
    return $ten
}

proc hud::Scale {} {
    variable point
    variable longest
    variable says
    set n [::lookout::chart scale]
    if {$n <= 0} return
    set each [expr {$n * $point}]
    set meters [Round [expr {$longest * $each}]]
    variable from
    set says [dict create number [::lookout::format scale $n] band [::lookout::format band $n] distance \
        [expr {$meters >= 1000 ? "[expr {round($meters / 1000)}] km" : $meters < 1 ? "$meters m" : "[expr {round($meters)}] m"}]]
    set by [::lookout::chart overscale]
    # It comes and goes at two numbers, so fingers that rest on a pinch near one
    # of them do not make it blink. That is for the line about the survey only: who
    # zoomed in because the line said so is at the right scale, and it goes.
    variable over
    variable soon
    set zooms [expr {$from != 0 && abs($n / double($from) - 1) > 0.01}]
    set now [expr {$by <= ([string match Zoomed* $over] ? 1.0 : 1.05) ? "" : $by < 1.05 ? "Zoomed in past the survey" : [format "Zoomed in ×%.1f past the survey" $by]}]
    # A zoom goes through many scales, and a chart that glides has a coarse one for a
    # moment. The line comes when it was true for a second with no zoom, and goes at once.
    if {$now eq "" || $over ne ""} {
        after cancel $soon; set soon ""; set over $now
    } elseif {$zooms || $soon eq ""} {
        after cancel $soon; variable patience; set soon [after $patience hud::Rests]
    }
    # A more detailed chart is here, and it comes a little closer in: that is what to do.
    if {$over ne "" && [::lookout::chart finer] > 0} { set over "Zoom in for a more detailed chart" }
    # The way of the boat to the north changes the scale by a hair, and that is no zoom.
    if {$from == 0} { set from $n }
    if {abs($n / double($from) - 1) > 0.01} { set from $n; Loud }
    Ruler [expr {round($meters / $each)}]
    Strip
}

proc hud::Rests {} {
    variable soon ""
    if {[::lookout::chart overscale] > 1.05} { variable over " " }
    Scale
}

proc hud::Loud {} {
    variable clear 1
    variable calms
    after cancel $calms
    set calms [after 2000 hud::Calm]
}
proc hud::Calm {} {
    variable clear 0
    variable drawn
    variable scale
    if {[winfo exists $scale] && $drawn ne ""} { Ruler [lindex $drawn 0] }
}

# The line is LONG points.
proc hud::Ruler {long} {
    variable scale
    variable says
    variable drawn
    variable clear
    variable over
    variable inks
    set loud [expr {$clear || $over ne ""}]
    set font [letters 12 bold]
    set now [list $long $says $loud $font [::lookout::mariner shown]]
    if {$now eq $drawn} return
    set drawn $now
    set text [said distance]
    if {$loud} { append text "   [said number]  [said band]" }
    set line [font metrics $font -linespace]
    set high [expr {max(16, $line + 2)}]
    $scale configure -width [expr {$long + [font measure $font $text] + 14}] -height $high
    $scale delete all
    lassign [dict get $inks [::lookout::mariner shown]] ink rest edge
    # Quiet ink lets the chart through. The edge of the letters is eight copies.
    set thin $edge
    if {!$loud} { append ink $rest; append thin 28; append edge 80 }
    set foot [expr {$high - 4}]
    set ends [list 2 [expr {$foot - 6}] 2 $foot [expr {2 + $long}] $foot [expr {2 + $long}] [expr {$foot - 6}]]
    $scale create line $ends -width 4 -fill $edge -capstyle projecting -joinstyle miter
    $scale create line $ends -width 2 -fill $ink -joinstyle miter
    set x [expr {$long + 9}]
    set y [expr {$high / 2.0}]
    foreach {dx dy} {-1 -1 0 -1 1 -1 -1 0 1 0 -1 1 0 1 1 1} { $scale create text [expr {$x + $dx}] [expr {$y + $dy}] -anchor w -text $text -font $font -fill $thin }
    $scale create text $x $y -anchor w -text $text -font $font -fill $ink -tags says
    app::class $scale [expr {$loud ? "remove" : "add"}] quiet
    ztk::accessible $scale -role image -name "Scale: a line of [said distance], [said number], [said band]"
}

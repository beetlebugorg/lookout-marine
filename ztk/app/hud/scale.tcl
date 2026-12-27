# The scale of the chart: a bar of a round distance, the number, and the name of
# the band. It warns when the chart is larger than its survey allows.
#
#   hud::scale FRAME
#   hud::scaleform FORM       "bar": all of it in one thin line, for the bar at the foot.
#                             "chart": the bar and its distance, for a small window
#
# In the bar the warning is not here: it is in the words beside it (hud/strip.tcl).

namespace eval hud {
    # The meters of a point at 1:1, as in the core
    variable point 0.0002645
    variable longest 80
    variable scale ""
    variable scaleforms ""
    # The words of the warning, or ""
    variable over ""
}

proc hud::scaleform {form} {
    variable scale
    variable longest
    variable scaleforms
    if {$form eq $scaleforms} return
    set scaleforms $form
    set in [expr {$form eq "bar"}]
    set longest [expr {$in ? 70 : 80}]
    foreach class {card small line} { ztk::class $scale [expr {$in ? "remove" : "add"}] $class }
    ztk::class $scale [expr {$in ? "add" : "remove"}] clear
    foreach part {distance number band} {
        ztk::class $scale.$part [expr {$in ? "remove" : "add"}] [expr {$part eq "band" ? "name" : "chip"}]
        ztk::class $scale.$part [expr {$in ? "add" : "remove"}] thin
        grid forget $scale.$part
    }
    grid forget $scale.over
    if {$in} {
        grid $scale.bar -row 0 -column 0 -sticky {} -padx {0 6} -pady {6 10}
        grid $scale.distance -row 0 -column 1 -padx {0 14} -pady {6 10}
        grid $scale.number -row 0 -column 2 -padx {0 6} -pady {6 10}
        grid $scale.band -row 0 -column 3 -pady {6 10}
    } else {
        grid $scale.bar -row 0 -column 0 -sticky {} -padx {8 6} -pady 0
        grid $scale.distance -row 0 -column 1 -sticky w -padx {0 8} -pady 2
    }
    Scale
}

proc hud::scale {w} {
    variable scale $w
    label $w.distance
    label $w.number
    label $w.band
    label $w.over
    foreach {part class} {distance chip number chip band name over warn} { ztk::class $w.$part add $class }
    frame $w.bar -height 9
    ztk::class $w.bar add clear
    foreach part {line left right} { frame $w.bar.$part; ztk::class $w.bar.$part add tick }
    place $w.bar.line -x 0 -y 6 -relwidth 1 -height 3
    place $w.bar.left -x 0 -y 0 -width 3 -height 9
    place $w.bar.right -relx 1 -y 0 -width 3 -height 9 -anchor ne
    variable scaleforms ""
    variable over ""
    app::on $w <<LookoutView>> hud::Scale
    scaleform chart
}

# The largest of 1, 2, and 5 with zeros that fits. LONGEST points are N meters.
proc hud::Round {n} {
    set ten [expr {10.0 ** floor(log10($n))}]
    foreach k {5 2 1} { if {$k * $ten <= $n} { return [expr {$k * $ten}] } }
    return $ten
}

proc hud::Scale {} {
    variable scale
    variable point
    variable longest
    set n [::lookout::chart scale]
    if {$n <= 0} return
    set each [expr {$n * $point}]
    set meters [Round [expr {$longest * $each}]]
    Set $scale.distance -text [expr {$meters >= 1000 ? "[expr {round($meters / 1000)}] km" : $meters < 1 ? "$meters m" : "[expr {round($meters)}] m"}]
    Set $scale.bar -width [expr {round($meters / $each)}]
    Set $scale.number -text [::lookout::format scale $n]
    Set $scale.band -text [::lookout::format band $n]
    set by [::lookout::chart overscale]
    # It comes and goes at two numbers, so fingers that rest on a pinch near one
    # of them do not make it blink.
    variable over
    variable scaleforms
    set over [expr {$by <= ($over ne "" ? 1.0 : 1.05) ? "" : $by < 1.05 ? "Zoomed in past the survey" : [format "Zoomed in ×%.1f past the survey" $by]}]
    # The screen looks at the words, to see that the scale has another height.
    set here [expr {$scaleforms eq "bar" ? "" : $over}]
    Set $scale.over -text $here
    if {$here eq ""} { grid forget $scale.over } elseif {[winfo manager $scale.over] eq ""} { grid $scale.over -row 2 -columnspan 2 -sticky w -padx 14 -pady {0 8} }
    Strip
}

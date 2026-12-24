# The scale of the chart: a bar of a round distance, the number, and the name of
# the band. It warns when the chart is larger than its survey allows.
#
#   hud::scale FRAME

namespace eval hud {
    # The meters of a point at 1:1, as in the core
    variable point 0.0002645
    variable longest 130
    variable scale ""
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
    grid $w.distance -row 0 -column 0 -sticky w -padx {14 18} -pady {6 0}
    grid $w.number -row 0 -column 1 -sticky e -padx {0 14} -pady {6 0}
    grid $w.bar -row 1 -column 0 -sticky w -padx {14 18} -pady {0 8}
    grid $w.band -row 1 -column 1 -sticky e -padx {0 14} -pady {0 6}
    app::on $w <<LookoutView>> hud::Scale
    Scale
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
    set over [::lookout::chart overscale]
    if {$over > 1.05} {
        Set $scale.over -text [format "Zoomed in ×%.1f past the survey" $over]
        if {[winfo manager $scale.over] eq ""} { grid $scale.over -row 2 -columnspan 2 -sticky w -padx 14 -pady {0 8} }
    } else { grid forget $scale.over }
}

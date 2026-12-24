# The scale of the chart: a bar of a round distance, the number, and the name of
# the band. It warns when the chart is larger than its survey allows.
#
#   hud::scale FRAME
#   hud::scaleform BRIEF      1: only the bar and its distance, in one line

namespace eval hud {
    # The meters of a point at 1:1, as in the core
    variable point 0.0002645
    variable longest 130
    variable scale ""
    variable briefscale 0
}

proc hud::scaleform {brief} {
    variable scale
    variable longest
    variable briefscale
    if {$brief == $briefscale} return
    set briefscale $brief
    set longest [expr {$brief ? 80 : 130}]
    ztk::class $scale [expr {$brief ? "add" : "remove"}] line
    if {$brief} {
        grid forget $scale.number $scale.band
        grid $scale.bar -row 0 -column 0 -sticky {} -padx {8 6} -pady 0
        grid $scale.distance -row 0 -column 1 -sticky w -padx {0 8} -pady 2
    } else { Large }
    Scale
}

proc hud::Large {} {
    variable scale
    set w $scale
    grid $w.distance -row 0 -column 0 -sticky w -padx {14 18} -pady {6 0}
    grid $w.number -row 0 -column 1 -sticky e -padx {0 14} -pady {6 0}
    grid $w.bar -row 1 -column 0 -sticky w -padx {14 18} -pady {0 8}
    grid $w.band -row 1 -column 1 -sticky e -padx {0 14} -pady {0 6}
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
    variable briefscale 0
    variable longest 130
    Large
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
    # It comes and goes at two numbers, so fingers that rest on a pinch near one
    # of them do not make it blink.
    set there [expr {[winfo manager $scale.over] ne ""}]
    if {$over > ($there ? 1.0 : 1.05)} {
        Set $scale.over -text [expr {$over < 1.05 ? "Zoomed in past the survey" : [format "Zoomed in ×%.1f past the survey" $over]}]
        if {!$there} { grid $scale.over -row 2 -columnspan 2 -sticky w -padx 14 -pady {0 8} }
    } elseif {$there} {
        # The screen looks at the words, to see that the scale has another height.
        Set $scale.over -text ""
        grid forget $scale.over
    }
}

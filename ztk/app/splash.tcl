# The start of the app: the beetle of beetlebug.org draws itself on navy, its
# feelers twitch while the app gets ready, and then it flies off over the top edge
# and leaves the chart.
#
#   splash::show          covers the window at once
#   splash::wait          calls splash::done when the first chart stands still, or
#                         at once when there is no chart to wait for
#   splash::done ?CMD?    the chart is whole: the beetle flies, then CMD runs
#
# The shape is the one of the site: a view box of 32, lines of 2, round ends. It
# is never in the way: "done" may come at any time, and a touch or a key ends it at
# once. When the navy is gone, only the place of the beetle takes a press, so the first
# one reaches the chart. With "reduce motion" it stands still and goes with no flight.
#
# After three seconds a line below it has the work that still goes on. The first start
# of a new Lookout can take that long, when it has many charts to look through.

namespace eval splash {
    variable navy #1f3a6e
    variable cream #f8f4ea
    variable size 84
    variable still 0
    variable t0 0
    variable left ""
    variable ready ""
    variable next ""
    variable parts {}
    variable step 16
    # The longest wait for a chart in ms, and how often in a row it stood still
    variable longest 20000
    variable same 0
    variable look ""
    # When the line with the work comes, and what it has
    variable patience 3000
    variable words ""
}

proc splash::Now {} { clock milliseconds }

proc splash::Curve {a b c d} {
    set out {}
    for {set i 0} {$i <= 14} {incr i} {
        set t [expr {$i / 14.0}]; set u [expr {1 - $t}]
        foreach k {0 1} {
            lappend out [expr {$u**3*[lindex $a $k] + 3*$u*$u*$t*[lindex $b $k] + 3*$u*$t*$t*[lindex $c $k] + $t**3*[lindex $d $k]}]
        }
    }
    return $out
}

# Each part: its points, the corner it turns on, how it turns, and when it is drawn
proc splash::Shape {} {
    variable parts
    set right [concat [Curve {16 13} {21.5 13} {24.5 17} {24.5 21.5}] [lrange [Curve {24.5 21.5} {24.5 26} {21 29} {16 29}] 2 end]]
    set left {}
    foreach {x y} $right { lappend left [expr {32 - $x}] $y }
    set head {}
    for {set i 0} {$i <= 24} {incr i} { set a [expr {$i * 0.2617994}]; lappend head [expr {16 + 4*sin($a)}] [expr {9 + 4*cos($a)}] }
    set parts [list \
        wing 1 $left 100 650   wing -1 $right 100 650 \
        wing 1 {16 13 16 29} 350 700   wing -1 {16 13 16 29} 350 700 \
        head 0 $head 450 800 \
        leg 1 {7.5 18 4 16.5} 650 900   leg 1 {7.6 23.5 4 25} 650 900 \
        leg -1 {24.5 18 28 16.5} 650 900   leg -1 {24.4 23.5 28 25} 650 900 \
        feeler 1 {11 6.5 8.5 3.5} 750 950   feeler -1 {21 6.5 23.5 3.5} 750 950]
}

proc splash::Ease {t a b} {
    set u [expr {max(0.0, min(1.0, double($t - $a) / ($b - $a)))}]
    expr {$u * $u * (3 - 2 * $u)}
}

proc splash::Turn {points x0 y0 a} {
    if {$a == 0} { return $points }
    set s [expr {sin($a)}]; set c [expr {cos($a)}]
    set out {}
    foreach {x y} $points { lappend out [expr {$x0 + ($x-$x0)*$c - ($y-$y0)*$s}] [expr {$y0 + ($x-$x0)*$s + ($y-$y0)*$c}] }
    return $out
}

# The first part U (0 to 1) of a line
proc splash::Part {points u} {
    if {$u >= 1} { return $points }
    set n [expr {[llength $points] / 2}]
    set last [expr {max(1, int(ceil($u * ($n - 1))))}]
    if {$n == 2} {
        lassign $points x0 y0 x1 y1
        return [list $x0 $y0 [expr {$x0 + ($x1-$x0)*$u}] [expr {$y0 + ($y1-$y0)*$u}]]
    }
    lrange $points 0 [expr {2 * $last + 1}]
}

proc splash::show {} {
    variable navy
    variable t0 [Now]
    variable left ""
    variable ready ""
    variable still [motion::less]
    variable same 0
    variable words ""
    Shape
    destroy .splash
    canvas .splash -highlightthickness 0 -borderwidth 0
    ztk::accessible .splash -name "Lookout Marine starts"
    ztk::class .splash add splash
    ztk::style add {Canvas.splash { background: transparent; }}
    place .splash -x 0 -y 0 -relwidth 1 -relheight 1
    raise .splash
    bind .splash <ButtonPress> splash::End
    bind .splash <KeyPress> splash::End
    focus .splash
    Draw
}

proc splash::wait {} {
    variable longest
    variable same
    variable look
    variable t0
    if {![winfo exists .splash]} return
    raise .splash
    set same [expr {[Whole] ? $same + 1 : 0}]
    if {$same >= 4 || [Now] - $t0 > $longest} { done; return }
    set look [after 60 splash::wait]
}

# 1 when nothing more comes: the chart is drawn, or there is none to draw. A folder
# is read some moments before its charts are in the library.
proc splash::Whole {} {
    if {[ready::finding] || [::lookout::chart building]} { return 0 }
    if {$::chart::loose eq "" && [::lookout::library charts] eq ""} {
        foreach s [::lookout::library list] { if {[dict get $s on] && [dict get $s charts]} { return 0 } }
        return 1
    }
    expr {[lindex [::lookout::chart state] 0] in {open failed}}
}

# The work that the beetle waits for
proc splash::Work {} {
    if {[ready::finding]} { return "Finding your charts…" }
    if {[lindex [::lookout::chart state] 1] eq "symbols"} { return "Preparing the symbols…" }
    expr {$::chart::loose eq "" && [::lookout::library charts] eq "" ? "Opening the chart…" : "Opening your charts…"}
}

proc splash::done {{command ""}} {
    variable left
    variable ready $command
    variable still
    if {![winfo exists .splash]} { if {$command ne ""} { uplevel #0 $command }; return }
    if {$still} { End; return }
    if {$left eq ""} { set left [Now] }
}

proc splash::End {} {
    variable next
    variable ready
    variable look
    after cancel $next
    after cancel $look
    if {![winfo exists .splash]} return
    destroy .splash
    if {$ready ne ""} { uplevel #0 $ready }
}

proc splash::Draw {} {
    variable next
    variable t0
    variable left
    variable still
    variable step
    variable patience
    variable words
    if {![winfo exists .splash]} return
    set now [Now]
    # The words stay as they are while the beetle flies.
    if {$left eq ""} {
        set new [expr {$now - $t0 >= $patience ? [Work] : ""}]
        if {$new ne $words} { set words $new; ztk::accessible .splash -name [expr {$new eq "" ? "Lookout Marine starts" : $new}] }
    }
    set t [expr {$still ? 1000 : $now - $t0}]
    set u [expr {$left eq "" ? -1 : $now - $left}]
    if {$u >= 1200} { End; return }
    At $t $u
    # A still beetle needs a new picture only for the words.
    set next [after [expr {$still ? 500 : $step}] splash::Draw]
}

# The picture T ms after the start, and U ms after "done" (or -1)
proc splash::At {t u} {
    variable parts
    variable size
    variable cream
    variable navy
    set w [winfo width .]
    set h [winfo height .]
    set crouch [expr {$u > 0 && $u < 220 ? sin($u / 220.0 * 3.14159265) * 0.07 : 0.0}]
    set g [expr {max(0.0, ($u - 200) / 950.0)}]
    set k [expr {$size * (1 + 0.55 * $g * $g) / 32.0}]
    set cx [expr {$w / 2.0 + 58 * sin($g * 2.98) * $g}]
    set cy [expr {$h / 2.0 + 84 * $crouch - ($h / 2.0 + 150) * $g ** 2.1}]
    set lean [expr {$g > 0 ? 0.30 * sin($g * 2.98 + 0.25) * min(1.0, $g * 4) - 0.42 * max(0.0, $g - 0.55) : 0.0}]
    set open [expr {$u < 0 ? 0.0 : 0.95 * [Ease $u 120 300] + ($u > 260 ? 0.20 * sin($u * 0.08796) : 0.0)}]
    set back [expr {$u < 0 ? 0.0 : 0.55 * [Ease $u 250 500]}]
    # Two short twitches each 2.6 seconds
    set c [expr {($t - 1200) % 2600}]
    set twitch [expr {$t > 1200 && $u < 0 && ($c < 400 || ($c > 650 && $c < 850)) ? 0.20 * sin($c * 0.0314159) : 0.0}]
    # The navy goes, and the chart is there
    set a [expr {$u < 0 ? 255 : int(255 * (1 - [Ease $u 300 800]))}]
    # The chart is free, but for a box around the beetle.
    set ox 0
    set oy 0
    if {$u >= 0 && $a <= 0} {
        set r [expr {int(21 * $k)}]
        set ox [expr {int($cx) - $r}]
        set oy [expr {int($cy) - $r}]
        if {$oy + 2 * $r <= 0} { End; return }
        place .splash -x $ox -y $oy -relwidth 0 -relheight 0 -width [expr {2 * $r}] -height [expr {2 * $r}]
    }
    .splash delete all
    if {$a > 0} { .splash create rectangle -1 -1 [expr {$w + 1}] [expr {$h + 1}] -outline "" -fill $navy[format %02x $a] }
    variable words
    if {$words ne "" && $a > 0} {
        .splash create text [expr {$w / 2.0}] [expr {$h / 2.0 + $size}] -text $words -anchor n -justify center -width [expr {$w - 48}] -font [letters 17] -fill $cream[format %02x $a]
    }
    foreach {kind side points from to} $parts {
        set drawn [Ease $t $from $to]
        if {$drawn <= 0} continue
        switch $kind {
            wing { set p [Turn $points 16 13 [expr {$side * $open}]] }
            leg { set p [Turn $points {*}[lrange $points 0 1] [expr {-$side * $back}]] }
            feeler { set p [Turn $points {*}[lrange $points 0 1] [expr {$side * $twitch}]] }
            default { set p $points }
        }
        set out {}
        foreach {x y} [Turn [Part $p $drawn] 16 16 $lean] {
            lappend out [expr {$cx - $ox + ($x - 16) * $k}] [expr {$cy - $oy + ($y - 16) * $k * (1 - $crouch)}]
        }
        .splash create line $out -fill $cream -width [expr {2 * $k}] -capstyle round -joinstyle round
    }
    # The box can still reach into the window when all of the beetle is out of it.
    if {$oy < 0 && $oy + [lindex [.splash bbox all] 3] <= 0} End
}

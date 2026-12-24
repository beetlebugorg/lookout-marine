# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# The boat at anchor, for a screen that is always on: the boat rocks on the water,
# its chain goes down to the anchor, and the whole scene drifts, so the anchor is
# in the picture at times and out of it at others. Nothing stands still, so nothing
# leaves a shadow on the glass. The beetle of splash.tcl keeps watch on the deck.
#
#   night::show READ      READ gives the lines now, as for saver.tcl
#   night::hide
#
# The chain and the anchor are a picture and no measure: the app does not know
# where the anchor lies. Only the numbers are true.

namespace eval night {
    variable read ""
    variable t0 0
    variable next ""
    variable room {240 200}
}

proc night::show {command} {
    variable read $command
    variable t0 [clock milliseconds]
    if {$::splash::parts eq ""} { splash::Shape }
    destroy .saver
    canvas .saver -highlightthickness 0 -borderwidth 0 -background #07111d
    place .saver -x 0 -y 0 -relwidth 1 -relheight 1
    raise .saver
    bind .saver <ButtonPress-1> night::hide
    Draw
}
proc night::hide {} { variable next; after cancel $next; destroy .saver }
proc night::Draw {} {
    variable next
    variable t0
    if {![winfo exists .saver]} return
    At [expr {([clock milliseconds] - $t0) / 1000.0}]
    set next [after 33 night::Draw]
}
proc night::Swing {t s a b} { expr {$a + ($b - $a) * (0.5 - 0.5 * cos($t * 6.2831853 / $s))} }
# The height of the water at X, for the row N of waves
proc night::Wave {x t n} { expr {5 * sin($x * .016 + $t * .8 + $n) + 2.5 * sin($x * .037 - $t * 1.1 + 2 * $n)} }

proc night::At {t} {
    variable read
    variable room
    set c .saver
    set w [winfo width $c]
    set h [winfo height $c]
    $c delete all
    # The scene drifts: SX SY is the boat on the screen
    set sx [Swing $t 211 [expr {$w * .26}] [expr {$w * .80}]]
    set sy [Swing $t 137 [expr {$h * .26}] [expr {$h * .52}]]
    # The sea below the surface gets darker with the depth
    set top {}
    for {set x -20} {$x <= $w + 20} {incr x 16} { lappend top $x [expr {$sy + [Wave [expr {$x - $sx}] $t 0]}] }
    foreach {from color} {0 #0a1b2e 90 #091827 200 #081421 330 #07111b} {
        set p {}
        foreach {x y} $top { lappend p $x [expr {$y + $from}] }
        $c create polygon {*}$p [expr {$w + 20}] [expr {$h + 40}] -20 [expr {$h + 40}] -fill $color -outline ""
    }
    # Some stars, which move with the scene at half its pace
    foreach {a b} {40 30 120 74 190 22 260 95 330 48 410 80 470 28 540 66 90 130 300 150 610 40 700 90} {
        set x [expr {fmod($a * 1.3 + $sx * .5 + 900, $w + 40) - 20}]
        set y [expr {$b + $sy * .5 - 60}]
        set g [format %02x [expr {int(110 + 60 * sin($t * .9 + $a))}]]
        if {$y < $sy - 20} { $c create oval [expr {$x - 1}] [expr {$y - 1}] [expr {$x + 1}] [expr {$y + 1}] -fill #cfe0f2$g -outline "" }
    }
    $c create line $top -fill #3d6c9a -width 2 -smooth 1
    set second {}
    foreach {x y} $top { lappend second $x [expr {$sy + 26 + .7 * [Wave [expr {$x - $sx}] $t 2]}] }
    $c create line $second -fill #17324d -width 1.6 -smooth 1

    # The boat rocks and lifts with its water
    set lift [Wave 0 $t 0]
    set roll [expr {.045 * sin($t * 1.05) + .02 * sin($t * 1.7)}]
    set bow [Boat $c $sx [expr {$sy + $lift}] $roll $t]
    # The chain: it hangs down from the bow, and lies on the ground before the anchor
    lassign $bow bx by
    set ground [expr {$sy + 270}]
    set ax [expr {$bx - 190 - 10 * sin($t * .3)}]
    set chain {}
    for {set i 0} {$i <= 30} {incr i} {
        set u [expr {$i / 30.0}]
        lappend chain [expr {$bx + ($ax - $bx) * $u}] [expr {$by + ($ground - $by) * (1 - (1 - $u) ** 2.6)}]
    }
    $c create line $chain -fill #6f8caa -width 2.2 -dash {5 4} -smooth 1
    set floor {}
    for {set x -20} {$x <= $w + 40} {incr x 24} { lappend floor $x [expr {$ground + 8 + 4 * sin(($x - $sx) * .021) + 2 * sin(($x - $sx) * .06)}] }
    $c create line $floor -fill #1b3148 -width 2 -smooth 1
    Anchor $c $ax $ground

    # The numbers go their own slow way, under the water beside the chain
    lassign $room wide high
    set x [Swing $t 173 [expr {$w * .5}] [expr {max($w * .5, $w - $wide - 20)}]]
    set y [Swing $t 119 [expr {min($h - $high - 20, $sy + 60)}] [expr {max(20, $h - $high - 20)}]]
    set n 0
    foreach line [{*}$read] {
        lassign $line value unit name old
        set size [expr {$n ? 24 : 66}]
        set v [$c create text $x $y -text $value -anchor nw -tags words -fill [expr {$old eq "old" ? "#5f7a98" : $n ? "#8fa9c6" : "#dbe8f5"}] -font [list Inter -$size bold]]
        lassign [$c bbox $v] - - right bottom
        $c create text [expr {$right + 6}] [expr {$bottom - $size * .2}] -anchor sw -tags words -text $unit -fill #8fa9c6 -font [list Inter -[expr {$n ? 16 : 26}]]
        $c create text [expr {$x + 2}] $bottom -anchor nw -tags words -text $name -fill #6d89a6 -font {Inter -14}
        set y [expr {$bottom + 24}]
        incr n
    }
    lassign [$c bbox words] x0 y0 x1 y1
    set room [list [expr {$x1 - $x0}] [expr {$y1 - $y0}]]
}

# A sloop from the side, its bow to the left. X Y is its middle at the waterline.
# It gives the place of the bow roller.
proc night::Boat {c x y roll t} {
    set ink #dfe7ee
    foreach {kind points fill width} {
        poly {-62 -15 60 -13 54 4 36 13 -30 13 -50 4} #0d2239 2.4
        poly {-6 13 14 13 10 34 -2 34} #0d2239 2
        poly {-22 -15 -14 -25 20 -25 28 -14} #0d2239 2
        line {-8 -25 -8 -128} "" 2.4
        line {-8 -34 48 -31} "" 2.2
        line {-62 -15 -8 -126 60 -13} "" 1
        line {-8 -36 0 -42 40 -39 48 -32} "" 2
    } {
        set p [splash::Turn $points 0 0 $roll]
        set out {}
        foreach {a b} $p { lappend out [expr {$x + $a}] [expr {$y + $b}] }
        if {$kind eq "poly"} { $c create polygon $out -fill $fill -outline $ink -width $width -joinstyle round } else {
            $c create line $out -fill $ink -width $width -capstyle round -joinstyle round
        }
    }
    # The anchor light at the top of the mast, a white one all around
    lassign [splash::Turn {-8 -131} 0 0 $roll] a b
    foreach {q g} {13 18 8 38 3 ff} {
        $c create oval [expr {$x + $a - $q}] [expr {$y + $b - $q}] [expr {$x + $a + $q}] [expr {$y + $b + $q}] -fill #fff6d8$g -outline ""
    }
    # The beetle keeps watch on the deck, and its feelers move
    lassign [splash::Turn {42 -23} 0 0 $roll] a b
    foreach {kind side points - -} $::splash::parts {
        if {$kind eq "feeler"} { set points [splash::Turn $points {*}[lrange $points 0 1] [expr {.2 * sin($t * 2.3 + $side) * (sin($t * .4) > 0)}]] }
        set out {}
        foreach {px py} [splash::Turn $points 16 16 $roll] { lappend out [expr {$x + $a + ($px - 16) * .56}] [expr {$y + $b + ($py - 16) * .56}] }
        $c create line $out -fill #f8f4ea -width 1.3 -capstyle round -joinstyle round
    }
    lassign [splash::Turn {-62 -13} 0 0 $roll] a b
    list [expr {$x + $a}] [expr {$y + $b}]
}

proc night::Anchor {c x y} {
    foreach points {{0 0 -34 6} {-34 6 -42 -8} {-34 6 -44 12 -22 12} {-6 -7 -4 8}} {
        set out {}
        foreach {a b} $points { lappend out [expr {$x + $a}] [expr {$y + $b}] }
        $c create line $out -fill #9fb6cc -width 3 -capstyle round -joinstyle round
    }
}

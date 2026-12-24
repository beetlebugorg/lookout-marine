# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# A dark sea for a screen that is always on, while the boat lies still. The numbers
# that a person wants at anchor drift slowly over it, and the beetle of
# splash.tcl walks across and leaves ripples. Nothing stands still, so nothing
# leaves a shadow on the glass.
#
#   saver::show READ      READ gives the lines now, the most important first:
#                         {VALUE UNIT NAME ?old?} ...   A line with "old" is weak
#   saver::hide           the chart is there at once
#
# When it may show, and what ends it, is not decided here (saver rules).

namespace eval saver {
    variable read ""
    variable t0 0
    variable next ""
    variable rings {}
    variable last {0 0}
    variable ink {#cfe0f2 #8fa9c6 #5f7a98}
    # The size of the numbers as they were drawn last, so that they never leave
    # the screen
    variable room {250 300}
}

proc saver::show {command} {
    variable read $command
    variable t0 [clock milliseconds]
    variable rings {}
    if {$::splash::parts eq ""} { splash::Shape }
    destroy .saver
    canvas .saver -highlightthickness 0 -borderwidth 0 -background #081320
    place .saver -x 0 -y 0 -relwidth 1 -relheight 1
    raise .saver
    bind .saver <ButtonPress-1> saver::hide
    Draw
}

proc saver::hide {} { variable next; after cancel $next; destroy .saver }

proc saver::Draw {} {
    variable next
    variable t0
    if {![winfo exists .saver]} return
    At [expr {([clock milliseconds] - $t0) / 1000.0}]
    set next [after 33 saver::Draw]
}

# A point that goes softly back and forth between A and B, once in S seconds
proc saver::Swing {t s a b} { expr {$a + ($b - $a) * (0.5 - 0.5 * cos($t * 6.2831853 / $s))} }

proc saver::At {t} {
    variable read
    variable ink
    variable rings
    variable last
    variable room
    set c .saver
    set w [winfo width $c]
    set h [winfo height $c]
    $c delete all
    # Long swells of the sea
    for {set i 0} {$i < 7} {incr i} {
        set y0 [expr {fmod($i / 7.0 * $h + $t * 5, $h * 1.1) - $h * .05}]
        set line {}
        for {set x -20} {$x <= $w + 40} {incr x 24} {
            lappend line $x [expr {$y0 + 7 * sin($x * .012 + $t * .5 + $i * 1.7) + 3 * sin($x * .031 - $t * .7 + $i)}]
        }
        $c create line $line -fill [lindex {#0d2036 #10263f #0c1d31} [expr {$i % 3}]] -width 2.5 -smooth 1
    }
    # The numbers, as one group that is always on its way
    set small [expr {min($w, $h) < 420 ? .8 : 1.0}]
    lassign $room wide high
    set x [Swing $t 173 24 [expr {max(24, $w - $wide - 24)}]]
    set y [Swing $t 97 24 [expr {max(24, $h - $high - 24)}]]
    set n 0
    foreach line [{*}$read] {
        lassign $line value unit name old
        set size [expr {round(($n ? 26 : 84) * $small)}]
        set color [lindex $ink [expr {$old eq "old" ? 2 : $n ? 1 : 0}]]
        set v [$c create text $x $y -text $value -anchor nw -tags saver -fill $color -font [list Inter -$size bold]]
        lassign [$c bbox $v] - - right bottom
        $c create text [expr {$right + 6}] [expr {$bottom - $size * .22}] -anchor sw -tags saver -text $unit -fill [lindex $ink [expr {$old eq "old" ? 2 : 1}]] -font [list Inter -[expr {round(($n ? 18 : 30) * $small)}]]
        $c create text [expr {$x + 2}] [expr {$bottom - $size * .02}] -anchor nw -tags saver -text $name -fill [lindex $ink 2] -font [list Inter -[expr {round(15 * $small)}]]
        set y [expr {$bottom + 26 * $small}]
        incr n
    }
    lassign [$c bbox saver] x0 y0 x1 y1
    set room [list [expr {$x1 - $x0}] [expr {$y1 - $y0}]]
    # The beetle: a long slow way over the whole screen
    set bx [expr {$w * (.5 + .56 * sin($t * .071 + .9))}]
    set by [expr {$h * (.5 + .44 * sin($t * .113))}]
    set dx [expr {$w * .56 * .071 * cos($t * .071 + .9)}]
    set dy [expr {$h * .44 * .113 * cos($t * .113)}]
    set turn [expr {atan2($dy, $dx) + 1.5707963}]
    if {hypot($bx - [lindex $last 0], $by - [lindex $last 1]) > 26} {
        set last [list $bx $by]
        lappend rings [list $t $bx $by]
    }
    set rings [lmap r $rings { if {$t - [lindex $r 0] > 3.2 || $t < [lindex $r 0]} continue; set r }]
    foreach r $rings {
        lassign $r at rx ry
        set u [expr {($t - $at) / 3.2}]
        set q [expr {4 + 34 * (1 - (1 - $u) ** 2)}]
        $c create oval [expr {$rx - $q}] [expr {$ry - $q}] [expr {$rx + $q}] [expr {$ry + $q}] -outline #7fb2e6[format %02x [expr {int(90 * (1 - $u))}]] -width 1.6
    }
    set k [expr {40 / 32.0}]
    foreach {kind side points - -} $::splash::parts {
        if {$kind eq "leg"} {
            # The legs step in turns.
            set p [splash::Turn $points {*}[lrange $points 0 1] [expr {.34 * sin($t * 9 + ([lindex $points 1] > 20 ? 3.14 : 0) + ($side > 0 ? 1.57 : 0))}]]
        } elseif {$kind eq "feeler"} {
            set p [splash::Turn $points {*}[lrange $points 0 1] [expr {.14 * sin($t * 3.1 + $side)}]]
        } else { set p $points }
        set out {}
        foreach {px py} [splash::Turn $p 16 16 $turn] { lappend out [expr {$bx + ($px - 16) * $k}] [expr {$by + ($py - 16) * $k}] }
        $c create line $out -fill #b9c7d6 -width [expr {2 * $k}] -capstyle round -joinstyle round
    }
}

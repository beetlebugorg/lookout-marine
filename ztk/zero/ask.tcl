# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# What is at a place, for a board with no core. The answers come from the core of
# Lookout, which was asked before at each point of a grid (ask/bake.tcl).
#
#   ask::open DIR          reads answers.tcl and grid.bin of DIR
#   ask::at LON LAT CMD    calls CMD ok LIST, LIST as from `lookout::pick at`
#
# A place lies between four points of the grid. The answer is the one of the
# nearest point. When another of the four has shallower water, its depth takes the
# place of the depth there, so the words never say more water than the chart.
#
# When the engine itself answers on the board, only ask::at changes.

namespace eval ask {
    variable box {}
    variable things {}
    variable answers {}
    variable grid ""
}

proc ask::open {dir} {
    variable grid
    source [file join $dir answers.tcl]
    set f [::open [file join $dir grid.bin] rb]
    set grid [read $f]
    close $f
    variable wet
    set f [::open [file join $dir wet.txt] rb]
    set wet [read $f]
    close $f
}

proc ask::at {lon lat command} {
    after 0 [list {*}$command ok [Things $lon $lat]]
    return
}

proc ask::Things {lon lat} {
    variable box
    lassign $box west south east north nx ny
    set gx [expr {($lon - $west) / ($east - $west) * $nx - .5}]
    set gy [expr {($north - $lat) / ($north - $south) * $ny - .5}]
    if {$gx < 0 || $gy < 0 || $gx > $nx - 1 || $gy > $ny - 1} { return [list {title "" class ""}] }
    set list [Cell [expr {round($gx)}] [expr {round($gy)}]]
    set mine [Depth $list]
    if {$mine eq ""} { return $list }
    set low [lindex $list $mine]
    foreach i [list [expr {int(floor($gx))}] [expr {int(ceil($gx))}]] {
        foreach j [list [expr {int(floor($gy))}] [expr {int(ceil($gy))}]] {
            set other [Cell $i $j]
            set n [Depth $other]
            if {$n ne "" && [Least [lindex $other $n]] < [Least $low]} { set low [lindex $other $n] }
        }
    }
    lreplace $list $mine $mine $low
}

proc ask::Cell {i j} {
    variable box
    variable things
    variable answers
    variable grid
    set n [expr {2 * ($j * [lindex $box 4] + $i)}]
    binary scan [string range $grid $n [expr {$n + 1}]] Su a
    lmap id [lindex $answers $a] { lindex $things $id }
}

# The index of the depth area in LIST, or nothing on land
proc ask::Depth {list} {
    set n 0
    foreach thing $list {
        if {[dict get $thing class] eq "DEPARE"} { return $n }
        incr n
    }
}

# The least depth of a depth area. Its title is "1.8 m–3.6 m".
proc ask::Least {thing} { expr {[scan [dict get $thing title] %f v] == 1 ? $v : -100.0} }

# How far the water goes around the point X Y of the chart, in 48 directions, the
# first one up and then clockwise: a length in points for each, from 0 to REACH.
# wet.txt has a "1" for each point of the grid that is water together with the
# next ones to the right and below, so a ripple ends at the shore or before it. A
# hundred points of the chart are flat enough for one step in each direction.
proc ask::water {x y reach} {
    variable box
    variable wet
    lassign $box west south east north nx ny
    lassign [cards::at $x $y] lon lat
    lassign [cards::at [expr {$x + 100}] [expr {$y + 100}]] lon2 lat2
    set step 5
    set gx [expr {($lon - $west) / ($east - $west) * $nx - .5}]
    set gy [expr {($north - $lat) / ($north - $south) * $ny - .5}]
    set ax [expr {($lon2 - $lon) / ($east - $west) * $nx * $step / 100}]
    set ay [expr {($lat - $lat2) / ($north - $south) * $ny * $step / 100}]
    set n [expr {$reach / $step}]
    set far [expr {hypot($ax, $ay) * $n + 1}]
    if {$gx < $far || $gy < $far || $gx > $nx - $far - 1 || $gy > $ny - $far - 1} { return [lrepeat 48 0] }
    if {[string index $wet [expr {int($gy) * $nx + int($gx)}]] ne "1"} { return [lrepeat 48 0] }
    set out {}
    for {set i 0} {$i < 48} {incr i} {
        set a [expr {$i * 0.13089969}]
        set dx [expr {sin($a) * $ax}]
        set dy [expr {-cos($a) * $ay}]
        for {set r 1} {$r <= $n} {incr r} {
            if {[string index $wet [expr {int($gy + $r * $dy) * $nx + int($gx + $r * $dx)}]] ne "1"} break
        }
        lappend out [expr {($r - 1) * $step}]
    }
    return $out
}

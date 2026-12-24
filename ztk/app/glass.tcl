# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
#
# Keeps a fixed LCD free of the weak shadow that bright, still parts leave on it.
#
#   glass::drift ?MS?     the still parts move by a point or two, one step each MS
#                         (default 2 minutes), so slowly that nobody sees it
#   glass::wash ?MS? ?CMD?
#                         one solid color covers the screen and goes slowly from dark
#                         to light and back, for MS (default 5 minutes), then CMD
#                         runs. So each point gets the same. A touch ends it
#   glass::stop           ends the wash
#
# The cross of the chart does not drift, as a person reads a place at it. The wash
# is slow, four seconds from dark to light, and never flashes. It covers the
# screen, so only a person starts it: never by itself on a boat.

namespace eval glass {
    # The places of the drift, one after the other, each a point from the last
    variable way {{0 0} {1 0} {2 0} {2 1} {1 1} {0 1} {0 2} {1 2} {2 2} {2 1} {2 0} {1 0}}
    variable at 0
    variable every 120000
    variable put {}
    variable next ""
    variable end 0
    variable after ""
}

proc glass::drift {{ms 120000}} {
    variable every $ms
    if {[info commands ::screen::PlaceStill] eq ""} {
        rename ::screen::Place ::screen::PlaceStill
        proc ::screen::Place {} { ::screen::PlaceStill; ::glass::Shift }
    }
    after cancel glass::Step
    after $every glass::Step
}

proc glass::Step {} {
    variable at
    variable way
    variable every
    set at [expr {($at + 1) % [llength $way]}]
    Shift
    after $every glass::Step
}

# Each still part of the window at its own place, and the step on top. `put` has
# what this proc wrote before, so that a step is never added to another one.
proc glass::Shift {} {
    variable put
    variable at
    variable way
    lassign [lindex $way $at] dx dy
    set new {}
    foreach w [place slaves .] {
        if {$w in {.chart .splash .wash}} continue
        array set now {-x 0 -y 0 -relwidth ""}
        array set now [place info $w]
        set x $now(-x)
        set y $now(-y)
        if {[dict exists $put $w]} {
            lassign [dict get $put $w] was_x was_y from_x from_y
            if {$x == $was_x && $y == $was_y} { set x $from_x; set y $from_y }
        }
        # A bar from edge to edge moves down only, so no gap opens at its side.
        set full [expr {[winfo width $w] >= [winfo width .]}]
        set to_x [expr {$full ? $x : $x + $dx}]
        set to_y [expr {$y + $dy}]
        if {$to_x != $now(-x) || $to_y != $now(-y)} { place configure $w -x $to_x -y $to_y }
        dict set new $w [list $to_x $to_y $x $y]
    }
    set put $new
}

proc glass::wash {{ms 300000} {command ""}} {
    variable end [expr {[clock milliseconds] + $ms}]
    variable after $command
    destroy .wash
    frame .wash -borderwidth 0 -background [Color 0]
    place .wash -x 0 -y 0 -relwidth 1 -relheight 1
    raise .wash
    variable begun [clock milliseconds]
    bind .wash <ButtonPress-1> glass::stop
    Breathe
}

proc glass::stop {} {
    variable next
    variable after
    ::after cancel $next
    destroy .wash
    if {$after ne ""} { set c $after; set after ""; uplevel #0 $c }
}

proc glass::Breathe {} {
    variable next
    variable end
    if {![winfo exists .wash]} return
    set now [clock milliseconds]
    if {$now >= $end} { stop; return }
    variable begun
    .wash configure -background [Color [expr {$now - $begun}]]
    set next [::after 40 glass::Breathe]
}

# From nearly black over the navy of the start to white, in four seconds, and back
proc glass::Color {ms} {
    set v [expr {0.5 - 0.5 * cos($ms % 8000 / 8000.0 * 6.2831853)}]
    if {$v < 0.4} { lassign {6 12 24 31 58 110} r0 g0 b0 r1 g1 b1; set u [expr {$v / 0.4}] } else {
        lassign {31 58 110 255 255 255} r0 g0 b0 r1 g1 b1
        set u [expr {($v - 0.4) / 0.6}]
    }
    format #%02x%02x%02x [expr {round($r0 + ($r1 - $r0) * $u)}] [expr {round($g0 + ($g1 - $g0) * $u)}] [expr {round($b0 + ($b1 - $b0) * $u)}]
}

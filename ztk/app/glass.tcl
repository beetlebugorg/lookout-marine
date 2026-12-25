# Keeps a fixed LCD free of the weak shadow that bright, still parts leave on it.
#
#   glass::drift ?MS?     the still parts move by a point or two, one step each MS
#                         (default 2 minutes), so slowly that nobody sees it
#
# It moves them only in a window that fills the screen, as on a plotter that shows
# one picture for days. The cross of the chart does not drift, as a person reads a
# place at it.

namespace eval glass {
    # The places of the drift, one after the other, each a point from the last
    variable way {{0 0} {1 0} {2 0} {2 1} {1 1} {0 1} {0 2} {1 2} {2 2} {2 1} {2 0} {1 0}}
    variable at 0
    variable every 120000
    variable put {}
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
    # A card on its way would jump.
    if {[motion::busy]} { after 500 glass::Step; return }
    set at [expr {[wm attributes . -fullscreen] ? ($at + 1) % [llength $way] : 0}]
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
        if {$w in {.chart .splash .rest}} continue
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

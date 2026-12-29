# The bar at the top of the window: the search, what lies under the cross, and which
# way is up.
#
#   hud::top W FIND COMMAND     makes the bar, and the button FIND above it. COMMAND
#                               opens the search
#   hud::stand LEFT TOP RIGHT FULL HIGH     its place. FULL is 1 for the whole bar, and
#                               0 for the small one: the search and the compass
#   hud::away                   takes both parts away
#
#   turn::open                  the three ways that the chart can turn, in a card below
#                               the compass
#   turn::close   turn::shown   turn::stand RIGHT TOP
#
# The compass is the right end of the bar, and it never moves: the bar grows from there
# to the left, and goes back to it. The line with the words (hud/what.tcl) lies on the
# bar, between the search and the compass, and so does the first line of the report. So
# a press on the search works above each of them.

namespace eval hud {
    variable top ""
    variable find ""
    # The upper edge of the bar
    variable topedge 0
}

proc hud::top {w search command} {
    variable top $w
    variable find $search
    variable size
    frame $w
    ztk::class $w add card small
    # What stands there while the cross is on nothing that has a name
    button $w.hint -text "Go to a place" -anchor w -command $command
    ztk::class $w.hint add hint
    frame $w.rule -width 1
    ztk::class $w.rule add rule
    place $w.rule -relx 1 -x -$size -y 9 -width 1 -relheight 1 -height -18
    button $search -image icon-search -command $command
    ztk::class $search add round ontop
    ztk::accessible $search -name "Go to a place"
}

proc hud::stand {left y right full high} {
    variable top
    variable find
    variable size
    variable topedge $y
    set to [list [expr {$full ? $right - $left : 2 * $size}] [expr {max($size, $high)}]]
    # A bar that was away is there at once, and so is one in a window of another size.
    if {[winfo manager $top] eq "" || [lindex [motion::size $top] 0] > $right - $left} { motion::size $top {*}$to }
    # The words of the bar stand there while the line has none.
    if {$full && [winfo manager .what] eq "" && ![pick::shown]} { place $top.hint -x $size -y 0 -width [expr {max(1, $right - $left - 2 * $size)}] -height $size } else { place forget $top.hint }
    motion::grow $top {*}$to hud::Topped
    Topped
    # From below: the bar, the line, the report, and the two buttons on all of them
    variable compass
    lower $top $compass
    foreach w {.what .report} { if {[winfo exists $w]} { lower $w $compass } }
    raise $find $compass
}

# The bar goes where the compass is, also on its way to another place, and the search is
# its left end.
proc hud::Topped {} {
    variable top
    variable find
    variable compass
    variable size
    if {[winfo manager $compass] ne "place" || [winfo manager .chart] eq ""} return
    set at [place info $compass]
    set right [dict get $at -x]
    set y [dict get $at -y]
    lassign [motion::size $top] wide high
    if {$wide eq "" || ![winfo exists $top]} return
    set x [expr {$right - $wide}]
    place $top -x $x -y $y -anchor nw -width $wide -height $high
    place $find -x $x -y $y -anchor nw -width $size -height $size
}

proc hud::away {} {
    variable top
    variable find
    place forget $top
    place forget $find
}

namespace eval turn {
    # 1 when the core can turn the chart with the bow
    variable bows 0
}

# north, course, heading, or "" for a chart that a person turned by hand
proc turn::now {} {
    switch [::lookout::chart courseup] {
        off { expr {[hud::Turned] ? "" : "north"} }
        default { return course }
    }
}

proc turn::shown {} { motion::here .turn }

proc turn::open {} {
    variable bows
    if {[shown]} { close; return }
    hold::close
    menu::close
    motion::end .turn
    set live [expr {[dict get [::lookout::boat position] state] eq "live"}]
    set now [now]
    frame .turn
    ztk::class .turn add card small
    # A way that is not there now says why.
    foreach {id name can why} [list north "North up" 1 "" course "Course up" $live "No position of the boat" heading "Heading up" $bows "No heading from the boat"] {
        set b .turn.$id
        button $b -text $name[expr {$can ? "" : "\n$why"}] -anchor w -justify left -image icon-[expr {$id eq "north" ? "up" : $id}] -compound left -state [expr {$can ? "normal" : "disabled"}] -command [list turn::To $id]
        ztk::class $b add way
        if {$id eq $now} { ztk::class $b add on }
        ztk::accessible $b -name "$name[expr {$can ? "" : ", [string tolower $why 0]"}][expr {$id eq $now ? {, chosen} : {}}]"
        pack $b -fill x -padx 4 -pady [expr {$id eq "north" ? {4 0} : $id eq "heading" ? {0 4} : 0}]
    }
    ztk::accessible .turn -role dialog -name "What is at the top"
    screen::layout
}

proc turn::To {way} {
    close
    switch $way {
        north hud::north
        course { ::lookout::chart courseup 1 }
        heading { ::lookout::chart courseup heading }
    }
    hud::Needle
}

proc turn::stand {right top} {
    if {![shown]} return
    place .turn -x $right -y $top -anchor ne
    raise .turn
    motion::in .turn card
}

proc turn::close {} { if {[shown]} { motion::out .turn } }

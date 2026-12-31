# The bar at the top of the window: what lies under the cross. It is there only with the
# cross, or with a report, so nothing stands on the chart while a person only sails. It is
# at the top, as the hand that moves the chart covers the foot of the window.
#
#   hud::top W COMMAND          makes the bar. COMMAND runs with a press on it while the
#                               cross is on nothing that has a name
#   hud::stand LEFT TOP RIGHT HIGH     its place
#   hud::away                   takes it away
#
#   turn::open                  the three ways that the chart can turn, in a card above
#                               the compass in the bar at the foot
#   turn::close   turn::shown   turn::stand RIGHT BOTTOM
#
namespace eval hud {
    variable top ""
    # The upper edge of the bar
    variable topedge 0
}

proc hud::top {w command} {
    variable top $w
    frame $w
    ztk::class $w add card small
    # What stands there while the cross is on nothing that has a name
    button $w.hint -text "Go to a place" -anchor w -command $command
    ztk::class $w.hint add hint
}

proc hud::stand {left y right high} {
    variable top
    variable size
    variable topedge $y
    set wide [expr {$right - $left}]
    set to [list $wide [expr {max($size, $high)}]]
    # A bar that was away is there at once, and so is one in a window of another size.
    if {[winfo manager $top] eq "" || [lindex [motion::size $top] 0] != $wide} { motion::size $top {*}$to }
    place $top -x $left -y $y -anchor nw
    # The words of the bar stand there while the line has none.
    if {[winfo manager .what] eq "" && ![pick::shown]} { place $top.hint -x 0 -y 0 -width $wide -height $size } else { place forget $top.hint }
    motion::grow $top {*}$to hud::Topped
    Topped
    # Below the line and the report
    lower $top .what
    if {[winfo exists .report]} { lower $top .report }
}
proc hud::Topped {} {
    variable top
    if {![winfo exists $top] || [winfo manager $top] eq ""} return
    lassign [motion::size $top] wide high
    place $top -width $wide -height $high
}

proc hud::away {} {
    variable top
    place forget $top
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
    screen::Alone .turn
    motion::end .turn
    set live [expr {[dict get [::lookout::boat position] state] eq "live"}]
    set now [now]
    frame .turn
    foreach class {card small docked} { ztk::class .turn add $class }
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

proc turn::stand {left right bottom} {
    if {![shown]} return
    # On a phone a sheet is as wide as the bar.
    place .turn -x $right -y $bottom -anchor se -height {} -width [expr {$::screen::wide ? "" : $right - $left}]
    raise .turn
    motion::rise .turn
}

proc turn::close {} { if {[shown]} { motion::out .turn } }

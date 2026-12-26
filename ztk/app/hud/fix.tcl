# The position: that of the boat, and if a person can trust it, or that of the
# cross while it shows. The word "Boat" or "Cross" stands before it, because the
# one must never look like the other.
#
#   hud::fix W                     makes the frame W with .name, .who, .value, .text,
#                                  and .far, the way from the boat to the cross
#   hud::fixform FORM              "line", "column" (two lines below the word), or
#                                  "stack" (a line, and .far below it)
#   hud::lost                      "No position for 40 s", or "" when it is not lost
#
# In a small window at rest the position is the text .text, and a press anywhere on
# the bar shows the buttons. Else it is the button .value, with the height that a
# finger needs. Its words stay where the text was.
#
# With a position, a press copies it. When the source is silent, the time since
# then stands in its place, and never an old position: a boat length matters
# here. With no source it is a button that opens "Boat data". Each form has the
# same size, so nothing moves when the position goes.

namespace eval hud {
    variable fix ""
    variable shape ""
    # 1 while the position is text, and no button
    variable resting 0
    # none, lost, or live, and "" before the first look
    variable fixed ""
    # What the button says now: live, lost, or none
    variable said ""
    # When the last position came, on two clocks
    variable since {0 0}
    # The least age of a position that is lost: the core waits that long.
    variable silent 5
    variable clock ""
}

proc hud::fix {w} {
    variable fix $w
    variable fixed ""
    variable said ""
    variable shape ""
    frame $w
    ztk::class $w add clear
    foreach {part class} {name name who name far name} { label $w.$part; ztk::class $w.$part add $class }
    button $w.value -justify left -anchor w
    ztk::class $w.value add fix
    label $w.text -justify left -anchor w
    ztk::class $w.text add fix
    ztk::class $w.who add beside
    foreach p [list $w $w.who $w.text $w.far] { bindtags $p [linsert [bindtags $p] 1 HudRest] }
    # In a column each form is as wide as a position.
    frame $w.room -width 146 -height 0
    ztk::class $w.room add clear
    app::on $w <<LookoutBoat>> hud::Fix
    app::on $w <<HudCross>> hud::Fix
    fixform line
}

proc hud::fixform {form} {
    variable fix
    variable shape
    if {$form eq $shape} return
    set shape $form
    if {$form eq "column"} {
        grid forget $fix.who $fix.far
        grid $fix.name -row 0 -sticky w -padx 8
        grid $fix.value -row 1 -column 0 -sticky w
        grid $fix.room -row 2
    } else {
        grid forget $fix.name $fix.room
        grid $fix.who -row 1 -column 0 -padx {9 0} -sticky s
        grid $fix.value -row 1 -column 1 -sticky w
        if {$form eq "stack"} { grid $fix.far -row 2 -column 1 -sticky w -padx 6 } else { grid $fix.far -row 1 -column 2 -sticky s -padx 0 }
        app::class $fix.far [expr {$form eq "stack" ? "remove" : "add"}] beside
    }
    app::class $fix.value [expr {$form eq "column" ? "add" : "remove"}] column
    fixrest $::hud::resting
    Fix
}

# The text at rest, or the button, in the same cell
proc hud::fixrest {on} {
    variable fix
    variable shape
    variable resting $on
    lassign [expr {$on ? {text value} : {value text}}] new old
    grid forget $fix.$old
    grid $fix.$new -row 1 -column [expr {$shape ne "column"}] -sticky w
}

# Seconds of a clock that nobody can set. It can stand still while the computer
# sleeps, so the time with no position is what the longer of the two clocks gives.
proc hud::Even {} { expr {[clock monotonic] / 1000000} }
proc hud::Away {} {
    variable since
    lassign $since seconds even
    expr {max([clock seconds] - $seconds, [Even] - $even)}
}

# When the last position came. The core knows its age, so this is right too when
# the window stood still and heard of the loss late.
proc hud::Last {age} {
    variable silent
    set age [expr {max($silent, int($age))}]
    list [expr {[clock seconds] - $age}] [expr {[Even] - $age}]
}

proc hud::lost {} {
    variable fixed
    expr {$fixed eq "lost" ? "No position for [Age [Away]]" : ""}
}

proc hud::Fix {} {
    variable fix
    variable fixed
    variable shape
    variable since
    variable clock
    after cancel $clock
    set now [::lookout::boat position]
    # Each time, as the core gives a value only from the second ask on.
    set last [lindex [::lookout::boat value navigation.position] 0]
    set before $fixed
    set fixed [dict get $now state]
    set b $fix.value
    set who ""
    if {$fixed eq "lost" && $before ne "lost"} {
        set since [Last [dict getdef $last age 0]]
        ztk::announce "No position"
    } elseif {$fixed eq "live" && $before eq "lost"} { ztk::announce "The position is back" }
    switch $fixed {
        live {
            set text [::lookout::format position [dict get $now lon] [dict get $now lat]]
            set name "Position of the boat, $text"
            set do [list chart::CopyText $text]
            set who Boat
        }
        lost {
            set text [lost]
            set name "No position of the boat"
            set do {page::open "Boat data"}
            # The next look is when the age in words changes, not each second.
            set old [Away]
            set step [expr {$old < 60 ? 5 : $old < 3600 ? 60 : 3600}]
            set clock [after [expr {($step - $old % $step) * 1000}] hud::Fix]
        }
        none {
            set text "Connect a position"
            set name $text
            set do {page::open "Boat data"}
        }
    }
    set far ""
    set state $fixed
    if {$::hud::where ne ""} {
        lassign $::hud::where text far
        # A boat with no position has no distance, for the eye and for a screen reader.
        if {$fixed ne "live"} { set far "" }
        set who Cross
        set state live
        set name "Position of the cross, $text[expr {$far eq "" ? "" : ", $far from the boat"}]"
        set do [list chart::CopyText $text]
        if {$fixed eq "lost"} { set far "Boat unknown" }
        # A phone of 320 points has room for the distance, and so has any phone with
        # larger text.
        if {"slim" in [ztk::class .] || ($::letters::now > 1.03 && [winfo width .] < 480)} { set far [expr {$fixed eq "lost" ? "" : [lindex [split $far ,] 0]}] }
    }
    foreach w {name who} { Set $fix.$w -text $who }
    # The line below the position needs room in the open bar.
    if {$shape eq "stack" && ($far eq "") != ([$fix.far cget -text] eq "")} screen::layout
    Set $fix.far -text $far
    # With nothing to say below it, the position is in the middle of the bar.
    if {$shape eq "stack"} { if {$far eq ""} { grid remove $fix.far } else { grid $fix.far } }
    # Two spaces, so that nobody reads the two numbers as one.
    set text [string map [expr {$shape eq "column" ? {"N " "N\n" "S " "S\n" " for" "\nfor" " a p" " a\np"} : {"N " "N  " "S " "S  "}}] $text]
    foreach w [list $b $fix.text] { Set $w -text $text }
    Set $b -command $do
    foreach w [list $b $fix.text] { if {[dict get [ztk::accessible $w] -name] ne $name} { ztk::accessible $w -name $name } }
    if {$fixed ne $before} Arranged
    variable said
    if {$said eq $state} return
    set said $state
    foreach w [list $b $fix.text] { app::class $w [expr {$state eq "lost" ? "add" : "remove"}] lost }
    foreach w [list $b $fix.text] { app::class $w [expr {$state eq "none" ? "add" : "remove"}] connect }
    # With an image and -compound none, the text would not show.
    foreach w [list $b $fix.text] { if {$state eq "lost"} { $w configure -image icon-clock -compound left } else { $w configure -image "" -compound none } }
}

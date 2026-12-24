# The position of the boat, with its other numbers, and if a person can trust it.
#
#   hud::fix W                     makes the frame W with .name and .value
#   hud::fixform "line"|"column"   one line, or two below the word "Position"
#   hud::lost                      "No position for 40 s", or "" when it is not lost
#
# With a position, a press copies it. When the source is silent, the time since
# then stands in its place, and never an old position: a boat length matters
# here. With no source it is a button that opens "Boat data". Each form has the
# same size, so nothing moves when the position goes.

namespace eval hud {
    variable fix ""
    variable shape ""
    # none, lost, or live, and "" before the first look
    variable fixed ""
    # When the position was lost. The core waits 5 seconds before it says so.
    variable since 0
    variable silent 5
    variable clock ""
}

proc hud::fix {w} {
    variable fix $w
    variable fixed ""
    variable shape ""
    frame $w
    ztk::class $w add clear
    label $w.name -text Position
    ztk::class $w.name add name
    button $w.value -justify left -anchor w
    ztk::class $w.value add fix
    grid $w.value -row 1 -sticky w
    # In a column each form is as wide as a position.
    frame $w.room -width 146 -height 0
    ztk::class $w.room add clear
    app::on $w <<LookoutBoat>> hud::Fix
    fixform line
}

proc hud::fixform {form} {
    variable fix
    variable shape
    if {$form eq $shape} return
    set shape $form
    if {$form eq "column"} { grid $fix.name -row 0 -sticky w -padx 8; grid $fix.room -row 2 } else { grid forget $fix.name $fix.room }
    ztk::class $fix.value [expr {$form eq "column" ? "add" : "remove"}] column
    Fix
}

proc hud::lost {} {
    variable fixed
    variable since
    expr {$fixed eq "lost" ? "No position for [Age [expr {[clock seconds] - $since}]]" : ""}
}

proc hud::Fix {} {
    variable fix
    variable fixed
    variable shape
    variable since
    variable silent
    variable clock
    after cancel $clock
    set now [::lookout::boat position]
    set before $fixed
    set fixed [dict get $now state]
    set b $fix.value
    if {$fixed eq "lost" && $before ne "lost"} {
        set since [expr {[clock seconds] - $silent}]
        ztk::announce "No position"
    } elseif {$fixed eq "live" && $before eq "lost"} { ztk::announce "The position is back" }
    switch $fixed {
        live {
            set text [::lookout::format position [dict get $now lon] [dict get $now lat]]
            set name "Position of the boat, $text"
            set do [list chart::CopyText $text]
        }
        lost {
            set text [lost]
            set name "No position of the boat"
            set do {page::open "Boat data"}
            set clock [after 1000 hud::Fix]
        }
        none {
            set text "Connect a position"
            set name $text
            set do {page::open "Boat data"}
        }
    }
    # Two spaces, so that nobody reads the two numbers as one.
    set text [string map [expr {$shape eq "column" ? {"N " "N\n" "S " "S\n" " for" "\nfor" " a p" " a\np"} : {"N " "N  " "S " "S  "}}] $text]
    Set $b -text $text
    Set $b -command $do
    if {[dict get [ztk::accessible $b] -name] ne $name} { ztk::accessible $b -name $name }
    if {$fixed eq $before} return
    Arranged
    ztk::class $b [expr {$fixed eq "lost" ? "add" : "remove"}] lost
    ztk::class $b [expr {$fixed eq "none" ? "add" : "remove"}] connect
    # With an image and -compound none, the text would not show.
    if {$fixed eq "lost"} { $b configure -image icon-clock -compound left } else { $b configure -image "" -compound none }
}

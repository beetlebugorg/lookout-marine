# The scale of the chart in the bar, as 1:25,000. In a wide window it is a cell beside the
# position. On a phone it stands in the free room at the foot, beside the position, so the
# bar gets no line more. A press opens the field for another scale (`goto::scale`).
#
#   scales::part W       makes it
#   scales::wants        1 when a person chose it, or a boat is connected
#   scales::shows        1 when it has a cell in the bar of a wide window
#   scales::Foot         puts it beside the position of a narrow window, where it has room
#
# The numbers of the boat go first: it comes by itself only where three of them have room.

namespace eval scales {
    variable part ""
    # 1 when the layout has room for the cell (app/screen.tcl)
    variable room 0
    variable wanted 0
}

proc scales::part {w} {
    variable part $w
    variable wanted 0
    frame $w
    ztk::class $w add fix
    label $w.who -text Scale -anchor w
    label $w.text -anchor w
    # The whole cell is the button: its text alone is too low for a finger.
    $w configure -takefocus 1
    frame $w.edge -width 1
    foreach {name class} {who name text place edge rule} { ztk::class $w.$name add $class }
    foreach p [list $w $w.who $w.text] { bindtags $p [linsert [bindtags $p] 1 HudScale]; $p configure -cursor hand2 }
    app::on $w <<LookoutView>> scales::Write
    app::on $w <<LookoutMariner>> scales::Write
    app::on $w <<LookoutBoat>> scales::Look
    # The place of the position changes with the window and with its own text.
    bind .bar.fix <Configure> {+scales::Foot}
    Look
    Write
}
bind HudScale <ButtonRelease-1> { if {%x >= 0 && %y >= 0 && %x < [winfo width %W] && %y < [winfo height %W]} scales::Pressed }
bind HudScale <Key-space> scales::Pressed
bind HudScale <Key-Return> scales::Pressed

proc scales::Pressed {} {
    variable part
    if {![change::free]} return
    # A second press closes what the first one opened.
    if {[shown]} { goto::close; return }
    goto::scale $part
}

# 1 while the field is open that a press here opened
proc scales::shown {} { variable part; expr {$::goto::kind eq "scale" && $::goto::bar eq $part && [motion::here .goto]} }
# Blue while that field is open
proc scales::Lit {on} {
    variable part
    foreach w [list $part $part.who $part.text] { app::class $w [expr {$on ? "add" : "remove"}] chosen }
}

proc scales::wants {} {
    set marks [hud::marks]
    if {"noscale" in $marks} { return 0 }
    if {"scale" in $marks || $::hud::fixed in {live lost}} { return 1 }
    foreach state [dict values $::hud::states] { if {$state ne "none"} { return 1 } }
    return 0
}
proc scales::shows {} { variable room; expr {$room && [wants]} }

# It comes with the first word of the boat.
proc scales::Look {} {
    variable wanted
    set now [wants]
    if {$now == $wanted} return
    set wanted $now
    set ::screen::form ""
    screen::layout
}

proc scales::Write {} {
    variable part
    if {![winfo exists $part]} return
    set n [::lookout::chart scale]
    if {$n <= 0} return
    set text [::lookout::format scale $n]
    if {[$part.text cget -text] eq $text} return
    $part.text configure -text $text
    Role
    if {$::hud::narrow} Foot else Fit
}

proc scales::Role {} {
    variable part
    if {[change::on] || ![winfo exists $part]} return
    ztk::accessible $part -role button -name "Scale of the chart, [$part.text cget -text], [::lookout::format band [::lookout::chart scale]]"
    $part configure -takefocus 1
}

proc scales::form {narrow {pad 0}} {
    variable part
    foreach w {who text edge} { grid forget $part.$w }
    app::class $part.text [expr {$narrow ? "add" : "remove"}] foot
    $part.text configure -font TkDefaultFont
    if {$narrow} {
        grid $part.text -row 0 -column 0 -padx {7 6}
        grid $part.edge -row 0 -column 1 -sticky ns
    } else {
        grid $part.who -row 0 -column 0 -sticky w -padx {12 6} -pady [list $pad 0]
        grid $part.text -row 1 -column 0 -sticky ew -padx {12 6}
    }
    grid rowconfigure $part 0 -weight $narrow
    grid columnconfigure $part 0 -weight 1
    if {!$narrow} Fit
}

# The scale of a whole ocean has ten letters, so it gets smaller ones.
# Its cell has one width for each scale: a wider one moves all numbers beside it at a zoom.
proc scales::Fit {} { Within [expr {int([hud::across scale]) - 18}] 11 }
# 1 when the text has room in WIDTH, with letters of LEAST points or more
proc scales::Within {width least} {
    variable part
    $part.text configure -font TkDefaultFont
    for {set size 16} {[winfo reqwidth $part.text] > $width} {incr size -1} {
        if {$size < $least} { return 0 }
        $part.text configure -font [list Inter -$size bold]
    }
    return 1
}

# The position stands at the right end of its place, and what is free at the left of it is
# for the scale. While it is cut or lost there, the scale waits.
proc scales::Foot {} {
    variable part
    set fix .bar.fix
    if {!$::hud::narrow || ![winfo exists $part]} return
    set free [expr {[winfo width $fix] - [winfo reqwidth $fix]}]
    if {[winfo manager $fix] eq "" || ![wants] || ![Within [expr {$free - 14}] 12]} { place forget $part; return }
    if {[winfo manager $part.edge] eq ""} { form 1; Within [expr {$free - 14}] 12 }
    place $part -in $fix -x 0 -y 0 -relheight 1 -width [expr {[winfo reqwidth $part.text] + 14}]
    raise $part
}

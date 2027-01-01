# A finger that rests on the chart opens a small card beside itself. It says what
# is there, and nothing moves.
#
#   hold::at X Y     asks for the point X Y of the chart, and opens the card
#   hold::close      hold::shown
#   hold::stand LEFT TOP RIGHT BOTTOM     puts it into this part of the window
#
# The card has the words of the line at the top (pick/aim.tcl), the position, and
# the work of the menu that a mouse opens there (chart/menu.tcl). It stands above
# the finger, so the hand does not cover it, and below where it has no room above.
# The next touch of the chart closes it.

namespace eval hold {
    # An answer with an older turn is late.
    variable turn 0
    variable point {0 0}
    variable at {}
    variable mark ""
    # What the report opens
    variable thing {}
}

proc hold::shown {} { motion::here .hold }

proc hold::at {x y} {
    variable turn
    variable point [list $x $y]
    close
    ::lookout::chart place $x $y -command [list hold::Place $turn]
}

proc hold::Place {mine status to args} {
    variable turn
    variable point
    variable at
    if {$mine != $turn || $status ne "ok"} return
    set at $to
    ::lookout::marker at {*}$point -command [list hold::Mark $mine]
}

proc hold::Mark {mine status value args} {
    variable turn
    variable point
    variable mark [expr {$status eq "ok" ? $value : ""}]
    if {$mine != $turn} return
    ::lookout::pick symbol {*}$point -command [list hold::Symbol $mine]
}

proc hold::Symbol {mine status value args} {
    variable turn
    variable at
    if {$mine != $turn} return
    if {$status eq "ok" && $value ne ""} { Open [aim::Vessel $value]; return }
    ::lookout::pick at {*}$at -command [list hold::Objects $mine]
}

proc hold::Objects {mine status value args} {
    variable turn
    if {$mine != $turn} return
    lassign [aim::Chosen $status $value] things water
    Open [expr {[llength $things] ? [lindex $things 0] : $water}]
}

proc hold::Open {what} {
    variable thing $what
    variable at
    variable mark
    motion::end .hold
    set name [dict get $what name]
    set about [dict get $what about]
    if {$mark ne ""} {
        # The marker has the first word, and the chart below it the second.
        set about $name
        set name [dict get $mark name]
    }
    set position [::lookout::format position {*}$at]
    frame .hold
    ztk::class .hold add card small
    set row -1
    foreach {part text class} [list name $name holdname about $about sub position $position sub] {
        if {$text eq ""} continue
        label .hold.$part -text $text -anchor w -justify left -wraplength [expr {[letters::huge] ? min(420, [winfo width .] - 60) : 250}]
        ztk::class .hold.$part add $class
        grid .hold.$part -row [incr row] -sticky w -padx $::screen::inside -pady [expr {$row ? {2 0} : {15 0}}]
    }
    frame .hold.work
    ztk::class .hold.work add clear
    grid .hold.work -row [incr row] -sticky ew -padx 7 -pady {8 7}
    grid columnconfigure .hold 0 -weight 1
    if {$mark eq ""} {
        set marker [list marker plus Marker [list ::lookout::marker add {*}$at -command chart::Marked]]
    } else {
        set id [dict get $mark id]
        set marker [list rename settings Rename [list goto::name $id [dict get $mark name]] remove close Remove [list ::lookout::marker remove $id -command chart::Marked]]
    }
    set column -1
    foreach {id icon text command} [list report list Report hold::Report {*}$marker copy copy Copy [list chart::CopyText $position]] {
        button .hold.work.$id -image icon-$icon -text $text -compound top -command "hold::close; $command"
        ztk::class .hold.work.$id add nav five
        incr column
        # Two in a line, where larger words need the width
        set line [expr {[letters::huge] ? 2 : 4}]
        grid .hold.work.$id -row [expr {$column / $line}] -column [expr {$column % $line}] -sticky ew
        grid columnconfigure .hold.work [expr {$column % $line}] -weight 1 -uniform work
    }
    ztk::accessible .hold.work.copy -name "Copy the position"
    if {$mark eq ""} { ztk::accessible .hold.work.marker -name "Drop a marker" }
    # The ring at the place itself. The fingers go through it.
    frame .holdmark
    ztk::class .holdmark add mark
    frame .holdmark.ring
    ztk::class .holdmark.ring add ring
    place .holdmark.ring -relwidth 1 -relheight 1
    foreach w {.holdmark .holdmark.ring} { chart::over $w }
    ::lookout::chart pin hold {*}$at
    ztk::announce "$name[expr {$about eq "" ? "" : ", $about"}]"
    screen::layout
}

proc hold::Report {} {
    variable thing
    variable at
    variable point
    if {[dict get $thing symbol] ne ""} { pick::object [dict get $thing symbol] {*}$point } elseif {[llength [dict get $thing things]]} {
        pick::these [dict get $thing things] {*}$at {*}$point
    } else { pick::ask {*}$point }
}

proc hold::stand {left top right bottom} {
    variable point
    if {![shown]} return
    set pins [::lookout::chart pins]
    if {[dict exists $pins hold]} { set point [dict get $pins hold] }
    lassign $point x y
    set w [winfo reqwidth .hold]
    set h [winfo reqheight .hold]
    place .holdmark -x [expr {round($x)}] -y [expr {round($y)}] -anchor center -width 56 -height 56
    # The ring has 28 points, and a finger more.
    set above [expr {$y - 40 - $h}]
    set to [expr {$above >= $top ? $above : $y + 40 + $h <= $bottom ? $y + 40 : max($top, min($above, $bottom - $h))}]
    place .hold -x [expr {round(max($left, min($x - $w / 2.0, $right - $w)))}] -y [expr {round($to)}] -anchor nw
    lower .holdmark .top
    raise .hold
    motion::in .hold card
}

proc hold::close {} {
    variable turn
    incr turn
    if {![shown]} return
    destroy .holdmark
    motion::out .hold
    ::lookout::chart unpin hold
}

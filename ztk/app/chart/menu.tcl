# The menu of a place on the chart: the right button, or a long press.
#
#   chart::menu X Y
#
# On a marker it has the name of that marker, to rename and to remove it. Else it
# drops a new one, which gets its name from the core at once.

namespace eval chart {
    # The menu that a person asked for last. An answer for an older one is late.
    variable menus 0
}

proc chart::menu {x y} {
    variable menus
    ::lookout::chart place $x $y -command [list chart::Place [incr menus] $x $y]
}

proc chart::Place {mine x y status at args} {
    variable menus
    if {$mine != $menus || $status ne "ok"} return
    ::lookout::marker at $x $y -command [list chart::Open $mine $x $y $at]
}

proc chart::Open {mine x y at status mark args} {
    variable widget
    variable menus
    if {$mine != $menus} return
    if {$status ne "ok"} { set mark "" }
    set m $widget.menu
    destroy $m
    menu::new $m
    # A press on the position copies it, so the title is not a dead line.
    set text [::lookout::format position {*}$at]
    $m add command -label "What is here?" -command [list pick::ask $x $y]
    $m add separator
    if {$mark eq ""} {
        $m add command -label "Drop a marker" -command [list ::lookout::marker add {*}$at -command chart::Marked]
    } else {
        set id [dict get $mark id]
        set name [dict get $mark name]
        $m add command -label "Rename \u201c$name\u201d…" -command [list goto::name $id $name]
        $m add command -label "Remove \u201c$name\u201d" -command [list ::lookout::marker remove $id -command chart::Marked]
    }
    $m add command -label "Copy $text" -command [list chart::CopyText $text]
    $m add separator
    $m add command -label [commands::text goto] -command goto::place
    $m add command -label [commands::text fit] -command { ::lookout::chart fit }
    # A Mac has these in its menu bar, and a phone in its settings.
    if {[tk windowingsystem] ni {aqua uikit android}} {
        $m add cascade -label "More for the chart" -menu [menu::new $m.more]
        menu::Chart $m.more
        menu::Items $m full
    }
    letters::menu $m [expr {[winfo width .] - 12}] [expr {[winfo height .] - 12}]
    tk_popup $m [expr {[winfo rootx $widget] + $x}] [expr {[winfo rooty $widget] + $y}]
}

# The chart shows the change, so only a fault needs words.
proc chart::Marked {status value args} {
    if {$status ne "ok"} { screen::note "The marker did not change: $value." 1 }
}

proc chart::CopyText {text} {
    clipboard clear
    clipboard append $text
    screen::note Copied
    after 1500 { if {[winfo exists .note] && [.note.text cget -text] eq "Copied"} { screen::note "" } }
}

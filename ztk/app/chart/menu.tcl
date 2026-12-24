# The menu of a place on the chart: the right button, or a long press.
#
#   chart::menu X Y

proc chart::menu {x y} { ::lookout::chart place $x $y -command [list chart::Open $x $y] }

proc chart::Open {x y status at args} {
    variable widget
    if {$status ne "ok"} return
    set m $widget.menu
    destroy $m
    menu::new $m
    # A press on the position copies it, so the title is not a dead line.
    set text [::lookout::format position {*}$at]
    $m add command -label "What is here?" -command [list pick::ask $x $y]
    $m add separator
    $m add command -label "Copy $text" -command [list chart::CopyText $text]
    $m add separator
    $m add command -label "Go to…" -command goto::place
    $m add command -label "Show all charts" -command { ::lookout::chart fit }
    tk_popup $m [expr {[winfo rootx $widget] + $x}] [expr {[winfo rooty $widget] + $y}]
}

proc chart::CopyText {text} {
    clipboard clear
    clipboard append $text
    screen::note Copied
    after 1500 { if {[winfo exists .note] && [.note.text cget -text] eq "Copied"} { screen::note "" } }
}

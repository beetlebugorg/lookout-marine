# What all screens share.
#
#   app::on WIDGET EVENT COMMAND    runs COMMAND at each EVENT of the core, such
#                                   as <<LookoutView>>, until WIDGET is gone

namespace eval app {
    # EVENT to {WIDGET COMMAND ...}
    variable listeners {}
}

proc app::on {w event command} {
    variable listeners
    if {![dict exists $listeners $event]} { bind . $event +[list app::Tell $event] }
    dict lappend listeners $event $w $command
}

proc app::Tell {event} {
    variable listeners
    # A command can make or destroy a widget, so the list is read once.
    foreach {w command} [dict get $listeners $event] {
        if {[winfo exists $w]} { uplevel #0 $command }
    }
    dict set listeners $event [concat {*}[lmap {w command} [dict get $listeners $event] {
        if {![winfo exists $w]} continue
        list $w $command
    }]]
}

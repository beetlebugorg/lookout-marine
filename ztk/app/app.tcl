# What all screens share.
#
#   app::on WIDGET EVENT COMMAND    runs COMMAND at each EVENT of the core, such
#                                   as <<LookoutView>>, until WIDGET is gone
#   $app::finger                    1 after the first touch of a finger

namespace eval app {
    # EVENT to {WIDGET COMMAND ...}
    variable listeners {}
    # `tk touchscreen` does not know the screens of Linux.
    variable finger 0
}
bind all <<TouchBegan>> {+app::Finger}

# On Linux ztk draws the keyboard for a finger. The other systems have their own.
proc app::Finger {} {
    variable finger
    if {$finger} return
    set finger 1
    if {[tk windowingsystem] eq "x11"} { ztk::keyboard configure -mode on }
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

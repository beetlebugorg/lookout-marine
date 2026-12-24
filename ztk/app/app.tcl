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
# A phone says x11 as its windowing system too, so the question is for the OS.
proc app::Finger {{os ""}} {
    variable finger
    if {$finger} return
    set finger 1
    if {($os eq "" ? [ztk::platform os] : $os) eq "linux"} { ztk::keyboard configure -mode on }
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

# A field shows the focus with its border, see app/theme.css. The ring of ztk
# would lie on it in another color.
option add *Entry.highlightThickness 0

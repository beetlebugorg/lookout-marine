# The window: its size, and full screen.
#
#   window::size ?SYSTEM?    the size at the start, and the smallest one
#   window::full             full screen, or back
#   window::isfull

namespace eval window {}

# A window of a phone is the whole screen, and its sizes come from the system.
# Below the smallest size the app still works, but it is made for a finger.
proc window::size {{system ""}} {
    if {$system eq ""} { set system $::tcl_platform(os) }
    wm geometry . 1280x800
    wm minsize . {*}[switch $system {
        Darwin { list 720 520 }
        Linux { list 640 480 }
        default { list 360 480 }
    }]
}

proc window::isfull {} { wm attributes . -fullscreen }
proc window::full {} { wm attributes . -fullscreen [expr {![isfull]}] }

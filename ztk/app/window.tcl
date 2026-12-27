# The window: its size, and full screen.
#
#   window::size ?SYSTEM?    the size at the start, and the smallest one
#   window::full             full screen, or back. The next start has it too
#   window::again            the start: as it was the last time
#   window::isfull
#   window::front            to the front, for a second start of the app

namespace eval window {}

# A window of a phone is the whole screen, and its sizes come from the system.
# Below the smallest size the app still works, but it is made for a finger.
proc window::size {{system ""}} {
    if {$system eq ""} { set system [tk windowingsystem] }
    # A small screen, such as the panel of a Raspberry Pi, is all for the app.
    if {[winfo screenwidth .] < 1280 || [winfo screenheight .] < 800} {
        wm minsize . 320 480
        wm attributes . -zoomed 1
        return
    }
    wm geometry . 1280x800
    wm minsize . {*}[switch $system {
        aqua { list 720 520 }
        x11 { list 640 480 }
        default { list 360 480 }
    }]
}

proc window::front {} {
    wm deiconify .
    raise .
    focus -force .
}

proc window::isfull {} { wm attributes . -fullscreen }
proc window::full {} {
    set on [expr {![isfull]}]
    wm attributes . -fullscreen $on
    ::lookout::setup full $on
}

# A plotter on a boat starts with nobody there. On a Mac the system does this for
# each window that a person left so.
proc window::again {} {
    if {[tk windowingsystem] ne "aqua" && [::lookout::setup full]} { wm attributes . -fullscreen 1 }
}

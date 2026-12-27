# The page of a computer that cannot draw a chart, as with no driver for its
# graphics. The plugins live with the chart, so there is no position and no alarm
# either, and the page says so. It covers the whole window: nothing below works.

namespace eval nodraw {}

proc nodraw::show {} {
    set w .nodraw
    if {[winfo exists $w]} return
    splash::End
    frame $w
    ztk::class $w add plain
    frame $w.in
    ztk::class $w.in add clear
    label $w.title -text "Lookout cannot draw the chart on this computer"
    label $w.why -text "It needs a graphics driver with Vulkan. Until one is installed, the app shows no position and gives no alarm."
    ztk::class $w.title add title
    set parts [list $w.title $w.why]
    if {[tk windowingsystem] ni {aqua uikit win32 android}} {
        label $w.how -text "On Debian and Ubuntu:"
        ztk::class $w.how add sub
        lappend parts $w.how
        # A field, so that a person can select the command and copy it.
        entry $w.line -font TkFixedFont -width 1
        $w.line insert 0 "sudo apt install mesa-vulkan-drivers"
        $w.line configure -state readonly
        ztk::accessible $w.line -name "The command for Debian and Ubuntu"
        ztk::class $w.line add command
    }
    label $w.then -text "After that, start Lookout again."
    button $w.quit -text "Quit" -command exit
    ztk::class $w.quit add main
    foreach part [list {*}$parts $w.then] {
        $part configure -justify left -anchor w
        pack $part -in $w.in -fill x -pady {0 12}
        raise $part
    }
    if {[winfo exists $w.line]} {
        pack configure $w.how -pady {0 4}
        pack $w.line -in $w.in -after $w.how -fill x -pady {0 12}
        raise $w.line
    }
    pack $w.quit -in $w.in -fill x -pady {12 0}
    raise $w.quit
    place $w.in -relx 0.5 -rely 0.5 -anchor center
    place $w -x 0 -y 0 -relwidth 1 -relheight 1
    raise $w
    bind $w <Configure> { nodraw::Fit %w }
    Fit [winfo width .]
    # The keyboard stays on the page: all that Tab can reach below is hidden.
    if {[winfo exists $w.line]} {
        foreach {from to} [list $w.line $w.quit $w.quit $w.line] {
            foreach key {<Tab> <Shift-Tab>} { bind $from $key "focus $to; break" }
        }
    } else {
        foreach key {<Tab> <Shift-Tab>} { bind $w.quit $key break }
    }
    focus $w.quit
}

proc nodraw::Fit {width} {
    # The command is whole on a small screen too, so there it is smaller.
    set small [expr {$width < 420}]
    set room [expr {max(200, min(520, $width - ($small ? 32 : 48)))}]
    if {[winfo exists .nodraw.line]} {
        ztk::class .nodraw.line [expr {$small ? "add" : "remove"}] small
    }
    foreach part {title why how then} { if {[winfo exists .nodraw.$part]} { .nodraw.$part configure -wraplength $room } }
}

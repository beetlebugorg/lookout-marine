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
        label $w.how -text "On Debian and Ubuntu:\nsudo apt install mesa-vulkan-drivers"
        ztk::class $w.how add sub
        lappend parts $w.how
    }
    button $w.quit -text "Quit" -command exit
    ztk::class $w.quit add main
    foreach part $parts {
        $part configure -justify left -anchor w
        pack $part -in $w.in -fill x -pady {0 12}
        raise $part
    }
    pack $w.quit -in $w.in -fill x -pady {12 0}
    raise $w.quit
    place $w.in -relx 0.5 -rely 0.5 -anchor center
    place $w -x 0 -y 0 -relwidth 1 -relheight 1
    raise $w
    bind $w <Configure> { nodraw::Fit %w }
    Fit [winfo width .]
    focus $w.quit
}

proc nodraw::Fit {width} {
    set room [expr {max(200, min(460, $width - 48))}]
    foreach part {title why how} { if {[winfo exists .nodraw.$part]} { .nodraw.$part configure -wraplength $room } }
}

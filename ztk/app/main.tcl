# The chrome of the ztk shell: the chart, the zoom buttons, the position
# and the scale. The chart is a label with a photo. The core renders a frame
# only when lookout::dirty is 1, so an idle chart costs no CPU time.
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::lk {
    variable drag {}
    variable pending 0
    variable pos ""
    variable scale ""
}

wm title . "Lookout Marine"
image create photo ::lk::chart
ttk::frame .bar
ttk::button .bar.in -text + -width 3 -command {::lk::zoom 1}
ttk::button .bar.out -text - -width 3 -command {::lk::zoom -1}
ttk::button .bar.fit -text Fit -command {lookout::fit; ::lk::redraw}
ttk::button .bar.scheme -text Scheme -command {lookout::scheme; ::lk::redraw}
ttk::label .bar.pos -textvariable ::lk::pos -width 28
ttk::label .bar.scale -textvariable ::lk::scale -width 14
pack .bar.in .bar.out .bar.fit .bar.scheme -side left -padx 2 -pady 2
pack .bar.scale .bar.pos -side right -padx 6
label .chart -image ::lk::chart -borderwidth 0 -highlightthickness 0
pack .bar -side top -fill x
pack .chart -side top -fill both -expand 1

# Asks for one frame at the next idle time. Calls in one burst of events
# give one frame.
proc ::lk::redraw {} {
    variable pending
    if {$pending} return
    set pending 1
    after idle ::lk::paint
}

proc ::lk::paint {} {
    variable pending
    set pending 0
    if {[lookout::dirty]} {
        lookout::frame ::lk::chart
    }
    ::lk::status
    # A build of the chart fills in over a few frames. Look again only while
    # the core has more to draw.
    if {[lookout::dirty]} {after 30 ::lk::redraw}
}

proc ::lk::status {} {
    variable scale
    set scale [format "1:%s" [::lk::group [expr {round([lookout::scale])}]]]
}

proc ::lk::group {n} {
    regsub -all {\d(?=(\d{3})+$)} $n {&,}
}

proc ::lk::zoom {d} {
    lassign [::lk::size] w h
    lookout::zoom $d [expr {$w / 2.0}] [expr {$h / 2.0}]
    ::lk::redraw
}

proc ::lk::size {} {
    list [winfo width .chart] [winfo height .chart]
}

# The position under the pointer, in degrees and minutes.
proc ::lk::where {x y} {
    variable pos
    lassign [lookout::geo $x $y] lon lat
    set pos "[::lk::dm $lat N S] [::lk::dm $lon E W]"
}

proc ::lk::dm {deg pos neg} {
    set h [expr {$deg < 0 ? $neg : $pos}]
    set deg [expr {abs($deg)}]
    set d [expr {int($deg)}]
    format "%d° %06.3f' %s" $d [expr {($deg - $d) * 60.0}] $h
}

bind .chart <ButtonPress-1> {set ::lk::drag [list %x %y]}
bind .chart <B1-Motion> {
    lassign $::lk::drag x0 y0
    lookout::pan [expr {%x - $x0}] [expr {%y - $y0}]
    set ::lk::drag [list %x %y]
    ::lk::redraw
}
bind .chart <ButtonRelease-1> {set ::lk::drag {}}
bind .chart <Motion> {::lk::where %x %y}
bind .chart <MouseWheel> {
    lookout::zoom [expr {%D > 0 ? 0.25 : -0.25}] %x %y
    ::lk::redraw
}
bind .chart <Configure> {
    lookout::resize %w %h
    ::lk::chart configure -width %w -height %h
    ::lk::redraw
}

# The charts are the arguments of the program. A raw S-57 cell (.000) is
# baked first into the cache folder.
proc ::lk::start {} {
    set charts {}
    foreach a $::argv {
        if {[string match *.000 $a]} {
            set out [file join [file dirname $a] [file rootname [file tail $a]].pmtiles]
            if {![file exists $out]} {lookout::bake $out $a}
            set a $out
        }
        lappend charts $a
    }
    if {![llength $charts]} {
        puts stderr "usage: lookout-ztk CHART ?CHART ...?"
        exit 2
    }
    lookout::open 800 560 {*}$charts
    ::lk::chart configure -width 800 -height 560
    ::lk::redraw
    if {[info exists ::env(LOOKOUT_SNAPSHOT)]} {
        lookout::frame ::lk::chart
        ::lk::chart write $::env(LOOKOUT_SNAPSHOT) -format png
        exit 0
    }
}
::lk::start

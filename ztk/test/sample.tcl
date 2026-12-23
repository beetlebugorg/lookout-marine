# A small window with each kind of control, for the tests of drive.tcl.

set ::depth 10
set ::taps 0
canvas .chart -width 300 -height 200 -background #3366cc -highlightthickness 0
ztk::accessible .chart -name Chart
button .plus -text + -command { lookout::zoom 1 }
ztk::accessible .plus -name "Zoom in"
entry .depth -textvariable ::depth
ztk::accessible .depth -name "Safety depth"
button .save -text Save -command { lookout::depth $::depth; incr ::taps }
button .off -text Delete -state disabled -command { incr ::taps }
label .status -textvariable ::status
menu .menu -tearoff 0
.menu add command -label Charts -command { set ::status "Charts open" }
.menu add separator
.menu add command -label Settings -command { set ::status "Settings open" }
.menu add command -label Print -state disabled
ttk::menubutton .more -text More -menu .menu
set ::status Ready
bind .chart <B1-Motion> { set ::dragged [list %x %y] }
bind .chart <MouseWheel> { lookout::zoom [expr {%D / 120}] }
pack .chart .plus .depth .save .off .status .more

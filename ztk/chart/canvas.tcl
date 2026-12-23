# The window of the test with the chart on a canvas (surface.zig).
wm title . "Lookout Marine"
wm geometry . 1000x700
canvas .c -background #93aebb -highlightthickness 0 -borderwidth 0 -confine 0
pack .c -fill both -expand 1
bind .c <ButtonPress-1> {.c scan mark %x %y}
bind .c <B1-Motion> {.c scan dragto %x %y 1}
bind .c <MouseWheel> {.c view zoom [expr {2.0 ** (%D / 480.0)}] %x %y}

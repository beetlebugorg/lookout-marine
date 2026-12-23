# The window of the test: the chart fills it, and widgets of ztk lie over it.
wm title . "Lookout Marine"
wm geometry . 1000x700
ztk::style add {
    Chart { border-width: 0; }
    Button.round { border-radius: 22px; min-width: 44px; min-height: 44px; font-size: 20px; }
    Label.glass { background: rgba(255, 255, 255, 0.72); color: #123; border-radius: 12px; padding: 8px 14px; }
}
lookout::chart .c
pack .c -fill both -expand 1
button .c.in -text "+" -command {.c zoom 0.5}
button .c.out -text "−" -command {.c zoom -0.5}
button .c.night -text "N" -command {.c scheme}
foreach {b y} {.c.in 16 .c.out 68 .c.night 120} {
    ztk::class $b add round
    place $b -relx 1 -x -16 -y $y -anchor ne -width 44 -height 44
}
label .c.hud -text "Annapolis"
ztk::class .c.hud add glass
place .c.hud -x 16 -rely 1 -y -16 -anchor sw

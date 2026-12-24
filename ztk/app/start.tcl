# The first screen: what this build is, and the way to a chart.

namespace eval start {
    variable version ""
    if {[info commands ::lookout::build] ne "" && [::lookout::build] ne ""} { set version "Build of [::lookout::build]" }
}

proc start::show {} {
    variable version
    set w .start
    frame $w
    ztk::class $w add card
    label $w.title -text "Lookout Marine"
    label $w.early -text "Early build. Not for navigation."
    label $w.version -text $version
    button $w.noaa -text "Get free charts from NOAA" -command { start::close; noaa::open }
    button $w.open -text "Open a chart" -image icon-charts -compound left -command { start::close; page::open Charts; chart::choose }
    button $w.online -text "Choose an online chart" -command { start::close; online::open }
    button $w.look -text "Look around first" -command start::close
    foreach {part class} {title title early early version sub noaa main open press online press look press} { ztk::class $w.$part add $class }
    pack $w.title -padx 24 -pady {22 6}
    pack $w.early -padx 24
    if {$version ne ""} { pack $w.version -padx 24 -pady {4 0} }
    pack $w.noaa -fill x -padx 24 -pady {20 0}
    pack $w.open -fill x -padx 24 -pady {10 0}
    pack $w.online -fill x -padx 24 -pady {10 0}
    pack $w.look -fill x -padx 24 -pady {10 24}
    screen::layout
    if {[::lookout::library charts] ne ""} charts
}
proc start::close {} { destroy .start }

# The charts of this device are behind the first screen.
proc start::charts {} {
    if {![winfo exists .start]} return
    .start.look configure -text "Show my charts"
}

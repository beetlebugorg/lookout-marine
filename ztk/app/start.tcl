# The first screen: what this build is, and the way to a chart.

namespace eval start {
    variable version ""
    if {[info commands ::lookout::build] ne "" && [::lookout::build] ne ""} { set version "Build of [::lookout::build]" }
}

# The settings have the list of the charts at once, before the core reads them. So
# the buttons have their order from the start, and none moves under a finger.
proc start::show {} {
    variable version
    set w .start
    frame $w
    ztk::class $w add card
    label $w.title -text "Lookout Marine"
    label $w.early -text "Early build. Not for navigation."
    label $w.version -text $version
    set order {noaa open online look}
    foreach s [::lookout::library list] { if {[dict get $s on]} { set order {look noaa open online}; break } }
    foreach b $order { button $w.$b }
    $w.noaa configure -text "Get free charts from NOAA" -command { start::close; noaa::open }
    $w.open configure -text "Open a chart" -image icon-charts -compound left -command { start::close; page::open Charts; chart::choose }
    $w.online configure -text "Choose an online chart" -command { start::close; online::open }
    $w.look configure -text "Show my charts" -command start::close
    if {[lindex $order 0] ne "look" || ![ready::finding]} charts
    foreach {part class} {title title early early version sub} { ztk::class $w.$part add $class }
    pack $w.title -padx 24 -pady {22 6}
    pack $w.early -padx 24
    if {$version ne ""} { pack $w.version -padx 24 -pady {4 0} }
    foreach b $order {
        set first [expr {$b eq [lindex $order 0]}]
        ztk::class $w.$b add [expr {$first ? "main" : "press"}]
        pack $w.$b -fill x -padx 24 -pady [list [expr {$first ? 20 : 10}] [expr {$b eq [lindex $order end] ? 24 : 0}]]
    }
    screen::layout
}
proc start::close {} { destroy .start }

# The core has read the charts of this device. They are behind the first screen, or
# there are none, as when their folder is gone.
proc start::charts {} {
    if {![winfo exists .start]} return
    .start.look configure -text [expr {[::lookout::library charts] ne "" ? "Show my charts" : "Look around first"}]
}

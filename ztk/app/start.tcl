# The first page: what this build is, and the way to a chart. It is there until a
# person has made the choice one time (`lookout::setup done`).

namespace eval start {
    variable version ""
    if {[info commands ::lookout::build] ne ""} { set version [::lookout::build] }
}

# The settings have the list of the charts at once, before the core reads them. So
# the buttons have their order from the start, and none moves under a finger.
proc start::show {} {
    variable version
    set w .start
    if {[winfo exists $w]} return
    frame $w
    foreach class {card start} { ztk::class $w add $class }
    frame $w.words
    frame $w.ways
    ztk::class $w.words add clear
    ztk::class $w.ways add clear
    label $w.title -text "Lookout Marine"
    label $w.early -text "Not for navigation" -justify center
    label $w.warning -text "Lookout is a prototype, and no certified navigation system. Always have official charts aboard." -wraplength 262 -justify center
    label $w.version -text $version
    # With a damaged file the app is as new, and nobody should think that all is lost.
    set kept [file tail [::lookout::setup damaged]]
    # With its own name the file could not be moved, and the app writes nothing over it.
    set words [expr {$kept eq "settings.json" ? "Lookout could not read your settings, and it cannot save new ones. Give this file another name, and start again: [::lookout::setup damaged]" : "Lookout could not read your settings, so it starts with new ones. The old file is kept: $kept"}]
    if {$kept ne ""} { label $w.kept -text $words -wraplength 262 -justify center }
    set order {noaa open online look}
    foreach s [::lookout::library list] { if {[dict get $s on]} { set order {look noaa open online}; break } }
    foreach b $order { button $w.$b -justify center }
    $w.noaa configure -text "Get free charts from NOAA" -command { setup::from noaa }
    $w.open configure -text "Use charts on this device" -command { setup::from device }
    $w.online configure -text "Choose an online chart" -command { setup::from online }
    $w.look configure -text "Show my charts" -command start::over
    if {[lindex $order 0] ne "look" || ![ready::finding]} charts
    foreach {part class} {title title early early warning sub version sub} { ztk::class $w.$part add $class }
    pack $w.title $w.early -in $w.words
    if {$kept ne ""} { ztk::class $w.kept add early; pack $w.kept -in $w.words -pady {6 0} }
    pack $w.warning -in $w.words -pady {6 0}
    if {$version ne ""} { pack $w.version -in $w.words -pady {6 0} }
    foreach b $order {
        set first [expr {$b eq [lindex $order 0]}]
        ztk::class $w.$b add [expr {$first ? "main" : "press"}]
        pack $w.$b -in $w.ways -fill x -pady [list [expr {$first ? 0 : 10}] 0]
        raise $w.$b
    }
    foreach part [concat {title early} [expr {$kept ne "" ? "kept" : ""}] {warning version}] { raise $w.$part }
    screen::layout
}

# The words stand above the buttons. In a low window, such as a phone on its side,
# they stand beside them.
proc start::Place {x0 y0 x1 y1} {
    set w .start
    set room [expr {$y1 - $y0}]
    set side [expr {$room < 430 && $x1 - $x0 >= 544}]
    foreach part {warning kept} { if {[winfo exists $w.$part]} { $w.$part configure -wraplength [expr {$side ? 230 : min([letters::huge] ? 440 : 262, $x1 - $x0 - 52)}] } }
    if {$side} {
        grid $w.words -row 0 -column 0 -padx {24 12} -pady 20
        grid $w.ways -row 0 -column 1 -padx {12 24} -pady 20 -sticky ew
    } else {
        grid $w.words -row 0 -column 0 -padx 24 -pady {20 0}
        grid $w.ways -row 1 -column 0 -padx 24 -pady {18 22} -sticky ew
    }
    grid columnconfigure $w $side -weight 1
    set words [expr {$side ? 230 : $x1 - $x0 - 52}]
    letters::whole $w.title $words 20 bold \n
    letters::whole $w.early $words 17 bold \n
    # Larger text needs a wider card, and on a phone two lines.
    set most [expr {$x1 - $x0}]
    foreach b {noaa open online look} { $w.$b configure -wraplength [expr {$side ? 0 : $most - 84}] }
    update idletasks
    set high [winfo reqheight $w]
    place $w -x [expr {($x0 + $x1) / 2}] -y [expr {max($y0 + $high / 2, ($y0 + $y1) * .45)}] -anchor center -width [expr {$side ? min(max(590, [winfo reqwidth $w]), $most) : min([winfo reqwidth $w] > 316 ? [winfo reqwidth $w] + 24 : 310, $most)}]
}
proc start::close {} { destroy .start }

# A person who wants no charts now is not asked again.
proc start::over {} { setup::over; close }

# The core has read the charts of this device. They are behind the first page, or
# there are none, as when their folder is gone.
proc start::charts {} {
    if {![winfo exists .start]} return
    .start.look configure -text [expr {[::lookout::library charts] ne "" ? "Show my charts" : "Set up later"}]
}

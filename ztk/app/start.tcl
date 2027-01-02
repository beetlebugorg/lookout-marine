# The first page: what this build is, and the way to a chart. It is there until a
# person has made the choice one time (`lookout::setup done`).

namespace eval start {
    variable version ""
    if {[info commands ::lookout::build] ne ""} { set version [::lookout::build] }
    # The main part of the United States: WEST SOUTH EAST NORTH. The free charts are of
    # its waters. Alaska and Hawaii would make it too small to see.
    variable states {-127 23.5 -65.5 50}
    # The view before this page moved the map, and the one that it asked for
    variable mine {}
}

# The settings have the list of the charts at once, before the core reads them. So
# the buttons have their order from the start, and none moves under a finger.
# BACK is 1 when a person comes back here from a step. A place that they chose on the
# map stays then.
proc start::show {{back 0}} {
    variable version
    set w .start
    if {[winfo exists $w]} return
    variable mine
    if {!$back} { set mine {} }
    frame $w
    foreach class {card start} { ztk::class $w add $class }
    frame $w.words
    frame $w.ways
    ztk::class $w.words add clear
    ztk::class $w.ways add clear
    label $w.title -text "Lookout Marine"
    label $w.early -text "Not for navigation" -justify center
    label $w.warning -text "Lookout is a prototype, not a certified navigation system. Always carry official charts." -wraplength 262 -justify center
    label $w.version -text $version -wraplength 262 -justify center
    # With a damaged file the app is as new, and nobody should think that all is lost.
    set kept [file tail [::lookout::setup damaged]]
    # With its own name the file could not be moved, and the app writes nothing over it.
    set words [expr {$kept eq "settings.json" ? "Lookout can't read or save your settings. Rename this file and start again: [::lookout::setup damaged]" : "Your settings could not be read, so Lookout starts with new ones. Old file: $kept"}]
    if {$kept ne ""} { label $w.kept -text $words -wraplength 262 -justify center }
    set order {noaa online open look}
    foreach s [::lookout::library list] { if {[dict get $s on]} { set order {look noaa online open}; break } }
    foreach b $order { button $w.$b -justify center }
    $w.noaa configure -text "Get free charts from NOAA" -command { setup::from noaa }
    $w.open configure -text "Open charts on this device" -command { setup::from device }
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
        pack $w.$b -in $w.ways -fill x -pady [list [expr {$first ? 0 : 8}] 0]
        raise $w.$b
    }
    foreach part [concat {title early} [expr {$kept ne "" ? "kept" : ""}] {warning version}] { raise $w.$part }
    screen::layout
}

# The words stand above the buttons. In a low window, such as a phone on its side,
# they stand beside them. The card leaves room for the map: at its right in a wide
# window, and above it on a phone.
proc start::Place {x0 y0 x1 y1} {
    set w .start
    set room [expr {$y1 - $y0}]
    set side [expr {$room < 430 && $x1 - $x0 >= 544}]
    foreach part {warning kept} { if {[winfo exists $w.$part]} { $w.$part configure -wraplength [expr {$side ? 230 : min([letters::huge] ? 440 : 262, $x1 - $x0 - 52)}] } }
    if {$side} {
        grid $w.words -row 0 -column 0 -padx [list $::screen::inside 12] -pady $::screen::inside
        grid $w.ways -row 0 -column 1 -padx [list 12 $::screen::inside] -pady $::screen::inside -sticky ew
    } else {
        grid $w.words -row 0 -column 0 -padx $::screen::inside -pady {19 0}
        grid $w.ways -row 1 -column 0 -padx $::screen::inside -pady {16 19} -sticky ew
    }
    grid columnconfigure $w $side -weight 1
    set words [expr {$side ? 230 : $x1 - $x0 - 52}]
    letters::whole $w.title $words 20 bold \n
    letters::whole $w.early $words 17 bold \n
    # Larger text needs a wider card, and on a phone two lines.
    set most [expr {$x1 - $x0}]
    foreach b {noaa online open look} { $w.$b configure -wraplength [expr {$side ? 0 : $most - 84}] }
    update idletasks
    set high [winfo reqheight $w]
    set width [expr {$side ? min(max(590, [winfo reqwidth $w]), $most) : min([winfo reqwidth $w] > 316 ? [winfo reqwidth $w] + 24 : 310, $most)}]
    set middle [expr {max($y0 + $high / 2, ($y0 + $y1) * .45)}]
    # The bar stays free, and the map ends above it.
    set foot [expr {$y1 - [screen::High] - $::screen::gap}]
    if {!$side && $most - $width >= 400} {
        # The next pages open at the left, 480 points wide. The card stands there too,
        # so the map stays in sight and does not move at any step.
        set strip [expr {$most >= 880 ? 480 : $width}]
        set top [expr {$y0 + $::hud::size + $::screen::gap}]
        place $w -x [expr {$x0 + $strip / 2}] -y [expr {max($top + $high / 2, ($y0 + $foot) / 2)}] -anchor center -width $width
        Frame [expr {$x0 + $strip}] $y0 $x1 $foot
    } elseif {!$side && $foot - $y0 - $high >= 160} {
        place $w -x [expr {($x0 + $x1) / 2}] -y $foot -anchor s -width $width
        Frame $x0 $y0 $x1 [expr {$foot - $high}]
    } else {
        place $w -x [expr {($x0 + $x1) / 2}] -y $middle -anchor center -width $width
        Frame $x0 $y0 $x1 $foot
    }
}

# Shows the states in this free part of the window. A device with charts, or with a
# place from the last time, keeps its view, and so does a person who moved the map.
proc start::Frame {x0 y0 x1 y1} {
    variable states
    variable mine
    # The map gives its own first view when it opens, so this one comes after it.
    if {[::lookout::chart state] ne "open" || [::lookout::chart remembered] || [::lookout::library list] ne "" || $::chart::loose ne ""} return
    set now [::lookout::chart view]
    if {$mine ne "" && ![Near $now [lindex $mine 0]] && ![Near $now [lindex $mine 1]]} return
    lassign $states west south east north
    set wide [expr {($east - $west) / 360.0}]
    set top [noaa::Up $north]
    set high [expr {[noaa::Up $south] - $top}]
    # The points of the whole world, which has 256 at zoom 0
    set world [expr {.94 * min(($x1 - $x0) / $wide, ($y1 - $y0) / $high)}]
    set lon [expr {($west + $east) / 2.0 + ([winfo width .chart] - $x0 - $x1) / 2.0 / $world * 360}]
    set y [expr {$top + $high / 2 + ([winfo height .chart] - $y0 - $y1) / 2.0 / $world}]
    set pi 3.14159265358979
    set to [list $lon [expr {atan(sinh($pi * (1 - 2 * $y))) * 180 / $pi}] [expr {log($world / 256) / log(2)}] 0]
    if {$mine ne "" && [Near $to [lindex $mine 1]]} return
    set mine [list $now $to]
    lassign $to lon lat zoom
    ::lookout::chart go $lon $lat -zoom $zoom -rotation 0 -ease 0
}
# The same view: the place, the zoom, and what is up
proc start::Near {a b} {
    if {abs(fmod([lindex $a 3] - [lindex $b 3] + 540, 360) - 180) > .01} { return 0 }
    foreach x [lrange $a 0 2] y [lrange $b 0 2] { if {abs($x - $y) > .01} { return 0 } }
    return 1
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

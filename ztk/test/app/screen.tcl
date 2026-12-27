# The chart screen on the stand-in of the core, for the tests and for pictures.
#
#   screen_on DEVICE ?VARIABLE VALUE ...?
#
# The variables of ::core say what the core knows. `core::tell EVENT` says that
# it changed.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
source [file join $root test/drive.tcl]
source [file join $root test/core.tcl]
source [file join $root test/app/plugins.tcl]
foreach file {app letters motion net icons chart/gestures chart/ripple chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/picture hud/buttons hud/fix qr hud/here hud/change hud/tuck hud/work hud/what hud/strip pick/report pick/aim pick/hold pick/hover alarm/sound alarm/banner library/ready page settings/chart setup/depths setup/flow setup/ready library/charts noaa/coast noaa/waters noaa/look online/links plugins boat/nearby boat/tables settings/advanced licenses about window single commands menu screen start nodraw splash glass rest} {
    source [file join $root app/$file.tcl]
}
set f [open [file join $root app/theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

source [file join $root test/app/standin.tcl]

proc screen_on {device args} {
    drive::reset
    array unset ::app::listeners
    set ::app::listeners {}
    core::screen
    foreach {name value} $args { set ::core::$name $value }
    after cancel $::plugin::next
    after cancel plugin::Hear
    after cancel $::table::next
    after cancel $::pick::next
    after cancel $::tip::next
    foreach {name value} {all {} rows {} known 0 at {} next ""} { set ::table::$name $value }
    foreach {name value} {all {} known 0 next ""} { set ::plugin::$name $value }
    set ::noaa::aim ""
    set ::noaa::seen {0 0}
    proc ::screen::insets {} { tk insets . }
    # The most tests are about the controls, so they show and stay. `at_rest`
    # gives the window that a person sees.
    screen::open
    drive::device $device
}

# 1 for a part that stands in the bar of a wide window
proc inbar {w} { expr {$w in {.scale .follow} && [winfo manager $w] in {grid pack}} }
# The words at the right of the line in the bar, or "" with none
proc strip {} { expr {[winfo ismapped .bar.strip.words] ? [.bar.strip.words cget -text] : ""} }
# What is too small for a finger. The two controls in the thin line of the bar have all of
# its height, which is 31 points: Jeremy wants that line small, and what they do is also
# in the menu and on the pages.
proc small {} {
    set thin [concat [expr {[inbar .scale] ? [drive::Name .scale] : ""}]]
    lmap is [drive::small] { if {[lindex $is 2] >= 31 && [lindex $is 0] in [list $thin [strip]]} continue; set is }
}

proc at_rest {} { drive::Settle }

set ::buoy {
    title "Lighted Buoy 5" subtitle "Annapolis Harbor Channel, port side" chip "" class BOYLAT cell US5MD1MC empty ""
    notes {"Replaced by a nun buoy in ice."}
    rows {
        {label Light value "Green, flashes each 4 s" depth 0 file ""} {label "On the chart" value "Fl G 4s" depth 0 file ""}
        {label Shape value "Pillar" depth 0 file ""} {label Color value Green depth 0 file ""} {label Status value "Seasonal" depth 0 file ""}
    }
    source {} footnote "" raw {}
}
set ::area { title "Depth area" subtitle "3.6 to 5.4 m" chip "" class DEPARE cell US5MD1MC empty attributes notes {} rows {} source {} footnote "" raw {} }

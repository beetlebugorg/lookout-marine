# Lookout Marine: the start of the app.
#
#   lookout ?CHART ...?

set home [file dirname [file normalize [info script]]]
foreach file {app net icons chart/gestures chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/buttons pick/report alarm/sound alarm/banner library/ready page settings/chart library/charts noaa/coast noaa/waters plugins boat/nearby boat/tables settings/advanced licenses about window commands menu screen start} {
    source [file join $home $file.tcl]
}
set f [open [file join $home theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

window::size
screen::open
if {[info exists argv] && $argv ne ""} { chart::open [lmap f $argv { file normalize $f }] } else {
    ready::open
    start::show
}

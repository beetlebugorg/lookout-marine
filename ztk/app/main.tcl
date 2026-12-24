# Lookout Marine: the start of the app.
#
#   lookout ?CHART|PLUGIN ...?

set home [file dirname [file normalize [info script]]]
foreach file {app net icons chart/gestures chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/buttons hud/fix pick/report alarm/sound alarm/banner library/ready page settings/chart library/charts noaa/coast noaa/waters online/links plugins boat/nearby boat/tables settings/advanced licenses about window commands menu screen start} {
    source [file join $home $file.tcl]
}
set f [open [file join $home theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

window::size
screen::open
set plugins {}
set charts {}
if {[info exists argv]} { foreach f $argv { lappend [expr {[plugin::Is $f] ? "plugins" : "charts"}] [file normalize $f] } }
if {$charts ne ""} { chart::open $charts } else {
    ready::open
    start::show
}
if {$plugins ne ""} { chart::Dropped $plugins }

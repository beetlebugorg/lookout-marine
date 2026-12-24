# Lookout Marine: the start of the app.
#
#   lookout ?CHART ...?

set home [file dirname [file normalize [info script]]]
foreach file {app icons chart/gestures chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/buttons pick/report alarm/sound alarm/banner library/ready boat/source page settings/chart library/charts settings/advanced about screen start} {
    source [file join $home $file.tcl]
}
set f [open [file join $home theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

wm geometry . 1280x800
wm minsize . 360 480
screen::open
if {[info exists argv] && $argv ne ""} { chart::open $argv } else {
    ready::open
    start::show
}

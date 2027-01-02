# Lookout Marine: the start of the app.
#
#   lookout ?CHART|PLUGIN ...?

set home [file dirname [file normalize [info script]]]
foreach file {app letters motion net icons chart/gestures chart/ripple chart/menu chart/files chart/goto chart/font hud/cross hud/pointer hud/numbers hud/others hud/scale hud/picture hud/buttons hud/sides hud/fix hud/scales hud/ships qr hud/here hud/change hud/choose hud/facts hud/work hud/what hud/top hud/strip pick/report pick/aim pick/hold pick/hover alarm/sound alarm/banner library/ready page settings/chart setup/depths setup/flow setup/ready setup/connect library/charts noaa/coast noaa/agreement noaa/waters noaa/look online/links online/kept plugins settings/bar boat/nearby boat/tables settings/advanced guest guest/core guest/layer guest/settings guest/record guest/package licenses about window commands menu screen start nodraw splash glass rest} {
    source [file join $home $file.tcl]
}
set f [open [file join $home theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f
letters::look

window::size
window::again
splash::show
app::Mouse
screen::open
depths::Check
glass::drift
rest::watch 180000
plugin::Hear
if {[info exists folder] && $folder ne ""} { record::start $folder }
guest::Begin
if {[info exists folder] && $folder ne ""} { package::start $folder }
bind . <Destroy> {+if {"%W" eq "."} { catch { record::sums } }}
set files [expr {[info exists argv] ? [lmap f $argv { file normalize $f }] : ""}]
# A plugin, and a chart that asks for its folder first, leave the charts of the person.
if {[lmap f $files { if {[plugin::Is $f] || [chart::Alone $f]} continue; set f }] eq ""} {
    ready::open
    if {![::lookout::setup done]} { start::show }
}
chart::Given $files
splash::wait

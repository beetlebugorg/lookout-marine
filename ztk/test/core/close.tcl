# A choice just before the app closes, with the real core:
#     test/core/close.sh zig-out/bin/lookout CHART
# The first start sets the safety depth while the core still opens the chart, and
# closes at once. The second one must know it. Then it opens the chart again,
# changes a plugin while the core is busy with that, and closes. The third one
# must know that too.
#: test settings.live-3 {A safety depth that a person sets just before the app closes is there at the next start}
lassign $argv start chart
set argv [list $chart]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
if {$start eq "first"} {
    lookout::mariner set safety-contour 7 safety-depth 8
    exit 0
}
proc real {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::tick 1}; vwait ::tick } }
proc got {status value} { set ::answer $value }
proc ask {args} { unset -nocomplain ::answer; {*}$args -command got; while {![info exists ::answer]} { real 10 }; return $::answer }
while {[lookout::chart state] ne "open"} { real 10 }
set ship org.beetlebug.ownship
# The core keeps this in a file beside the plugin, so it is no part of the new home.
proc right {} {
    foreach p [ask lookout::plugin list] {
        if {[dict get $p id] eq $::ship} { foreach r [dict get $p rights] { if {[dict get $r id] eq "overlay.draw"} { return [dict get $r on] } } }
    }
}
# A build with -Dplugins=false has none, so there is nothing to change or to look at.
set none [expr {[ask lookout::plugin list] eq ""}]
if {$start eq "last"} {
    if {$none} { puts "SKIP the plugin: this build has none"; exit 0 }
    set right [right]
    set line [dict get [ask lookout::plugin config $ship] vector_min]
    ask lookout::plugin grant $ship overlay.draw 1
    if {$right ne "0" || $line != 2} { puts "FAIL the plugin has the right \"$right\", and its line has $line minutes"; exit 1 }
    puts "ok the plugin has no right to draw, and its line has 2 minutes"
    exit 0
}
set now [list [lookout::mariner get safety-contour] [lookout::mariner get safety-depth]]
if {$now ne "7.0 8.0"} { puts "FAIL the next start has $now"; exit 1 }
puts "ok the next start has the safety depth"
if {$none} { exit 0 }
#: test plugin.grants-2 {A right that a person takes away from a plugin just before the app closes is gone at the next start}
ask lookout::plugin grant $ship overlay.draw 1
if {[right] ne "1"} { puts "FAIL the plugin has no right at first"; exit 1 }
lookout::chart open [list $chart]
# The core has begun with the chart, and the next two have to wait for it.
real 50
lookout::plugin config $ship {vector_min 2} -command got
lookout::plugin grant $ship overlay.draw 0 -command got
exit 0

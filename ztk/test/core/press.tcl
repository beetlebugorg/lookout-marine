# What a press on a sharp screen asks for, in the whole app:
#     test/core/sharp.py zig-out/bin/lookout test/core/press.tcl CHART.pmtiles

lassign $argv file
set argv [list $file]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]

set failed 0
proc check {what condition} {
    set end [expr {[clock milliseconds] + 10000}]
    while {![set ok [uplevel #0 [list expr $condition]]] && [clock milliseconds] < $end} {
        after 20 { set ::tick 1 }
        vwait ::tick
    }
    if {$ok} { puts "ok      $what" } else { puts "FAILED  $what"; set ::failed 1 }
}
proc near {a b by} { expr {$a ne "" && abs($a - $b) <= $by} }
# The point of a pin, or nothing while the chart has none of this name
proc pin {name} { set at [lookout::chart pins]; expr {[dict exists $at $name] ? [dict get $at $name] : ""} }
# The place of a point, from the view and with no help of the core.
proc by_hand {x y} {
    lassign [lookout::chart view] lon lat zoom
    set pi [expr {acos(-1)}]
    set world [expr {256 * 2 ** $zoom}]
    set down [expr {log(tan($pi / 4 + $lat * $pi / 360)) - ($y - [winfo height .chart] / 2.) * 2 * $pi / $world}]
    list [expr {$lon + ($x - [winfo width .chart] / 2.) * 360. / $world}] [expr {atan(sinh($down)) * 180 / $pi}]
}

wm geometry . 1024x768
check "the chart opens" {[lookout::chart state] eq "open" && ![lookout::chart building] && [winfo width .chart] == 1024}
# The size of a picture says the density: its width is at byte 16 of the file.
check "a point has two pixels" {[binary scan [binary decode base64 [ztk::snapshot .]] @16I pixels] && $pixels == 2048}
foreach {x y} {100 90 900 700 512 40 30 384} {
    set by [by_hand $x $y]
    set got {}
    lookout::chart place $x $y -command {lappend got}
    lookout::chart pin me {*}$by
    check "the place of $x $y" {[near [lindex $got 1 0] [lindex $by 0] 1e-5] && [near [lindex $got 1 1] [lindex $by 1] 1e-5]}
    check "a pin at $x $y" {[near [lindex [pin me] 0] $x .5] && [near [lindex [pin me] 1] $y .5]}
}
#: test pick.open-20 {the report is about the place under the press on a sharp screen}
set by [by_hand 700 250]
set asked {}
trace add execution pick::Place enter {apply {{call op} { set ::asked [lindex $call 3] }}}
pick::ask 700 250
check "the report is about the place under the press" {[near [lindex $asked 0] [lindex $by 0] 1e-5] && [near [lindex $asked 1] [lindex $by 1] 1e-5]}
exit $failed

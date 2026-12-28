# The hand on the chart and the cross with the real core and no display: a place
# stays under the finger, and the cross says the place that it is on.
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/gestures.tcl

foreach f {app.tcl icons.tcl chart/gestures.tcl hud/what.tcl hud/cross.tcl} { source [file join [file dirname [info script]] ../../app $f] }

set failed 0
proc spin {} { after 5 {incr ::tick}; vwait ::tick }
proc until {name script} {
    set end [expr {[clock seconds] + 20}]
    while {![uplevel #0 [list expr $script]]} {
        if {[clock seconds] > $end} { puts "FAILED $name: view [lookout::chart view]"; incr ::failed; return }
        spin
    }
    puts "ok $name"
}
proc whereis {x y} {
    set ::got {}
    lookout::chart place $x $y -command {lappend ::got}
    while {$::got eq ""} spin
    lindex $::got 1
}
# ztk gives whole points, so the middle of two fingers can be half a point off.
# The points between two places, at the scale of now: a point is some degrees.
proc points {a b} {
    lassign [whereis 300 300] x0 y0
    lassign [whereis 301 300] x1 y1
    lassign $a ax ay
    lassign $b bx by
    set k [expr {cos($ay * acos(-1) / 180)}]
    expr {hypot(($bx - $ax) * $k, $by - $ay) / hypot(($x1 - $x0) * $k, $y1 - $y0)}
}
proc stays {name want x y {within 0}} {
    set off [points $want [whereis $x $y]]
    if {$off < $within + 1} { puts "ok $name ([format %.2f $off] points)" } else { puts "FAILED $name: $off points away"; incr ::failed }
}
proc touch {args} { foreach {what id x y} $args { ztk::inject . touch $what $id $x $y }; update }
proc view {i} { lindex [lookout::chart view] $i }

# The chart has this size until the widget lookout::view gives its own.
wm geometry . 1024x768
frame .chart
pack .chart -fill both -expand 1
update
# The boat is given: this core has no source for it.
namespace eval lookout {}
set boat {state none}
proc lookout::boat {verb} { return $::boat }
chart::gestures .chart
hud::cross .chart -bottom 200

lookout::chart open {}
until "open" {[lookout::chart state] eq "open" && [lookout::chart scale] > 0}
lookout::chart go -76.48 38.97 -zoom 13 -rotation 0
until "go" {abs([view 2] - 13) < 0.001}

set p [whereis 400 300]
touch down 0 400 300 move 0 430 310 move 0 500 420
# The chart does not make up for the 10 points that a finger waits.
stays "drag" $p 500 420 10
after 200
touch up 0 500 420

# With the crosshairs on the chart, two fingers keep the place under them.
set p [whereis 512 284]
set z [view 2]
touch down 0 200 250 down 1 400 250
foreach d {120 140 160 180 200} { touch move 0 [expr {300 - $d + 40}] 280 move 1 [expr {300 + $d + 40}] 280 }
stays "pinch" $p 512 284
until "twice the distance is one level" {abs([view 2] - $z - 1) < 0.01}
touch up 0 140 280 up 1 540 280

touch down 0 600 500 down 1 800 500
for {set d 2} {$d <= 60} {incr d 2} {
    set a [expr {$d * acos(-1) / 180}]
    touch move 0 [expr {700 - 100 * cos($a)}] [expr {500 - 100 * sin($a)}] move 1 [expr {700 + 100 * cos($a)}] [expr {500 + 100 * sin($a)}]
}
stays "turn" $p 512 284
until "turned by 60 less 18 degrees" {abs(abs(fmod([view 3] + 540, 360) - 180) - 42) < 1}
touch up 0 650 413 up 1 750 587

set boat [list state live lon [view 0] lat [view 1]]
until "the cross has a text" {$hud::where ne ""}
set at [whereis 512 284]
until "the cross says its place" {[lindex $hud::where 0] eq [lookout::format position {*}$at]}
event generate . <<LookoutBoat>>
# The boat is in the middle of the chart, and the cross 100 points above it.
set want [hud::Miles [lindex [hud::Range [dict get $boat lon] [dict get $boat lat] {*}$at] 0]]
until "the cross says the distance from the boat" {[string match "$want, *" [lindex $hud::where 1]]}
puts $hud::where

set z [view 2]
touch down 0 300 300 up 0 300 300 down 0 300 300 up 0 300 300
until "a double tap is one level nearer" {abs([view 2] - $z - 1) < 0.02}
puts [expr {$failed ? "$failed FAILED" : "all passed"}]
exit [expr {$failed > 0}]

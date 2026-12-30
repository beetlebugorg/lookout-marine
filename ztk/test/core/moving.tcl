# Each way to move the chart, with the real core and no display.
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/moving.tcl

foreach f {app.tcl chart/gestures.tcl} { source [file join [file dirname [info script]] ../../app $f] }

# With no display the clock of ztk goes ahead to the next timer, so the times of the fingers are
# not those of this script. A real window has one clock.
proc chart::When {} { Now }

set failed 0
# With no display the timers run at once, so this waits by the clock.
proc spin {{ms 5}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick }
}
proc check {name ok {why ""}} {
    if {$ok} { puts "ok $name" } else { puts "FAILED $name: $why, view [lookout::chart view], scale [lookout::chart scale]"; incr ::failed }
}
proc until {name script} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![set ok [uplevel #0 [list expr $script]]] && [clock milliseconds] < $end} spin
    check $name $ok "did not come"
}
# Waits until the chart stands still for 300 ms, and before that until it has left the view
# where it stood the last time: a busy machine can take longer than 300 ms to begin. A move
# to the same view ends that after 3 s.
set stood ""
proc rest {} {
    set now [clock milliseconds]
    while {[lookout::chart view] eq $::stood && [clock milliseconds] < $now + 3000} spin
    while {[set ::stood [lookout::chart view]] ne [spin 300; lookout::chart view] && [clock milliseconds] < $now + 20000} {}
}
proc whereis {x y} {
    set ::got {}
    lookout::chart place $x $y -command {lappend ::got}
    while {$::got eq ""} spin
    lindex $::got 1
}
# The points between two places at the scale of now
proc points {a b} {
    lassign [whereis 300 300] x0 y0
    lassign [whereis 301 300] x1 y1
    lassign $a ax ay
    lassign $b bx by
    set k [expr {cos($ay * acos(-1) / 180)}]
    expr {hypot(($bx - $ax) * $k, $by - $ay) / hypot(($x1 - $x0) * $k, $y1 - $y0)}
}
proc stays {name want x y} { set off [points $want [whereis $x $y]]; check $name [expr {$off < 1}] "[format %.2f $off] points away" }
proc touch {args} { foreach {what id x y} $args { ztk::inject . touch $what $id $x $y }; update }
proc view {i} { lindex [lookout::chart view] $i }
proc turn {} { set d [expr {fmod([view 3], 360)}]; expr {min(abs($d), 360 - abs($d))} }
proc start {{turn 0}} { lookout::chart go -76.48 38.97 -zoom 13 -rotation $turn; rest }

wm geometry . 1024x768
frame .chart
pack .chart -fill both -expand 1
update
chart::gestures .chart
lookout::chart open {}
until "open" {[lookout::chart state] eq "open" && [lookout::chart scale] > 0}
start

set p [whereis 200 600]
event generate .chart <MouseWheel> -x 200 -y 600 -delta 480
until "the wheel zooms" {abs([view 2] - 14) < 0.02}
rest
stays "the wheel zooms at the pointer" $p 200 600

start
touch down 0 400 300 down 1 500 300 up 0 400 300 up 1 500 300
rest
check "a tap with two fingers doubles the scale" [expr {abs([view 2] - 12) < 0.02}]

start
# The finger moves before the first wait: a long press comes at once here.
touch down 0 200 400
foreach x {230 270 320 380} { touch move 0 $x 400; spin 12 }
touch up 0 380 400
set lift [view 0]
until "the chart glides after the lift" {[view 0] < $lift}
rest
set still [lookout::chart view]
check "the glide ends" [expr {$still eq [lookout::chart view]}]

touch down 0 200 400
foreach x {260 330 420 520} { touch move 0 $x 400; spin 12 }
touch up 0 520 400
spin 60
set before [view 0]
# A slow machine takes longer than this for one picture.
until "it glides again" {[view 0] < $before}
touch down 0 600 500
# The picture in work ends first, and a busy machine needs a while for it.
spin 250
set held [lookout::chart view]
spin 200
check "a finger stops the glide at once" [expr {$held eq [lookout::chart view]}] "was at $held"
touch up 0 600 500

start
set middle [lookout::chart view]
lookout::chart rotate 700 384 512 584
rest
check "a drag with Shift turns the chart" [expr {[turn] > 45}]
check "about its middle" [expr {abs([view 0] - [lindex $middle 0]) < 1e-7 && abs([view 1] - [lindex $middle 1]) < 1e-7}]

lookout::chart northup
rest
check "north up" [expr {[turn] < 0.05}]
# The fault of issue #97: the first zoom after north up was at the centre.
set p [whereis 250 250]
event generate .chart <MouseWheel> -x 250 -y 250 -delta 480
rest
stays "a zoom after north up is at the pointer" $p 250 250

start 30
foreach text {{38 58.6 N 76 28.6 W} {38°58.6'N 076°28.6'W} {38.976667, -76.476667} {38 58 36 N, 76 28 36 W}} {
    lookout::chart go -76.3 39.1
    rest
    lookout::chart go {*}[lookout::parse position $text]
    rest
    check "go to $text" [expr {abs([view 0] + 76.476667) < 1e-5 && abs([view 1] - 38.976667) < 1e-5}]
}
check "the zoom and the turn stay" [expr {abs([view 2] - 13) < 0.001 && abs([turn] - 30) < 0.01}]
check "a wrong text is no place" [expr {[lookout::parse position abc] eq "" && [lookout::parse position {91 0 N 76 0 W}] eq ""}]

start
foreach {text n} {1:25k 25000 25,000 25000 700000 700000 1:2000 2000} {
    lookout::chart zoom [expr {log([lookout::chart scale] / double([lookout::parse scale $text])) / log(2)}]
    rest
    check "the scale $text" [expr {abs([lookout::chart scale] / $n - 1) < 0.01}]
}
check "a wrong text is no scale" [expr {[lookout::parse scale abc] eq ""}]

# A move that glides goes there in steps, and ends in the same place.
start
lookout::chart glide 0.4
set from [view 0]
lookout::chart go -76.47 38.97
set end [expr {[clock milliseconds] + 20000}]
while {[view 0] == $from && [clock milliseconds] < $end} spin
check "a move glides" [expr {[view 0] > $from && [view 0] < -76.47}]
rest
check "and ends in its place" [expr {abs([view 0] + 76.47) < 1e-9 && abs([view 1] - 38.97) < 1e-9 && abs([view 2] - 13) < 1e-9}]
set p [whereis 250 250]
lookout::chart zoom 1 -at {250 250}
rest
check "a step of the zoom is a whole one" [expr {abs([view 2] - 14) < 0.001}]
stays "about its place" $p 250 250
set view [lookout::chart view]
lookout::chart go -76.2 38.9 -ease 0
# There is no view between the old one and the new one.
until "with -ease 0 it jumps" {[lookout::chart view] ne $view}
check "to its place at once" [expr {[view 0] == -76.2}]
lookout::chart go -76.48 38.97 -ease 0
rest
lookout::chart go -76.47 38.97
spin 100
# In the app it is app/motion.tcl that says that a new place is a glide.
set chart::glides 1
touch down 0 600 500
spin 250
set held [lookout::chart view]
spin 300
check "a finger stops it where it is" [expr {$held eq [lookout::chart view] && [view 0] < -76.47}] "was at $held"
touch up 0 600 500
lookout::chart glide 0

puts [expr {$failed ? "$failed FAILED" : "all passed"}]
exit [expr {$failed > 0}]

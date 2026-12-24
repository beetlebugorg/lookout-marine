# Checks of drawn.tcl with no window, at the size of the board: 800 by 444, one
# point for one pixel.
#
#   ztk --headless --allow file,channels,clock,event drawn-check.tcl FOLDER
#
# FOLDER has chart.t57, a region of `tile57 drawing --area` around Annapolis with
# the zooms 11 to 16, and drawing.tcl and region.tcl of tile57. The status is 0
# when each check passes.

set here [file dirname [file normalize [info script]]]
set folder [lindex $argv 0]
foreach f {drawing region} { source $folder/$f.tcl }
source $here/drawn.tcl

set failed 0
proc check {what got want} {
    if {$got ne $want} { puts "FAILED: $what: got \"$got\", and not \"$want\""; incr ::failed } else { puts "ok: $what" }
}
# Lets the app work for MS milliseconds, and gives the fewest pictures of ground
# that any frame of that time had.
proc run {ms} {
    set end [expr {[clock milliseconds] + $ms}]
    set least 1000000
    while {[clock milliseconds] < $end} {
        update
        set least [expr {min($least, [llength [.chart find withtag ground]])}]
        after 4
    }
    return $least
}
proc near {a b {by 0.5}} { expr {abs($a - $b) <= $by} }
proc zoom {} { lindex [drawn::chart view] 2 }

wm geometry . 800x444
drawn::open $folder/chart.t57 -76.4767 38.9763 13.4
pack [drawn::view .chart] -fill both -expand 1
update
run 1500

check "the window has the size of the board" [list [winfo width .chart] [winfo height .chart]] {800 444}
lassign [drawn::chart view] lon lat z turn
check "the chart opens at its place" [list [format %.4f $lon] [format %.4f $lat] $z $turn] {-76.4767 38.9763 13.4 0}
check "the middle is on a chart" [drawn::covered] 1
check "the ground is shapes, not prepared pictures" [lsort -unique [lmap id [.chart find withtag ground] { .chart type $id }]] picture
check "the scale is the one of the zoom" [expr {round([drawn::chart scale])}] 40209

# A window of a new size.
wm geometry . 600x300
run 300
check "the place stays in the middle of a window of a new size" [list [format %.1f [.chart canvasx 300]] [format %.1f [.chart canvasy 150]]] {0.0 0.0}
wm geometry . 800x444
run 300

# The two buttons.
drawn::chart zoom 1
set least [run 600]
check "one step in from 13.4 ends at 14" [zoom] 14.0
check "the chart is never empty during the step" [expr {$least > 0}] 1
drawn::chart zoom 1
run 600
check "one more step in ends at 15" [zoom] 15.0
run 1500
check "after the step the signs and the texts show" [list [.chart layer cget marks -visible] [.chart layer cget patterns -visible] [expr {[llength [.chart find withtag signs]] > 100}]] {1 1 1}
# A sign is where its place is at the new zoom: a pin at the place of a sign is on it.
set id [lindex [.chart find withtag signs] 0]
lassign [.chart coords $id] sx sy
set px [expr {$sx - [.chart canvasx 0]}]
set py [expr {$sy - [.chart canvasy 0]}]
set place [drawn::at $px $py]
drawn::chart zoom 0.3
run 300
drawn::chart zoom -0.2
run 300
lassign [.chart coords $id] sx sy
lassign [drawn::Point {*}$place] qx qy
check "a sign stays on its place over two eased steps" [expr {[near [expr {$sx - [.chart canvasx 0]}] $qx 0.01] && [near [expr {$sy - [.chart canvasy 0]}] $qy 0.01]}] 1
drawn::chart zoom 1
after 60
update
check "during a step the signs and the texts are out of sight" [.chart layer cget marks -visible] 0
run 600
drawn::chart zoom -1
run 1500
drawn::chart zoom -1
drawn::chart zoom -1
run 600
check "two quick steps out end two zooms out" [zoom] 13.0
drawn::chart zoom 0.4 -ease 0
drawn::chart zoom -1
run 600
check "one step out from 13.4 ends at 13" [zoom] 13.0

# The place under the finger stays.
set before [drawn::at 100 100]
drawn::chart zoom 0.7 -at {100 100} -ease 0
lassign [drawn::at 100 100] lon lat
check "the place under the point of a zoom stays" [expr {[near [lindex $before 0] $lon 1e-9] && [near [lindex $before 1] $lat 1e-9]}] 1
check "a free zoom stays where it is" [zoom] 13.7

# A pin follows the chart.
drawn::chart pin mark -76.48 38.97
lassign [lindex [drawn::chart pins] 1] px py
drawn::chart pan 50 -20
lassign [lindex [drawn::chart pins] 1] qx qy
check "a pin moves with the chart" [expr {[near [expr {$qx - $px}] 50 0.001] && [near [expr {$qy - $py}] -20 0.001]}] 1
drawn::chart go -76.48 38.97 -zoom 15
run 800
lassign [lindex [drawn::chart pins] 1] px py
check "go brings the place to the middle" [expr {[near $px 400 0.001] && [near $py 222 0.001]}] 1
check "go takes the zoom" [zoom] 15.0
drawn::chart unpin mark
check "a pin goes" [drawn::chart pins] {}

# The ends of the zoom.
drawn::chart zoom 9 -ease 0
check "the zoom ends one step above the largest level" [zoom] 17.0
check "there the chart is larger than its survey" [drawn::chart overscale] 2.0
drawn::chart zoom -9 -ease 0
check "the zoom ends half a step below the smallest level" [zoom] 10.5
drawn::chart go -76.4767 38.9763 -zoom 14
run 1500

# Day, dusk, and night.
set day [.chart cget -background]
foreach name {dusk night} {
    drawn::scheme $name
    run 1500
    check "$name has a ground of its own" [expr {[.chart cget -background] ne $day}] 1
    check "$name shows the chart again" [expr {[llength [.chart find withtag ground]] > 0}] 1
}
drawn::scheme day
run 1500
check "day comes back" [.chart cget -background] $day

# A glide.
lassign [drawn::chart view] lon
drawn::chart fling 400 0
run 1500
check "a glide to the right moves the chart to the west" [expr {[lindex [drawn::chart view] 0] < $lon}] 1
set rest [drawn::chart view]
run 200
check "the glide ends" [drawn::chart view] $rest

# The screens hear of a move.
set ::heard 0
bind . <<LookoutView>> {+incr ::heard}
drawn::chart pan 1 0
run 200
check "the screens hear of a move" $::heard 1

puts [expr {$failed ? "$failed checks failed" : "each check passed"}]
exit [expr {$failed > 0}]

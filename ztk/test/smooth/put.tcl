# A part that the layout places glides to a new place instead of jumping there in
# one picture. motion::put is the motion for such a part; its rule is in RULES.md.
#
#     zig-out/bin/lookout test/smooth/put.tcl     (from ztk/)
#
# A part gets a new form, and with it a new place: its way there has many steps.
set here [file dirname [file normalize [info script]]]
source [file join $here ../../app/main.tcl]
set ::root [file dirname [file dirname [file dirname $here]]]
wm minsize . 1 1

# A part of our own, at a known place, that the layout would place.
catch { destroy .probe }
frame .probe -width 30 -height 30
place .probe -x 20 -y 20 -anchor nw -width 30 -height 30
update idletasks
set from [dict get [place info .probe] -y]

# The layout wants it far below: put must glide there, not jump.
proc Look {until} {
    lappend ::ys [dict get [place info .probe] -y]
    if {[clock milliseconds] >= $until} { set ::done 1; return }
    after 6 [list Look $until]
}
# The first form is where it stands, and the second one is the new place.
motion::put .probe high -x 20 -y 20 -anchor nw -width 30 -height 30
update idletasks
motion::put .probe low -x 20 -y 220 -anchor nw -width 30 -height 30
Look [expr {[clock milliseconds] + 500}]
vwait ::done

set ys $::ys
set uniq {}
foreach y $ys { if {![llength $uniq] || $y ne [lindex $uniq end]} { lappend uniq $y } }
set jumps 0
for {set i 1} {$i < [llength $uniq]} {incr i} {
    if {abs([lindex $uniq $i] - [lindex $uniq $i-1]) > 200} { incr jumps }
}
set end [lindex $uniq end]
set ok 1
if {$end != 220} { puts "the part ended at $end, not 220"; set ok 0 }
if {[llength $uniq] < 4} { puts "the part went in [llength $uniq] pictures, not a glide"; set ok 0 }
if {$jumps} { puts "the part jumped in one picture"; set ok 0 }
if {$from == 220} { puts "the part did not start where it was"; set ok 0 }
if {$ok} { puts "put: the part glides in [llength $uniq] pictures, all cases pass"; exit 0 } else { exit 1 }

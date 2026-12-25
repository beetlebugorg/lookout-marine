# The objects at a place, with the real core and a real chart:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/pick.tcl CHART
proc done {status value} { set ::answer [list $status $value] }
proc ask {args} { unset -nocomplain ::answer; {*}$args -command done; if {![info exists ::answer]} {vwait ::answer}; return $::answer }

lookout::chart open $argv
proc settle {} {
    while {[lookout::chart state] eq "none" || [string match "opening*" [lookout::chart state]] || [lookout::chart building]} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
}
settle
if {[lookout::chart state] ne "open"} { puts "FAILED [lookout::chart state]"; exit 1 }
lookout::chart fit
# The answer of a question comes after the jobs before it.
ask lookout::chart place 0 0
settle
# A grid over the chart, and what is there.
set classes {}; set rows 0; set notes 0
for {set x 64} {$x < 1024} {incr x 128} {
    for {set y 64} {$y < 768} {incr y 128} {
        lassign [ask lookout::chart place $x $y] status at
        lassign [ask lookout::pick at {*}$at] status list
        if {$status ne "ok"} { puts "FAILED at $at: $list"; exit 1 }
        foreach f $list {
            foreach key {title subtitle chip class cell empty notes rows source footnote raw} { dict get $f $key }
            dict incr classes [dict get $f class]
            incr rows [llength [dict get $f rows]]
            incr notes [llength [dict get $f notes]]
        }
    }
}
puts "scale 1:[format %.0f [lookout::chart scale]]"
puts "classes $classes"
puts "rows $rows, notes $notes"
if {[dict size $classes] < 2 || $rows == 0} { puts "FAILED: too little"; exit 1 }
puts "file: [ask lookout::pick file NONE NONE.TXT]"
puts "ok"
exit

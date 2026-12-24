# How far the water goes around a point, with the real core and a real chart with
# a shore, such as US5MD1MC. Each length is checked against the pick: there is
# water a little before its end, and none a little after it.
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/water.tcl CHART LON LAT
proc done {status value} { set ::answer [list $status $value] }
proc ask {args} { unset -nocomplain ::answer; {*}$args -command done; if {![info exists ::answer]} {vwait ::answer}; return $::answer }
proc check {what ok} { puts "[expr {$ok ? "ok  " : "FAILED"}] $what"; if {!$ok} { set ::bad 1 } }
set bad 0

lassign $argv chart lon lat
lookout::view .view -width 1024 -height 768
pack .view
lookout::chart open [list $chart]
proc settle {} {
    while {[lookout::chart state] in {none opening} || [lookout::chart building]} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
}
settle

# 1 for a point on charted water, by the pick.
proc water {x y} {
    lassign [ask lookout::chart place $x $y] status at
    lassign [ask lookout::pick at {*}$at] status list
    set wet 0
    foreach f $list {
        switch [dict get $f class] { LNDARE { return 0 } DEPARE - DRGARE { set wet 1 } }
    }
    return $wet
}

proc around {what} {
    set reach 52
    set ends 0; set open 0; set land 0; set wrong {}; set times {}
    for {set x 100} {$x < 1024} {incr x 137} {
        for {set y 70} {$y < 768} {incr y 113} {
            set t [clock microseconds]
            lassign [ask lookout::chart water $x $y $reach] status far
            lappend times [expr {[clock microseconds] - $t}]
            if {$status ne "ok" || [llength $far] != 48} { lappend wrong "$x $y $status"; continue }
            if {[water $x $y] != ([lindex $far 0] > 0)} { lappend wrong "the point $x $y" }
            if {[lindex $far 0] == 0} { incr land; continue }
            # Each sixth direction is enough.
            for {set i 0} {$i < 48} {incr i 6} {
                set r [lindex $far $i]
                set a [expr {$i * acos(-1) / 24}]
                if {$r > 3 && ![water [expr {$x + ($r - 3) * sin($a)}] [expr {$y - ($r - 3) * cos($a)}]]} { lappend wrong "$x $y $i: no water before $r" }
                if {$r < $reach} {
                    incr ends
                    if {[water [expr {$x + ($r + 2) * sin($a)}] [expr {$y - ($r + 2) * cos($a)}]]} { lappend wrong "$x $y $i: water after $r" }
                } else { incr open }
            }
        }
    }
    set times [lsort -integer $times]
    puts "     $what: $land points on land, $ends ends at a shore, $open open; [lindex $times [expr {[llength $times] / 2}]] us in the middle, [lindex $times end] us at most"
    foreach w [lrange $wrong 0 9] { puts "     $w" }
    # An end can be on an island or a pier that is less than 5 points wide.
    check "$what: [llength $wrong] of [expr {$ends * 2 + $open}] ends are wrong" [expr {$ends > 10 && $open > 20 && [llength $wrong] * 50 <= $ends + $open}]
}
foreach {scale turn} {20000 0 12000 0 50000 0 20000 130} {
    lookout::chart go $lon $lat -scale $scale -rotation $turn
    ask lookout::chart place 0 0
    settle
    around "1:$scale turned $turn"
}
lookout::chart go 0 0 -scale 20000
ask lookout::chart place 0 0
check "no chart, no water" [expr {[ask lookout::chart water 500 400 52] eq [list ok [lrepeat 48 0.0]]}]
exit $bad

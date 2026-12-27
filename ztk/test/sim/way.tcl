# The way of a trip on the chart: 25 meters by 25 meters, and 50 to each side.
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/sim/way.tcl TRIP CHART
#
# It fails on land, on a danger, where the chart has no depth, and where the
# water is not two times as deep as the boat.
lassign $argv trip chart
set argv [list $chart]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc W {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::q 1}; vwait ::q } }
proc bgerror {text} { puts "FAILED $text"; exit 1 }
set asked 0
set bad {}
set least 1e9
proc Ask {lon lat need} { incr ::asked; lookout::pick at $lon $lat -command [list Came $lon $lat $need]; while {$::asked > 100} { W 2 } }
proc Came {lon lat need status things args} {
    incr ::asked -1
    set low ""
    foreach t $things {
        set class [dict get $t class]
        if {$class in {LNDARE UWTROC WRECKS OBSTRN SLCONS PILPNT MORFAC BRIDGE FSHFAC}} { lappend ::bad "$class at $lat $lon" }
        # The line between two areas is in none of them.
        if {$class eq "DEPCNT"} return
        if {$class ni {DEPARE DRGARE}} continue
        foreach row [dict get $t source] { if {[dict get $row label] eq "DRVAL1"} { set v [dict get $row value]; if {$low eq "" || $v < $low} { set low $v } } }
    }
    if {$low eq "" || $low < $need} { lappend ::bad "depth \"$low\" at $lat $lon" } else { set ::least [expr {min($::least, $low)}] }
}
wm geometry . 800x600
W 2000
set f [open $trip]; set rows {}
foreach line [split [read $f] \n] { if {$line ne "" && [string index $line 0] ne "#"} { lappend rows $line } }
lookout::chart go [lindex $rows 0 2] [lindex $rows 0 1] -zoom 17
W 1500
foreach a [lrange $rows 0 end-1] b [lrange $rows 1 end] {
    lassign $a t0 y0 x0 course v draft; lassign $b t1 y1 x1
    set n [expr {int(($t1 - $t0) * $v * 0.5144 / 25) + 1}]
    set r [expr {($course + 90) * acos(-1) / 180}]
    for {set i 0} {$i <= $n} {incr i} { foreach side {-50 -25 0 25 50} {
        set y [expr {$y0 + ($y1 - $y0) * $i / $n + $side * cos($r) / 111120}]
        set x [expr {$x0 + ($x1 - $x0) * $i / $n + $side * sin($r) / 86550}]
        Ask $x $y [expr {2 * $draft}]
    } }
}
while {$asked > 0} { W 5 }
if {$least == 1e9} { lappend bad "no depth at all" }
puts "[expr {$bad eq "" ? "ok" : "FAILED"}] [file tail $trip]: the least depth is $least m[expr {$bad eq "" ? "" : ", [llength $bad] problems: [join [lrange $bad 0 5] {; }]"}]"
exit [expr {$bad ne ""}]

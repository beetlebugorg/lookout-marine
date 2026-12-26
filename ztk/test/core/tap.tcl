# A tap finds an object from the scale on at which the chart shows it, with the
# real core and a real chart:
#     ZTK_HEADLESS=1 zig-out/bin/lookout test/core/tap.tcl CHART.pmtiles
#
# SCAMIN is the smallest scale of an object. The core gave the engine a zoom that
# was one too small, and the engine did not count the latitude. So a tap at 39
# degrees north missed what the chart showed from 1:30,000 to 1:25,000. The two
# faults hid each other in part, and each one alone is worse.
proc done {status value} { set ::answer [list $status $value] }
proc ask {args} { unset -nocomplain ::answer; {*}$args -command done; if {![info exists ::answer]} {vwait ::answer}; return $::answer }
proc settle {} {
    # The answer of a question comes after the jobs before it.
    ask lookout::chart place 0 0
    while {[lindex [lookout::chart state] 0] in {none opening} || [lookout::chart building]} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
}
# A view with the scale 1:N at LON LAT. The core moves in its own time.
proc go {lon lat n} {
    lookout::chart go $lon $lat -scale $n
    set end [expr {[clock milliseconds] + 10000}]
    while {[clock milliseconds] < $end} {
        lassign [lookout::chart view] x y
        if {abs([lookout::chart scale] / $n - 1) < .001 && abs($x - $lon) < 1e-6 && abs($y - $lat) < 1e-6} break
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    settle
}
# The words of each object at AT with the smallest scale N
proc found {at n} {
    set out {}
    foreach f [lindex [ask lookout::pick at {*}$at] 1] {
        if {[regexp {"SCAMIN":"(\d+)"} [dict get $f raw] - s] && $s == $n} { lappend out "[dict get $f class] [dict get $f raw]" }
    }
    lsort -unique $out
}
lookout::chart open $argv
settle
if {[lookout::chart state] ne "open"} { puts "FAILED [lookout::chart state]"; exit 1 }
lookout::chart fit
settle
# The view of a new chart moves for a moment.
set was ""
while {$was ne [lookout::chart view]} {
    set was [lookout::chart view]
    set end [expr {[clock milliseconds] + 300}]
    while {[clock milliseconds] < $end} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
}
puts "the middle is $was"
lassign [lookout::chart view] lon lat
go $lon $lat 8000

# One place for each smallest scale
set places {}
for {set x 32} {$x < 1024} {incr x 64} {
    for {set y 32} {$y < 768} {incr y 64} {
        set at [lindex [ask lookout::chart place $x $y] 1]
        foreach f [lindex [ask lookout::pick at {*}$at] 1] {
            if {[regexp {"SCAMIN":"(\d+)"} [dict get $f raw] - s] && $s > 9000 && ![dict exists $places $s]} { dict set places $s $at }
        }
    }
}
if {[dict size $places] < 2} { puts "FAILED: this chart has too few objects with a smallest scale: $places"; exit 1 }
set bad 0
dict for {n at} $places {
    set seen {}
    foreach part {.5 .97 1.03 1.5} {
        go {*}$at [expr {$n * $part}]
        lappend seen [expr {[llength [found $at $n]] > 0}]
    }
    # A harbor chart begins at 1:36,123, and its bake shows all objects from there
    # on, so that no hole opens. Only a larger number is a limit on both sides.
    if {$n < 36123 ? [lrange $seen 0 1] eq {1 1} : $seen eq {1 1 0 0}} { puts "ok 1:$n at $at" } else { incr bad; puts "FAILED 1:$n at $at: at .5, .97, 1.03, and 1.5 of its limit a tap finds $seen" }
}
puts [expr {$bad ? "$bad failed" : "ok all"}]
exit [expr {$bad > 0}]

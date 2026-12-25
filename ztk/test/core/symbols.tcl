# Own ship and a vessel on the chart, as a person sees them: the test looks at the
# pixels. It needs the real core and the real plugins:
#     QUIET=30 test/core/boat.sh zig-out/bin/lookout test/core/symbols.tcl
# The boat goes 45 degrees with 6 knots. A vessel is 1,570 m before it, goes 225
# degrees with 8 knots, and will hit it, so it is red.
set argv ""
# The app has the plugins, and its first page goes away.
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 10000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [lookout::chart pins]"; exit 1 }
        wait 50
    }
    puts "ok $what"
}
proc got {status value} { set ::answer [list $status $value] }
proc ask {args} { set ::answer ""; {*}$args -command got; while {$::answer eq ""} { wait 20 }; lindex $::answer 1 }

# The place N seconds away on COURSE with KNOTS
proc ahead {lon lat course knots seconds} {
    set a [expr {$course * acos(-1) / 180}]
    set d [expr {$knots * $seconds / 3600. / 60}]
    list [expr {$lon + $d * sin($a) / cos($lat * acos(-1) / 180)}] [expr {$lat + $d * cos($a)}]
}
# How much of a color is there, at a place on the chart: `dark` or `red`
proc is {color lon lat} {
    lookout::chart pin look $lon $lat
    wait 80
    if {![dict exists [lookout::chart pins] look]} { return 0 }
    lassign [dict get [lookout::chart pins] look] x y
    image create photo picture -data [ztk::snapshot .chart]
    # The picture has pixels, and a pin stands in points.
    set by [expr {[image width picture] / double([winfo width .chart])}]
    set found 0
    for {set i -4} {$i <= 4} {incr i} {
        for {set j -4} {$j <= 4} {incr j} {
            lassign [picture get [expr {round(($x + $i) * $by)}] [expr {round(($y + $j) * $by)}]] r g b
            if {$color eq "dark" ? $r < 70 && $g < 70 && $b < 80 : $r > 170 && $g < 110 && $b < 110} { incr found }
        }
    }
    image delete picture
    return $found
}

check "a boat" {[dict get [lookout::boat position] state] eq "live"}
lookout::chart go -76.4767 38.9763 -scale 20000
set boat {-76.4767 38.9763}
# The vessel moves, so its place is new for each look. It began north of the boat.
proc vessel {} { set v [ask lookout::pick symbol -id org.beetlebug.ais/t899000001]; if {$v eq ""} { return {0 0} }; list [dict get $v lon] [dict get $v lat] }

#: test boat.own-ship-1 {own ship is at its place, with a line as long as the setting says}
check "own ship is at its place" {[is dark {*}$boat] > 15}
check "beside it there is no ship" {[is dark {*}[ahead {*}$boat 135 6 180]] == 0}
check "its line goes 5 minutes ahead" {[is dark {*}[ahead {*}$boat 45 6 300]] > 3}
guest::Choose org.beetlebug.ownship vector_min 2
check "with a line of 2 minutes, the same place is empty" {[is dark {*}[ahead {*}$boat 45 6 300]] == 0}
check "and the line is there for 1 minute" {[is dark {*}[ahead {*}$boat 45 6 60]] > 3}
#: test ais.targets-1 {a vessel is at its place, red when it comes too near, with a line of its course}
check "the vessel is where its reports say" {abs([lindex [vessel] 0] + 76.4638) < .003 && abs([lindex [vessel] 1] - 38.9863) < .003}
check "the vessel is at its place, in red" {[is red {*}[vessel]] > 10}
check "beside it there is none" {[is red {*}[ahead {*}[vessel] 135 8 120]] == 0}
check "its line goes ahead" {[is red {*}[ahead {*}[vessel] 225 8 90]] > 2}
ask lookout::plugin config org.beetlebug.ais {tcpa_limit 1}
check "with a limit of 1 minute it is not red, as they meet in 3.6 minutes" {[is red {*}[vessel]] == 0}
exit

# The way of each demo on the chart, as a sailor would look at it:
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/way.tcl CHART
#
# Every 10 meters it asks the chart for the place itself, and for the places 25
# and 50 meters to each side. It fails on land, on less than 3 meters of water,
# on a danger or a building of the shore, and where the chart has no depth. Each
# way comes in from the sea: red marks to starboard and green ones to port, and
# no mark nearer than 25 meters.
#
# CHART has the waters of the demos to look at: US5MD1MC for Annapolis, and the
# charts of San Francisco for the film. A demo with its whole way in other waters is
# left out, and the test says so. A way that only leaves the chart fails.

set here [file dirname [file normalize [info script]]]
set argv [list [file join $here ../../demo/annapolis.demo] {*}$argv]
set source [open [file join $here ../../demo/play.tcl]]
# The procedures only, so that no demo begins.
set text [read $source]
close $source
eval [string range $text 0 [string first "\n# ---- The start" $text]]
source [file join $here ../../app/main.tcl]

set failed 0
set looked 0
set annapolis 0
proc check {what ok} { puts "[expr {$ok ? "ok" : "FAILED"}] $what"; if {!$ok} { set ::failed 1 } }
proc W {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::q 1}; vwait ::q } }

set asked 0
proc Ask {lat lon back} { incr ::asked; lookout::pick at $lon $lat -command [list Came $back]; while {$::asked > 150} { W 2 } }
proc Came {back status value args} { incr ::asked -1; {*}$back [expr {$status eq "ok" ? $value : ""}] }
proc Deeps {things} { lappend ::depths [lindex [demo::Depth $things] 0] }
proc All {} { while {$::asked > 0} { W 5 } }

# The place D meters to starboard of LAT LON on this course
proc Beside {lat lon course d} {
    set a [expr {($course + 90) * acos(-1) / 180}]
    list [expr {$lat + $d * cos($a) / 111120}] [expr {$lon + $d * sin($a) / (111320 * cos($lat * acos(-1) / 180))}]
}

proc Looked {name gone side things} {
    foreach thing $things {
        set class [dict get $thing class]
        if {$class in {LNDARE UWTROC WRECKS OBSTRN SLCONS PILPNT MORFAC PONTON BRIDGE FSHFAC MARCUL OFSPLF HRBFAC DAMCON}} {
            dict set ::bad $name "$class at [expr {round($gone)}] m, $side m beside" 1
        }
        if {abs($side) <= 25 && $class in {BOYLAT BCNLAT BOYSPP BCNSPP BOYCAR BCNCAR LITFLT}} {
            dict set ::bad $name "[dict get $thing title] at [expr {round($gone)}] m, $side m beside" 1
        }
    }
    # The line between two depth areas is in none of them.
    if {"DEPCNT" in [lmap t $things { dict get $t class }]} return
    set low [lindex [demo::Depth $things] 0]
    if {$low eq "" || $low < 3} { dict set ::bad $name "depth \"$low\" at [expr {round($gone)}] m, $side m beside" 1 }
}
proc Mark {gone side things} {
    foreach thing $things {
        if {[dict get $thing class] in {BOYLAT BCNLAT}} { dict lappend ::marks [list [dict get $thing title] [dict get $thing subtitle]] [list $gone $side] }
    }
}

# The problems of the way NAME, as a list
proc Problems {name points} {
    set ::bad [dict create $name {}]
    set ::marks {}
    set way [demo::Bend $points]
    set long [lindex $way end-1]
    for {set gone 0} {$gone <= $long} {set gone [expr {$gone + 10}]} {
        lassign [demo::Along $way $gone] lat lon course
        foreach side {0 -25 25 -50 50} { Ask {*}[Beside $lat $lon $course $side] [list Looked $name $gone $side] }
        for {set side -150} {$side <= 150} {incr side 10} { Ask {*}[Beside $lat $lon $course $side] [list Mark $gone $side] }
    }
    All
    set out [dict keys [dict get $::bad $name]]
    dict for {mark seen} $::marks {
        lassign $mark title is
        set sum 0
        foreach at $seen { incr sum [lindex $at 1] }
        set where [expr {$sum > 0 ? "starboard" : "port"}]
        puts "   $title to $where"
        if {[string match "*preferred channel*" $is]} continue
        if {([string match "*starboard-hand*" $is] ? "starboard" : "port") ne $where} { lappend out "$title is to $where" }
    }
    return $out
}

wm geometry . 800x600
W 2000
foreach path [lsort [glob [file join $here ../../demo/*.demo]]] {
    foreach step [demo::Read $path] {
        lassign $step line only word
        if {$word ne "way"} continue
        set points [lrange $step 3 end]
        lookout::chart go [lindex $points 1] [lindex $points 0] -zoom 19 -rotation 0
        W 1500
        set ::depths {}
        foreach {lat lon} $points { Ask $lat $lon Deeps }
        All
        if {[join $::depths ""] eq ""} { puts "left out: [file tail $path]: its water isn't on this chart"; continue }
        incr ::looked
        if {[file tail $path] eq "annapolis.demo"} { set annapolis 1 }
        set bad [Problems [file tail $path] $points]
        check "[file tail $path]: a boat can sail this way[expr {$bad eq "" ? "" : ". [llength $bad] problems: [join [lrange $bad 0 7] {; }]"}]" [expr {$bad eq ""}]
    }
}
check "the chart has the water of a demo" [expr {$looked > 0}]
# These three are of Annapolis.
if {!$annapolis} { exit $failed }
# Over the Naval Academy
check "a way over land fails" [string match "*LNDARE*" [Problems wall {38.9790 -76.4745 38.9790 -76.4800}]]
check "a buoy on the wrong side fails" [string match "*is to*" [Problems wrong {38.9700 -76.4630 38.9735 -76.4630}]]
check "a way off the chart fails" [string match "*depth \"\"*" [Problems off {38.94 -75.5 38.941 -75.5}]]
exit $failed

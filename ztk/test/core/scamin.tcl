# A report names what the chart shows, and not what it hides, in the whole app:
#     test/core/scamin.sh zig-out/bin/lookout
#
# The cell has four arrows of a current in open water, with a smallest scale
# (SCAMIN) of 1:999,999. S-52 PresLib 4.0, Part I, 10.4.2 says: an object shows
# when the scale of the display is 1/SCAMIN or larger, at the latitude of the
# place. So the test takes the limit from the rule and not from the engine, and
# looks at the pixels and at the report on both sides of it. The steps are 20 %,
# as the renderer rounds its zoom to a quarter, which is up to 9 %, and the engine
# has another size of a pixel than the scale of the app, which is 6 %.
# NORTH is how far scamin.sh moved the cell.
lassign $argv cell north
set argv {}
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close

set failed 0
proc real {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 10 {set ::tick 1}; vwait ::tick } }
proc until {condition {ms 40000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} { if {[clock milliseconds] > $end} { return 0 }; real 20 }
    return 1
}
proc check {what condition} {
    if {[uplevel #0 [list expr $condition]]} { puts "ok      $::north: $what" } else { puts "FAILED  $::north: $what"; set ::failed 1 }
}
# The picture, after it stayed the same for a second
proc still {} {
    set last ""
    set since [clock milliseconds]
    set end [expr {$since + 40000}]
    while {[clock milliseconds] - $since < 1000 && [clock milliseconds] < $end} {
        real 50
        set new [ztk::snapshot .chart]
        if {$new ne $last || [lookout::chart building]} { set since [clock milliseconds]; set last $new }
    }
    return $last
}
proc pixels {} {
    image create photo shot -data [still]
    set by [expr {[image width shot] / double([winfo width .chart])}]
    set x [expr {round([winfo width .chart] / 2. * $by)}]
    set y [expr {round([winfo height .chart] / 2. * $by)}]
    set r [expr {round(8 * $by)}]
    set out [shot data -from [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}]]
    image delete shot
    concat {*}$out
}
# How many pixels in the middle of the chart belong to the arrow. It is in the
# category "Other", so the picture without that category is all but the arrow.
proc drawn {} {
    lookout::mariner set category standard
    set without [pixels]
    lookout::mariner set category other
    set n 0
    foreach a $without b [pixels] { if {$a ne $b} { incr n } }
    return $n
}
# The classes that a report about the middle of the chart has. A person gets the
# same report from a tap and from "What is here?".
proc report {} {
    pick::close
    set pick::things none
    pick::ask [expr {[winfo width .chart] / 2.}] [expr {[winfo height .chart] / 2.}]
    if {![until {$pick::things ne "none"}]} { return "no answer" }
    set out [lmap t $pick::things { dict getdef $t class "" }]
    pick::close
    return $out
}

# As a person does it: the app opens the new chart and shows all of it. A step
# of the test before that would be undone.
set fitted 0
trace add execution lookout::chart leave {apply {{call args} { if {[lindex $call 1] eq "fit"} { set ::fitted 1 } }}}
ready::prepare $cell
check "the cell is ready" {[until {[llength [lookout::library charts]] == 1}]}
check "the chart opens" {[until {[lookout::chart state] eq "open" && $fitted}]}
set limit 999999
#: test pick.open-21 {a tap names an object at the scale where it just shows, and not one step before, at three latitudes}
foreach {lon lat} {-81.443314 23.8837207 -81.3208521 23.9374336} {
    foreach {step scale shows} [list before [expr {$limit * 1.2}] 0 after [expr {$limit * .8}] 1] {
        # With no glide: on a Mac the chart was not there after 5 seconds, and the test
        # judged another scale.
        lookout::chart go $lon [expr {$lat + $north}] -scale $scale -ease false
        until {abs([lookout::chart scale] / $::scale - 1) < 1e-4} 20000
        set real [lookout::chart scale]
        set pixels [drawn]
        set named [report]
        set words [expr {$shows ? "is there" : "is not there"}]
        check "1:[format %.0f $real], $step the limit: the arrow $words on the screen ($pixels pixels)" {abs($real / $scale - 1) < 1e-4 && ($pixels > 10) == $shows}
        check "1:[format %.0f $real], $step the limit: the arrow $words in the report ($named)" {("CURENT" in $named) == $shows}
    }
}
exit $failed

#: test view.undrawn-1 {the place of a chart that is still being drawn has gray ground with lines, then words, then the chart}
# See undrawn.sh, which makes each tile wait for WAIT milliseconds. With a FOLDER the
# picture of each step goes there, for a person. With GONE the file goes away after the
# chart opened, and before its first tile, and then it comes back. With GONE as `still`
# nobody moves the map then. With GONE as `bad` the tiles of the file do not read.
lassign $argv cell wait folder gone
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
proc check {what ok} { if {$ok} { puts "ok      $what" } else { puts "FAILED  $what"; set ::failed 1 } }
# How many pixels in the middle of the chart have each color
proc colors {} {
    image create photo shot -data [ztk::snapshot .chart]
    set by [expr {[image width shot] / double([winfo width .chart])}]
    set x [expr {round([winfo width .chart] / 2. * $by)}]
    set y [expr {round([winfo height .chart] / 2. * $by)}]
    set r [expr {round(80 * $by)}]
    set out [dict create]
    foreach row [shot data -from [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}]] {
        foreach c $row { dict incr out [string tolower [string range $c 0 6]] }
    }
    image delete shot
    return $out
}
proc share {color} {
    set all [colors]
    set n [expr {[dict exists $all $color] ? [dict get $all $color] : 0}]
    expr {$n / double([tcl::mathop::+ {*}[dict values $all]])}
}
proc keep {name} {
    if {$::folder eq ""} return
    set out [open $::folder/$name.png wb]
    puts -nonewline $out [binary decode base64 [ztk::snapshot .]]
    close $out
}

set places {day {-76.4767 38.9736} dusk {-76.45 38.955} night {-76.485 38.945}}
set ground {day #dfe2e5 dusk #3a4046 night #12181d}
# The sign has the colors of the bar, which changes with the chart.
proc plate {} { expr {[lookout::mariner shown] eq "day" ? "#ffffff" : "#0d1215"} }
lookout::chart open [list $cell]
if {$gone eq "bad"} {
    lookout::mariner set scheme day
    until {[lindex [lookout::chart state] 0] eq "open"}
    lookout::chart go -76.4767 38.9736 -scale 12000 -ease false
    check "bad: the ground is gray" [until {[share #dfe2e5] > 0.4}]
    until {![lookout::chart building]}
    real 1500
    keep bad
    check "bad: the ground stays, with words" [expr {[share #dfe2e5] > 0.4 && [share #ffffff] > 0.1}]
    exit $failed
}
if {$gone ne ""} {
    lookout::mariner set scheme day
    # The first chart of a new home brings its own view when it opens.
    until {[lindex [lookout::chart state] 0] eq "open"}
    lookout::chart go -76.4767 38.9736 -scale 12000 -ease false
    # The file of a chart in a ZIP is the ZIP.
    set file [regsub {(\.zip)/.*$} $cell {\1}]
    file rename $file $file.kept
    check "gone: the ground is gray" [until {[share #dfe2e5] > 0.6}]
    until {![lookout::chart building]}
    real 1500
    keep gone
    check "gone: the ground stays, with words" [expr {[share #dfe2e5] > 0.4 && [share #ffffff] > 0.1}]
    check "gone: no line that Lookout tries again" [until {![string match "Parts of*" [$::online::label cget -text]]}]
    check "gone: the file is on the list of those that failed" [until {[lookout::chart refused] == 1}]
    # The file is back when no tile is on its way, and the map asks for tiles that it has
    # not asked for before. So each one is good, and nothing fails once more.
    until {![lookout::chart building]}
    real 4000
    file rename $file.kept $file
    if {$gone eq "still"} {
        # Nobody moves the map, so it is Lookout that looks for the file.
        check "still: the chart comes by itself" [until {[share #dfe2e5] < 0.02 && ![lookout::chart building]}]
        check "still: the file is off the list" [until {[lookout::chart refused] == 0} 5000]
        keep still
        exit $failed
    }
    lookout::chart go -76.45 38.955 -scale 12000 -ease false
    check "back: the chart takes the place of the ground" [until {[share #dfe2e5] < 0.02 && ![lookout::chart building]}]
    check "back: the file is off the list" [until {[lookout::chart refused] == 0} 5000]
    keep back
    # The place that failed at first
    lookout::chart go -76.4767 38.9736 -scale 12000 -ease false
    check "back: the place that failed before has its chart" [until {[share #dfe2e5] < 0.02 && ![lookout::chart building]}]
    keep back-first
    exit $failed
}
check "the chart is open" [until {[lindex [lookout::chart state] 0] eq "open"}]
# The plugins start with the app, and their compile takes the processor from the chart. In a
# debug build that is seconds, so the times below begin when each plugin works.
check "the plugins work" [until {[dict size $guest::early] == 0}]
dict for {scheme place} $places {
    lookout::mariner set scheme $scheme
    lookout::chart go {*}$place -scale [dict get {day 12000 dusk 6000 night 3000} $scheme] -ease false
    set begin [clock milliseconds]
    set c [dict get $ground $scheme]
    check "$scheme: the ground is gray at once" [until {[share $::c] > 0.6} [expr {$wait - 300}]]
    set came [expr {[clock milliseconds] - $begin}]
    keep $scheme-lines
    check "$scheme: the words come later" [until {[share [plate]] > 0.1} [expr {$wait * 2}]]
    set words [expr {[clock milliseconds] - $begin}]
    check "$scheme: ground after $came ms, words after $words ms" [expr {$words >= 700 && $words > $came + 200}]
    keep $scheme-words
    check "$scheme: the chart takes the place of both" [until {[share $::c] < 0.02 && ![lookout::chart building]}]
    keep $scheme-chart
}
exit $failed

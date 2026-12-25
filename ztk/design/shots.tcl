# The pictures of the app for the website, the README, and the guide, made by the
# real app. One app, one place, three screens, by day and by night:
#
#     QUIET=100 ZTK_SCALE=2 test/core/boat.sh zig-out/bin/lookout design/shots.tcl CHART.pmtiles FOLDER
#
# It writes lookout-SCREEN-SCHEME.png into FOLDER: laptop, panel (the 7-inch
# screen of a Raspberry Pi), and phone, each with day and night. CHART has the
# waters of Annapolis (US5MD1MC). The boat is made up and lies still, so each run
# gives the same pictures.
#
# The settings of the person who runs this stay as they are: boat.sh gives the app
# a home of its own.

lassign $argv chart folder
set argv [list $chart]
source [file join [file dirname [file normalize [info script]]] ../app/main.tcl]

# NAME {WIDTH HEIGHT LON LAT SCALE}, in points, with the middle of the chart. With
# ZTK_SCALE=2 a picture has twice as many pixels. Each one shows the Severn River
# at 1:20,000, with the boat in the upper left third. The chart cell is 6.6 km wide,
# and a window of more than 1200 points shows its end at this scale. A larger scale
# brings each sounding, and the picture is full of numbers.
set screens {
    laptop {1200 800 -76.4618 38.9700 20000}
    panel  {1024 600 -76.4640 38.9720 20000}
    phone  {390 844 -76.4730 38.9720 20000}
}

proc wait {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        set ::tick 0
        after 5 {set ::tick 1}
        vwait ::tick
    }
    return 1
}
proc stop {text} { puts stderr "shots.tcl: $text"; exit 1 }

file mkdir $folder
wm minsize . 1 1
splash::done
catch {start::over}
set mine [::lookout::mariner get scheme]
foreach {name size} $screens {
    lassign $size wide high lon lat scale
    wm geometry . ${wide}x$high
    update
    if {![wait {[lookout::chart state] eq "open" && ![lookout::chart building]}]} { stop "the chart did not open" }
    if {![wait {[dict get [lookout::boat position] state] eq "live"}]} { stop "the boat has no position" }
    foreach a [::lookout::alert list] { ::lookout::alert ack [dict get $a id] }
    ::lookout::chart glide 0
    ::lookout::chart go $lon $lat -scale $scale -rotation 0
    update
    foreach scheme {day night} {
        screen::scheme $scheme
        update
        wait 0 1500
        if {![wait {![lookout::chart building]}]} { stop "the chart of the $scheme did not end" }
        wait 0 500
        set f [open [file join $folder lookout-$name-$scheme.png] wb]
        puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
        close $f
        puts "ok      lookout-$name-$scheme.png"
    }
}
screen::scheme $mine
exit

# The chart says where a chart is known and not ready to draw:
#   ZTK_HEADLESS=1 XDG_CONFIG_HOME=NEW XDG_DATA_HOME=NEW zig-out/bin/lookout test/core/waits.tcl CELL.000
# NEW is an empty folder. CELL covers Annapolis, as US5MD1MC does.
#: test library.waits-1 {a chart that is not ready has an outline and its words, and both go when it is ready}
wm geometry . 640x480
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 10 {set ::tick 1}; vwait ::tick } }
# The points that have the orange of the outline, and about the brown of the words
proc marks {} {
    set i [image create photo -data [ztk::snapshot .chart]]
    set line 0
    set words 0
    foreach row [$i data] {
        foreach p $row {
            if {[string range $p 0 6] eq "#e06a00"} { incr line; continue }
            scan $p #%2x%2x%2x r g b
            if {abs($r - 115) < 40 && abs($g - 51) < 30 && $b < 40} { incr words }
        }
    }
    image delete $i
    list $line $words
}
proc until {name condition} {
    set end [expr {[clock milliseconds] + 60000}]
    while {[clock milliseconds] < $end} {
        wait 300
        lassign [marks] line words
        if $condition { puts "ok $name: $line $words"; return }
    }
    puts "FAILED $name: $line $words"
    exit 1
}
set cell [lindex $argv 0]
lookout::chart open {}
lookout::chart go -76.48 38.96 -scale 100000 -ease 0
until "nothing is there" {$line == 0 && $words < 10}
lookout::library add $cell
until "the chart waits" {$line > 300 && $words > 40}
# Close in the outline is outside, and the words come with the view.
lookout::chart go -76.48 38.975 -scale 8000 -ease 0
until "the words are in a close view" {$line == 0 && $words > 40}
lookout::library switch $cell 0
until "a set that is off says nothing" {$words < 10}
lookout::library switch $cell 1
until "and on again" {$words > 40}
lookout::library prepare $cell
until "the chart is ready" {$line == 0 && $words < 10 && [dict get [lookout::library progress] state] eq "done"}
exit

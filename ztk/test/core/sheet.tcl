# The sheet of the symbols loads once for a screen, however often the chart is drawn.
# See sheet.sh. The argument is a chart.
lassign $argv file
proc fail {what} { puts "FAILED $what"; exit 1 }
proc until {what script} {
    set end [expr {[clock milliseconds] + 60000}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { fail "no $what" }
        after 5 {set ::tick 1}
        vwait ::tick
    }
}
wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1
update
lookout::chart open [list $file]
until "open chart" {expr {[lindex [lookout::chart state] 0] eq "open"}}
for {set i 0} {$i < 8} {incr i} {
    lookout::chart go [expr {-76.48 + $i * .001}] 38.97 -scale 20000 -ease false
    after 60 {set ::tick 1}
    vwait ::tick
    until "picture" {expr {![lookout::chart building]}}
}
puts "drawn"
exit

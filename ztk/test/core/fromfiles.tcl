# The charts of a folder draw from the files of the office, and nothing is prepared.
# Its arguments are a folder with one cell and the step. The step
# "again" is the next start, which finds the switch as it was.
# The step "zip" gets the chart out of the archive instead.
lassign $argv dir step zip
proc fail {what} { puts "FAILED $what"; exit 1 }
proc until {what script {ms 60000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { fail "no $what: [lookout::chart state], [lookout::library progress], [lookout::library charts]" }
        after 5 {set ::tick 1}
        vwait ::tick
    }
}
proc shows {n} {
    until "$n charts from their files" [list apply {{n} {
        set c [lookout::library charts]
        expr {[llength $c] == $n && [llength [lsearch -all $c *.000]] == $n}
    }} $n]
    lookout::chart open [lookout::library charts]
    until "open chart" {expr {[lindex [lookout::chart state] 0] eq "open"}}
    lookout::chart go -76.4767 38.9736 -scale 20000 -ease false
    until "picture" {expr {![lookout::chart building]}}
}
wm geometry . 1280x800
lookout::view .chart
pack .chart -fill both -expand 1
update
if {$step eq "first"} {
    lookout::library from-files 1
    set begin [clock milliseconds]
    # The app calls this for a file or a folder that a person picks.
    lookout::library prepare $dir
}
if {$step eq "zip"} {
    lookout::library remove $dir
    until "empty list" {expr {[lookout::library list] eq ""}}
    set begin [clock milliseconds]
    lookout::library prepare $zip
    until "chart out of the zip" {expr {[lindex [dict get [lookout::library progress] state] 0] eq "done"}}
}
shows 1
if {$step ne "again"} { puts "the first picture after [expr {[clock milliseconds] - $begin}] ms" }
# What lies under a point comes from the file too.
set found ""
lookout::pick at -76.4767 38.9736 -command {apply {{state value args} { set ::found [list $state $value] }}}
until "answer of a tap" {expr {$found ne ""}}
if {[lindex $found 0] ne "ok" || [lindex $found 1] eq ""} { fail "a tap found nothing: $found" }
foreach s [lookout::library list] {
    if {[dict get $s unprepared] || [dict get $s outdated] || ![dict get $s charts]} { fail "something still has to be prepared: $s" }
}
puts "ok from the files, $step"
exit

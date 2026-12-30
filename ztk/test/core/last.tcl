# test/core/last.sh runs this.
lassign $argv step path
set argv [expr {$step eq "file" ? [list $path] : ""}]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 15000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [lookout::chart state] [lookout::chart view]"; exit 1 }
        # With no display the timers run at once, so this waits by the clock.
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
proc calm {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick } }
proc near {} {
    lassign [lookout::chart view] lon lat zoom turn
    expr {abs($lon + 76.47) < 0.0005 && abs($lat - 38.975) < 0.0005 && abs($zoom - 14.5) < 0.01 && abs($turn - 30) < 0.1}
}
check "a chart is open ($step)" {[lindex [lookout::chart state] 0] eq "open"}
if {$step eq "first"} {
    check "the first screen says the build" {[string match "Build of 20??-??-??, *" [.start.version cget -text]]}
    start::close
    chart::open [list $path]
    check "the chart comes into view" {!$chart::fitting && [lindex [lookout::chart view] 2] > 9}
    calm 500
    lookout::chart go -76.47 38.975 -zoom 14.5 -rotation 30 -ease 0
    check "it goes to a place" {[near]}
    screen::scheme night
    calm 300
} elseif {$step eq "again"} {
    check "it is at the last place, turned as before" {[near]}
    check "it is night, in the app and in the chart" {$screen::night && [lookout::mariner get scheme] eq "night"}
    calm 1500
    check "it stays there" {[near]}
} else {
    calm 1500
    check "a chart from a file comes into view" {![near] && [lindex [lookout::chart view] 2] > 9}
    # A zoom deeper than the chart allows: the limit pulls it back, and the view went
    # to the corner of the world with it (lookout#151).
    lookout::chart go -76.47 38.975 -zoom 23 -ease 0
    check "the limit pulls the zoom back" {[lindex [lookout::chart view] 2] < 21.5}
    calm 1000
    check "the place stays" {abs([lindex [lookout::chart view] 0] + 76.47) < 0.0005 && abs([lindex [lookout::chart view] 1] - 38.975) < 0.0005}
}
exit

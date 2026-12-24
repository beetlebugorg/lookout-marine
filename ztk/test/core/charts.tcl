# The page "Charts" with the real core: add, switch, the next start, remove.
#
# charts.sh starts it two times with one home folder of its own.
#

lassign $argv step chosen
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set bad 0
proc check {name script} {
    if {[catch {uplevel #0 [list expr $script]} out] || !$out} { incr ::bad; puts "FAIL $name: $out" } else { puts "ok $name" }
}
proc until {script {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} {
        if {[uplevel #0 [list expr $script]]} { return 1 }
        after 50 { set ::tick 1 }
        vwait ::tick
    }
    return 0
}
proc row {} { lindex [lsearch -all -inline [winfo children .page.view.rows] *] 1 }

if {$step eq "first"} {
    start::close
    page::open Charts
    check "no chart at first" {[lookout::library list] eq ""}
    chart::Add [list $chosen]
    check "the file is on the list" {[until {[lookout::library list] ne "" && [lookout::library charts] ne ""}]}
    check "it opens" {[until {[lindex [lookout::chart state] 0] eq "open"}]}
    set path [dict get [lindex [lookout::library list] 0] path]
    # First all of the chart, and then on to 1:20,000. Only that is the place.
    check "it is in view" {[until {abs([lookout::chart scale] - 20000) < 200}]}
    # A place of its own, as the view of the whole chart comes also by itself.
    lookout::chart go -76.47 38.97 -zoom 12
    check "a place of its own" {[until {abs([lindex [lookout::chart view] 2] - 12) < 0.01}]}
    set before [lookout::chart view]
    charts::Switch $path 0
    check "off: no chart is left" {[until {[lookout::library charts] eq ""}]}
    charts::Switch $path 1
    check "on: it is back" {[until {[lookout::library charts] ne "" && [lindex [lookout::chart state] 0] eq "open"}]}
    after 1500 { set ::tock 1 }
    vwait tock
    check "the place stays" {max(abs([lindex [lookout::chart view] 0] - [lindex $before 0]), abs([lindex [lookout::chart view] 2] - [lindex $before 2])) < 0.01}
    charts::Switch $path 0
    until {[lookout::library charts] eq ""}
} else {
    #: test library.switch-2 {a set that is off is still off at the next start}
    check "the set is still there, and off" {[until {[lookout::library list] ne "" && [dict get [lindex [lookout::library list] 0] read]}] && ![dict get [lindex [lookout::library list] 0] on]}
    page::open Charts
    set path [dict get [lindex [lookout::library list] 0] path]
    page::go Set $path
    proc tk_messageBox {args} { return ok }
    charts::Remove $path
    check "removed" {[until {[lookout::library list] eq ""}]}
    check "the file is still there" {[file exists $::chosen]}
    check "back on the page Charts" {[page::at] eq "Charts"}
}
after 300 { exit [expr {$::bad > 0}] }

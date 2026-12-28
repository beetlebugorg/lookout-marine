# Makes charts of files from a chart office, with the real core.
#
#   test/core/library.sh zig-out/bin/lookout
#
# library.sh makes the files in the first argument: a cell, a zip with three
# cells, a file that is no chart, and a broken cell.
lassign $argv dir step
set events 0
bind . <<LookoutLibrary>> {incr events}

proc check {what script} {
    # Real time: with no display the clock of ztk does not run.
    set end [expr {[clock milliseconds] + 40000}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} {
            puts "FAILED $what: [lookout::library progress], [lookout::library list]"
            exit 1
        }
        set ::tick 0; after 20 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
proc now {key} { dict get [lookout::library progress] $key }
proc ended {} { expr {[now state] in {done stopped failed} && [now path] ne ""} }
proc names {} { lsort [lmap p [lookout::library charts] {file rootname [file tail $p]}] }

lookout::chart open {}
if {$step eq "again"} {
    # The app started again: the sets are still there, with nothing to do.
    check "the charts are there again" {expr {[names] eq "US3CU1EF US4TE3W0 US5MD1MC US5OR2XF"}}
    check "nothing is left to prepare" {expr {[tcl::mathop::+ {*}[lmap s [lookout::library list] {dict get $s unprepared}]] == 0}}
    lookout::library switch $dir/three.zip off
    check "a set is off" {expr {[names] eq "US5MD1MC"}}
    lookout::library remove $dir/US5MD1MC.000
    check "a set is gone" {expr {[names] eq "" && [llength [lookout::library list]] == 1}}
    exit
}
check "no charts at first" {expr {[lookout::library charts] eq "" && [now state] eq "idle"}}
lookout::library prepare $dir/US5MD1MC.000
check "one cell is ready" {expr {[ended] && [names] eq "US5MD1MC"}}
puts "   [lookout::library progress]"
check "it is done" {expr {[now state] eq "done" && [now done] == 1 && [now total] == 1}}
lookout::chart open [lookout::library charts]
check "it opens" {expr {[lookout::chart state] eq "open"}}

lookout::library prepare $dir/three.zip
set most 0
check "a zip of three cells is ready" {set most [expr {max($most, [now total])}]; expr {[ended] && [string match *three.zip [now path]]}}
puts "   [lookout::library progress]"
# The work can end between the last look and the answer that it ended.
check "the progress counted three" {set most [expr {max($most, [now total])}]; expr {[now state] eq "done" && $most == 3}}
check "the charts of both sets" {expr {[names] eq "US3CU1EF US4TE3W0 US5MD1MC US5OR2XF"}}

lookout::library prepare $dir/text.000
check "a broken cell says so" {expr {[ended] && [now state] eq "failed" && [now reason] ne "" && [string match *text.000 [now path]]}}
puts "   [now reason]"
lookout::library prepare $dir/empty
check "a folder with no chart says so" {expr {[ended] && [now state] eq "failed" && [string match */empty [now path]]}}
puts "   [now reason]"
# The core leaves the ZIP files of a folder to the app, and the app asks for each.
source [file join [file dirname [file normalize [info script]]] .. .. app library ready.tcl]
check "the ZIP files of a folder, with a name in capitals, and no folder" {expr {[lmap f [ready::Zips $dir/zips] { file tail $f }] eq "a.zip b.ZIP"}}
check "a cell and a folder that is not there have none" {expr {[ready::Zips $dir/US5MD1MC.000] eq "" && [ready::Zips $dir/gone] eq ""}}
check "neither stays on the list" {expr {[llength [lookout::library list]] == 2}}

lookout::library prepare $dir/US5MD1MC.000
check "again there is nothing to do" {expr {[ended] && [now state] eq "done" && [string match *MC.000 [now path]] && [now total] == 0}}
lookout::library prepare $dir/stop.zip
check "the work starts" {expr {[now state] eq "working"}}
lookout::library stop
check "it stops" {expr {[now state] eq "stopped"}}
puts "   [lookout::library progress]"
lookout::library remove $dir/stop.zip
check "it leaves the list" {expr {[llength [lookout::library list]] == 2}}
check "events came" {expr {$events > 5}}
exit

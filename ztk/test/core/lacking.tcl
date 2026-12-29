#: test library.lacks-3 {a chart that draws from its own file and has a damaged update says so in the real app, also from a ZIP}
# See fromfiles.sh. Its argument is a folder or a ZIP with the chart US3CU1EF.000 and
# a letter with the name US3CU1EF.001.
lassign $argv set
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set failed 0
proc check {what ok {more ""}} {
    puts [expr {$ok ? "ok $what" : "FAILED $what: $more"}]
    if {!$ok} { incr ::failed }
}
proc until {condition} {
    set end [expr {[clock milliseconds] + 30000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        after 10 {set ::tick 1}
        vwait ::tick
    }
    return 1
}
proc row {} { lindex [::lookout::library list] 0 }
proc said {} { list [row] [::lookout::chart state] [::lookout::library charts] $::chart::lacking [hud::Status] }

wm geometry . 800x600
splash::done
start::over
::lookout::library from-files 1
chart::Add [list $set]
check "the chart draws from its own file" [until {[lindex [::lookout::chart state] 0] eq "open" && [string match *.000 [::lookout::library charts]]}] [said]
check "the page of its set says what it lacks" [until {[row] ne "" && [string match "*1 chart is missing an update*" [charts::About [row]]] && [charts::Incomplete [row]] eq "US3CU1EF"}] [said]
check "the line at the top says so" [until {[lindex [hud::Status] 0] eq "Old charts may be missing a danger"}] [said]

# The same chart, whole again, as a person has it after a new copy.
set file [::lookout::library charts]
if {[file isfile $set]} { file rename -force $set.whole $set } else { file delete [file rootname $file].001 }
::lookout::chart open $file
check "and a whole chart says nothing" [until {[lindex [hud::Status] 0] eq "" && [charts::Incomplete [row]] eq ""}] [said]
exit [expr {$failed > 0}]

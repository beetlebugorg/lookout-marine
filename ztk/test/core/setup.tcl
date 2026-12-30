# test/core/setup.sh runs this.
#: test setup.flow-5 {with the real core: from the first page to a chart, and the next start does not ask}
#: test setup.importing-3 {the real core counts the charts of each scale}
lassign $argv step folder
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc chart::choose {} { chart::Add [list $::folder] }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 120000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [page::at] [::lookout::library progress]"; exit 1 }
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
splash::done
if {$step eq "first"} {
    check "the first page is there" {[winfo exists .start]}
    .start.open invoke
    # Few charts are ready in a second, so a check by the clock comes too late.
    set steps [list [page::at] [winfo exists .start]]
    foreach n {1 2 3} {
        # On a fast computer the charts are ready before the boat, and then there is no
        # page about the work.
        set last [expr {[setup::Working] || $::ready::ordered == 1 ? "Preparing" : ""}]
        setup::next
        lappend steps [page::at]
        if {$n == 1} { update; [depths::Field] insert end 1.8 }
    }
    check "it leads to the list of the charts, the boat, its instruments, and the work" {$steps eq [list Charts 0 Boat "Boat data" $last]}
    set all [llength [glob [file join $folder *.000]]]
    check "each chart is made" {[dict get [::lookout::library progress] state] eq "done"}
    set bands [dict get [::lookout::library progress] bands]
    puts "the scales: $bands"
    check "the counts of the scales are those of the files" {[tcl::mathop::+ {*}[lmap {name b} $bands { dict get $b done }]] == $all}
    check "the chart is open" {[::lookout::chart state] eq "open"}
    check "it has the depths of the boat" {[depths::Is [depths::Plan]]}
    page::close
    check "the setup is over" {[::lookout::setup done]}
} else {
    check "the chart is open again" {[::lookout::chart state] eq "open" && [::lookout::library charts] ne ""}
    check "the app does not ask again" {![winfo exists .start]}
}
set end [expr {[clock milliseconds] + 500}]
while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick }
exit

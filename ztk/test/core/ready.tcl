# The screen makes a chart of a real cell, with the real core. ready.sh starts
# it two times with one new folder for the home of the person.
lassign $argv dir step picture
set argv [expr {$step eq "make" ? [list $dir/three.zip $dir/US5MD1MC.000 $dir/text.000] : ""}]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc check {what condition} {
    set end [expr {[clock milliseconds] + 25000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: [lookout::library progress] [lookout::chart state]"; exit 1 }
        # With no display the timers run at once, so this waits by the clock.
        set ::tick 0; after 5 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
# The work is fast, so this writes down what the panel said.
set said {}
trace add execution ready::Show leave {apply {args { lappend ::said "[.ready.name cget -text]: [.ready.now cget -text]" }}}
proc drawn {} { expr {[lookout::chart state] eq "open" && ![lookout::chart building]} }
proc shoot {name} {
    if {$::picture eq ""} return
    update
    set f [open $::picture-$name.png wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f
}
if {$step eq "make"} {
    # Three small charts can be ready before the panel counts one.
    check "the panel of the zip" {[lsearch $said "three.zip: *"] >= 0}
    check "the panel of a cell" {"US5MD1MC.000: This can take a minute." in $said}
    shoot work
    check "a file that is no chart says so" {[winfo exists .note] && [string match "text.000 did not open: *" [.note.text cget -text]]}
    puts "   [.note.text cget -text]"
    check "the panel is gone, and all four charts are there" {![winfo exists .ready] && [llength [lookout::library charts]] == 4}
    check "the new cell is in view, and not all of the country" {[drawn] && $::chart::all eq "" && $::chart::place eq "" && [lindex [lookout::chart view] 2] > 9 && abs([lindex [lookout::chart view] 1] - 38.96) < 0.1}
} else {
    check "the first screen has the charts behind it" {[.start.look cget -text] eq "Show my charts" && [drawn]}
}
shoot $step
exit

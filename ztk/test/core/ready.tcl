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
# The work is fast, so this writes down what the line said.
set said {}
set early ""
trace add execution ready::Read enter {apply {args {
    set p [lookout::library progress]
    if {$::early eq "" && [dict get $p state] ne "idle"} { set ::early [expr {[dict get $p state] eq "done" || [dict get $p done] > 0 || ![string match *.zip [dict get $p path]]}] }
}}}
trace add execution hud::Strip leave {apply {args { if {[winfo exists .bar.words]} { lappend ::said [.bar.words cget -text] } }}}
# And the charts that had the thin line at the bar.
set lined {}
trace add execution hud::working enter {apply {{call op} { if {[lindex $call 1] eq "ready" && [lindex $call 2] ne ""} { lappend ::lined [file tail [dict get [lookout::library progress] path]] } }}}
proc drawn {} { expr {[lookout::chart state] eq "open" && ![lookout::chart building]} }
proc shoot {name} {
    if {$::picture eq ""} return
    update
    set f [open $::picture-$name.png wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f
}
if {$step eq "make"} {
    # Three small charts, or some of them, can be ready before the app looks for the
    # first time.
    check "the line for the zip" {$early eq 1 || [lsearch $said "Looking at*"] >= 0 || [lsearch $said "Preparing charts*"] >= 0}
    # A chart is open now, so the line at the top stays for the place under the cross.
    check "only the thin line for a cell" {"US5MD1MC.000" in $lined && "Preparing the chart…" ni $said}
    shoot work
    check "a file that is no chart says so" {[winfo exists .note] && [string match "text.000 did not open: *" [.note.text cget -text]]}
    puts "   [.note.text cget -text]"
    check "the line is away, and all four charts are there" {![winfo ismapped .what] && [llength [lookout::library charts]] == 4}
    check "the new cell is in view, and not all of the country" {[drawn] && $::chart::all eq "" && $::chart::place eq "" && [lindex [lookout::chart view] 2] > 9 && abs([lindex [lookout::chart view] 1] - 38.96) < 0.1}
} else {
    check "the first screen has the charts behind it" {[.start.look cget -text] eq "Show my charts" && [drawn]}
}
shoot $step
exit

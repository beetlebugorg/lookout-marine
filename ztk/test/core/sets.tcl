# Sets of the page "Charts" with the real core: a damaged file, a stop, and what
# "Remove" deletes. sets.sh starts it with a new folder DIR.
lassign $argv dir prepared
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set bad 0
proc check {name script} {
    if {[catch {uplevel #0 [list expr $script]} out] || !$out} { incr ::bad; puts "FAIL $name: $out [lookout::library progress] [lookout::library list]" } else { puts "ok $name" }
}
proc until {script {ms 25000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} {
        if {[uplevel #0 [list expr $script]]} { return 1 }
        after 10 { set ::tick 1 }
        vwait ::tick
    }
    return 0
}
proc now {} { dict get [lookout::library progress] state }
proc set_of {name} { charts::Find $::dir/$name }
proc bytes {name} { set out {}; foreach p [lsort [glob $::dir/$name/*]] { set c [open $p rb]; lappend out $p [read $c]; close $c }; return $out }

start::close
page::open Charts
chart::Add [list $dir/mixed]
#: test library.refused-1 {a damaged file does not stop the others, and the row counts it}
check "a damaged file does not stop the others" {[until {[now] in {done failed} && [dict exists [set_of mixed] charts]}] && [dict get [set_of mixed] charts] == 2}
check "the row says it" {[string match "2 charts, * 1 chart is damaged and was left out" [charts::About [set_of mixed]]]}
check "the scales are there" {[tcl::mathop::+ {*}[dict values [dict get [set_of mixed] bands]]] == 3}

chart::Add [list $dir/many]
check "stop after the first chart" {[until {[now] eq "working" && [dict get [lookout::library progress] done] >= 1}]}
lookout::library stop
check "it stops, and what is ready stays" {[until {[now] eq "stopped"}] && [dict get [set_of many] charts] in [lseq 1 to 23]}
set ready [dict get [set_of many] charts]
page::go Set $dir/many
# The button of the page
ready::prepare $dir/many
#: test library.stop-3 {what is ready stays, and a new start does only the rest}
check "a new start does only the rest" {[until {[now] eq "working" && [dict get [lookout::library progress] total] > 0}] && [dict get [lookout::library progress] total] == 24 - $ready}
check "then all are there, also the good copy of the damaged one" {[until {[now] eq "done"} 200000] && [dict get [set_of many] charts] == 24}

check "their prepared charts are on the disk" {[llength [glob -nocomplain $prepared/many/*]] >= 24 && [llength [glob -nocomplain $prepared/mixed/*]] >= 2}
set before [bytes many]
set other [glob -nocomplain $prepared/mixed/*]
proc tk_messageBox {args} { return ok }
charts::Remove $dir/many
#: test library.remove-2 {the prepared charts are gone, and the files of the person are the same}
check "removed, and its prepared charts are gone from the disk" {[until {[set_of many] eq "" && [glob -nocomplain -types {d} $prepared/many $prepared/.removing-*] eq ""}]}
check "the files of the person are the same" {[bytes many] eq $::before}
check "the other set still has its charts" {$::other ne "" && [glob -nocomplain $::prepared/mixed/*] eq $::other}

chart::Add [list $dir/many]
until {[now] eq "working"}
charts::Remove $dir/many
#: test library.remove-3 {Remove in the middle of the work leaves nothing}
check "removed in the middle of the work: nothing is left" {[until {[now] ni {reading working} && [glob -nocomplain -types {d} $prepared/many $prepared/.removing-*] eq ""}] && [set_of many] eq ""}

source [file join [file dirname [file normalize [info script]]] ../drive.tcl]
# With each set off, a press on "Your charts" in the card brings the chart back.
page::close
# The app asks for the chart in the middle only when a person sees the answer.
change::Mark chart 1
set chart [lsearch -inline [lookout::library charts] *US5OR2XF*]
set box [lsearch -exact [lookout::library charts] $chart]
lassign [lindex [lookout::library boxes] $box] west south east north
lookout::chart go [expr {($west + $east) / 2}] [expr {($south + $north) / 2}] -zoom 13
check "a chart of the set is in the middle" {[until {$::choose::here ne ""}]}
charts::Switch $dir/mixed 0
check "off: the middle has no chart, and the bar says why" {[until {$::choose::here eq ""}] && [choose::Said] eq "Your charts are off"}
choose::show
# The card rises out of the bar, and a person presses when it is up. With no window the clock jumps
# from timer to timer, and a chart at rest asks for no picture. So this wait asks for one each time.
check "the card is up" {[until {[update idletasks; winfo ismapped .goto.row.t0] && [winfo rooty .goto.row.t0] + [winfo height .goto.row.t0] <= [winfo rooty .bar] && ![motion::busy]} 3000]}
drive::click "Your charts" -in .goto
#: test library.off-1 {a press on "Your charts" turns the set on, and its chart is on the screen}
check "the press turns the set on, and the chart is on the screen" {[until {$::choose::here ne ""}] && [dict get [set_of mixed] on]}
exit [expr {$bad > 0}]

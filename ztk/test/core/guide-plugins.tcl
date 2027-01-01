# The two plugins of the page "Build your first plugin" with the real core, and no
# instruments: the test boat gives the position, and the ring is around it.
#     zig-out/bin/lookout test/core/guide-plugins.tcl
set argv ""
set here [file dirname [file normalize [info script]]]
source [file join $here ../../app/main.tcl]
start::close
set failed 0
proc check {what script {ms 15000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what: $::guest::stopped"; set ::failed 1; return }
        set ::tick 0; after 10 {set ::tick 1}; vwait ::tick
    }
    puts "ok $what"
}
set drawn {}
trace add execution guest::Drawn enter {apply {{cmd args} { dict set ::drawn [lindex $cmd 1] $cmd }}}
# As a person does: the file opens, and "Install" says yes to all rights.
proc install {name} {
    set path [file join $::here ../../plugins/tcl $name manifest.json]
    package::offer $path
    package::install $path
}
check "no position at the start" {expr {[dict get [lookout::boat position] state] ne "live"}}
install ring
check "the ring runs" {dict exists $guest::works org.example.ring}
after 1000 {set waited 1}; vwait waited
check "no ring with no position" {expr {![dict exists $drawn org.example.ring]}}
install test-boat
check "the boat has a position" {expr {[dict get [lookout::boat position] state] eq "live"}}
puts "   [lookout::boat position]"
check "the ring is there" {dict exists $drawn org.example.ring}
puts "   [string range [dict getdef $drawn org.example.ring {}] 0 160]"
set was [dict getdef $drawn org.example.ring {}]
check "it moves with the boat" {expr {[dict get $drawn org.example.ring] ne $was}}
guest::open org.example.ring
# One mile with 5 knots
check "the panel says 12 minutes" {expr {[dict exists $guest::running org.example.ring] && ![catch {[dict get $guest::running org.example.ring] eval {[winfo children .] cget -text}} said] && $said eq "The ring is 12 minutes away."}}
puts "   $said"
exit $failed

# The ring of the guide, in Zig and in Tcl, with the real core: how long each takes, and how
# much it holds. `plugins/make.sh plugins/ring` first. test/core/boat.sh starts it.
set argv ""
set here [file dirname [file normalize [info script]]]
source [file join $here ../../app/main.tcl]
start::close
proc wait {script {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { puts "FAILED: $script"; puts "  stopped: $::guest::stopped"; exit 1 }
        set ::tick 0; after 2 {set ::tick 1}; vwait ::tick
    }
}
proc rss {} { set f [open /proc/self/status]; set t [read $f]; close $f; regexp {VmRSS:\s+(\d+)} $t -> n; return $n }
wait {expr {[dict get [lookout::boat position] state] eq "live"}}
set drawn {}
trace add execution guest::Drawn leave {apply {{cmd args} { set id [lindex $cmd 1]; if {![dict exists $::drawn $id] && [string match *coord* [lindex $cmd 3]]} { dict set ::drawn $id [clock microseconds] } }}}
trace add execution guest::Drawn enter {apply {{cmd args} { dict set ::last [lindex $cmd 1] $cmd }}}
set last {}
foreach dir {ring tcl/ring} {
    set path [file join $here ../../plugins $dir manifest.json]
    set before [rss]
    set from [clock microseconds]
    lassign [package::read $path] plugin module
    set id [dict get $plugin id]
    foreach right [dict get $plugin rights] { guest::allow $id $right }
    package::Run [dict replace $plugin origin developer] $module
    wait {expr {[dict exists $last $id]}}
    puts "$dir: module [string length $module] bytes, first ring after [expr {([clock microseconds] - $from) / 1000.0}] ms"
    set t [dict get $guest::works $id]
    set one ""
    dict for {h w} [dict get $guest::watches $id] { if {[dict get $w part] eq "work" && [dict get $w kind] eq "boat"} { set one [dict get $w callback] } }
    foreach n {1 50} {
        set ::got ""
        thread::send -async $t [list time [list ztk::wasm::event $one] $n] ::got
        wait {expr {$got ne ""}}
        puts "   $n redraws: $got"
    }
    puts "   RSS +[expr {[rss] - $before}] kB"
    puts "   [string range [dict get $last $id] 0 200]"
}
exit

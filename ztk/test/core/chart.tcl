# lookout::chart with the real core and no display. The other tests use a
# stand-in for the core, so this one says if the two are the same.
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/chart.tcl
#
# With no display the clock of ztk does not run, so each step waits for its
# result and not for a time.

set failed 0

# Waits until SCRIPT gives true, 20 s at most.
proc until {name script} {
    set end [expr {[clock seconds] + 20}]
    while {![uplevel #0 [list expr $script]]} {
        if {[clock seconds] > $end} {
            puts "FAILED $name: view [lookout::chart view], state [lookout::chart state]"
            incr ::failed
            return
        }
        after 5 {incr ::tick}
        vwait ::tick
    }
    puts "ok $name"
}
proc near {a b {by 0.001}} { expr {$a ne "" && abs($a - $b) < $by} }
proc view {i} { lindex [lookout::chart view] $i }

set changes 0
bind . <<LookoutView>> {incr changes}

lookout::chart open {}
until "open with no charts" {[lookout::chart state] eq "open" && [lookout::chart scale] > 0}
lookout::chart go -124.4 42.8 -scale 50000
until "go to a scale" {[near [view 0] -124.4] && [near [lookout::chart scale] 50000 1]}
lookout::chart pin me -124.4 42.8
until "a pin in the middle" {[near [lindex [lookout::chart pins] 1 0] 512 1] && [near [lindex [lookout::chart pins] 1 1] 384 1]}
set got {}
lookout::chart place 512 384 -command {lappend got}
until "a place" {[lindex $got 0] eq "ok" && [near [lindex $got 1 0] -124.4] && [near [lindex $got 1 1] 42.8]}
set before [view 2]
lookout::chart zoom 1
until "zoom with an ease" {[near [view 2] [expr {$before + 1}]]}
lookout::chart zoom -1 -ease no
until "zoom with no ease" {[near [view 2] $before]}
lookout::chart rotate 612 384 512 484
until "rotate" {![near [view 3] 0]}
lookout::chart northup
until "north up" {[near [view 3] 0]}
lookout::chart follow on
until "follow waits for a boat" {[lookout::chart follow] eq "waiting"}
lookout::chart pan 100 0
until "a pan ends follow" {[lookout::chart follow] eq "off" && [view 0] < -124.4001}
set before [view 0]
lookout::chart fling 800 0
until "fling" {![near [view 0] $before 0.0001]}
until "the build ends" {![lookout::chart building]}
until "events came" {$changes > 5}
lookout::chart open /no/such.pmtiles
until "an open that fails" {[lookout::chart state] eq "failed {the chart did not open}"}
until "the old chart stays" {[lookout::chart pins] ne "" && [lookout::chart scale] > 0}
lookout::chart memory low
lookout::chart close
until "close" {[lookout::chart state] eq "none"}
exit [expr {$failed > 0}]

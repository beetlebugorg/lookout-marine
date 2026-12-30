# lookout::chart with the real core and no display. The other tests use a
# stand-in for the core, so this one says if the two are the same.
#
#   ZTK_HEADLESS=1 zig-out/bin/lookout test/core/chart.tcl
#   ZTK_HEADLESS=1 ZTK_SCALE=2 zig-out/bin/lookout test/core/chart.tcl 2
#
# The second one is a screen with two pixels for each point, and the 2 at the end
# checks that it is one. Run both.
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

# The chart hears the density of the screen from its widget.
lookout::view .view -width 1024 -height 768
pack .view
update
binary scan [string range [binary decode base64 [ztk::snapshot .view]] 16 19] I wide
until "[lindex [concat $argv 1] 0] pixels for each point" {$wide == [winfo width .view] * [lindex [concat $argv 1] 0] && [winfo width .view] == 1024 && [winfo height .view] == 768}

lookout::chart open {}
until "open with no charts" {[lookout::chart state] eq "open" && [lookout::chart scale] > 0}
lookout::chart go -124.4 42.8 -scale 50000
until "go to a scale" {[near [view 0] -124.4] && [near [view 1] 42.8] && [near [lookout::chart scale] 50000 1]}
#: test chart.go-9 {from a view of the whole world, a place far north with a scale is the right place}
lookout::chart go 0 0 -zoom 1 -ease no
until "the whole world" {[near [view 0] 0] && [view 2] < 3}
lookout::chart go -20 78 -scale 50000 -ease no
until "a place far north, from there" {[near [view 0] -20] && [near [view 1] 78] && [near [lookout::chart scale] 50000 1]}
lookout::chart go -124.4 42.8 -scale 50000
until "and back" {[near [view 0] -124.4] && [near [view 1] 42.8] && [near [lookout::chart scale] 50000 1]}
lookout::chart pin me -124.4 42.8
until "a pin in the middle" {[near [lindex [lookout::chart pins] 1 0] 512 1] && [near [lindex [lookout::chart pins] 1 1] 384 1]}
set got {}
lookout::chart place 512 384 -command {lappend got}
until "a place" {[lindex $got 0] eq "ok" && [near [lindex $got 1 0] -124.4] && [near [lindex $got 1 1] 42.8]}
# Places far from the middle, worked out here from the view and with no help of
# the core. A pin and a place can be wrong together, and then they agree.
#: test marker.drop-3 {the place of a point and the point of a place are right}
#: test hud.cross-12 {the position of a point is right on a sharp screen too}
proc by_hand {x y} {
    lassign [lookout::chart view] lon lat zoom
    set pi [expr {acos(-1)}]
    set world [expr {256 * 2 ** $zoom}]
    set down [expr {log(tan($pi / 4 + $lat * $pi / 360)) - ($y - 384) * 2 * $pi / $world}]
    list [expr {$lon + ($x - 512) * 360. / $world}] [expr {atan(sinh($down)) * 180 / $pi}]
}
foreach {x y} {100 90 900 700 512 40 30 384} {
    set by [by_hand $x $y]
    set got {}
    lookout::chart place $x $y -command {lappend got}
    lookout::chart pin me {*}$by
    until "the place of $x $y" {[lindex $got 0] eq "ok" && [near [lindex $got 1 0] [lindex $by 0] 1e-5] && [near [lindex $got 1 1] [lindex $by 1] 1e-5]}
    until "a pin at $x $y" {[near [lindex [lookout::chart pins] 1 0] $x .5] && [near [lindex [lookout::chart pins] 1 1] $y .5]}
}
lookout::chart pin me -124.4 42.8
set before [view 2]
lookout::chart zoom 1
until "zoom with an ease" {[near [view 2] [expr {$before + 1}]]}
lookout::chart zoom -1 -ease no
until "zoom with no ease" {[near [view 2] $before]}
lookout::chart rotate 612 384 512 484
until "rotate" {![near [view 3] 0]}
lookout::chart northup
until "north up" {[near [view 3] 0]}
# The point under the pointer stays, also when the compass turned the chart just now
# (lookout-marine#97).
lookout::chart pin under {*}[by_hand 300 200]
lookout::chart zoom 1 -at {300 200}
until "a zoom at the pointer after north up" {[near [view 2] [expr {$before + 1}]] && [near [lindex [lookout::chart pins] 3 0] 300 1] && [near [lindex [lookout::chart pins] 3 1] 200 1]}
lookout::chart zoom -1 -at {300 200} -ease no
until "and back" {[near [view 2] $before]}
lookout::chart unpin under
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

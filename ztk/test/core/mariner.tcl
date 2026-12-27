# The settings of the chart display on the real core: test/core/mariner.sh runs
# it. A setting that is on the chart must change its picture, and each one must
# be there after a new start of the app. Two are not on the chart: the core does
# nothing with `text-size` and `sounding-size` (notes in README.md).

lassign $argv chart step
wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1

proc wait {ms} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $what"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
# The picture, after it was the same for a while.
proc picture {} {
    set last ""
    set same 0
    while {$same < 12} {
        wait 20
        set new [ztk::snapshot .chart]
        if {$new eq $last && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    return $last
}
# Another value than the one of now, for each type.
proc other {name} {
    set i [lookout::mariner info $name]
    set v [dict get $i value]
    switch [dict get $i type] {
        switch { return [expr {!$v}] }
        choice { foreach x [concat [dict get $i values] und] { if {$x ne $v} { return $x } } }
        depth { return [expr {$v + 1.5}] }
        size { return 1.25 }
        date { return 20260715 }
    }
}

lookout::chart open [list $chart]
check "the chart opens" {[lookout::chart state] eq "open"}
if {$step eq "again"} {
    set wrong {}
    foreach name [lookout::mariner list] {
        set i [lookout::mariner info $name]
        if {[dict get $i value] eq [dict get $i default]} { lappend wrong $name }
    }
    #: test settings.live-2 {each setting is there after a new start}
    check "each setting is there after a new start" {$wrong eq ""}
    exit
}
puts "   [lookout::mariner get]"
puts "   languages: [lookout::mariner languages]"
lookout::chart fit
# Two steps in: at one, the chart has no soundings yet.
lookout::chart zoom 2 -ease no
set before [picture]
check "the same picture twice" {[picture] eq $before}
foreach {name value} {
    scheme night category base simple-symbols 1 boundaries plain shades 2 depth-unit feet
    safety-contour 2 soundings off names 0 light-descriptions 0 other-text 0 size 2 data-quality 1 meta-bounds 1
} {
    set old [lookout::mariner get $name]
    # A setting that is so already shows nothing new.
    if {$old eq $value} { set value [other $name] }
    lookout::mariner set $name $value
    check "$name $value is on the chart" {[picture] ne $before}
    lookout::mariner set $name $old
    check "$name $old is as before" {[picture] eq $before}
}
# Close in the chart hides nothing, so "far-out" has its test from far away.
lookout::chart fit
set before [picture]
lookout::mariner set far-out 1
check "far-out 1 is on the chart" {[picture] ne $before}
lookout::mariner set far-out 0
check "far-out 0 is as before" {[picture] eq $before}
foreach name [lookout::mariner list] { lookout::mariner set $name [other $name] }
check "all are set" {[picture] ne $before}
# An app with a window stays open at the end of a script.
exit

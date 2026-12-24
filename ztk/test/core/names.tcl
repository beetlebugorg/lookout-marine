# Names in Japanese on the real core: test/core/names.sh runs it. Names that the
# core cannot draw are not on the chart at all, so the two charts then have the
# same picture.

wm geometry . 800x600
lookout::view .chart
pack .chart -fill both -expand 1

# As app/screen.tcl does
source [file join [file dirname [info script]] ../../app/chart/font.tcl]
bind . <<LookoutChart>> font::Choose
bind . <<LookoutMariner>> font::Choose

proc wait {ms} { set ::tick 0; after 20 {set ::tick 1}; vwait ::tick }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 60000}]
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
    while {$same < 25} {
        wait 20
        set new [ztk::snapshot .chart]
        if {$new eq $last && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    return $last
}

lookout::mariner set language und
foreach cell $argv {
    lookout::library prepare $cell
    check "the chart is ready" {[lookout::library progress] ne "" && [dict get [lookout::library progress] state] eq "done" && [dict get [lookout::library progress] path] eq $::cell}
    check "it is on the list" {[llength [lookout::library charts]] == [array size ::pictures] + 1}
    foreach c [lookout::library charts] { if {$c ni [array names pictures]} { set chart $c } }
    lookout::chart open [list $chart]
    check "it opens" {[lookout::chart state] eq "open"}
    check "it has national names" {[lookout::mariner languages] eq "und"}
    lookout::chart go -76.4767 38.9763 -zoom 14
    set pictures($chart) [picture]
}
check "there are two charts" {[array size ::pictures] == 2}
lassign [array names pictures] a b
#: test settings.fallback-font-3 {names in Japanese change the picture of the chart}
check "the names are on the chart" {$::pictures($::a) ne $::pictures($::b)}
exit

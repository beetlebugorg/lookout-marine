# The same places, drawn from the prepared charts and then from the files of the office.
# The pictures have to be the same in each point, and so has what lies under a tap:
#     zig-out/bin/lookout test/core/same.tcl FOLDER OUT ?PLACES?
# PLACES is a list of LON LAT SCALE. With none it takes the middle, a corner, and an
# edge of the first charts, at the scale of the chart, closer, and far away. Two
# pictures that are not the same go to the folder OUT, which begins empty.
#
# A chart that is prepared goes on to draw with the switch on. So the folder has two
# names here, and only one of them is prepared.
#
# A view depends a little on the views before it, and on which tile came first: a name
# moves by a part of a point. So the charts open anew at each place, and a place gets a
# few tries until one picture is the same. With none it is still right when only a few
# points have another shade, as at the edge of a symbol. A symbol, a number, or a line that
# is missing gives a step of 100 and more.
lassign $argv what out places
set bad 0
proc real {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { after 5 {set ::tick 1}; vwait ::tick } }
proc until {what script {ms 7200000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 $script]} {
        if {[clock milliseconds] > $end} { puts "FAILED no $what: [lookout::chart state], [lookout::library progress]"; exit 1 }
        real 20
    }
}
proc charts {live} {
    lookout::library from-files $live
    foreach s [lookout::library list] { lookout::library remove [dict get $s path] }
    until "empty list" {expr {[lookout::library list] eq ""}}
    set t [clock milliseconds]
    lookout::library prepare $::out/[expr {$live ? "live" : "prepared"}]
    if {!$live} { until "prepared charts" {expr {[lindex [dict get [lookout::library progress] state] 0] in {done failed}}} }
    set ::end [expr {$live ? "*.000" : "*.pmtiles"}]
    until "charts" {expr {[lookout::library charts] ne "" && [llength [lsearch -all [lookout::library charts] $::end]] == [llength [lookout::library charts]]}}
    # A chart has to be open before it can go to a place.
    lookout::chart open [lookout::library charts]
    until "open chart" {expr {[lindex [lookout::chart state] 0] eq "open"}}
    puts "[llength [lookout::library charts]] charts [expr {$live ? "from their files" : "prepared"}] after [expr {[clock milliseconds] - $t}] ms"
}
proc picture {lon lat scale} {
    lookout::chart go $lon $lat -scale $scale -ease 0
    real 200
    lookout::chart open [lookout::library charts]
    until "open chart" {expr {[lindex [lookout::chart state] 0] eq "open"}}
    set was ""
    for {set i 0} {$i < 100} {incr i} {
        until "picture" {expr {![lookout::chart building] && ![lookout::chart waiting]}} 600000
        set now [ztk::snapshot .chart]
        if {$now eq $was} { return $now }
        set was $now
        real 300
    }
    puts "FAILED the picture never rests"
    exit 1
}
# How many points differ, and by how much at most, of 255
proc apart {a b} {
    foreach v {a b} { image create photo ::shot$v -data [set $v] }
    set n 0
    set most 0
    foreach r [::shota data] s [::shotb data] {
        if {$r eq $s} continue
        foreach p $r q $s {
            if {$p eq $q} continue
            incr n
            scan $p #%2x%2x%2x x y z
            scan $q #%2x%2x%2x u v w
            set most [expr {max($most, abs($x - $u), abs($y - $v), abs($z - $w))}]
        }
    }
    image delete ::shota ::shotb
    list $n $most
}
proc under {lon lat} {
    set ::got ""
    lookout::pick at $lon $lat -command {apply {{state value args} { set ::got [list $state $value] }}}
    until "answer of a tap" {expr {$::got ne ""}} 60000
    lsort [lindex $::got 1]
}
if {[file exists $out]} { puts "FAILED $out is there already"; exit 1 }
file mkdir $out
foreach name {live prepared} { file link -symbolic $out/$name [file normalize $what] }
wm geometry . 700x700
lookout::view .chart
pack .chart -fill both -expand 1
update
if {$places eq ""} {
    charts 1
    foreach box [lrange [lookout::library boxes] 0 5] {
        if {$box eq ""} continue
        lassign $box west south east north
        set wide [expr {($east - $west) * 111320 * cos(($south + $north) * 0.00872665)}]
        # So much of the chart fills the window at the first scale.
        set fits [expr {$wide / (700 * 0.0002645)}]
        set x [expr {($west + $east) / 2}]
        set y [expr {($south + $north) / 2}]
        lappend places $x $y $fits  $x $y [expr {$fits / 6}]  $x $y [expr {$fits * 8}]  $west $south [expr {$fits / 4}]  $east $y [expr {$fits / 4}]
    }
}
charts 0
set seen {}
foreach {lon lat scale} $places { lappend seen [picture $lon $lat $scale] [under $lon $lat] }
charts 1
set n 0
foreach {lon lat scale} $places {picture things} $seen {
    set at "place $n: $lon $lat 1:[format %.0f $scale]"
    for {set try 1} {$try <= 8} {incr try} { if {[set now [picture $lon $lat $scale]] eq $picture} break }
    if {$try > 8} {
        lassign [apart $picture $now] points step
        set right [expr {$points <= 1000 && $step <= 48}]
        if {!$right} { incr bad }
        puts "[expr {$right ? "note:" : "FAILED"}] $at has another picture, $points points by at most $step"
        foreach {way p} [list prepared $picture live $now] { set f [open $out/$n-$way.png wb]; puts -nonewline $f [binary decode base64 $p]; close $f }
    }
    set mine [under $lon $lat]
    if {$mine ne $things} { incr bad; puts "FAILED $at has other things under a tap: [llength $things] prepared, [llength $mine] from the file" }
    puts "$at, $try, [llength $mine] things"
    incr n
}
puts "[expr {$bad ? "$bad are not the same" : "ok the same picture and the same taps"}], $n places"
exit [expr {$bad > 0}]

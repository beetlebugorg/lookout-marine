# The online charts with the real core, the loader, and the map service of
# online.py in DIR. online.sh starts it two times: the second is the next start.
lassign $argv dir start
set argv ""
set f [open $dir/port]
set server http://127.0.0.1:[read $f]
close $f
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
# The clock with no screen jumps from timer to timer, so 30 seconds are over
# before a file is here.
set net::quiet 1000000000
set bad 0
proc check {name script} {
    if {[catch {uplevel #0 [list expr $script]} out] || !$out} { incr ::bad; puts "FAIL $name: $out [lookout::online state] $net::wants" } else { puts "ok $name" }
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
proc S {key} { dict getdef [lookout::online state] $key "" }
proc turn {name on} { if {$on} { close [open $::dir/$name w] } else { file delete $::dir/$name } }
# {CONNECTION PATH ...}
proc asked {} { if {![file exists $::dir/log]} return; set f [open $::dir/log]; set out [read $f]; close $f; return $out }
proc tiles {} { lsearch -all -inline [asked] /t/* }
proc forget {} { file delete $::dir/log }
proc picture {url} { set ::got ""; lookout::online picture $url -76.48 38.97 9 168 126 -command {apply {{ok answer} { set ::got [lindex $answer 0]; set ::bytes [lindex $answer 1] }}}; until {$::got ne ""}; return $::got }
start::close
until {[lookout::online state] ne ""}

if {$start eq "first"} {
    check "at the start: the chart of Lookout" {[S active] eq "" && [S links] eq ""}

    # The loader
    proc loads {path} { set ::end ""; net::small x $::server$path {apply {{bytes status} { set ::got $bytes; set ::end $status }}}; until {$::end ne ""}; return $::end }
    check "a small file, one that moved, and one that is not there" {[loads /satellite/tiles.json] == 200 && [string match *Satellite* $got] && [loads /satellite/moved.json] == 200 && [string match *Satellite* $got] && [loads /gone] == 404 && $got eq ""}
    set net::quiet 300
    turn slow 1
    check "no answer in time" {[loads /t/1/1/1.png] == 0 && [dict size $net::crew] == 0}
    set net::quiet 1000000000
    turn slow 0
    forget
    set n 0
    for {set i 0} {$i < 60} {incr i} { net::small $i $server/t/9/$i/1.png {apply {{bytes status} { incr ::n [expr {$status == 200 && [string length $bytes] > 100}] }}} }
    check "60 tiles come over at most 6 connections" {[until {$n == 60}] && [llength [lsort -unique [dict keys [asked]]]] <= 6 && [dict size $net::crew] <= 6}
    set n 0
    for {set i 0} {$i < 60} {incr i} { net::small $i $server/t/9/$i/1.png {apply {{args} { incr ::n }}} }
    net::drop
    until 0 300
    check "nobody needs them: no answer, and the queue is empty" {$n == 0 && $net::queue eq "" && $net::wants eq ""}

    # A chart
    page::open Charts
    page::go Shown
    page::go "Add online"
    set online::link $server/gone.json
    online::Go
    check "a wrong link: a reason, and no chart" {[until {[S problem] ne "" && ![S busy]}] && [S links] eq "" && [page::at] eq "Add online"}
    puts "   it says: [S problem]"
    forget
    set online::link " $server/style.json "
    online::Go
    check "a style: it shows, and the page goes back" {[until {[S active] eq "$server/style.json"}] && [S problem] eq "" && [dict get [S links] $server/style.json] eq "Harbor map" && [until {[page::at] eq "Shown"}]}
    check "the credit is on the chart, with no HTML" {[S credit] eq "© The mappers" && [.credit cget -text] eq "© The mappers"}
    lookout::chart go -76.48 38.97 -zoom 12
    check "the tiles come" {[until {[llength [tiles]] > 4}]}
    online::Select $server/satellite/moved.json
    check "a TileJSON that moved" {[until {[S active] eq "$server/satellite/moved.json"}] && [dict get [S links] $server/satellite/moved.json] eq "Satellite"}
    check "a picture of the one that does not show" {[until {[picture $server/style.json] eq "ready"}] && [string range $bytes 0 14] eq "P6 168 126 255\n" && [string length $bytes] == 15 + 168 * 126 * 3}
    # A press on the row of the first one
    online::Select $server/style.json
    check "back to the first one" {[until {[S active] eq "$server/style.json"}]}

    # A chart from the network that names files of this device
    set spied {}
    trace add execution open enter {apply {{call op} { if {[string match */secret/* $call]} { lappend ::spied $call } }}}
    set named {}
    trace add execution online::Load enter {apply {{call op} { if {[lindex $call 2 0] eq "get" && [string match file:* [lindex $call 2 2]]} { lappend ::named [lindex $call 2 3] } }}}
    online::Select $server/spy.json
    check "a chart from the network reads no file here" {[until {[S active] eq "$server/spy.json"}] && ![until {1 in $named} 1500] && $spied eq ""}
    lookout::online remove $server/spy.json
    check "removed: the chart of Lookout shows" {[until {[S active] eq ""}] && ![dict exists [S links] $server/spy.json] && [until {[.credit cget -text] eq ""}]}

    # A file of this device
    set f [open "$dir/my chart.json" w]
    puts $f [string map [list SERVER $server] {{"version": 8, "name": "Mine", "sources": {"a": {"type": "raster", "tiles": ["SERVER/t/{z}/{x}/{y}.png"], "tileSize": 256}}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}}]
    close $f
    lookout::online add "$dir/my chart.json"
    check "a style from a file" {[until {[S active] ne ""}] && [dict values [S links]] eq {{Harbor map} Satellite Mine}}

    # The core needs no tile of a chart that does not show any more.
    lookout::online select $server/style.json
    until {[S active] eq "$server/style.json"}
    until {$net::wants eq ""}
    turn slow 1
    lookout::chart go 10 54 -zoom 13
    until {[dict size $net::wants] > 10}
    set old [dict keys $net::wants]
    lookout::online select
    check "another chart: the tiles that wait are dropped" {[llength $old] > 10 && [until {![llength [lmap id $old { if {![dict exists $net::wants $id]} continue; set id }]]} 1000]}
    lookout::online select $server/style.json
    until {[S active] eq "$server/style.json"}
    turn slow 0
} else {
    check "the next start shows the same chart" {[until {[S active] eq "$server/style.json"}] && [dict values [S links]] eq {{Harbor map} Satellite Mine} && [until {[.credit cget -text] eq "© The mappers"}]}
    lookout::online select
    check "the chart of Lookout again" {[until {[S active] eq ""}] && [until {[.credit cget -text] eq ""}]}
}
puts [expr {$bad ? "$bad failed" : "$start: all passed"}]
exit $bad

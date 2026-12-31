# The online charts with the real core, the loader, and the map service of
# online.py in DIR. online.sh starts it four times: the second is the next start,
# the third has CHART open too, and the fourth has no service any more.
lassign $argv dir start chart
set argv ""
set f [open $dir/port]
set server http://127.0.0.1:[read $f]
close $f
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
# A press on a chart that Lookout offers asks its service. Here this server gets those
# requests, and never the true one.
set net::instead [list https://tiles.openwaters.io/seamap/ $server/ https://tiles.openwaters.io $server]
# The clock with no screen jumps from timer to timer, so 30 seconds are over
# before a file is here.
set net::quiet 1000000000
set kept::patience 1000000000
set bad 0
proc check {name script} {
    if {[catch {uplevel #0 [list expr $script]} out] || !$out} { incr ::bad; puts "FAIL $name: $out [lookout::online state]"
        puts "    asked now: [lmap w [dict values $net::wants] { lindex $w 0 }]"
        puts "    rests: $kept::resting, first: $kept::first, held: [dict map {host calls} $kept::held { llength $calls }], down: $kept::down, threads: [dict size $net::crew]"
    } else { puts "ok $name" }
}
proc until {script {ms 25000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} {
        if {[uplevel #0 [list expr $script]]} { return 1 }
        after 10 { set ::tick 1 }
        vwait ::tick
    }
    # One turn of a debug build can take longer than the time.
    return [expr {[uplevel #0 [list expr $script]] ? 1 : 0}]
}
proc S {key} { dict getdef [lookout::online state] $key "" }
proc turn {name on} { if {$on} { close [open $::dir/$name w] } else { file delete $::dir/$name } }
# {CONNECTION PATH ...}
proc asked {} { if {![file exists $::dir/log]} return; set f [open $::dir/log]; set out [read $f]; close $f; return $out }
proc tiles {} { lsearch -all -inline [asked] /t/* }
proc forget {} { file delete $::dir/log }
proc picture {url {lon -76.48}} { set ::got ""; lookout::online picture $url $lon 38.97 9 168 126 -command {apply {{ok answer} { set ::got [lindex $answer 0]; set ::bytes [lindex $answer 1] }}}; until {$::got ne ""}; return $::got }
# At its start the core says that it needs no file. That would also drop the
# files of this script, so wait for it.
set cleared 0
trace add execution net::drop enter {apply {{args} { set ::cleared 1 }}}
start::close
until {[lookout::online state] ne "" && $cleared}

if {$start eq "first"} {
    check "at the start: the chart of Lookout" {[S active] eq "" && [S links] eq ""}

    # The loader
    proc loads {path} { loads2 $::server$path }
    proc loads2 {url} { set ::end ""; net::small x $url {apply {{bytes status} { set ::got $bytes; set ::end $status }}}; until {$::end ne ""}; return $::end }
    check "a small file, one that moved, and one that is not there" {[loads /satellite/tiles.json] == 200 && [string match *Satellite* $got] && [loads /satellite/moved.json] == 200 && [string match *Satellite* $got] && [loads /gone] == 404 && $got eq ""}
    check "an address in capitals that moved" {[loads2 [string map {http:// HTTP://} $server]/satellite/moved.json] == 200 && [string match *Satellite* $got]}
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
    check "nobody needs them: no answer, and the queue is empty" {[until {$net::queue eq ""}] && $n == 0 && $net::queue eq "" && $net::wants eq ""}

    # A service that does not answer
    turn stuck 1
    for {set i 0} {$i < 30} {incr i} { net::small $i $server/t/9/$i/1.png {apply {{args} {}}} }
    until 0 200
    set other [string map {127.0.0.1 localhost} $server]
    # The start of a worker takes 2.5 seconds in a debug build, and 9 on a busy computer. The
    # dead service gives no answer in all that time.
    proc soon {url} { set ::end ""; net::small x $url {apply {{bytes status} { set ::end $status }}}; expr {[until {$::end ne ""} 30000] && $::end == 200} }
    check "a dead service does not stop another one" {[soon $other/satellite/tiles.json] && [llength $net::queue] == 24}
    net::drop
    check "nobody needs its files: it can load others at once" {[soon $server/satellite/tiles.json]}
    turn stuck 0

    source [file join [file dirname [info script]] kept.tcl]

    # Lookout has its own pictures of the two charts that it offers, so nobody hears of a
    # person who only looks at the pages. The log has what came to this server in their place.
    set offered [dict keys $online::known]
    # The places that show the pictures, and what each one asked for
    proc look {} {
        set out {}
        forget
        page::open Charts
        page::go Shown
        until 0 2000
        if {[page::at] ne "Shown" || [asked] ne ""} { lappend out Shown [asked] }
        foreach url $::offered {
            forget
            page::go Online $url
            until 0 2000
            if {[page::at] ne "Online" || [asked] ne ""} { lappend out $url [asked] }
            page::back
        }
        page::close
        # A star is no choice of a chart either.
        set ids [lmap c [choose::all] { if {[dict getdef $c url ""] ni $::offered} continue; dict get $c id }]
        foreach id $ids { choose::star $id 1 }
        forget
        choose::show
        until 0 2000
        if {![choose::shown] || [asked] ne ""} { lappend out card [asked] }
        goto::close
        foreach id $ids { choose::star $id 0 }
        if {$out ne ""} { puts "   asked: $out" }
        return $out
    }
    check "nobody is asked before a person chooses an offered chart" {[look] eq ""}
    forget
    online::Select [lindex $offered 0]
    check "a press on one asks its service, and it shows" {[until {[S active] eq [lindex $offered 0]}] && [asked] ne ""}
    lookout::online select
    until {[S active] eq "" && $net::wants eq ""}
    # A new place, so no picture is here already
    lookout::chart go 20 40 -zoom 9
    check "nor when a person chose one and went back" {[dict exists [S links] [lindex $offered 0]] && [look] eq ""}
    lookout::online remove [lindex $offered 0]
    until {[S links] eq ""}
    forget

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

    # Many styles use one name for their source, and each has its own tiles.
    # The core keeps a picture for its place, so each one is for a new place.
    proc shown {lon} {
        if {[picture [S active] $lon] ne "ready"} { return none }
        binary scan [string range $::bytes end-2999 end] cu* all
        set n 0
        foreach {r - -} $all { incr n [expr {$r > 130}] }
        expr {$n > 900 ? "red" : $n < 100 ? "blue" : "both $n"}
    }
    set seen {}
    set place 0
    foreach {name color} {red red style blue red red style blue} {
        online::Select $server/$name.json
        until {[S active] eq "$server/$name.json"}
        incr place 5
        until {[set now [shown $place]] ne "none"}
        lappend seen [expr {$now eq $color}]
    }
    check "another chart with the same names in it shows its own tiles" {$seen eq {1 1 1 1}}
    lookout::online remove $server/red.json

    # The points of the colors in COLORS, and the height of each patch of the last one
    proc paint {colors} {
        set photo [image create photo -data [ztk::snapshot .chart]]
        set rows [$photo data]
        image delete $photo
        foreach c $colors { set n($c) 0 }
        set high 0
        set run 0
        foreach row $rows {
            foreach c $colors { incr n($c) [set some [llength [lsearch -all -exact $row $c]]] }
            if {$some} { incr run } else { set run 0 }
            set high [expr {max($high, $run)}]
        }
        list {*}[lmap c $colors { set n($c) }] $high
    }
    online::Select $server/signs.json
    until {[S active] eq "$server/signs.json"}
    lookout::chart go 10 54 -zoom 12
    check "a chart with signs: buoys, piles, borders, and names" {[until {[tcl::mathop::> [tcl::mathfunc::min {*}[lrange [set ::painted [paint {#ff0000 #0000ff #000000 #00ff00}]] 0 3]] 100]}]}
    # A capital has 0.71 of the 48 points of its text. With letters of another
    # size it was 45 points high.
    check "its names have the size of the style" {[until {[set ::high [lindex [paint {#00ff00}] end]] >= 31 && $high <= 36}]}
    puts "   $painted $high"
    lookout::online remove $server/signs.json

    # The small pictures of the page "Favorites" ask the services too, also the one that rests.
    page::close
    online::Select $server/broken.json
    check "tiles that do not come: the app says so" {[until {[string match "Parts of this chart are missing*" [.credit cget -text]]}]}
    online::Select $server/style.json
    check "and no longer, with a chart that comes" {[until {[.credit cget -text] eq "© The mappers"}]}
    lookout::online remove $server/broken.json
    # One hole between tiles that come. It stays, so the line stays too.
    online::Select $server/gap.json
    check "one tile that does not come: the app says so" {[until {[string match "Parts of this chart are missing*" [.credit cget -text]]}]}
    check "and it says so for as long as the hole is there" {![until {![string match "Parts of this chart are missing*" [.credit cget -text]]} 2000]}
    # Two services: one wants a rest, and the chart of the other one has a hole.
    set other [string map {127.0.0.1 localhost} $server]
    online::Select $server/rest.json
    check "a service that wants a rest: the app says so" {[until {[string match "*its service is busy*" [.credit cget -text]]}]}
    # The chart asks for a part that failed again by itself, after 1, 2, 4 seconds and so on. So
    # the log of the service does not say who asked, and the test looks at the app.
    set reads {}
    trace add execution ::lookout::online enter {apply {{call op} { if {[lindex $call 1] eq "refresh"} { lappend ::reads [lindex $call 2] } }}}
    proc over {} { set ::reads {}; dict set kept::resting [net::Host $::server] 1; kept::Back [net::Host $::server]; return $::reads }
    check "the rest is over: the app reads its own chart again" {[over] eq "$server/rest.json"}
    check "and it wants another rest" {[until {[kept::Rests $server/x]}]}
    online::Select $other/gap.json
    check "the chart of another service: the app says no word of the rest" {[until {[S active] eq "$other/gap.json" && [string match "*no answer from its service*" [.credit cget -text]]}] && [kept::Rests $server/x]}
    check "the rest is over: the app does not read the chart of the other service again" {[over] eq ""}
    online::Select $server/style.json
    until {[S active] eq "$server/style.json"}
    foreach link [list $server/gap.json $server/rest.json $other/gap.json] { lookout::online remove $link }
    set kept::resting {}

    # A map has room for some sources only, and a chart that goes gives its place back.
    set seen {}
    for {set i 0} {$i < 12} {incr i} {
        set link $server/n$i.json
        set added [S added]
        online::Select $link
        # A link that failed has its words at once, so the test does not wait for it.
        until {[S active] eq $link || [S added] > $added && ![S busy] && [S problem] ne ""} 30000
        lappend seen [expr {[S active] eq $link}]
        lookout::online remove $link
    }
    online::Select $server/many.json
    check "a chart with more sources than a map holds has its own words" {[until {[S problem] ne ""}] && [S problem] eq "That chart has too many sources of data." && [S active] eq ""}
    lookout::online remove $server/many.json
    check "12 charts, each with another name in it" {0 ni $seen}
    online::Select $server/style.json
    until {[S active] eq "$server/style.json"}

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

    # The core needs no tile of a chart that does not show any more. The map asks
    # for zoom 13, and a small picture of a chart for zoom 9.
    proc waits {} { lsearch -all -inline -not -glob [lmap w [dict values $net::wants] { lindex $w 0 }] */t/9/* }
    lookout::online select $server/style.json
    until {[S active] eq "$server/style.json"}
    until {$net::wants eq ""}
    turn slow 1
    lookout::chart go 10 54 -zoom 13
    until {[llength [waits]] > 10}
    set old [waits]
    lookout::online select
    check "another chart: the tiles that wait are dropped" {[llength $old] > 10 && [until {[waits] eq ""} 4000]}
    lookout::online select $server/style.json
    until {[S active] eq "$server/style.json"}
    turn slow 0
} elseif {$start eq "beside"} {
    # A person has charts, and their sources stay in the map beside those of the online one.
    lookout::online select
    until {[S active] eq ""}
    chart::Show [list $chart]
    check "a chart of this device is open" {[until {[lindex [lookout::chart state] 0] eq "open" && ![lookout::chart building]}]}
    foreach name {six style six} {
        online::Select $server/$name.json
        check "$name beside it" {[until {[S active] eq "$server/$name.json" && ![S busy]}] && [S problem] eq ""}
    }
    lookout::chart go -76.48 38.97 -zoom 12
    forget
    check "and its tiles come" {[until {[llength [tiles]] > 4}]}
    lookout::online select
    check "the chart of this device again" {[until {[S active] eq ""}] && [until {[lindex [lookout::chart state] 0] eq "open"}]}
    check "a picture of the online chart, for the start with no service" {[until {[picture $server/style.json] eq "ready"}]}
} elseif {$start eq "away"} {
    # The service is gone.
    online::Select $server/style.json
    check "with no network the chart still shows" {[until {[S active] eq "$server/style.json"}]}
    check "and its tiles that stayed here" {[until {[picture $server/style.json] eq "ready"}] && [string length $bytes] > 1000}
    page::open Charts
    check "the page knows how much is here" {[until {$kept::room ni {"" 0}}]}
} else {
    check "the next start shows the same chart" {[until {[S active] eq "$server/style.json"}] && [dict values [S links]] eq {{Harbor map} Satellite Mine} && [until {[.credit cget -text] eq "© The mappers"}]}
    lookout::online select
    check "the chart of Lookout again" {[until {[S active] eq ""}] && [until {[.credit cget -text] eq ""}]}
}
puts [expr {$bad ? "$bad failed" : "$start: all passed"}]
exit $bad

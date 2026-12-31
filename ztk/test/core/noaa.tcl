# The page of the waters with the real core, the loader, and the server of
# noaa.py in DIR. noaa.sh starts it once for each START: `first` and `again` are
# two days of one device, and `cut`, `goes-on`, and `stays` are another device,
# where the app is killed two times.
lassign $argv dir start
set argv ""
set f [open $dir/port]
set server http://127.0.0.1:[read $f]
close $f
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set net::instead [list https://www.charts.noaa.gov $server]
# The clock with no screen jumps from timer to timer, so 30 seconds are over
# before a file is here.
set net::quiet 1000000000
set bad 0
proc check {name script} {
    if {[catch {uplevel #0 [list expr $script]} out] || !$out} { incr ::bad; puts "FAIL $name: $out [lookout::noaa state] [lookout::library list]" } else { puts "ok $name" }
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
proc S {key} { dict getdef [lookout::noaa state] $key "" }
proc water {id} { dict get [lookout::noaa state] waters $id }
proc turn {name on} { if {$on} { close [open $::dir/$name w] } else { file delete $::dir/$name } }
proc asked {} { if {![file exists $::dir/log]} return; set f [open $::dir/log]; set out [read $f]; close $f; lmap p $out { file tail $p } }
proc forget {} { file delete $::dir/log }
proc choose {args} {
    foreach r [lookout::noaa regions] { set id [dict get $r id]; if {($id in $args) != ($id in $noaa::picked)} { noaa::Pick $id [expr {$id in $args}] } }
    until {[lindex $noaa::cost 0] eq $noaa::picked && [llength $noaa::cost] == 2}
    lindex $noaa::cost 1
}
# A Mac has the charts of NOAA in the documents of the person.
set store $dir/home/[expr {[tk windowingsystem] eq "aqua" ? "Documents/Charts" : "data/lookout-marine/downloads"}]
proc cells {} { lsort [lmap p [glob -nocomplain -directory $::store/NOAA -types d */US* US*] { file tail $p }] }
proc on_chart {} { lsort [lmap c [lookout::library charts] { file rootname [file tail $c] }] }
# How many points of the chart have the violet of the place of a better chart
proc violet {} {
    image create photo shot -data [ztk::snapshot .chart]
    set n 0
    foreach row [shot data] {
        foreach c $row {
            scan $c #%2x%2x%2x r g b
            if {$b > $r + 35 && $r > $g + 20} { incr n }
        }
    }
    image delete shot
    return $n
}
proc tk_messageBox {args} { return ok }
# The end with no warning, as from the system: noaa.sh kills the app when it sees
# the file.
proc die {} {
    if {$::bad} { puts "$::bad failed"; exit 1 }
    turn kill 1
    until 0 20000
    puts "FAIL: nobody killed it"
    exit 1
}
start::close
until {[lookout::noaa state] ne ""}

if {$start eq "cut"} {
    # A first download, and the app is killed in the middle of it. `slow` never
    # ends the third file.
    turn slow 1
    noaa::open
    check "a list to choose from" {[until {[S catalog]}]}
    choose d5 d7
    noaa::Get
    noaa::Agree
    check "two charts came, the third is on its way" {[until {[S work] eq "running" && [S done] == 2}] && [S total] == 3}
    die
} elseif {$start eq "goes-on"} {
    # noaa.sh has turned `slow` off, and nobody presses a thing.
    check "the page has the waters of the choice" {[until {[dict get [water d5] chosen]}] && [noaa::open; set noaa::picked] eq {d5 d7}}
    page::close
    check "the rest loads by itself, and only the rest" {[until {[S work] eq "done"}] && [lsearch -all -inline [asked] *.zip] eq "US4TE3W0.zip"}
    check "all three are on the chart" {[until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9}}] && [cells] eq {US3CU1EF US4TE3W0 US4TE9X9}}
    check "nothing half is left" {[glob -nocomplain -directory $store *.new NOAA/*.part] eq ""}
    # The place, with one move and then no frame that would write it
    check "a chart is open" {[until {[lindex [lookout::chart state] 0] eq "open"}]}
    until 0 4000
    lookout::chart go -76.25 35.5 -zoom 9.5
    until 0 500
    lookout::chart go -76.5 35.25 -zoom 10.5
    # A slow computer draws few pictures, and then the way there takes longer.
    check "the chart is at the place" {[until {[lmap v [lrange [lookout::chart view] 0 2] { format %.3f $v }] eq {-76.500 35.250 10.500}} 60000]}
    until 0 6000
    die
} elseif {$start eq "stays"} {
    check "the place is the one of the kill" {[until {[lindex [lookout::chart state] 0] eq "open"}] && [until {[lmap v [lrange [lookout::chart view] 0 2] { format %.3f $v }] eq {-76.500 35.250 10.500}} 5000]}
    until 0 1000
    check "it asks for no chart again" {[lsearch -all -inline [asked] *.zip] eq ""}
} elseif {$start eq "looks"} {
    proc zips {} { lsort [lsearch -all -inline [asked] *.zip] }
    until {[lindex [lookout::chart state] 0] eq "open"}
    lookout::chart go -76.5 35.25 -zoom 12
    until 0 1500
    check "nothing loads by itself before a person says yes" {[asked] eq ""}
    noaa::open
    looks::Turn 1
    check "the rules come first" {[page::at] eq "Terms" && ![S looks]}
    noaa::Agree
    check "the switch is on, and no water is chosen" {[until {[S looks]}] && [noaa::Chosen [lookout::noaa state]] eq ""}
    page::close
    check "the charts of the view come, are made, and are on the chart" {[until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9} && [S look] eq "done"} 60000]}
    check "nothing is missing there, and each file came one time" {[S lacks] == 0 && [zips] eq {US3CU1EF.zip US4TE3W0.zip US4TE9X9.zip}}
    until 0 2000
    check "the place of the map stays" {[lmap v [lrange [lookout::chart view] 0 2] { format %.2f $v }] eq {-76.50 35.25 12.00}}

    # Another place, with no network first
    forget
    turn down 1
    lookout::chart go -123.5 45.5 -zoom 12
    check "with no network it says so, and the charts stay" {[until {[S look] eq "network"}] && [S lacks] == 1 && [S again] > 0 && [llength [on_chart]] == 3}
    check "inside of the place of a better chart, the words are there" {[until {[violet] > 20}]}
    lookout::chart go -124 45.5 -zoom 12
    check "at its edge the line is there too" {[until {[violet] > 500}]}
    turn down 0
    check "it tries again by itself, and nobody touches a thing" {[until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9 US5OR2XF}} 60000] && [until {[S look] eq "done"}]}
    check "the line goes when the chart is here" {[until {[violet] == 0}]}
} elseif {$start eq "looked"} {
    turn new 1
    check "the switch is on after a start" {[until {[lindex [lookout::chart state] 0] eq "open"}] && [S looks]}
    until 0 3000
    check "what is here does not come again" {[lsearch -all -inline [asked] *.zip] eq ""}
    lookout::noaa refresh
    check "a new edition loads by itself" {[until {[lsearch -all -inline [asked] *.zip] eq "US4TE3W0.zip"}]}
    until {[S look] eq "done"} 30000
    lookout::noaa looks 0
    check "the switch turns it off" {[until {![S looks] && [S look] eq "off"}]}
    turn new 0
} elseif {$start in {stop fails}} {
    noaa::open
    until {[S catalog]}
    choose d5
    noaa::Get
    noaa::Agree
    until {[S work] eq "done"}
    page::close
    # The app goes to its new charts by itself, so the test goes to its place after that:
    # `chart::place` is the place that the app still has to go to.
    until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9} && [lindex [lookout::chart state] 0] eq "open" && $::chart::place eq ""}
    proc there {} { expr {[lmap v [lrange [lookout::chart view] 0 2] { format %.2f $v }] eq {-81.45 23.95 12.00}} }
    for {set i 0} {$i < 10 && ![there]} {incr i} {
        lookout::chart go -81.45 23.95 -zoom 12
        until {[there]} 3000
        until 0 2000
    }
    check "the map is at the place" {[there]}
    proc Depth {status value args} { set ::depth [list $status [lmap x $value { dict getdef $x title "" }]] }
    # The names of what lies in the middle of the screen
    proc depth {} {
        set ::depth ""
        lookout::pick at {*}[lrange [lookout::chart view] 0 1] -command Depth
        until {$::depth ne ""} 5000
        return [lindex $::depth 1]
    }
    proc whole {} { until {![lookout::chart building] && [lookout::chart waiting] == 0}; until 0 1500; ztk::snapshot .chart }
    check "the chart is on the screen" {[until {"914.4 m\u20131828.8 m" in [depth]}]}
    set before [whole]

    # Both have a new edition. That of US3CU1EF comes, the other one does not.
    turn new 1
    turn shoal 1
    turn slow 1
    noaa::open
    lookout::noaa refresh
    until {[S outdated] == 2}
    forget
    noaa::Update
    check "one new edition came, the other one did not" {[until {[S work] eq "running" && [S done] == 1}] && [S total] == 2}
    if {$start eq "stop"} { lookout::noaa stop } else { turn slow 0 }
    # A run with one lost file ends as done, and it counts the file.
    check "$start: the work ends as it must" {[until {[S work] ni {running none} && ![S preparing]} 60000] && [list [S work] [S done] [S failed]] eq [dict get {stop {stopped 1 0} fails {done 1 1}} $start]}
    page::close
    #: test noaa.updates-4 {after a stop the map has the new editions that came}
    check "$start: a tap gives the new depths" {[until {"001.4 m\u20130003.8 m" in [depth]} 15000]}
    check "$start: the picture is another one" {[whole] ne $before}
    turn slow 0
} elseif {$start eq "first"} {
    # The loader
    proc loads {path} {
        set ::got ""
        set ::end ""
        net::get 18446744073709551615 $::server$path {apply {{bytes status done} { append ::got $bytes; if {$done} { lappend ::end $status } }}}
        until {$::end ne ""}
        return $::end
    }
    check "a large file comes whole, also from another place" {[loads /large] eq "200" && [string length $got] == 3072000 && [string range $got 253 257] eq "\xfd\xfe\xff\x00\x01" && [loads /moved] eq "200" && [string length $got] == 3072000}
    check "what is not there, or not whole, is no file" {[lmap p {/gone /short /round /other} { loads $p }] eq {404 0 0 0}}
    set net::quiet 300
    check "a server that says nothing" {[loads /quiet] eq "0"}
    set net::quiet 1000000000
    forget

    # No connection, then one
    turn down 1
    noaa::open
    check "no connection: the page says so" {[until {[S problem] ne ""}] && ![S catalog]}
    turn down 0
    lookout::noaa refresh
    check "again: the list is there" {[until {[S catalog]}] && [S problem] eq ""}
    check "a water needs the charts that reach into it" {[dict get [choose d7] charts] == 2 && [dict get [choose d5] charts] == 3 && [dict get [choose d5 d7] charts] == 3}
    until {[lindex [lookout::chart state] 0] eq "open"}
    lookout::chart go -76.5 35.25 -zoom 12
    check "with the switch off it says what the place lacks" {[until {[S lacks] == 3}] && [S look] eq "off" && ![S looks]}
    check "nothing loaded yet" {[lsearch -all -inline [asked] *.zip] eq "" && [cells] eq ""}
    noaa::Get
    check "the terms come first" {[page::at] eq "Terms" && [S work] eq "none"}

    # A stop in the middle
    turn slow 1
    noaa::Agree
    check "two charts came, the third did not" {[until {[S work] eq "running" && [S done] == 2}] && [S total] == 3}
    lookout::noaa stop
    check "a stop keeps the whole ones, and no half one" {[until {[S work] eq "stopped"}] && [cells] eq {US3CU1EF US4TE9X9}}
    turn slow 0
    check "they are on the chart" {[until {[on_chart] eq {US3CU1EF US4TE9X9}}] && [until {[lindex [lookout::chart state] 0] eq "open"}]}

    forget
    choose d5 d7
    noaa::Get
    check "the rest comes, and only the rest" {[until {[S work] eq "done"}] && [asked] eq "US4TE3W0.zip" && [cells] eq {US3CU1EF US4TE3W0 US4TE9X9} && [until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9}}]}
    check "both waters are chosen" {[dict get [water d5] chosen] && [dict get [water d7] chosen] && ![dict get [water d13] chosen]}
    check "the set leads to the page" {[noaa::here]}
    lookout::noaa check daily
} elseif {$start in {daily never}} {
    # noaa.sh made the last look two days old, so a daily one is due.
    #: test noaa.updates-3 {with never, the app asks nobody at its start, also when the last look is old}
    check "$start: it is the choice of the file" {[S check] eq $start}
    check "$start: the charts are there" {[until {[on_chart] ne ""}]}
    if {$start eq "daily"} {
        check "daily: it looks, and a list that did not change has no body" {[until {[asked] eq "ENCProdCat.xml unchanged"}] && [until {[clock seconds] - [S checked] < 1000}]}
        check "the list is still there" {[S catalog] && [S problem] eq ""}
    } else {
        until 0 5000
        check "never: it asks nothing" {[asked] eq "" && [clock seconds] - [S checked] > 100000}
    }
} else {
    check "the next start has the charts" {[until {[on_chart] eq {US3CU1EF US4TE3W0 US4TE9X9}}]}
    lookout::noaa check never
    # The core opens the charts first, so on a busy machine this takes a second.
    check "the choice never is there" {[until {[S check] eq "never"}]}
    turn new 1
    noaa::open
    lookout::noaa refresh
    check "a new edition" {[until {[S outdated] == 1}]}
    forget
    noaa::Update
    check "only the old one comes again" {[until {[S work] in {done empty} && ![S preparing]}] && [asked] eq "US4TE3W0.zip"}
    turn new 0
    forget
    noaa::open
    set noaa::picked {d5 d7}
    noaa::Apply -again 1
    check "all of them again" {[until {[S work] eq "running" || [S run] == 2}] && [until {[S work] eq "done"}] && [lsort [asked]] eq {US3CU1EF.zip US4TE3W0.zip US4TE9X9.zip}}

    check "without 5: it says what goes" {[until {[dict get [water d5] chosen]}] && [dict get [choose d7] gone] eq "d5"}
    noaa::Get
    check "the charts that both use stay" {[until {[on_chart] eq {US4TE3W0 US4TE9X9}}] && [cells] eq {US4TE3W0 US4TE9X9}}
    choose
    noaa::Get
    check "without all: nothing stays" {[until {[on_chart] eq ""}] && [cells] eq "" && [until {![noaa::here]}]}
}
puts [expr {$bad ? "$bad failed" : "$start: all passed"}]
exit $bad

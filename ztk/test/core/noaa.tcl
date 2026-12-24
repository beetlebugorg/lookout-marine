# The page of the waters with the real core, the loader, and the server of
# noaa.py in DIR. noaa.sh starts it two times: the second is the next start.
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
proc cells {} { lsort [lmap p [glob -nocomplain -directory $::dir/home/data/lookout-marine/downloads/NOAA -types d */US* US*] { file tail $p }] }
proc on_chart {} { lsort [lmap c [lookout::library charts] { file rootname [file tail $c] }] }
proc tk_messageBox {args} { return ok }
start::close
until {[lookout::noaa state] ne ""}

if {$start eq "first"} {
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
        check "daily: it looks for new editions" {[until {[asked] eq "ENCProdCat.xml"}] && [until {[clock seconds] - [S checked] < 1000}]}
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

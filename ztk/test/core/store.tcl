# The charts of a store with the real core, the loader, and the server of store.py in DIR.
# store.sh starts it for each START, all on one device: `first` loads, `offline` has no
# server, `update` gets new editions, and lists and files that are not right, and `after` has
# no server again.
lassign $argv dir start
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
package require ztcl::crypto
proc read_file {path} { set f [open $path rb]; set out [read $f]; close $f; return $out }
proc write {path bytes} { file mkdir [file dirname $path]; set f [open $path wb]; puts -nonewline $f $bytes; close $f }
set net::instead [list http://store.test [expr {$start in {offline after} ? "http://127.0.0.1:1" : "http://127.0.0.1:[read_file $dir/port]"}]]
# The clock with no screen jumps from timer to timer.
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
proc turn {name on} { if {$on} { write $::dir/$name "" } else { file delete $::dir/$name } }
proc asked {} { if {![file exists $::dir/log]} return; lmap p [split [string trim [read_file $::dir/log]] \n] { string range $p 1 1 } }
proc sha {bytes} { ztcl::crypto hash sha256 $bytes }

# Signs a list of version V, that looked at NOAA at SEEN. CHARTS has NAME to {STATE EDITION
# LISTED DISTRICTS BOX}: 1 is a chart, and 2 one that NOAA cancelled.
proc publish {v seen charts {root r}} {
    set all ""
    dict for {name x} [lsort -stride 2 $charts] {
        lassign $x state edition listed districts box
        if {$state == 1} {
            set zip [read_file $::dir/$name-$edition.zip]
            write $::dir/www/z/[binary encode hex [sha $zip]] $zip
        } else { set zip ""; set edition 0 }
        append all [binary format a8ccs5iiia32a32x8 $name $state 1 [list $edition 0 $listed 0 $districts] 80000 [string length $zip] [expr {$zip eq "" ? 0 : 128}] \
            [expr {$zip eq "" ? "" : [sha $zip]}] ""]
        append all [binary format i4 [lmap c $box { expr {round($c * 1e7)} }]]
    }
    set index [binary format a8a8ix12 LKINDX01 noaa-enc [dict size $charts]]$all
    write $::dir/www/i/[binary encode hex [sha $index]] $index
    lassign [list [string repeat $root 32] [string repeat s 32]] root signer
    set cert [binary format a8a8ix4wwa32x16 LKCERT01 noaa-enc 3 0 4000000000 [ztcl::crypto pubkey ed25519 $signer]]
    append cert [ztcl::crypto sign ed25519 $root $cert]
    set head [binary format a8a8wwwix4a32x24a* LKHEAD01 noaa-enc $v $seen $seen [string length $index] [sha $index] $cert]
    write $::dir/www/head $head[ztcl::crypto sign ed25519 $signer $head]
}

set today [clock seconds]
# The first two are in the Mid-Atlantic, and the second also in the Southeast.
set bay {1 1 1 2 {-77 35 -75 36}}
set coast {1 1 1 6 {-78 33 -76 35.5}}
proc edition {name} {
    set at [glob -nocomplain -directory $::store/NOAA */$name/$name.000]
    if {$at eq "" || ![regexp "$name.000\x1f(\\d+)\x1f" [encoding convertfrom iso8859-1 [read_file $at]] - e]} { return "" }
    return $e
}
set store $dir/home/[expr {[tk windowingsystem] eq "aqua" ? "Documents/Charts" : "data/lookout-marine/downloads"}]
proc choose {args} {
    foreach r [lookout::noaa regions] { set id [dict get $r id]; if {($id in $args) != ($id in $noaa::picked)} { noaa::Pick $id [expr {$id in $args}] } }
    until {[lindex $noaa::cost 0] eq $noaa::picked && [llength $noaa::cost] == 2}
    lindex $noaa::cost 1
}
proc drawn {name} { expr {[lsearch -glob [lookout::library charts] *$name*] >= 0} }
proc look {} { until {![S reading]}; lookout::noaa refresh; until {[S reading]} 500; until {![S reading]} }
proc renew {} { noaa::Update; until {[S work] eq "running"} 2000; until {[S work] ne "running" && ![S preparing]} }
start::close
until {[lookout::noaa state] ne ""}
if {[S from] ne "tests"} { puts "This program has no store with a key for tests. See the top of store.sh."; exit 77 }

if {$start eq "first"} {
    publish 5 $today [list US3CU1EF $bay US4TE3W0 $coast US5OR2XF {1 1 1 64 {-124 45 -123 46}}]
    noaa::open
    check "a head, and the index that it names" {[until {[S catalog]}] && [asked] eq {h i}}
    check "the day is the one of the store" {[S seen] == $today}
    check "a chart in two waters loads for each of them" {[dict get [choose d7] charts] == 1 && [dict get [choose d5] charts] == 2}
    noaa::Get
    check "the agreement comes first" {[page::at] eq "Terms" && [asked] eq {h i}}
    noaa::Agree
    check "both charts come" {[until {[S work] eq "done"}] && [edition US3CU1EF] == 1 && [edition US4TE3W0] == 1 && [asked] eq {h i z z}}
} elseif {$start eq "offline"} {
    check "the list of the last time is here with no network" {[until {[S catalog]}] && [S seen] > $today - 600}
    page::open Charts
    check "and the page says the day of it" {[lindex [noaa::Fresh [lookout::noaa state]] 1] eq "Up to date"}
} elseif {$start eq "after"} {
    check "nor after a start with no network" {[until {[drawn US3CU1EF]}] && ![drawn US4TE3W0] && [edition US4TE3W0] == 1}
} else {
    page::open Charts
    until {[S catalog]}
    check "both charts draw" {[until {[drawn US3CU1EF] && [drawn US4TE3W0]}]}
    look
    publish 6 [expr {$today - 60}] [list US3CU1EF {1 2 2 2 {-77 35 -75 36}} US4TE3W0 $coast]
    look
    check "a new edition, and its size" {[S outdated] == 1 && [S updatesize] == [file size $dir/US3CU1EF-2.zip]}
    # A list that is older, and one that another key signed
    publish 4 $today [list US3CU1EF $bay]
    look
    check "an older list changes nothing" {[S problem] ne "" && [S outdated] == 1 && [S seen] == $today - 60}
    publish 9 $today [list US3CU1EF $bay] x
    look
    check "nor does one of another key" {[S problem] ne "" && [S outdated] == 1}
    publish 7 $today [list US3CU1EF {1 2 2 2 {-77 35 -75 36}} US4TE3W0 $coast]
    look
    foreach how {lies long} {
        turn $how 1
        renew
        check "a store that $how puts no chart here" {[S work] in {failed done} && [S failed] == 1 && [S reason] ne "" && [edition US3CU1EF] == 1}
        turn $how 0
    }
    # The list names edition 3, and the file has edition 2.
    file copy -force $dir/US3CU1EF-2.zip $dir/US3CU1EF-3.zip
    publish 8 $today [list US3CU1EF {1 3 3 2 {-77 35 -75 36}} US4TE3W0 $coast]
    look
    renew
    check "nor does a file of another edition" {[S failed] == 1 && [edition US3CU1EF] == 1}
    publish 10 $today [list US3CU1EF {1 2 2 2 {-77 35 -75 36}} US4TE3W0 $coast]
    look
    renew
    check "the right file does" {[S work] eq "done" && [edition US3CU1EF] == 2 && [until {[S outdated] == 0}]}
    # NOAA adds a chart to a water of this person. It comes with the updates, and a try that
    # fails is no update any more.
    file copy -force $dir/US3CU1EF-1.zip $dir/US5NEW1A-1.zip
    file copy -force $dir/US4TE3W0-1.zip $dir/US4NEW1B-1.zip
    set all [list US3CU1EF {1 2 2 2 {-77 35 -75 36}} US4TE3W0 $coast US5NEW1A $bay]
    publish 11 $today $all
    look
    check "a new chart of an ordered water is an update" {[S outdated] == 1 && [S unloaded] eq "" && [S updatesize] == [file size $dir/US5NEW1A-1.zip]}
    renew
    check "one that did not load has its name" {[until {[S unloaded] eq "US5NEW1A"}] && [S outdated] == 0}
    # NOAA has edition 5, and the store does not have it yet.
    publish 12 $today [list US3CU1EF {1 2 5 2 {-77 35 -75 36}} US4TE3W0 {2 0 0 6 {-78 33 -76 35.5}} US4NEW1B {1 1 1 6 {-78 33 -76 35.5}}]
    look
    check "the chart in place of a withdrawn one is an update" {[S outdated] == 1 && [S cancelled] eq "US4TE3W0"}
    check "the app says what is newer at NOAA, and what NOAA withdrew" {[S behind] eq "US3CU1EF" && [S withdrawn] == 1}
    check "a chart that NOAA cancelled draws no more, and its file stays" {[until {![drawn US4TE3W0]}] && [drawn US3CU1EF] && [edition US4TE3W0] == 1}
}
if {$bad} { puts "$bad failed"; exit 1 }
exit

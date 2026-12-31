# The files of online charts that stay on this device, a part of online.tcl.

#: test online.kept-1 {a file stays for as long as its service allows, then only a change loads it again, without the network the kept one shows, and a service with too much to do has a rest}
# Loads PATH, and gives {STATUS EDITION REQUESTS}. A request with the answer "the same"
# counts as "same".
proc keeps {path} {
    forget
    set ::end ""
    kept::get k$path $::server/keep/$path {apply {{bytes status} { set ::got $bytes; set ::end $status }}}
    until {$::end ne ""}
    list $::end [string index $::got 1] [lmap {- what} [asked] { expr {$what eq "same" ? "same" : "get"} }]
}
proc settled {} { until 0 300; return }
proc kept_files {} { glob -nocomplain -type f [lookout::online folder]/*/* }

check "a file that is fresh loads one time" {[keeps fresh/1.png] eq {200 1 get} && [settled] eq "" && [keeps fresh/1.png] eq {200 1 {}}}
check "one to check: the service says that it is the same" {[keeps check/1.png] eq {200 1 get} && [settled] eq "" && [keeps check/1.png] eq {200 1 {get same}}}
check "one that nobody may keep loads each time" {[keeps never/1.png] eq {200 1 get} && [settled] eq "" && [keeps never/1.png] eq {200 1 get}}
check "and it is not on the disk" {[llength [kept_files]] == 2}
check "with no word about it, it loads each time" {[keeps plain/1.png] eq {200 1 get} && [settled] eq "" && [keeps plain/1.png] eq {200 1 get}}

check "a place with nothing: the service is asked each time" {[keeps empty/1.png] eq {204 {} get} && [settled] eq "" && [keeps empty/1.png] eq {204 {} get}}
check "and one that is not there" {[keeps gone/1.png] eq {404 {} get}}
settled

turn new 1
check "a new edition: the fresh one stays, and the other one comes" {[keeps fresh/1.png] eq {200 1 {}} && [keeps check/1.png] eq {200 2 get}}
settled
kept::again
check "Reload: the fresh one comes too" {[keeps fresh/1.png] eq {200 2 get}}
settled
set kept::since 0
turn new 0

turn dead 1
check "the service has a fault: the kept files show" {[lrange [keeps check/1.png] 0 1] eq {200 2} && [lrange [keeps plain/1.png] 0 1] eq {200 1}}
check "and a place with nothing stays one" {[lindex [keeps empty/1.png] 0] == 204}
check "one that was not there is not kept" {[lindex [keeps gone/1.png] 0] == 503}
check "and one that nobody has kept does not" {[lindex [keeps check/9.png] 0] == 503 && [lindex [keeps never/1.png] 0] == 503}
turn dead 0

# The clock with no screen jumps from timer to timer, so the patience is over at once.
turn slow 1
set kept::patience 1000
check "no answer: the kept file shows" {[lrange [keeps check/1.png] 0 1] eq {200 2}}
check "and the next one without a question" {[keeps plain/1.png] eq {200 1 {}}}
turn slow 0
set kept::patience 1000000000
set kept::down {}

# A file that is not whole, as after a lost power
set file [lindex [lsort [kept_files]] 0]
set f [open $file rb]; set half [read $f 20]; close $f
set f [open $file wb]; puts -nonewline $f $half; close $f
set all {}
foreach p {fresh/1.png check/1.png plain/1.png} { lappend all {*}[lrange [keeps $p] 0 1] }
check "a damaged file loads again" {$all eq {200 2 200 1 200 1} || $all eq {200 1 200 1 200 1}}
settled

# The room: the oldest ones go first.
page::open Charts
check "the page knows the room" {[until {$kept::room > 1000}]}
page::close
for {set i 10} {$i < 30} {incr i} { keeps fresh/$i.png }
settled
check "each file is there" {[until {[llength [kept_files]] == 24}]}
set old [lindex [kept_files] 3]
file mtime $old 1000000000
thread::send [kept::Thread] {set most [expr {$total - 1}]}
keeps fresh/31.png
check "past the limit the oldest ones go" {[until {[llength [kept_files]] < 24}] && ![file exists $old]}
thread::send [kept::Thread] [list set most $kept::most]
kept::Tell empty
check "Remove them: the folder is empty" {[until {[kept_files] eq "" && $kept::room == 0}]}

# A service with too much to do gets no request at all until its rest is over.
proc busy {wait} { set f [open $::dir/busy w]; puts $f $wait; close $f }
proc rests {} { dict getdef $::kept::resting [net::Host $::server] 0 }
# Loads PATHS at one time, and gives the count of each status and how often the service was asked
proc many {args} {
    forget
    set ::stats {}
    set n 0
    foreach path $args { kept::get many[incr n] $::server/keep/$path {apply {{bytes status} { lappend ::stats $status }}} }
    set ::wanted $n
    until {[llength $::stats] == $::wanted}
    set count {}
    foreach status [lsort $::stats] { dict incr count $status }
    list $count [expr {[llength [asked]] / 2}]
}
keeps check/1.png
keeps plain/1.png
settled
busy 3600
check "too many requests: the kept file shows" {[keeps check/1.png] eq {200 1 get}}
check "and the service gets no request more, for a kept one or another one" {[many check/1.png plain/1.png check/50.png check/51.png] eq {{200 2 429 2} 0}}
check "it gets the time that it wants" {abs([rests] - [clock milliseconds] - 3600000) < 60000}
check "it has a rest, and no chart lacks a part by it" {[kept::Rests $server/keep/1.png] && ![kept::pause]}
set kept::resting {}
busy 31536000
keeps check/1.png
check "a year is too long: an hour" {[rests] - [clock milliseconds] <= 3600000}
set kept::resting {}
busy [clock format [expr {[clock seconds] + 600}] -format "%a, %d %b %Y %H:%M:%S GMT" -gmt 1]
keeps check/1.png
check "a date" {abs([rests] - [clock milliseconds] - 600000) < 60000}
set kept::resting {}
busy ""
check "with no kept file: a minute, and it does not come" {[lindex [keeps check/52.png] 0] == 429 && abs([rests] - [clock milliseconds] - 60000) < 30000}
set kept::resting {}
set paths [lmap i {60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79} { string cat check/$i.png }]
check "20 files at one time: the ones that still wait are not asked for" {[lindex [set got [many {*}$paths]] 0] eq {429 20} && [lindex $got 1] <= 6}
puts "   $got"
dict set kept::resting [net::Host $server] 1
check "the rest is over: one file asks, and the others wait for it" {[many {*}$paths] eq {{429 20} 1} && [rests] > [clock milliseconds]}
turn busy 0
dict set kept::resting [net::Host $server] 1
check "and when it comes, the others come too" {[many {*}$paths] eq {{200 20} 20} && [kept::pause] == 0 && $kept::resting eq ""}
settled
# An older request gets its answer while the first one asks: the service wants an hour more.
foreach status {429 503} {
    dict set kept::resting [net::Host $server] 1
    turn slow 1
    forget
    set ends {}
    kept::get p $server/keep/never/3.png {apply {{bytes status} { dict set ::ends p $status }}}
    until {[dict exists $kept::first [net::Host $server]]}
    kept::get h $server/keep/never/4.png {apply {{bytes status} { dict set ::ends h $status }}}
    until {[dict exists $kept::held [net::Host $server]]}
    dict set kept::wants late [list $server/keep/never/5.png {apply {{args} {}}} "" "" ""]
    kept::Loaded late "" $status {retry-after 3600}
    set ready [expr {![dict exists $ends p]}]
    until {[dict size $ends] == 2}
    until 0 300
    check "$status while the first one asks: its good answer does not end the new rest" {$ready && [dict get $ends p] == 200 && [dict get $ends h] == 429 && [rests] - [clock milliseconds] > 3500000 && ![string match */4.png* [asked]]}
    turn slow 0
    set kept::resting {}
}
# Nobody needs the first one any more, so the next one asks.
dict set kept::resting [net::Host $server] 1
forget
set end ""
kept::get a $server/keep/never/1.png {apply {{args} {}}}
kept::get b $server/keep/never/2.png {apply {{bytes status} { set ::end $status }}}
until {[dict exists $kept::held [net::Host $server]]}
kept::drop [lindex [dict values $kept::first] 0]
check "the first one goes: the next one asks" {[until {$::end ne "" || $kept::first eq "" && $kept::held eq ""}] && $kept::first eq ""}
kept::drop
set kept::resting {}
# The request of the first one can still be on its way, and the next test reads the log.
until {[string match */never/1.png* [asked]]} 5000
settled
#: end

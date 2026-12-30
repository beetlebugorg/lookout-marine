# The files of online charts that stay on this device, a part of online.tcl.

#: test online.kept-1 {a file stays for as long as its service allows, then only a change loads it again, and without the network the kept one shows}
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
#: end

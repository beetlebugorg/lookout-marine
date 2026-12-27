# test/core/full.sh starts this, with the step and the folder of the home.
lassign $argv step home
set argv {}
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
start::close
proc wait {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 10 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 20000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $::step $what: [lines]"; exit 1 }
        wait 20
    }
    puts "ok $what"
}
# The title and the words of each line on the screen
proc lines {} {
    set out {}
    for {set i 1} {[winfo exists .alert.r$i]} {incr i} { lappend out [.alert.r$i.title cget -text] [.alert.r$i.body cget -text] }
    return $out
}
proc got {status value args} { set ::answer [list $status $value] }
proc ask {args} { set ::answer ""; {*}$args -command got; while {$::answer eq ""} { wait 5 }; lindex $::answer 1 }
proc contents {file} { set f [open $file]; try { read $f } finally { close $f } }
proc marks {} { lmap m [ask lookout::marker list] { dict get $m name } }

# Where the app keeps its files is other on each system, so the app writes them first.
proc place {name} {
    global home
    foreach folder [list $home/config $home/data "$home/Library/Application Support"] { foreach f [glob -nocomplain -directory $folder */$name] { return $f } }
}
switch $step {
    full {
        ask lookout::marker add -76.45 38.96
        lookout::setup done 1
        check "both files are there" {[place markers.json] ne "" && [place settings.json] ne ""}
        set walls [list [place markers.json].tmp [place settings.json].new]
        foreach wall $walls { file mkdir $wall }
        #: test alarm.save-1 {a mark that cannot be saved has a line on the screen, and the file has it when the disk has room}
        ask lookout::marker add -76.46 38.97
        check "the screen has a line" {[lindex [lines] 0] eq "Lookout cannot save"}
        check "the file does not have the mark" {[string first 38.97 [contents [place markers.json]]] < 0}
        file delete {*}$walls
        check "the line has the end of it" {[lindex [lines] 0] eq "Over: Lookout cannot save"}
        check "the file has the mark" {[string first 38.97 [contents [place markers.json]]] >= 0}
        .alert.r1.ok invoke
        check "OK takes the line away" {[lines] eq ""}
        # The last change before the end: the disk has room in the moment of the close.
        foreach wall $walls { file mkdir $wall }
        ask lookout::marker add -76.47 38.98
        file delete {*}$walls
    }
    again {
        check "all three marks are there" {[llength [marks]] == 3}
        check "nothing to tell" {[lines] eq ""}
        set f [open [place markers.json] w]
        puts $f {{"markers":[{"id":1,"lon":-76.4,"lat":38.9,"name":"Rock","dropped_ms":5},{"id":2,"lon":"nowhere"}]}}
        close $f
    }
    damaged {
        #: test alarm.save-2 {a file of marks that does not read well has a line on the screen}
        check "the screen has a line" {[lindex [lines] 0] eq "Some of your marks are missing"}
        check "the good mark is there" {[marks] eq "Rock"}
        check "the copy is there" {[place markers.json.broken*] ne ""}
    }
}
exit

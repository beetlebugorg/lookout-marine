# The first program of single.sh: it takes one start of the app, and no other.
source [file join [file dirname [info script]] ../../app/single.tcl]
namespace eval window { proc front {} { incr ::front } }
# No Flatpak here, so each chart needs its file.
namespace eval chart { proc Given files { set ::got $files }; proc Alone file { return 0 } }
proc want {what is should} { if {$is ne $should} { puts "$what: $is, and not $should"; exit 1 } }
set front 0
lassign $argv folder chart

# A program that has the port of an app that crashed, and says yes to all.
if {$chart eq "false"} {
    set ::heard {}
    proc said c { if {[gets $c line] >= 0} { lappend ::heard $line; puts $c yes } elseif {[eof $c]} { close $c; set ::end 1 } }
    set s [socket -server {apply {{c host port} { fconfigure $c -blocking 0 -buffering line; fileevent $c readable [list said $c] }}} -myaddr 127.0.0.1 0]
    file mkdir $folder
    set f [open [file join $folder window] w]
    puts $f "[lindex [fconfigure $s -sockname] 2] secret"
    close $f
    after 20000 { set end 1 }
    vwait end
    want "what a false app hears" [llength $heard] 1
    want "the length of it" [string length [lindex $heard 0]] 32
    # The app that opens now has a word of its own, and it is not what we heard.
    after 1500 { set end 2 }
    vwait end
    set f [open [file join $folder window]]
    set new [lindex [gets $f] 1]
    close $f
    want "a new door" [expr {$new ne "secret"}] 1
    want "a false app knows the new word" [expr {$new eq [lindex $heard 0]}] 0
    exit
}
want "the first start" [single::first $folder secret {}] 1

# A stranger has no word, or a wrong one, or sends a page of a browser.
set f [open [file join $folder window]]
lassign [gets $f] port word
close $f
# In a proc, as a vwait in a loop of a script does not wait before ztk 1.0.0-beta.29.
proc strangers {port} {
    global end said c
    foreach line [list "" "GET / HTTP/1.1" "wrong [binary encode base64 /etc/passwd]" "\{ \{" "secret"] {
        set c [socket 127.0.0.1 $port]
        fconfigure $c -blocking 0 -buffering line
        puts $c $line
        set end 0
        set wait [after 3000 { set end 1 }]
        fileevent $c readable { if {[gets $c said] >= 0} { puts "a stranger got: $said"; exit 1 } elseif {[eof $c]} { set end 2 } }
        vwait end
        after cancel $wait
        close $c
        want "the end of a stranger" $end 2
    }
}
strangers $port
want "a window for a stranger" $front 0

after 20000 { puts "no second start came"; exit 1 }
vwait got
want "to the front" $front 1
want "the files that are there" $got [list $chart]
exit

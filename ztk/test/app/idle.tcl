# What an idle chart screen costs, on the stand-in of the core.
#
#   ztk --headless --allow file,channels,clock,event test/app/idle.tcl ?SECONDS?
#
# For each case it waits SECONDS (60) with no input, and gives the frames that
# the window drew, the timers that the app set, the times that the process woke up (all of its
# threads), and its CPU time.
# The stand-in has no chart, so the numbers are those of the screens alone.

source [file join [file dirname [file normalize [info script]]] screen.tcl]

namespace eval idle { variable timers 0 who {} }
rename ::after ::idle::after
proc ::after {args} {
    if {[string is integer -strict [lindex $args 0]] && [llength $args] > 1} {
        incr ::idle::timers
        dict incr ::idle::who [lindex [lindex $args 1] 0]
    }
    uplevel 1 [list ::idle::after {*}$args]
}

# The CPU time of this process in milliseconds, from the kernel of Linux.
proc idle::cpu {} {
    set f [open /proc/self/stat]
    set row [read $f]
    close $f
    set row [lrange [split [string range $row [string last ")" $row]+2 end] " "] 0 end]
    expr {([lindex $row 11] + [lindex $row 12]) * 10}
}
# The times that the process went to sleep and woke up again.
proc idle::wakes {} {
    set f [open /proc/self/status]
    set text [read $f]
    close $f
    regexp {voluntary_ctxt_switches:\s+(\d+)} $text -> n
    return $n
}

# The fixes of a boat at anchor come each second. JITTER moves each by some
# decimeters, as a receiver does.
proc idle::anchor {jitter} {
    set d [expr {$jitter ? (rand() - 0.5) * 4e-6 : 0}]
    set ::core::fix [list state live lon [expr {-76.4596 + $d}] lat [expr {38.9671 + $d}]]
    core::boat {value 0.0 age 0.2 state live} {value 327.2 age 0.2 state live} {value 5.42 age 0.3 state live}
    event generate . <<LookoutBoat>>
    set ::idle::feed [::idle::after 1000 [list idle::anchor $jitter]]
}

# The numbers of an old position: the core says "lost", and the age grows.
proc idle::old {} {
    set ::idle::since [clock milliseconds]
    set ::core::fix {state lost lon -76.4596 lat 38.9671}
    core::does boat {verb args} {
        if {$verb eq "position"} { return $::core::fix }
        set age [expr {30 + ([clock milliseconds] - $::idle::since) / 1000.0}]
        lmap path $args { dict create value 2.0 age $age state lost }
    }
    event generate . <<LookoutBoat>>
}

proc idle::measure {name seconds setup} {
    screen_on computer
    at_rest
    set ::idle::feed ""
    uplevel #0 $setup
    drive::Wait 1500
    drive::Settle
    set ::idle::timers 0
    set ::idle::who {}
    set cpu [cpu]
    set wakes [wakes]
    ztk::debug trace start -kinds frame
    drive::Wait [expr {$seconds * 1000}]
    set frames [llength [ztk::debug trace records]]
    ztk::debug trace stop
    ::idle::after cancel $::idle::feed
    puts [format "%-44s %5d frames %5d timers %6d wake-ups %6d ms of CPU   %s" $name $frames $::idle::timers [expr {[wakes] - $wakes}] [expr {[cpu] - $cpu}] [lsort -stride 2 -index 1 -integer -decreasing $::idle::who]]
}

set seconds [expr {[llength $argv] ? [lindex $argv 0] : 60}]
puts "in $seconds seconds:"
idle::measure "at rest, no position" $seconds { set ::core::fix {state none}; event generate . <<LookoutBoat>> }
idle::measure "at rest, a position that does not come again" $seconds {}
idle::measure "at anchor, the same fix each second" $seconds { idle::anchor 0 }
idle::measure "at anchor, each fix some decimeters away" $seconds { idle::anchor 1 }
idle::measure "an old position" $seconds { idle::old }
exit

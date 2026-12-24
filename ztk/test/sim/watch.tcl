# The app of test/sim/one.py. Ten times a second it writes what a person sees:
#   saw MILLISECONDS STATE LONGITUDE LATITUDE TEXT
# TEXT is the readout on the screen. The judge is one.py, not this.
set argv [lassign $argv last beat]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc say {text} { puts $text; flush stdout }
proc bgerror {text} { say "error $text" }
wm geometry . 1024x600
start::close
proc look {} {
    set p [lookout::boat position]
    set at {- -}
    if {[dict exists $p lon]} { set at [list [dict get $p lon] [dict get $p lat]] }
    set text [expr {$hud::fix ne "" && [winfo exists $hud::fix.value] ? [$hud::fix.value cget -text] : ""}]
    say "saw [clock milliseconds] [dict get $p state] $at [string map {\n " "} $text]"
}
# In a procedure, as a loop at the top of a script does not wait in ztk beta 28
if {$beat} { set beats [socket 127.0.0.1 $beat] }
proc watch {last} {
    set begin [clock milliseconds]
    while {[clock milliseconds] - $begin < $last * 1000} {
        if {$::beat} {
            # With no window the timers do not wait, so one.py gives the beat.
            if {[gets $::beats line] < 0} break
            update
        } else {
            after 100 {set ::tick 1}
            vwait ::tick
        }
        look
    }
}
watch $last
say "end [clock milliseconds]"
exit

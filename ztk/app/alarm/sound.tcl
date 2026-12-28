# The sound of an alarm, at once and again until a person says OK. A danger that is
# there has six short beeps on two notes each 10 seconds. One that is over has two
# low ones each 30 seconds: come and look, but nothing burns.
#
#   siren::sound KIND     alarm, over, or "" to stop
#   siren::works          0 when this computer made no sound at the last try
#   siren::changed        a command for when that changes at a later beep

namespace eval siren {
    variable every {alarm 10000 over 30000}
    # -in counts milliseconds.
    variable song {alarm {880 0 1245 200 880 400 1245 600 880 800 1245 1000} over {660 0 440 250}}
    variable kind ""
    variable next ""
    variable works 1
    variable changed ""
    variable notes {}
    # The notes of the last strike: some of them can still wait for their moment.
    variable played {}
}

proc siren::works {} { variable works; return $works }

proc siren::sound {to} {
    variable kind
    variable next
    variable played
    if {$to eq $kind} return
    set kind $to
    after cancel $next
    set next ""
    foreach v $played { catch { ::ztcl::audio stop $v } }
    set played {}
    if {$to ne ""} { Strike }
}

proc siren::Strike {} {
    variable kind
    variable next
    variable every
    variable song
    variable works
    variable notes
    variable played
    set played {}
    set next [after [dict get $every $kind] siren::Again]
    set before $works
    set works [expr {![catch {
        if {[::ztcl::audio cget -device] eq "none"} {
            # On a phone an alarm has its own volume, and that of music can be at zero.
            # It must be set before the device opens. An older ztcl does not have it.
            catch { ::ztcl::audio configure -category alarm }
            ::ztcl::audio configure -device default
        }
        foreach {f at} [dict get $song $kind] {
            if {![dict exists $notes $f]} { dict set notes $f [::ztcl::audio load -wave square -freq $f -length 120 -attack 5 -release 5] }
            lappend played [::ztcl::audio play [dict get $notes $f] -in $at]
        }
    } message]}]
    if {!$works && $before} { puts stderr "alarm: no sound: $message" }
}

# A loudspeaker can go or come while the alarm sounds, and the banner says which.
proc siren::Again {} {
    variable works
    variable changed
    set before $works
    Strike
    if {$works != $before} { {*}$changed }
}

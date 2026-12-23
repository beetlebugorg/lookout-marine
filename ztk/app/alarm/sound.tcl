# The sound of an alarm: six short beeps on two notes, at once and again each
# 10 seconds, until a person says OK or the danger is over.
#
#   siren::sound ON       starts or stops it
#   siren::works          0 when this computer made no sound at the last try

namespace eval siren {
    variable every 10000
    variable next ""
    variable works 1
    variable notes {}
}

proc siren::works {} { variable works; return $works }

proc siren::sound {on} {
    variable next
    if {$on == ($next ne "")} return
    if {$on} { Strike } else {
        after cancel $next
        set next ""
        catch { ::ztcl::audio stop }
    }
}

proc siren::Strike {} {
    variable next
    variable every
    variable works
    variable notes
    set next [after $every siren::Strike]
    set before $works
    set works [expr {![catch {
        if {[::ztcl::audio cget -device] eq "none"} { ::ztcl::audio configure -device default }
        if {$notes eq ""} { set notes [lmap f {880 1245} { ::ztcl::audio load -wave square -freq $f -length 120 -attack 5 -release 5 }] }
        # -in counts milliseconds.
        for {set i 0} {$i < 6} {incr i} { ::ztcl::audio play [lindex $notes [expr {$i % 2}]] -in [expr {$i * 200}] }
    } message]}]
    if {!$works && $before} { puts stderr "alarm: no sound: $message" }
}

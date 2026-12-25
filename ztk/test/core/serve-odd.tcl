# The source of the odd values for the tests. odd.sh starts it with a folder (beat.tcl)
# and the plugin, signalk or nmea0183. It sends what is in the file "case" of the
# folder, five times a second.
lassign $argv folder kind

proc said {} {
    if {[catch {open [file join $::folder case]} f]} return
    fconfigure $f -encoding utf-8
    set text [read $f]
    close $f
    return $text
}
proc sentence {s} {
    set time [clock format [clock seconds] -format %H%M%S -gmt 1].[format %02d [expr {[clock milliseconds] / 10 % 100}]]
    set s [string map [list @T $time @D [clock format [clock seconds] -format %d%m%y -gmt 1]] $s]
    if {[string index $s 0] eq "!"} { return [string range $s 1 end]\r\n }
    set sum 0
    foreach c [split $s ""] { set sum [expr {$sum ^ [scan $c %c]}] }
    return $$s*[format %02X $sum]\r\n
}
proc delta {values} {
    set time [clock format [clock seconds] -format %Y-%m-%dT%H:%M:%S.000Z -gmt 1]
    set all {}
    foreach {path value} $values {
        if {$path eq "time"} { set time $value } else { lappend all "{\"path\":\"$path\",\"value\":$value}" }
    }
    return "{\"context\":\"$::self\",\"updates\":\[{\"timestamp\":\"$time\",\"\$source\":\"test\",\"values\":\[[join $all ,]\]}\]}"
}

set ships {}
if {$kind eq "signalk"} {
    package require ztcl::websocket
    set self vessels.urn:mrn:imo:mmsi:234567890
    proc take {to} {
        ztcl::websocket onmessage $to [list hear $to]
        ztcl::websocket send $to "{\"name\":\"test\",\"version\":\"1.7.0\",\"self\":\"$::self\",\"roles\":\[\"master\",\"main\"\]}"
        lappend ::ships $to
    }
    proc hear {to of type data} { if {$type eq "close"} { set ::ships [lsearch -all -inline -exact -not $::ships $to]; ztcl::websocket close $to } }
    set server [ztcl::websocket server 0 take -host 127.0.0.1]
} else {
    proc take {to host port} { fconfigure $to -blocking 0 -translation binary; lappend ::ships $to }
    set server [socket -server take -myaddr 127.0.0.1 0]
}
source [file join [file dirname [info script]] beat.tcl]
beat [lindex [fconfigure $server -sockname] 2] {
    set now [said]
    foreach to $ships {
        if {$now eq ""} break
        if {$kind eq "signalk"} { catch {ztcl::websocket send $to [delta $now]}; continue }
        catch { foreach s $now { puts -nonewline $to [sentence $s] }; flush $to }
    }
}

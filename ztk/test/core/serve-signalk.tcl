# A Signal K server for the tests: the WebSocket stream of a boat. signalk.sh starts it
# with a folder (beat.tcl) and the address where it listens.
package require ztcl::websocket
set self vessels.urn:mrn:imo:mmsi:234567890

proc take {to} {
    ztcl::websocket onmessage $to [list hear $to]
    ztcl::websocket send $to "{\"name\":\"test\",\"version\":\"1.7.0\",\"self\":\"$::self\",\"roles\":\[\"master\",\"main\"\]}"
    lappend ::ships $to
}
proc hear {to of type data} { if {$type eq "close"} { set ::ships [lsearch -all -inline -exact -not $::ships $to]; ztcl::websocket close $to } }
proc feed {to} {
    set time [clock format [clock seconds] -format %Y-%m-%dT%H:%M:%S.000Z -gmt 1]
    set values {{"path":"navigation.position","value":{"longitude":-76.4767,"latitude":38.9763}},{"path":"navigation.speedOverGround","value":2.5},{"path":"environment.depth.belowTransducer","value":4.2}}
    catch {ztcl::websocket send $to "{\"context\":\"$::self\",\"updates\":\[{\"timestamp\":\"$time\",\"\$source\":\"test\",\"values\":\[$values\]}\]}"}
}

set ships {}
set server [ztcl::websocket server 0 take -host [lindex $argv 1]]
source [file join [file dirname [info script]] beat.tcl]
beat [lindex [fconfigure $server -sockname] 2] { foreach to $ships { feed $to } }

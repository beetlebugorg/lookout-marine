# A boat for the tests: an NMEA 0183 server. boat.sh starts it with a folder (beat.tcl)
# and QUIET.
#
# It sends position, course, speed, and depth five times a second, and one vessel that
# comes toward the boat, so the AIS plugin raises an alarm. After QUIET seconds it
# sends nothing more. With one more word the boat really moves, 0.0002 degrees each
# time: east for 5 seconds, and then south. With the name of a file NEAR the vessel is
# ten miles off and sails away, and it comes toward the boat only while that file exists.
# With FLEET=N there are N more vessels, which lie still around the boat: each one says its
# place once in 2 seconds, one part of them each time.
lassign $argv folder quiet moves near fleet
if {$fleet eq ""} { set fleet 0 }
set lat 38.9763
set lon -76.4767
proc now {} { expr {[clock milliseconds] / 1000.0} }

proc line {body {start $}} {
    set sum 0
    foreach c [split $body ""] { set sum [expr {$sum ^ [scan $c %c]}] }
    return $start$body*[format %02X $sum]\r\n
}

# A position report of a class A vessel (message 1)
proc ais {lat lon sog cog {mmsi 899000001}} {
    set bits ""
    set second [scan [clock format [clock seconds] -format %S -gmt 1] %d]
    foreach {v n} [list 1 6 0 2 $mmsi 30 0 4 128 8 [expr {int($sog * 10)}] 10 1 1 \
            [expr {round($lon * 600000)}] 28 [expr {round($lat * 600000)}] 27 [expr {int($cog * 10)}] 12 [expr {int($cog)}] 9 \
            $second 6 0 2 0 3 0 1 0 19] {
        append bits [format %0${n}b [expr {$v & ((1 << $n) - 1)}]]
    }
    set text ""
    for {set i 0} {$i < [string length $bits]} {incr i 6} {
        set c [scan [string range $bits $i $i+5] %b]
        append text [format %c [expr {$c < 40 ? $c + 48 : $c + 56}]]
    }
    return [line AIVDM,1,1,,A,$text,0 !]
}

proc position {v wide} {
    set v [expr {abs($v)}]
    return [format %0${wide}d%07.4f [expr {int($v)}] [expr {($v - int($v)) * 60}]]
}

# The place and the course of the boat now. A second connection meets it on its way.
set start [now]
proc way {} {
    global lat lon start moves
    if {$moves eq ""} { return [list $lat $lon 45.0] }
    set steps [expr {([now] - $start) / 0.2}]
    set east [expr {min($steps, 25)}]
    return [list [expr {$lat - 0.0002 * ($steps - $east)}] [expr {$lon + 0.0002 * $east}] [expr {$steps <= 25 ? 90.0 : 180.0}]]
}

# A new chart starts the plugins again, so they connect again.
proc take {to host port} {
    fconfigure $to -blocking 0 -translation binary
    dict set ::ships $to [now]
}
proc feed {to since} {
    set gone [expr {[now] - $since}]
    if {$gone >= $::quiet} return
    lassign [way] lat lon course
    # Degrees that the vessel came nearer: 8 knots toward the southwest
    set nearer [expr {8.0 / 3600 / 60 * 0.7071 * $gone}]
    lassign [clock format [clock seconds] -format {%H%M%S %d%m%y} -gmt 1] time day
    set text [line GPRMC,$time.00,A,[position $lat 2],N,[position $lon 3],W,6.0,$course,$day,,,A]
    append text [line SDDBT,13.8,f,4.2,M,2.3,F]
    if {$::near ne "" && ![file exists $::near]} { append text [ais [expr {$::lat + 0.12}] [expr {$::lon + 0.15}] 8.0 45.0]
    } else { append text [ais [expr {$::lat + 0.01 - $nearer}] [expr {$::lon + 0.0129 - $nearer * 1.29}] 8.0 225.0] }
    for {set i $::part} {$i < $::fleet} {incr i 10} {
        append text [ais [expr {$::lat - 0.02 - 0.002 * ($i / 25)}] [expr {$::lon - 0.03 + 0.0025 * ($i % 25)}] 0.0 45.0 [expr {899001000 + $i}]]
    }
    if {[catch {puts -nonewline $to $text; flush $to}]} { dict unset ::ships $to; catch {close $to} }
}

set ships {}
set part 0
set server [socket -server take -myaddr 127.0.0.1 0]
source [file join [file dirname [info script]] beat.tcl]
beat [lindex [fconfigure $server -sockname] 2] { dict for {to since} $ships { feed $to $since }; set part [expr {($part + 1) % 10}] }

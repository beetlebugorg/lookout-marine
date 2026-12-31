# The boat and the ships of the pictures of the guide: an NMEA 0183 server, which
# guide.sh starts. All of them are made up. SCENE is the third word:
#   bay     the boat comes in from the ocean, before the Golden Gate Bridge, and
#           three ships pass far off. It keeps to the southern lane, as a sailor does.
#           It lies beside the 88 of the chart, so the depth and the chart agree
#   bay-alarm   one of these ships comes close
#   sail    the boat goes north in the harbor of Annapolis, and three ships pass far off
#   alarm   one of the ships comes close
#   ships   the list: two ships come closer, one has no name, one sends no course, two move away
#   swing   the boat lies at anchor and swings   drag    its anchor does not hold
#   ring    at anchor, and a neighbor comes close
# The boat of sail and alarm sends the same place each time, so each run gives the
# same pictures.
lassign $argv folder scene
set anchor {38.97565 -76.46790}

proc line {body {start $}} {
    set sum 0
    foreach c [split $body ""] { set sum [expr {$sum ^ [scan $c %c]}] }
    return $start$body*[format %02X $sum]\r\n
}
proc sixes {bits} {
    set text ""
    for {set i 0} {$i < [string length $bits]} {incr i 6} {
        set c [scan [string range $bits $i $i+5] %b]
        append text [format %c [expr {$c < 40 ? $c + 48 : $c + 56}]]
    }
    return [line AIVDM,1,1,,A,$text,0 !]
}
proc bits {list} {
    set out ""
    foreach {v n} $list { append out [format %0${n}b [expr {$v & ((1 << $n) - 1)}]] }
    return $out
}
# Message 1: the place of a ship. Message 24, part A: its name.
proc ship {mmsi name lat lon sog cog} {
    set second [scan [clock format [clock seconds] -format %S -gmt 1] %d]
    set text [sixes [bits [list 1 6 0 2 $mmsi 30 0 4 128 8 [expr {round($sog * 10)}] 10 1 1 \
        [expr {round($lon * 600000)}] 28 [expr {round($lat * 600000)}] 27 [expr {round($cog * 10)}] 12 [expr {round($cog)}] 9 $second 6 0 2 0 3 0 1 0 19]]]
    set b [bits [list 24 6 0 2 $mmsi 30 0 2]]
    foreach c [split [format %-20s $name] ""] { set n [scan $c %c]; append b [bits [list [expr {$n >= 64 ? $n - 64 : $n}] 6]] }
    return $text[sixes ${b}00]
}
proc position {v wide} { set v [expr {abs($v)}]; format %0${wide}d%07.4f [expr {int($v)}] [expr {($v - int($v)) * 60}] }

set began [clock milliseconds]
# LAT LON SPEED COURSE HEADING DEPTH
proc boat {} {
    global scene anchor began
    if {$scene in {sail alarm ships line}} { return {38.9670 -76.4568 5.0 335 335 6.9} }
    if {$scene in {bay bay-alarm}} { return {37.8122 -122.4921 5.0 66 66 88.0} }
    set t [expr {([clock milliseconds] - $began) / 1000.0}]
    # Once to and fro in 12 seconds, 34 m from the anchor. The wind is from the north.
    set swing [expr {55 * sin($t * 0.52)}]
    set away [expr {(180 + $swing) * 0.0174532925}]
    lassign $anchor lat lon
    if {$scene eq "drag"} { set lat [expr {$lat - min($t, 40) * 0.0000250}]; set lon [expr {$lon + min($t, 40) * 0.0000120}] }
    list [expr {$lat + 34 * cos($away) / 111320.0}] [expr {$lon + 34 * sin($away) / 86540.0}] 0.3 [expr {fmod(450 + $swing, 360)}] [expr {fmod(360 + $swing, 360)}] 4.6
}
proc all {} {
    global scene
    lassign [boat] lat lon speed course heading depth
    lassign [clock format [clock seconds] -format {%H%M%S %d%m%y} -gmt 1] time day
    set text [line GPRMC,$time.00,A,[position $lat 2],N,[position $lon 3],W,[format %.1f $speed],[format %.1f $course],$day,,,A]
    append text [line HEHDT,[format %.1f $heading],T][line SDDPT,$depth,0.0]
    switch $scene {
        sail  { append text [ship 899000001 "TEST SHIP A" 38.9850 -76.4350 6.5 100][ship 899000002 "TEST SHIP B" 38.9560 -76.4690 4.0 215][ship 899000003 "TEST SHIP C" 38.9722 -76.4400 0 0] }
        bay   { append text [ship 899000001 "TEST SHIP A" 37.8215 -122.4640 9.0 75][ship 899000002 "TEST SHIP B" 37.8060 -122.5080 6.0 240][ship 899000003 "TEST SHIP C" 37.8284 -122.4586 0 0] }
        bay-alarm { append text [ship 899000001 "TEST SHIP A" 37.8190 -122.4816 6.0 215][ship 899000002 "TEST SHIP B" 37.8060 -122.5080 6.0 240][ship 899000003 "TEST SHIP C" 37.8284 -122.4586 0 0] }
        alarm { append text [ship 899000001 "TEST SHIP A" 38.9752 -76.4635 6.0 150][ship 899000002 "TEST SHIP B" 38.9560 -76.4690 4.0 215][ship 899000003 "TEST SHIP C" 38.9722 -76.4400 0 0] }
        ships {
            append text [ship 899000001 "TEST SHIP A" 38.9930 -76.4710 6.0 160][ship 899000002 "TEST SHIP B" 38.9890 -76.4300 7.0 255]
            append text [ship 899000003 "" 38.9990 -76.4860 4.0 150][ship 899000004 "TEST SHIP D" 38.9780 -76.4420 5.0 360]
            append text [ship 899000005 "TEST SHIP E" 38.9560 -76.4690 4.0 215][ship 899000006 "TEST SHIP F" 38.9520 -76.4400 9.0 140]
        }
        ring  { append text [ship 899000003 "TEST SHIP C" 38.97665 -76.46690 0.4 200] }
    }
    return $text
}
set to {}
proc take {channel host port} { fconfigure $channel -blocking 0 -translation binary; lappend ::to $channel }
set server [socket -server take -myaddr 127.0.0.1 0]
source [file join [file dirname [info script]] ../test/core/beat.tcl]
beat [lindex [fconfigure $server -sockname] 2] {
    set text [all]
    foreach c $to { if {[catch {puts -nonewline $c $text; flush $c}]} { set to [lsearch -all -inline -not $to $c]; catch {close $c} } }
}

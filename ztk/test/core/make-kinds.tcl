# The kinds of files that a person adds, for kinds.sh:
#     lookout make-kinds.tcl DIR US5MD1MC.000 FOLDER_WITH_CELLS PLACE
# DIR/cell/US5MD1MC.000 is the cell. DIR/updated has the same cell and an update,
# which deletes its first buoy. DIR/set.zip is an exchange set. DIR/s101 has a small
# chart of S-101 and an update, which adds an obstruction: both are made up here, as
# the test charts of tile57 are. The file PLACE gets the place of that buoy, LON LAT.
source [file join [file dirname [info script]] files.tcl]
lassign $argv to cell cells where

proc number {digits} { scan $digits %d }
# A record of ISO 8211 to {TAG OFFSET ...}, where the first field of each TAG begins
proc fields {r} {
    set base [number [string range $r 12 16]]
    lassign [split [string range $r 20 23] ""] size place - tag
    set out {}
    for {set at 24} {[string index $r $at] ne "\x1e"} {incr at [expr {$tag + $size + $place}]} {
        set name [string range $r $at [expr {$at + $tag - 1}]]
        set from [expr {$at + $tag + $size}]
        if {![dict exists $out $name]} { dict set out $name [expr {$base + [number [string range $r $from [expr {$from + $place - 1}]]]}] }
    }
    return $out
}
# What the field TAG of the record R has from BYTE on, and R with other BYTES there
proc at {r tag format {byte 0}} {
    binary scan $r @[expr {[dict get [fields $r] $tag] + $byte}]$format out
    return $out
}
proc change {r tag byte bytes} {
    set from [expr {[dict get [fields $r] $tag] + $byte}]
    string replace $r $from [expr {$from + [string length $bytes] - 1}] $bytes
}

set data [made::read $cell]
set records {}
for {set at 0} {$at < [string length $data]} {incr at $n} {
    set n [number [string range $data $at [expr {$at + 4}]]]
    lappend records [string range $data $at [expr {$at + $n - 1}]]
}
set buoy ""
set factor 10000000
foreach r [lrange $records 1 end] {
    set f [fields $r]
    # 17 is BOYLAT.
    if {$buoy eq "" && [dict exists $f FRID] && [at $r FRID su 7] == 17} { set buoy $r }
    if {[dict exists $f DSPM]} { set factor [at $r DSPM iu 16] }
    if {[dict exists $f VRID] && [dict exists $f SG2D]} { set points([at $r VRID a5]) [at $r SG2D i2] }
}
lassign $points([at $buoy FSPT a5]) lat lon
made::put $where "[expr {$lon / double($factor)}] [expr {$lat / double($factor)}]"

# The update: the head, the name of the data set with its number 1, and the
# record of the buoy with the word "delete".
set name [change [lindex $records 1] DSID 5 \x02]
set words [split [at $name DSID a* 7] \x1f]
if {[string length [lindex $words 2]] != 1} { error "the number of the update is \"[lindex $words 2]\"" }
set name [change $name DSID [expr {7 + [string length [join [lrange $words 0 1] .]] + 1}] 1]
set name [string map {.000 .001} $name]
set gone [change $buoy FRID 9 [binary format sc [expr {[at $buoy FRID su 9] + 1}] 2]]
foreach folder {cell updated} { made::put $to/$folder/US5MD1MC.000 $data }
made::put $to/updated/US5MD1MC.001 [lindex $records 0]$name$gone
made::put $to/set.zip [made::zip [concat {*}[lmap n {US3CU1EF US4TE3W0 US5OR2XF} { list ENC_ROOT/$n/$n.000 [made::read $cells/$n.000] }]] 1]

# ---- S-101: a square of water from 20 to 30 m, and in its update an obstruction
lassign {-76.5 -76.4 38.9 39.0} west east south north

# A record of ISO 8211 with these TAG DATA
proc record {kind args} {
    set table ""
    set body ""
    foreach {tag d} $args {
        append d \x1e
        append table $tag [format %03d%04d [string length $d] [string length $body]]
        append body $d
    }
    set base [expr {24 + [string length $table] + 1}]
    return "[format %05d [expr {$base + [string length $body]}]]3$kind 1 09[format %05d $base]   3404$table\x1e$body"
}
proc place {args} { binary format i* [lmap v $args { expr {round($v * 1e7)} }] }
proc names {args} { set n 0; join [lmap w $args { string cat $w \x1f [binary format s [incr n]] }] "" }
proc bytes {args} { binary format c* $args }
proc dsid {update counts} {
    set text [join [list "S-100 Part 10a" 5.2 INT.IHO.S-101.2.1 2.1 [expr {$update ? 2 : 1}] [format 101TESTAA.%03d $update] "" [expr {$update ? 20261222 : 20261221}]EN "" 2.0 ""] \x1f]
    set size [binary format q3i* {0 0 0} [list 10000000 10000000 [expr {$update ? 100 : 10}] {*}$counts]]
    record D DSID [bytes 10 1 0 0 0]$text DSSI $size \
        ATCS [names optimumDisplayScale depthRangeMinimumValue depthRangeMaximumValue valueOfSounding waterLevelEffect fileReference] \
        FTCS [names DataCoverage DepthArea Obstruction] ITCS [names NauticalInformation]
}
proc feature {number kind spatial place args} {
    set values [join [lmap {k v} $args { string cat [binary format sssc $k 1 0 1] $v \x1f }] ""]
    record D FRID [binary format cissc 100 $number $kind 1 1] FOID [binary format sis 550 $number 1] ATTR $values SPAS [binary format ciciic $spatial $place 1 0 0 1]
}
set start [record L FTCS "0000;&   "]
set chart $start
append chart [dsid 0 {0 1 0 1 0 1 2}] \
    [record D PRID [bytes 110 1 0 0 0 1 0 1] C2IT [place $south $west]] \
    [record D CRID [bytes 120 1 0 0 0 1 0 1] PTAS [bytes 110 1 0 0 0 1 110 1 0 0 0 2] C2IL [place $south $east $north $east $north $west]] \
    [record D SRID [bytes 130 1 0 0 0 1 0 1] RIAS [bytes 120 1 0 0 0 1 1 1]] \
    [feature 1 1 130 1 1 12000] [feature 2 2 130 1 2 20 3 30]
set update $start
append update [dsid 1 {0 0 0 0 0 0 0}] [record D PRID [binary format cisc 110 9001 1 1] C2IT [place 38.95 -76.45]] [feature 9001 3 110 9001 4 1 5 3]
made::put $to/s101/101TESTAA.000 $chart
made::put $to/s101/101TESTAA.001 $update
exit

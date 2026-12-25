# Writes a copy of an S-57 cell in which each name also has a national name:
#     lookout make-names.tcl CELL.000 OUT.000 TEXT
# A national name (NOBJNM) is in the field NATF of a feature, as UCS-2.
source [file join [file dirname [info script]] files.tcl]
namespace import made::number
lassign $argv cell out text

# A record as {TAG DATA ...}
proc fields {r} {
    set base [number [string range $r 12 16]]
    lassign [split [string range $r 20 23] ""] size place - tag
    set out {}
    for {set at 24} {$at < $base - 1} {incr at [expr {$tag + $size + $place}]} {
        set from [expr {$at + $tag}]
        set n [number [string range $r $from [expr {$from + $size - 1}]]]
        set start [expr {$base + [number [string range $r [expr {$from + $size}] [expr {$from + $size + $place - 1}]]]}]
        lappend out [string range $r $at [expr {$from - 1}]] [string range $r $start [expr {$start + $n - 1}]]
    }
    return $out
}
proc record {leader parts} {
    set table ""
    set data ""
    foreach {tag body} $parts {
        append table $tag [format %06d%06d [string length $body] [string length $data]]
        append data $body
    }
    set base [expr {24 + [string length $table] + 1}]
    string cat [format %05d [expr {$base + [string length $data]}]] [string range $leader 5 11] [format %05d $base] [string range $leader 17 19] 6604 $table \x1e $data
}

set records [made::records [made::read $cell]]
set done [list [lindex $records 0]]
if {[string first NATF $done] < 0} { error "the cell does not describe NATF" }
set names 0
foreach r [lrange $records 1 end] {
    set parts {}
    set changed 0
    foreach {tag body} [fields $r] {
        # The second byte is the level of the national text: 2 is UCS-2.
        if {$tag eq "DSSI"} { set body [string replace $body 1 1 \x02]; set changed 1 }
        lappend parts $tag $body
        if {$tag ne "ATTF"} continue
        for {set i 0} {$i + 2 < [string length $body]} {set i [expr {$end + 1}]} {
            binary scan $body @${i}su code
            set end [string first \x1f $body [expr {$i + 2}]]
            # OBJNAM is 116, and NOBJNM 301.
            if {$code == 116 && $end > $i + 2} {
                lappend parts NATF [binary format s 301][encoding convertto utf-16le $text]\x1f\0\x1e\0
                incr names
                set changed 1
            }
        }
    }
    lappend done [expr {$changed ? [record $r $parts] : $r}]
}
made::put $out [join $done ""]
puts "$names names"
exit

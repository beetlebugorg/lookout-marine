# Files for the tests, made with nothing but Tcl. make-*.tcl use these:
#   put PATH BYTES                 writes a file, and its folder
#   text WORDS                     the bytes of WORDS in UTF-8
#   zip PAIRS ?PACK?               a ZIP file with {NAME BYTES ...}, packed with 1
#   png RED GREEN BLUE             a picture of 256 x 256 in one color
#   database TABLES                a file of SQLite with {NAME COLUMNS ROWS ...}. A
#                                  value is {int N}, {text WORDS}, or {blob BYTES}
#   records BYTES                  the records of a chart cell, which is ISO 8211
#   mbtiles PATH COLOR WEST SOUTH EAST NORTH    a chart in one color
namespace eval made { namespace export number }

proc made::put {path data} {
    file mkdir [file dirname $path]
    set f [open $path wb]
    puts -nonewline $f $data
    close $f
}
proc made::read {path} { set f [open $path rb]; set data [::read $f]; close $f; return $data }
proc made::text {words} { encoding convertto utf-8 $words }

# The digits can begin with zeros.
proc made::number {digits} { scan $digits %d }
proc made::records {data} {
    set out {}
    for {set at 0} {$at < [string length $data]} {incr at $n} {
        set n [number [string range $data $at [expr {$at + 4}]]]
        lappend out [string range $data $at [expr {$at + $n - 1}]]
    }
    return $out
}

proc made::zip {pairs {pack 0}} {
    set out ""
    set list ""
    foreach {name data} $pairs {
        set name [text $name]
        set in [expr {$pack ? [zlib deflate $data] : $data}]
        # 33 is the first day that a ZIP file can say: 1 January 1980.
        set about [binary format sssssiiiss 20 0x800 [expr {$pack ? 8 : 0}] 0 33 [zlib crc32 $data] [string length $in] [string length $data] [string length $name] 0]
        append list "PK\x01\x02" [binary format s 20] $about [binary format sssii 0 0 0 0 [string length $out]] $name
        append out "PK\x03\x04" $about $name $in
    }
    set n [expr {[llength $pairs] / 2}]
    return $out$list[string cat "PK\x05\x06" [binary format ssssiis 0 0 $n $n [string length $list] [string length $out] 0]]
}

proc made::png {red green blue} {
    set out "\x89PNG\r\n\x1a\n"
    set row "\0[string repeat [binary format ccc $red $green $blue] 256]"
    foreach {name data} [list IHDR [binary format IIccccc 256 256 8 2 0 0 0] IDAT [zlib compress [string repeat $row 256]] IEND ""] {
        append out [binary format I [string length $data]] $name $data [binary format I [zlib crc32 $name$data]]
    }
    return $out
}

# ---- A file of SQLite: https://www.sqlite.org/fileformat2.html
# The ztcl that people install has no SQLite, and Lookout has none either. A table
# here is a list of leaves with one page above them, so it has at most some hundred.
proc made::Varint {n} {
    set out [binary format c [expr {$n & 127}]]
    while {[set n [expr {$n >> 7}]]} { set out [binary format c [expr {$n & 127 | 128}]]$out }
    return $out
}
proc made::Row {id values} {
    set types ""
    set body ""
    foreach v $values {
        lassign $v kind data
        switch $kind {
            int { append types [Varint 4]; append body [binary format I $data] }
            text { set data [text $data]; append types [Varint [expr {13 + 2 * [string length $data]}]]; append body $data }
            blob { append types [Varint [expr {12 + 2 * [string length $data]}]]; append body $data }
        }
    }
    set body [Varint [expr {[string length $types] + 1}]]$types$body
    if {[string length $body] > 4000} { error "a row of [string length $body] bytes needs more than one page" }
    return [Varint [string length $body]][Varint $id]$body
}
# A page of CELLS, with SKIP bytes free at its start. ABOVE is the last page below it.
proc made::Leaf {cells {skip 0} {above ""}} {
    set at 4096
    set data ""
    set places ""
    foreach c $cells {
        incr at -[string length $c]
        set data $c$data
        append places [binary format S $at]
    }
    set head [binary format cSSSc [expr {$above eq "" ? 13 : 5}] 0 [llength $cells] $at 0]
    if {$above ne ""} { append head [binary format I $above] }
    append head $places
    return $head[string repeat \0 [expr {$at - $skip - [string length $head]}]]$data
}
proc made::database {tables} {
    set pages {}
    set master {}
    foreach {name columns rows} $tables {
        set root [expr {[llength $pages] + 2}]
        lappend pages ""
        set leaves {}
        set cells {}
        set size 0
        set id 0
        foreach row $rows {
            set c [Row [incr id] $row]
            if {$size + [string length $c] + 2 > 4000} { lappend leaves [list $cells [expr {$id - 1}]]; set cells {}; set size 0 }
            lappend cells $c
            incr size [expr {[string length $c] + 2}]
        }
        if {$leaves eq ""} { lset pages end [Leaf $cells] } else {
            lappend leaves [list $cells $id]
            set below {}
            foreach l $leaves {
                lappend pages [Leaf [lindex $l 0]]
                set last [expr {[llength $pages] + 1}]
                lappend below [binary format I $last][Varint [lindex $l 1]]
            }
            lset pages [expr {$root - 2}] [Leaf [lrange $below 0 end-1] 0 $last]
        }
        lappend master [Row [expr {[llength $master] + 1}] [list {text table} [list text $name] [list text $name] [list int $root] [list text "CREATE TABLE ${name}($columns)"]]]
    }
    set head "SQLite format 3\0"
    append head [binary format Scccccc 4096 1 1 0 64 32 32] [binary format I* [list 1 [expr {[llength $pages] + 1}] 0 0 1 4 0 0 1 0 0 0]] [string repeat \0 20] [binary format II 1 3045000]
    return $head[Leaf $master 100][join $pages ""]
}

proc made::mbtiles {path color west south east north} {
    set about {}
    foreach {name value} [list name [file tail $path] format png type baselayer minzoom 8 maxzoom 14 bounds $west,$south,$east,$north] {
        lappend about [list [list text $name] [list text $value]]
    }
    set tile [png {*}$color]
    set tiles {}
    set pi [expr {acos(-1)}]
    for {set z 8} {$z < 15} {incr z} {
        set n [expr {1 << $z}]
        lassign [lmap lon [list $west $east] { expr {int(($lon + 180) / 360.0 * $n)} }] x0 x1
        lassign [lmap lat [list $north $south] { expr {int((1 - asinh(tan($lat * $pi / 180)) / $pi) / 2 * $n)} }] y0 y1
        for {set x $x0} {$x <= $x1} {incr x} {
            for {set y $y0} {$y <= $y1} {incr y} { lappend tiles [list [list int $z] [list int $x] [list int [expr {$n - 1 - $y}]] [list blob $tile]] }
        }
    }
    put $path [database [list metadata "name text, value text" $about \
        tiles "zoom_level integer, tile_column integer, tile_row integer, tile_data blob" $tiles]]
}

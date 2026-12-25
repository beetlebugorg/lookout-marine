# The server of NOAA for noaa.sh: a list of four charts, and their zips.
#     serve-noaa.tcl FOLDER CELLS
# A file in FOLDER changes what it does: `down` answers nothing, `slow` stops in the
# middle of a zip, and `new` lists a new edition of US4TE3W0.
source [file join [file dirname [info script]] files.tcl]
source [file join [file dirname [info script]] serve-http.tcl]
set cells [lindex $argv 1]
# The name, the district, and the box: WEST SOUTH EAST NORTH. The two of scale 4
# overlap, so the waters 5 and 7 both need them. US4TE9X9 is a copy of another chart,
# with a name of its own.
set charts {US3CU1EF 5 {-77 35 -75 36} US4TE3W0 7 {-78 33 -76 35.5} US4TE9X9 5 {-77 35 -76 36} US5OR2XF 13 {-124 45 -123 46}}
foreach {name district box} $charts {
    set from [expr {$name eq "US4TE9X9" ? "US4TE3W0" : $name}]
    set zips($name) [made::zip [list ENC_ROOT/$name/$name.000 [string map [list $from $name] [made::read $cells/$from.000]]] 1]
}
set large [string repeat [binary format c* [lmap n [lrepeat 256 0] { expr {[incr byte] - 1} }]] 12000]

proc catalog {} {
    set out "<ENC_Product_Catalog><date_valid>20260301</date_valid>"
    foreach {name district box} $::charts {
        lassign $box w s e n
        set edition [expr {$name eq "US4TE3W0" && [is_on new] ? 999 : 1}]
        append out "<cell><name>$name</name><lname>$name</lname><cscale>80000</cscale><edtn>$edition</edtn><updn>0</updn><isdt>20260301</isdt>" \
            "<zipfile_location>https://www.charts.noaa.gov/ENCs/$name.zip</zipfile_location><zipfile_size>[string length $::zips($name)]</zipfile_size>" \
            "<coast_guard_district>$district</coast_guard_district><panel><vertex><lat>$s</lat><long>$w</long></vertex>" \
            "<vertex><lat>$n</lat><long>$e</long></vertex></panel></cell>"
    }
    return "$out</ENC_Product_Catalog>"
}
# Each answer is the last one of its connection.
proc answer {to path} {
    set name [file rootname [file tail $path]]
    switch $path {
        /large { reply $to 200 $::large }
        /moved { reply $to 302 "" Location /large }
        /round { reply $to 302 "" Location /round }
        /other { reply $to 302 "" Location ftp://127.0.0.1/large }
        /short { reply $to 200 hello Content-Length 500 }
        /quiet { reply $to 200 hello Content-Length 500; return [later 3000 [list end $to]] }
        default {
            if {[is_on down]} { return [end $to] }
            if {$name eq "ENCProdCat"} { reply $to 200 [catalog] } elseif {![info exists ::zips($name)]} { reply $to 404 } else {
                set zip $::zips($name)
                set n [string length $zip]
                if {$name eq "US4TE3W0" && [is_on slow]} {
                    reply $to 200 [string range $zip 0 [expr {$n / 2 - 1}]] Content-Length $n
                    return [stuck $to]
                }
                reply $to 200 $zip
            }
        }
    }
    end $to
}
proc stuck {to} { if {[is_on slow]} { later 50 [list stuck $to] } else { end $to } }
serve

# A map service for online.sh.
#     serve-online.tcl FOLDER
# /style.json is a map style with PNG tiles, /red.json another one with the same names
# in it, and /n0.json and so on have a name of their own. The tiles of /broken.json do
# not come, and /gap.json has one hole in each 16 tiles. /spy.json is one that names
# files of this device. /satellite/tiles.json is a TileJSON, and /satellite/moved.json
# an address that moved to it. They have a folder of their own, because the core takes
# a style.json beside a TileJSON. With the file FOLDER/slow, a tile takes 5 seconds.
source [file join [file dirname [info script]] files.tcl]
source [file join [file dirname [info script]] serve-http.tcl]
set credit "<a href='https://example.org'>&copy; The mappers</a>"
# Squares of two colors, so that a person sees each tile.
foreach dark {0 1} { foreach {kind red} {t 40 gap 40 red 220} { set tiles($kind$dark) [made::png $red [expr {120 + 60 * $dark}] [expr {200 - 80 * $dark}]] } }

proc line {to path} { return "$::others($to) $path" }
proc json {to text} { reply $to 200 $text Content-Type application/json }
proc source_ {tiles} { return "\"tiles\":\[\"$tiles\"\],\"minzoom\":0,\"maxzoom\":16,\"attribution\":\"$::credit\"" }
proc style {to name tiles {id a}} {
    json $to "{\"version\":8,\"name\":\"$name\",\"sources\":{\"$id\":{\"type\":\"raster\",\"tileSize\":256,[source_ $tiles]}},\"layers\":\[{\"id\":\"a\",\"type\":\"raster\",\"source\":\"$id\"}\]}"
}
proc answer {to path} {
    set base http://127.0.0.1:$::port
    set all "{z}/{x}/{y}.png"
    if {[regexp {^/(t|red|gap)/(\d+)/(\d+)/(\d+)\.png$} $path - kind z x y]} {
        if {$kind eq "gap" && $x % 4 == 0 && $y % 4 == 0} { return [reply $to 503] }
        set tile [list reply $to 200 $::tiles($kind[expr {($x + $y) % 2}]) Content-Type image/png]
        return [if {[is_on slow]} { later 5000 $tile } else $tile]
    }
    switch -glob $path {
        /style.json { style $to "Harbor map" $base/t/$all }
        /red.json { style $to "Red map" $base/red/$all }
        /broken.json { style $to Broken $base/broken/$all }
        /gap.json { style $to Gap $base/gap/$all }
        /spy.json { style $to Spy file://$::folder/secret/$all }
        /broken/* { reply $to 503 }
        /n*.json { set name [file rootname [file tail $path]]; style $to $name $base/t/$all $name }
        /satellite/tiles.json { json $to "{\"tilejson\":\"2.2.0\",\"name\":\"Satellite\",[source_ $base/t/$all]}" }
        /satellite/moved.json { reply $to 302 "" Location /satellite/tiles.json }
        default { reply $to 404 }
    }
}
serve

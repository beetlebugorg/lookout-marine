# test/core/pictures.sh runs this, with a new start of the app for each STEP.
#: test raster.add-2 {the real core shows a picture in its place, and a KAP becomes one}
#: test raster.select-2 {next, next, and next: the first, the second, none, and a restart keeps the choice}
#: test raster.hide-enc-2 {only the picture shows where one is, and a restart keeps it}
#: test raster.folder-2 {a folder with three pictures adds three}
#: test raster.forget-2 {after a restart there is no picture in the list}
lassign $argv step dir chart
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc pass {ms} { set end [expr {[clock milliseconds] + $ms}]; while {[clock milliseconds] < $end} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick } }
proc check {what condition} {
    set end [expr {[clock milliseconds] + 30000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { puts "FAILED $::step: $what: [::lookout::raster list] [.picture cget -text] [colors]"; exit 1 }
        pass 20
    }
    puts "ok $what"
}
# The share of red and of green in percent, in the part that no label covers
proc colors {} {
    image create photo shot -data [ztk::snapshot .chart]
    set red 0; set green 0; set n 0
    foreach row [lrange [shot data] 100 449] {
        foreach p [lrange $row 0 699] {
            incr n
            scan $p #%2x%2x%2x r g b
            if {$r > 180 && $g < 70 && $b < 70} { incr red } elseif {$g > 150 && $r < 70 && $b < 70} { incr green }
        }
    }
    image delete shot
    list [expr {100 * $red / $n}] [expr {100 * $green / $n}]
}
proc red {} { lindex [colors] 0 }
proc green {} { lindex [colors] 1 }
proc names {} { lmap p [::lookout::raster list] { dict get $p name } }
proc shows {} { lmap p [hud::pictures] { if {![dict get $p active]} continue; dict get $p name } }
proc to {lon lat} { ::lookout::chart go $lon $lat -scale 20000; pass 300 }

wm geometry . 800x600
splash::done
if {$step eq "add"} {
    start::over
    chart::Add [list $chart]
    check "the chart is open" {[::lookout::chart state] eq "open"}
    pass 500
    to -76.47 38.975
    check "no picture is there" {[hud::pictures] eq "" && [.picture cget -text] eq ""}
    proc tk_chooseDirectory {args} { return $::dir/folder }
    chart::folder
    check "a folder with three pictures adds three" {[llength [names]] == 3 && [dict get [charts::Find $::dir/folder] pictures] == 3}
    to -76.47 38.975
    check "two of them are here, and the first one shows" {[lmap p [hud::pictures] { dict get $p name }] eq {Bing ESRI} && [shows] eq "Bing" && [red] > 20 && [green] == 0}
    # The last depths of the chart can come after the first look at it.
    check "the chart is whole" {![::lookout::chart building] && [red] == [pass 300; red]}
    set with [red]
    hud::Alone 1
    check "only the picture shows" {[red] > 95 && [string match "* chart hidden" [.picture cget -text]]}
    hud::Alone 0
    check "the chart is on it again" {abs([red] - $::with) <= 3}
    hud::NextPicture
    check "the next one is the second" {[shows] eq "ESRI" && [green] > 20 && [red] == 0}
    hud::NextPicture
    check "then comes none" {[shows] eq "" && [colors] eq {0 0} && [string match "* off" [.picture cget -text]]}
    hud::NextPicture
    check "and then the first one" {[shows] eq "Bing" && [red] > 20}
    to -76.55 39.27
    check "the third one shows in its place" {[shows] eq "Google" && [red] > 90}
    chart::Add [list $dir/sheet.kap]
    check "the KAP became a picture" {[dict exists [charts::Find $::dir/sheet.kap] pictures] && [dict get [charts::Find $::dir/sheet.kap] pictures] == 1 && [llength [names]] == 4}
    to -69.95 41.05
    check "it shows in its place" {[llength [shows]] == 1 && [red] > 20}
    to -76.47 38.975
    hud::NextPicture
    hud::Alone 1
    check "the second one alone, for the next start" {[shows] eq "ESRI" && [green] > 95}
} elseif {$step eq "again"} {
    check "the four pictures are there again" {[llength [names]] == 4}
    to -76.47 38.975
    check "the second one shows, and the chart is hidden" {[shows] eq "ESRI" && [::lookout::raster hidechart] && [green] > 95}
    proc tk_messageBox {args} { return ok }
    commands::run forget
    check "the pictures are gone, and the chart stays" {[charts::WithPictures] eq "" && [hud::pictures] eq "" && [llength [::lookout::library list]] == 1 && [colors] eq {0 0}}
} else {
    check "the chart is open" {[::lookout::chart state] eq "open"}
    to -76.47 38.975
    check "no picture is in the list" {[names] eq "" && [llength [::lookout::library list]] == 1 && [colors] eq {0 0}}
}
pass 500
exit

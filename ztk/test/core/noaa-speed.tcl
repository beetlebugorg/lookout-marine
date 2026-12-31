# noaa-speed.sh starts this in the app: DIR LON LAT ZOOM. Each line has the
# seconds since the list of NOAA was read, and what is there.
lassign $argv dir lon lat zoom
set argv ""
set lacks $dir/lacks
set f [open $dir/port]
set port [read $f]
close $f
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
set net::instead [list https://www.charts.noaa.gov http://127.0.0.1:$port]
# With no screen the clock jumps from timer to timer, so the patience of the
# loader would be over before a file is here.
set net::quiet 1000000000
proc until {script seconds} {
    set end [expr {[clock milliseconds] + $seconds * 1000}]
    while {[clock milliseconds] < $end} {
        if {[file exists $::lacks]} { exit 1 }
        if {[uplevel #0 [list expr $script]]} { return 1 }
        after 10 { set ::tick 1 }
        vwait ::tick
    }
    return 0
}
proc S {key} { dict get [lookout::noaa state] $key }
proc charts {} { llength [lookout::library charts] }
proc say {what} { puts [format "speed: %6.1f s  %3d charts  %s" [expr {([clock milliseconds] - $::began) / 1000.0}] [charts] $what] }

until {[lindex [lookout::chart state] 0] eq "open"} 30
lookout::chart go $lon $lat -zoom $zoom
set noaa::agreed 1
looks::Turn 1
if {![until {[S total] || [S look] eq "done"} 120]} { puts "speed: no list came: [lookout::noaa state]"; exit 1 }
set began [clock milliseconds]
set view [S lacks]
say "the view lacks $view"
until {[charts] || [S look] eq "done"} 300
say "the first one"
until {[S look] ne "getting" || ([S catalog] && ![S lacks])} 600
say "all of the view, look [S look]"
until {[S look] ne "getting"} 900
say "the overview of all waters too, look [S look], [S lacks] missing"
exit

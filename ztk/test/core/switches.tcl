# Each setting of the app, on and off, with the real core and real charts:
#
#   LOOKOUT_COPY=1 lookout test/core/switches.tcl CHART.pmtiles [FOLDER]
#
# It presses the control on its page as a person does, asks the core for the
# value, closes the page, and looks if the picture of the chart changed. Then it
# puts the setting back and looks if the picture is the old one. FOLDER gets a
# picture of the chart before and after each one.
#
# One line for each control: the ID of ztk/features.md, "ok" or "FAILED", the
# words, the values, and what the chart did. "same" is no failure: at this place
# the chart has nothing that the setting changes.

lassign $argv chart folder
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv [list $chart]
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1

proc wait {ms} { after $ms {incr ::tick}; vwait ::tick }
proc until {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        wait 20
    }
    return 1
}
# The picture of the chart, after it was the same for a while
proc picture {{name ""}} {
    set last ""
    set same 0
    set end [expr {[clock milliseconds] + 15000}]
    while {$same < 8 && [clock milliseconds] < $end} {
        wait 25
        set new [ztk::snapshot .chart]
        if {$new eq $last && ![lookout::chart building]} { incr same } else { set same 0 }
        set last $new
    }
    if {$name ne "" && $::folder ne ""} {
        set f [open [file join $::folder $name.png] wb]
        puts -nonewline $f $last
        close $f
    }
    return $last
}
proc show {page} { if {[page::at] ne $page} { page::open {*}$page; wait 350 } }
proc hide {} { page::close; until {![winfo exists .page]}; wait 60 }

set bad 0
set n 0
# ID NAME PAGE WORDS BACK: presses WORDS on PAGE, and then BACK. Both are lists
# of controls.
proc try {id name page words back} {
    incr ::n
    set key [format %02d-%s $::n $name]
    if {[catch {
        set was [lookout::mariner get $name]
        set before [picture $key-a]
        show $page
        foreach w $words { drive::click {*}$w; wait 30 }
        set now [lookout::mariner get $name]
        hide
        set after [picture $key-b]
        show $page
        foreach w $back { drive::click {*}$w; wait 30 }
        set end [lookout::mariner get $name]
        hide
        set again [picture]
    } err]} {
        puts "$id FAILED $name: [string map {\n " "} $err]"
        incr ::bad
        catch hide
        return
    }
    set why {}
    if {$now eq $was} { lappend why "the core still has $was" }
    if {$end ne $was} { lappend why "it did not go back: $end and not $was" }
    if {$again ne $before} { lappend why "the picture did not go back" }
    if {$why ne ""} { incr ::bad }
    puts "$id [expr {$why eq "" ? "ok" : "FAILED"}] $name: $was -> $now -> $end, chart [expr {$after ne $before ? "changed" : "same"}][expr {$why ne "" ? " ([join $why {, }])" : ""}]"
}
proc switch_ {id name page words} { set w [list [list $words -role "check box"]]; try $id $name $page $w $w }

if {![until {[lookout::chart state] eq "open"}]} { puts "chart.open-view FAILED the chart does not open"; exit 1 }
after 700 {incr ::tick}; vwait ::tick
if {[winfo exists .start]} start::close
page::close
lookout::chart follow 0
lookout::chart go -76.4735 38.9665
wait 300
lookout::chart zoom [expr {14.2 - [lindex [lookout::chart view] 2]}] -ease no
wait 1500
# The start: what a person sees after the first start of the app
foreach {k v} {scheme day category other simple-symbols 0 sectors 0 boundaries symbolized shades 4 depth-unit meters soundings on
    names 1 light-descriptions 1 other-text 1 size 1.0 data-quality 0 meta-bounds 0 overscale 1 isolated-dangers 0 callouts 0 dates 1 mark-dates 0
    shallow-contour 2.0 safety-contour 5.0 deep-contour 10.0 safety-depth 5.0} {
    if {[catch {lookout::mariner set $k $v} err]} { puts "   start: $k: $err" }
}

try settings.scheme scheme Display {{Dusk -in .page}} {{Day -in .page}}
try settings.scheme scheme Display {{Night -in .page}} {{Day -in .page}}
try settings.category category Display {{Base -in .page}} {{All -in .page}}
try settings.category category Display {{Standard -in .page}} {{All -in .page}}
switch_ settings.symbols simple-symbols Display "Simple symbols"
switch_ settings.symbols sectors Display "Full lines of the lights"
switch_ settings.symbols boundaries Display "Symbols on boundaries"
try settings.sizes size Display {{"All symbols and text: more"} {"All symbols and text: more"}} {{"All symbols and text: less"} {"All symbols and text: less"}}
try settings.contours safety-contour Depths {{"Safety line: more"}} {{"Safety line: less"}}
try settings.contours shallow-contour Depths {{"Shallow water: more"} {"Shallow water: more"}} {{"Shallow water: less"} {"Shallow water: less"}}
try settings.contours deep-contour Depths {{"Deep water: less"} {"Deep water: less"}} {{"Deep water: more"} {"Deep water: more"}}
try settings.contours safety-depth Depths {{"Bold depth numbers: more"} {"Bold depth numbers: more"}} {{"Bold depth numbers: less"} {"Bold depth numbers: less"}}
try settings.shades shades Depths {{Two -in .page}} {{Four -in .page}}
try settings.depth-unit depth-unit Depths {{Feet -in .page}} {{Meters -in .page}}
try settings.soundings soundings Depths {{Never -in .page}} {{Always -in .page}}
switch_ settings.text names Text "Names of places"
switch_ settings.text light-descriptions Text Lights
switch_ settings.text other-text Text "Other text"
switch_ settings.quality overscale Advanced "Zoomed in too far"
switch_ settings.quality isolated-dangers Advanced "Dangers in shallow water"
switch_ settings.quality data-quality Advanced "Quality of the survey"
switch_ settings.quality callouts Advanced "Signs for more information"
switch_ settings.quality meta-bounds Advanced "Edges of the data"
switch_ settings.dates dates Advanced "Seasonal objects"
switch_ settings.dates mark-dates Advanced "Mark seasonal objects"
try settings.view-date date Date {{"Month: more"} {"Month: more"} {"Month: more"} {"Month: more"} {"Month: more"} {"Month: more"}} {{"Back to today"}}
puts "$n controls, $bad failed"
exit [expr {$bad > 0}]

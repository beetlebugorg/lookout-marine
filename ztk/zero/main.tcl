# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: MIT
# Lookout Marine with charts that were drawn before, and no core: for a board with
# no operating system. The screens are the ones of the app, unchanged.
#
# Made from ztk/app/main.tcl and ztk/test/app/screen.tcl of lookout-marine.

set home [file dirname [file normalize [info script]]]
source $home/core.tcl
# With a drawn chart in the folder (`chart.t57` of `tile57 drawing --area`, and the
# two readers of tile57), the chart is shapes. Without it, it is prepared pictures.
set chart [expr {[file exists $home/chart.t57] ? "drawn" : "cards"}]
if {$chart eq "drawn"} {
    source $home/drawing.tcl
    source $home/region.tcl
    source $home/drawn.tcl
} else {
    source $home/cards.tcl
}
source $home/ask.tcl

# The files of the app, in the order of its own main.tcl
set f [open $home/app/main.tcl]
regexp -line {^foreach file \{([^\}]*)\}} [read $f] - files
close $f
foreach file $files { source [file join $home app $file.tcl] }
set f [open $home/app/theme.css]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

# The stand-in of the tests says what the core knows: here no boat, no plugin, and
# no picture under the chart.
set ::plugins {}
source $home/standin.tcl
core::screen
set ::core::fix {state none}
core::boat {value 0 age 0 state none} {value 0 age 0 state none} {value 0 age 0 state none}
set ::core::sets {{path /charts name "Annapolis, NOAA" on 1 read 1 charts 1 pictures 0 unprepared 0 refused 0 outdated 0 noaa 0 size 0 bands {Overview 0 General 0 Coastal 0 Approach 0 Harbor 1 Berthing 0}}}
set ::core::charts {/charts/annapolis}

# The chart, the numbers of the chart, and day and night are real here.
core::does chart {verb args} { ${::chart}::chart $verb {*}$args }
rename ::lookout::chart {}
proc ::lookout::chart {verb args} { ${::chart}::chart $verb {*}$args }
core::does pick {verb args} {
    if {$verb eq "at"} { ask::at {*}[lrange $args 0 1] [lindex $args end] } else { {*}[lindex $args end] ok "" }
}
proc ::lookout::view {w} { ${::chart}::view $w }
proc ::lookout::build {} { return "" }
bind . <<LookoutMariner>> {+${::chart}::scheme [::lookout::mariner get scheme] }
proc Angle {v width plus minus} {
    set a [expr {abs($v)}]; set d [expr {int($a)}]; set m [format %06.3f [expr {($a - $d) * 60}]]
    if {$m eq "60.000"} { incr d; set m 00.000 }
    return [format %0*d $width $d]°$m'[expr {$v < 0 ? $minus : $plus}]
}
proc ::lookout::format {verb args} {
    switch $verb {
        position { return "[Angle [lindex $args 1] 2 N S] [Angle [lindex $args 0] 3 E W]" }
        scale { return "1:[regsub -all {(\d)(?=(\d{3})+$)} [expr {round([lindex $args 0])}] {\1,}]" }
        band {
            set n [lindex $args 0]
            foreach {top name} {4000 Berthing 22000 Harbor 90000 Approach 350000 Coastal 1500000 General} { if {$n <= $top} { return $name } }
            return Overview
        }
    }
}

# As on a tablet: made for a finger, the light look of the app, the keyboard on the
# screen, and "More" in the bar. The numbers of the boat come when there is a boat,
# so the chart has nearly the whole screen.
set ::app::finger 1
catch { ztk::style theme ember }
catch { ztk::style scheme light }
catch { ztk::keyboard configure -mode on }
# This build knows only the chart. What it can not do is not offered, and what it
# says about the water is what the tiles really have.
rename screen::Bar screen::BarOfAll
proc screen::Bar {free args} {
    BarOfAll $free {*}$args
    # No boat is connected, so only the place of the cross stands in the bar.
    pack forget .bar.line
    foreach n {speed course depth} { grid forget .bar.numbers.$n }
    foreach b {charts source settings} {
        set b .bar.buttons.$b
        if {![winfo exists $b] || [grid info $b] eq ""} continue
        # The two that are left share the bar.
        grid columnconfigure .bar.buttons [dict get [grid info $b] -column] -weight 0 -uniform "" -minsize 0
        grid forget $b
    }
    update idletasks
}
proc chart::menu {x y} {}
proc menu::More {} {
    page::to "Go to a place" "" "" goto::place 0 icon-none
    page::to "Show all of the chart" "" "" {menu::Leave fit} 0 icon-none
}
rename start::show start::ShowAll
proc start::show {} {
    ShowAll
    foreach b {noaa open online} { pack forget .start.$b }
    .start.look configure -text "Show the chart"
    pack configure .start.look -pady {20 24}
    screen::layout
}
# A position is "38.9717, -76.4617", or "38 58.3 N 76 27.7 W" with its two letters,
# also with seconds and with the signs of a copied one. A scale is "25,000",
# "1:25000", or "25k". A text that can mean two places means none: the answer is
# empty, as from the core, and the panel says what it takes.
proc ::lookout::parse {kind text} {
    set text [string toupper [string trim $text]]
    if {$kind eq "scale"} {
        if {![regexp {^(?:1\s*:\s*)?([0-9]+|[0-9]{1,3}(?:[, ][0-9]{3})+|[0-9]+\.[0-9]+(?=\s*K))\s*(K?)$} $text - n k]} return
        # scan, as Tcl reads 010 as eight
        set n [expr {[scan [string map {, {} { } {}} $n] %f] * ($k eq "K" ? 1000 : 1)}]
        return [expr {$n > 0 ? $n : ""}]
    }
    set text [string map {\u2212 - \u00b0 " " \u00ba " " ' " " \u2019 " " \u2032 " " \" " " \u201d " " \u2033 " "} $text]
    set n {([0-9]+(?:\.[0-9]+)?)}
    if {[regexp "^(\[-+]?$n)(?:\\s*,\\s*|\\s+(?=\[-+]))(\[-+]?$n)\$" $text - lat - lon]} {
        set lat [scan $lat %f]
        set lon [scan $lon %f]
    } else {
        # 38-58.3N is a way to write it too.
        regsub -all {([0-9])-(?=[0-9])} $text {\1 } text
        set half "$n\(?:\\s+$n)?(?:\\s+$n)?"
        if {[regexp "^$half\\s*(\[NS])\[\\s,;/]*$half\\s*(\[EW])\$" $text - a b c h d e f k]} {
        } elseif {![regexp "^(\[NS])\\s*$half\[\\s,;/]*(\[EW])\\s*$half\$" $text - h a b c k d e f]} return
        set lat [Degrees $a $b $c]
        set lon [Degrees $d $e $f]
        if {$lat eq "" || $lon eq ""} return
        if {$h eq "S"} { set lat [expr {-$lat}] }
        if {$k eq "W"} { set lon [expr {-$lon}] }
    }
    if {abs($lat) > 85 || abs($lon) > 180} return
    return [list $lon $lat]
}
# Degrees, minutes, and seconds as one number: only the last one has a fraction,
# and minutes and seconds are less than 60. Empty for all else.
proc ::lookout::Degrees {d m s} {
    if {($m ne "" && [string first . $d] >= 0) || ($s ne "" && [string first . $m] >= 0)} return
    foreach v {m s} { set $v [expr {[set $v] eq "" ? 0.0 : [scan [set $v] %f]}] }
    if {$m >= 60 || $s >= 60} return
    return [expr {[scan $d %f] + $m / 60 + $s / 3600}]
}

namespace eval board {
    # These two lines stay on the chart always.
    variable words "Not for navigation.\nSafety line 10 m. Depths in meters."
}
proc board::quiet {} { catch { destroy .note }; screen::layout }
proc board::open {} {
    variable words
    foreach {w text} [list .truth $words .nochart "No chart here"] {
        frame $w
        ztk::class $w add card
        ztk::class $w add small
        label $w.text -text $text -justify left
        pack $w.text -padx 12 -pady 6
    }
    app::on .truth <<LookoutView>> board::look
    bind .scale <Configure> {+after idle {catch board::look}}
    look
}
proc board::look {} {
    # Above the scale, which grows when the chart is larger than its survey
    set top [expr {[winfo exists .scale] && [winfo ismapped .scale] ? [winfo y .scale] - 12 : [winfo height .] - 76}]
    place .truth -x 16 -y $top -anchor sw
    if {[${::chart}::covered]} { place forget .nochart } else { place .nochart -relx .5 -rely .5 -y -60 -anchor center }
}

ask::open $home/ask
if {$chart eq "drawn"} { drawn::open $home/chart.t57 -76.4767 38.9763 13.4 } else { cards::open $home/charts -76.4767 38.9763 13.4 }
set ::hud::nowhere {"Move the chart to read a place" screen::turn}
window::size
splash::show
screen::open
glass::drift
board::open
# The compass turns the chart, and this build cannot.
rename screen::Place screen::PlaceAll
# And the buttons of the zoom stay, as not each panel feels two fingers.
proc screen::Place {} {
    variable compact
    variable opened
    PlaceAll
    place forget .compass
    if {$compact && !$opened && [page::at] eq "" && ![winfo exists .goto] && ![pick::shown]} {
        place .zoom -x [expr {[winfo width .chart] - 12}] -y [expr {[winfo height .chart] - [winfo reqheight .bar] - 12}] -anchor se
    }
}
start::show
. configure -menu {}
raise .splash
after 1300 {splash::done}
if {[info exists ::env(ZERO_SHOT)]} {source $::env(ZERO_SHOT)}

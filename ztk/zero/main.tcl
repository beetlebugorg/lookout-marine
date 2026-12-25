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
source $home/splash.tcl

foreach file {app motion net icons chart/gestures chart/ripple chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/picture hud/buttons hud/fix hud/work hud/what pick/report pick/aim pick/hover alarm/sound alarm/banner library/ready page settings/chart library/charts noaa/coast noaa/waters online/links plugins boat/nearby boat/tables settings/advanced licenses about window commands menu screen start} { source [file join $home app $file.tcl] }
set f [open $home/app/theme.css]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

proc core::boat {speed course depth} {
    set ::core::values [dict create navigation.speedOverGround $speed navigation.courseOverGroundTrue $course environment.depth.belowTransducer $depth]
}

proc core::tell {args} { foreach e $args { event generate . <<Lookout$e>> }; update }

# The five plugins. ::core::set has the values that a person changed, ID to
# {KEY VALUE ...}, and ::core::answer the state of each connection.
proc core::plugins {} {
    lmap p $::core::plugins {
        set id [dict get $p id]
        set items {}
        dict set p settings [lmap s [dict get $p settings] {
            set key [dict get $s key]
            if {[dict exists $::core::config $id $key]} { dict set s value [dict get $::core::config $id $key] }
            if {[dict get $s kind] eq "list"} { foreach r [dict get $s value] { lappend items [dict create id [dict get $r id] state $::core::answer detail ""] } }
            set s
        }]
        dict set p items $items
        set p
    }
}


proc core::screen {} {
    clear
    set ::licenses::find ""
    set ::licenses::copied ""
    nearby::Stop
    namespace eval ::lan { variable now {} on 1 }
    namespace eval ::core {
        variable state open building 0 withdrawn 0 view {-76.4767 38.9763 14 0} scale 25000.0 overscale 1.0 follow off courseup off
        variable fix {state none} pins {} at {-76.4663 38.9702} symbol {} objects {} alerts {} remembered 0 plugins {} table {} open 0 file {} config {} answer reconnecting scheme day mariner {} languages {} charts {} sets {} noaa {} here {} online {} pictures {} layers {} alone 0 added {} progress {state idle path {} done 0 total 0 chart {} reason {}} marks {} on {} full 0
    }
    boat {value 0 age 0 state none} {value 0 age 0 state none} {value 0 age 0 state none}
    does chart {verb args} {
        switch $verb {
            view - scale - overscale - state - pins { return [set ::core::$verb] }
            building - withdrawn { return [set ::core::$verb] }
            remembered { return $::core::remembered }
            follow - courseup { if {$args eq ""} { return [set ::core::$verb] } }
            place { {*}[lindex $args end] ok $::core::at }
            pin { set ::core::pins [list [lindex $args 0] [list 640 300]] }
            unpin { set ::core::pins {} }
        }
        return
    }
    does boat {verb args} {
        if {$verb eq "position"} { return $::core::fix }
        lmap path $args { dict get $::core::values $path }
    }
    does pick {verb args} { {*}[lindex $args end] ok [expr {$verb eq "symbol" ? $::core::symbol : $::core::objects}] }
    # The marks are {id ID name NAME lon LON lat LAT} in ::core::marks. A press at
    # the place ::core::on is on the first of them.
    does marker {verb args} {
        variable marks
        set id [lindex $args 0]
        switch $verb {
            add { lappend marks [set new [list id [expr {[llength $marks] + 1}] name "Mark [expr {[llength $marks] + 1}]" lon [lindex $args 0] lat [lindex $args 1]]] }
            rename { set marks [lmap m $marks { if {[dict get $m id] == $id} { dict set m name [lindex $args 1] }; set m }] }
            remove { set marks [lmap m $marks { if {[dict get $m id] == $id} continue; set m }] }
        }
        {*}[lindex $args end] {*}[switch $verb {
            at { list ok [expr {[lrange $args 0 1] eq $::core::on ? [lindex $marks 0] : ""}] }
            add { list ok $new }
            default { expr {$::core::full ? {error {there is no such marker}} : {ok {}}} }
        }]
    }
    # The settings that differ from the default are in ::core::mariner.
    does mariner {verb args} {
        variable mariner
        variable scheme
        set all [dict merge {
            category standard simple-symbols 0 boundaries symbolized sectors 0 depth-unit meters shades 4 shallow-contour 2.0
            safety-contour 5.0 deep-contour 10.0 safety-depth 5.0 soundings category names 1 light-descriptions 1 other-text 1 language {}
            data-quality 0 isolated-dangers 0 callouts 0 meta-bounds 0 overscale 1 size 1.0 text-size 1.0 sounding-size 1.0
            dates 1 mark-dates 0 date {}
        } $mariner [list scheme $scheme]]
        switch $verb {
            get { return [dict get $all [lindex $args 0]] }
            set {
                foreach {name value} $args {
                    if {![dict exists $all $name]} { error "unknown setting $name" }
                    if {$name eq "scheme"} { set scheme $value } else { dict set mariner $name $value }
                }
                event generate . <<LookoutMariner>> -when tail
            }
            info {
                set name [lindex $args 0]
                set limits [expr {$name in {size text-size sounding-size} ? [list 1.0 [expr {$name eq "sounding-size" ? 1.5 : 2.0}] 0.05] : [list 0.0 660.0 [expr {[dict get $all depth-unit] eq "feet" ? 0.3048 : 1.0}]]}]
                return [list type depth value [dict get $all $name] min [lindex $limits 0] max [lindex $limits 1] step [lindex $limits 2]]
            }
            languages { return $::core::languages }
            color { return [dict get {LANDA #bfbe8f DEPVS #61b7ff DEPMS #82caff DEPMD #a7d9fb DEPDW #c9edff} [lindex $args 0]] }
        }
        return
    }
    does alert {verb args} { if {$verb eq "list"} { return $::core::alerts } }
    does plugin {verb args} {
        if {$verb eq "config" && [llength $args] == 4} {
            foreach {key value} [lindex $args 1] { dict set ::core::config [lindex $args 0] $key $value }
        }
        set id [lindex $args 0]
        switch $verb {
            inspect { if {$::core::file eq ""} { {*}[lindex $args end] error "a.lkplug is not a plugin package this host can read."; return } }
            install { lappend ::core::plugins [dict create id [dict get $::core::file id] name [dict get $::core::file name] version [dict get $::core::file version] origin installed live 1 state running detail "" items {} rights {} settings {}] }
            uninstall { set ::core::plugins [lmap p $::core::plugins { if {[dict get $p id] eq $id} continue; set p }] }
            grant {
                set ::core::plugins [lmap p $::core::plugins {
                    if {[dict get $p id] eq $id} { dict set p rights [lmap r [dict get $p rights] { if {[dict get $r id] eq [lindex $args 1]} { dict set r on [lindex $args 2] }; set r }] }
                    set p
                }]
            }
        }
        {*}[lindex $args end] ok [switch $verb list core::plugins inspect { set ::core::file } default { string cat "" }]
    }
    # ::core::table has the rows. The stand-in turns them when a page asks for it.
    does table {verb args} {
        if {$verb eq "open"} { set ::core::open [lindex $args 2]; return }
        if {$verb eq "list"} {
            {*}[lindex $args end] ok [expr {$::core::table eq "none" ? "" : {{plugin org.beetlebug.ais key targets title "AIS Targets" menu Vessels sort cpa down 0 columns {
                {key name label Vessel type text} {key mmsi label MMSI type text} {key range label Range type distance} {key brg label Bearing type bearing}
                {key sog label SOG type speed} {key cpa label CPA type distance} {key tcpa label TCPA type duration} {key state label {} type flag}}}}}]
            return
        }
        set rows [expr {$::core::open ? $::core::table : ""}]
        {*}[lindex $args end] ok [expr {[dict get $args -down] ? [lreverse $rows] : $rows}]
    }
    does library {verb args} { if {$verb in {list charts progress}} { return [set ::core::[dict get {list sets charts charts progress progress} $verb]] } }
    # The state is the default with the changes in ::core::online. A new chart is
    # there at once, and a link with "wrong" in it has a problem. ::core::pictures
    # says for a URL what the core answers, and the default is none.
    does online {verb args} {
        set url [lindex $args 0]
        switch $verb {
            state { return [dict merge {active "" credit "" problem "" busy 0 missing 0 added 0 links {}} $::core::online] }
            add {
                if {[info exists ::core::late]} return
                dict set ::core::online problem ""
                dict incr ::core::online added
                if {[string match *wrong* $url]} { dict set ::core::online problem "the link did not answer" } else {
                    dict set ::core::online links $url ""
                    dict set ::core::online active $url
                    dict set ::core::online credit "© OpenStreetMap contributors"
                }
            }
            select { dict set ::core::online active $url }
            remove { dict unset ::core::online links $url; if {[dict get $::core::online active] eq $url} { dict set ::core::online active "" } }
            picture { {*}[lindex $args end] ok [expr {[dict exists $::core::pictures $url] ? [dict get $::core::pictures $url] : "none"}]; return }
            default { return }
        }
        event generate . <<LookoutOnline>> -when tail
    }
    # The state is the default with the changes in ::core::noaa. The waters that
    # are here are in ::core::here, and each has 118 charts.
    does noaa {verb args} {
        switch $verb {
            state {
                set waters {}
                foreach id {d1 d5 d7 d8 d9 d11 d13 d14 d17} { dict set waters $id [expr {$id in $::core::here ? {charts 118 here 118 chosen 1} : {charts 118 here 0 chosen 0}}] }
                return [dict merge [list catalog 1 reading 0 problem {} work none loading 0 done 0 total 0 failed 0 bytes 0 size 0 preparing 0 prepared 0 toprepare 0 reason {} run 0 removing 0 check daily checking 0 checked 0 outdated 0 waters $waters] $::core::noaa]
            }
            regions {
                return {
                    {id d1 name Northeast box {-74.5 39.6 -66.9 45.2} panel states} {id d5 name Mid-Atlantic box {-78.5 33.8 -73.4 40.6} panel states}
                    {id d7 name Southeast box {-83.4 24.2 -75.0 33.9} panel states} {id d8 name {Gulf Coast} box {-97.4 25.8 -81.0 31.4} panel states}
                    {id d9 name {Great Lakes} box {-92.4 41.2 -76.0 49.0} panel states} {id d11 name California box {-125.0 32.5 -117.1 42.0} panel states}
                    {id d13 name {Pacific Northwest} box {-125.4 42.0 -122.0 49.0} panel states} {id d14 name {Pacific Islands} box {-160.6 18.6 -154.6 22.4} panel hawaii}
                    {id d17 name Alaska box {-169.0 51.5 -130.5 71.4} panel alaska}
                }
            }
            cost {
                set picked [lindex $args 0]
                set new [llength [lmap id $picked { if {$id in $::core::here} continue; set id }]]
                set gone [lmap id $::core::here { if {$id in $picked} continue; set id }]
                {*}[lindex $args end] ok [dict create charts [expr {118 * $new}] size [expr {96000000 * $new}] here [expr {118 * ([llength $picked] - $new)}] again [expr {96000000 * ([llength $picked] - $new)}] gone $gone]
            }
        }
        return
    }
    # The pictures under the chart are in ::core::layers.
    does raster {verb args} {
        switch $verb {
            list { return $::core::layers }
            hidechart { if {$args eq ""} { return $::core::alone }; set ::core::alone $args }
        }
        return
    }
    does parse {verb text} {
        switch $verb\ $text {
            {position 38 58.3 N 76 27.7 W} { return {-76.46167 38.97167} }
            {scale 1:25k} { return 25000.0 }
        }
        return
    }
    # The system has one font, and the chart needs it for Japanese alone.
    does font {verb args} { expr {$verb eq "has" && ([lindex $args 0] ne "あ" || [string match *Sans-Regular* [lindex $args 1]])} }
    does format {verb args} {
        switch $verb {
            position { return [expr {"-short" in $args ? "38°58.21'N 076°27.98'W" : "38°58.212'N 076°27.978'W"}] }
            scale { return "1:[regsub -all {(\d)(?=(\d{3})+$)} [expr {round([lindex $args 0])}] {\1,}]" }
            band { return Harbor }
        }
    }
}


core::screen
set ::core::sets {{path /charts name "Annapolis, NOAA" on 1 read 1 charts 1 pictures 0 unprepared 0 refused 0 noaa 0 size 0 bands {Overview 0 General 0 Coastal 0 Approach 0 Harbor 1 Berthing 0}}}
set ::core::charts {/charts/annapolis}
set ::core::progress {state idle}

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
    foreach b {charts source settings} { if {[winfo exists .bar.buttons.$b]} { grid forget .bar.buttons.$b } }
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
window::size
splash::show
screen::open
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

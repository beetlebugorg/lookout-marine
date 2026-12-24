# The chart screen on the stand-in of the core, for the tests and for pictures.
#
#   screen_on DEVICE ?VARIABLE VALUE ...?
#
# The variables of ::core say what the core knows. `core::tell EVENT` says that
# it changed.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
source [file join $root test/drive.tcl]
source [file join $root test/core.tcl]
foreach file {app net icons chart/gestures chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/buttons pick/report alarm/sound alarm/banner library/ready boat/source page settings/chart library/charts noaa/coast noaa/waters settings/advanced licenses about window commands menu screen start} {
    source [file join $root app/$file.tcl]
}
set f [open [file join $root app/theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

proc core::boat {speed course depth} {
    set ::core::values [dict create navigation.speedOverGround $speed navigation.courseOverGroundTrue $course environment.depth.belowTransducer $depth]
}
proc core::tell {args} { foreach e $args { event generate . <<Lookout$e>> }; update }

proc core::plugins {} {
    lmap {id key} {org.beetlebug.signalk servers org.beetlebug.nmea0183 connections} {
        set rows [dict get $::core::connections $id]
        dict create id $id settings [list [dict create key $key value $rows]] items [lmap r $rows { dict create id [dict get $r id] state $::core::answer detail "" }]
    }
}

# Three parts in the place of vendor/licenses/licenses.json, which is outside of
# the project of these tests.
set licenses::all [dict create app {name "Lookout Marine" summary {} license MIT copyright "© Jeremy Collins" url https://example.org/lookout text "MIT License"} components [lmap {id name group summary license shells text} {
    tile57 tile57 "Chart and rendering" "The engine of the chart." MIT {linux ztk-linux ztk-macos ztk-ios ztk-windows} "The terms of tile57"
    gtk GTK Platform "The old window." LGPL {linux} "The terms of GTK"
    inter Inter Fonts "The font of the app." "SIL Open Font License 1.1" {ztk-linux ztk-ios} "The terms of Inter"
} { dict create id $id name $name group $group summary $summary license $license license_short $license license_note {} version {} commit 69b3b1adcf61 copyright "© $name" url https://example.org/$id shells $shells text $text notice {} }]]

proc core::screen {} {
    clear
    set ::licenses::find ""
    set ::licenses::copied ""
    namespace eval ::core {
        variable state open building 0 view {-76.4767 38.9763 14 0} scale 25000.0 overscale 1.0 follow off courseup off
        variable fix {state live lon -76.4596 lat 38.9671} pins {} at {-76.4663 38.9702} symbol {} objects {} alerts {} remembered 0 connections {org.beetlebug.signalk {} org.beetlebug.nmea0183 {}} answer reconnecting scheme day mariner {} languages {} charts {} sets {} noaa {} here {} progress {state idle path {} done 0 total 0 chart {} reason {}}
    }
    boat {value 2.675 age 0.4 state live} {value 327.2 age 0.4 state live} {value 5.42 age 0.8 state live}
    does chart {verb args} {
        switch $verb {
            view - scale - overscale - state - pins { return [set ::core::$verb] }
            building { return $::core::building }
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
            foreach {key rows} [lindex $args 1] { dict set ::core::connections [lindex $args 0] $rows }
        }
        {*}[lindex $args end] ok [expr {$verb eq "list" ? [core::plugins] : ""}]
    }
    does library {verb args} { if {$verb in {list charts progress}} { return [set ::core::[dict get {list sets charts charts progress progress} $verb]] } }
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

proc screen_on {device args} {
    drive::reset
    array unset ::app::listeners
    set ::app::listeners {}
    core::screen
    foreach {name value} $args { set ::core::$name $value }
    proc ::screen::insets {} { tk insets . }
    screen::open
    drive::device $device
}

set ::buoy {
    title "Lighted Buoy 5" subtitle "Annapolis Harbor Channel, port side" chip "" class BOYLAT cell US5MD1MC empty ""
    notes {"Replaced by a nun buoy in ice."}
    rows {
        {label Light value "Green, flashes each 4 s" depth 0 file ""} {label "On the chart" value "Fl G 4s" depth 0 file ""}
        {label Shape value "Pillar" depth 0 file ""} {label Color value Green depth 0 file ""} {label Status value "Seasonal" depth 0 file ""}
    }
    source {} footnote "" raw {}
}
set ::area { title "Depth area" subtitle "3.6 to 5.4 m" chip "" class DEPARE cell US5MD1MC empty attributes notes {} rows {} source {} footnote "" raw {} }

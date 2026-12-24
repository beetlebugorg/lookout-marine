# The chart screen on the stand-in of the core, for the tests and for pictures.
#
#   screen_on DEVICE ?VARIABLE VALUE ...?
#
# The variables of ::core say what the core knows. `core::tell EVENT` says that
# it changed.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
source [file join $root test/drive.tcl]
source [file join $root test/core.tcl]
foreach file {app icons chart/gestures chart/menu chart/files chart/goto hud/cross hud/numbers hud/scale hud/buttons pick/report alarm/sound alarm/banner library/ready boat/source page library/charts about screen start} {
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

proc core::screen {} {
    clear
    namespace eval ::core {
        variable state open view {-76.4767 38.9763 14 0} scale 25000.0 overscale 1.0 follow off courseup off
        variable fix {state live lon -76.4596 lat 38.9671} pins {} at {-76.4663 38.9702} symbol {} objects {} alerts {} remembered 0 connections {org.beetlebug.signalk {} org.beetlebug.nmea0183 {}} answer reconnecting scheme day charts {} sets {} progress {state idle path {} done 0 total 0 chart {} reason {}}
    }
    boat {value 2.675 age 0.4 state live} {value 327.2 age 0.4 state live} {value 5.42 age 0.8 state live}
    does chart {verb args} {
        switch $verb {
            view - scale - overscale - state - pins { return [set ::core::$verb] }
            building { return 0 }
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
    does mariner {verb name args} { if {$verb eq "set"} { set ::core::scheme [lindex $args 0] }; return $::core::scheme }
    does alert {verb args} { if {$verb eq "list"} { return $::core::alerts } }
    does plugin {verb args} {
        if {$verb eq "config" && [llength $args] == 4} {
            foreach {key rows} [lindex $args 1] { dict set ::core::connections [lindex $args 0] $rows }
        }
        {*}[lindex $args end] ok [expr {$verb eq "list" ? [core::plugins] : ""}]
    }
    does library {verb args} { if {$verb in {list charts progress}} { return [set ::core::[dict get {list sets charts charts progress progress} $verb]] } }
    does parse {verb text} {
        switch $verb\ $text {
            {position 38 58.3 N 76 27.7 W} { return {-76.46167 38.97167} }
            {scale 1:25k} { return 25000.0 }
        }
        return
    }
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

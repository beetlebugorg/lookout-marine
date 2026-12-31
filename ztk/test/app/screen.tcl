# The chart screen on the stand-in of the core, for the tests and for pictures.
#
#   screen_on DEVICE ?VARIABLE VALUE ...?
#
# The variables of ::core say what the core knows. `core::tell EVENT` says that
# it changed.

set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
source [file join $root test/drive.tcl]
source [file join $root test/core.tcl]
source [file join $root test/app/plugins.tcl]
foreach file {app letters motion net icons chart/gestures chart/ripple chart/menu chart/files chart/goto chart/font hud/cross hud/numbers hud/scale hud/picture hud/buttons hud/sides hud/fix hud/ships qr hud/here hud/change hud/choose hud/facts hud/work hud/what hud/top hud/strip pick/report pick/aim pick/hold pick/hover alarm/sound alarm/banner library/ready page settings/chart setup/depths setup/flow setup/ready setup/connect library/charts noaa/coast noaa/agreement noaa/waters noaa/look online/links online/kept plugins settings/bar boat/nearby boat/tables settings/advanced licenses about window single commands menu screen start nodraw splash glass rest} {
    source [file join $root app/$file.tcl]
}
# With no display a picture comes at another time than a timer, and a test steps the timers. The
# motions with the pictures of a true window are in test/smooth.
set motion::pictures 0
set f [open [file join $root app/theme.css]]
fconfigure $f -encoding utf-8
ztk::style add [read $f]
close $f

proc core::boat {speed course depth} {
    set ::core::values [dict create navigation.speedOverGround $speed navigation.courseOverGroundTrue $course environment.depth.belowTransducer $depth]
}
# The network of the boat. `lan::says TYPE ANSWER` is what the search of the system
# gives, and ::lan::now has the searches and questions that are open.
namespace eval net { variable now {} last 0 on 1 }
namespace eval ::ztcl {}
proc ::ztcl::device {verb args} {
    if {$verb eq "cancel"} { dict unset ::lan::now [lindex $args 0]; return }
    # Only a search counts. A look at the network of the device is none.
    if {$verb ne "services"} return
    if {!$::lan::on} { error "DNS-SD is not available on this platform" }
    dict set ::lan::now device[incr ::lan::last] $args
    return device$::lan::last
}
namespace eval lan {}
proc lan::says {what type answer} {
    foreach {handle asked} $::lan::now {
        if {[lindex $asked 0] ne $what || $type ni $asked} continue
        if {$what eq "resolve"} { dict unset ::lan::now $handle }
        {*}[lindex $asked end] $answer
    }
    update
}
proc lan::server {type name host port} {
    says browse $type [dict create found $name type $type domain local.]
    says resolve $type [dict create resolved $name host $host port $port txt {}]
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

# Three parts in the place of vendor/licenses/licenses.json, which is outside of
# the project of these tests.
set licenses::all [dict create app {name "Lookout Marine" summary {} license MIT copyright "© Jeremy Collins" url https://example.org/lookout text "MIT License"} components [lmap {id name group summary license shells text} {
    tile57 tile57 "Chart and rendering" "The engine of the chart." MIT {linux ztk-linux ztk-macos ztk-ios ztk-windows ztk-android} "The terms of tile57"
    gtk GTK Platform "The old window." LGPL {linux} "The terms of GTK"
    inter Inter Fonts "The font of the app." "SIL Open Font License 1.1" {ztk-linux ztk-macos ztk-windows} "The terms of Inter"
} { dict create id $id name $name group $group summary $summary license $license license_short $license license_note {} version {} commit 69b3b1adcf61 copyright "© $name" url https://example.org/$id shells $shells text $text notice {} }]]

# The plan of the core for a boat: its rules in short, and a picture that is only
# four straight lines. test/core/depths.tcl has the ones of the real core.
proc core::plan {draft clearance unit} {
    set feet [expr {$unit eq "feet"}]
    set one [expr {$feet ? 0.3048 : 1.0}]
    set offers [expr {$feet ? {1.0 2.0 3.0 4.0 5.0} : {0.3 0.6 1.0 1.5}}]
    if {$draft <= 0} { set draft [expr {$feet ? 5.5 * $one : 1.7}]; set clearance [expr {[lindex $offers 1] * $one}] }
    set most [expr {($feet ? 100 : 30) * $one}]
    set draft [expr {min($draft, $most)}]
    set near [lindex [lsort -real -index 0 [lmap x $offers { list [expr {abs($x * $one - $clearance)}] $x }]] 0 1]
    set need [expr {ceil($draft / $one + $near - 1e-9)}]
    set steps [expr {$feet ? {6 12 18 30 60 90 120 180 240 300} : {2 5 10 20 30 50 75 100}}]
    set rung {{depth steps} { foreach x $steps { if {$x >= $depth} { return $x } }; return $x }}
    set safe [apply $rung $need $steps]
    set deep [apply $rung [expr {$safe * 2}] $steps]
    set spots {}
    for {set n 0} {$n < 12} {incr n} {
        set depth [expr {int(ceil(($n + 1) * $safe / 6.0))}]
        lappend spots [list [expr {($n % 4 + .5) / 4}] [expr {.85 - $n * .07}] $depth [expr {$depth <= $need}]]
    }
    list draft $draft clearance [expr {$near * $one}] rounded $draft safety-depth [expr {$need * $one}] shallow-contour [expr {$need * $one}] \
        safety-contour [expr {$safe * $one}] deep-contour [expr {$deep * $one}] clearances [lmap x $offers { expr {$x * $one} }] max $most \
        lines [lmap y {.9 .7 .5 .2} { lrepeat 49 $y }] spots $spots
}
proc core::Pan {dx dy} { dict for {id at} $::core::pins { dict set ::core::pins $id [list [expr {[lindex $at 0] + $dx}] [expr {[lindex $at 1] + $dy}]] } }

proc core::screen {} {
    clear
    set ::licenses::find ""
    set ::licenses::copied ""
    nearby::Stop
    namespace eval ::lan { variable now {} on 1 }
    namespace eval ::core {
        variable state open building 0 waiting 0 withdrawn 0 view {-76.4767 38.9763 14 0} scale 25000.0 overscale 1.0 finer 0.0 follow off courseup off
        variable origin {} water [lrepeat 48 60] outdated {} refused {} lacking {} loading 0 faults 0 faulty {} boxes {} fix {state live lon -76.4596 lat 38.9671} pins {} pinned {640 300} at {-76.4663 38.9702} symbol {} objects {} alerts {} danger {} remembered 0 plugins $::plugins table {} open 0 file {} config {} answer reconnecting scheme day mariner {} languages {} charts {} sets {} noaa {} here {} online {} pictures {} layers {} alone 0 added {} hull {} byhand 0 setup_done 0 setup_full 0 setup_bar {} setup_favorites {} progress {state idle path {} done 0 total 0 chart {} reason {}} marks {} on {} full 0
    }
    boat {value 2.675 age 0.4 state live} {value 327.2 age 0.4 state live} {value 5.42 age 0.8 state live}
    does chart {verb args} {
        switch $verb {
            view - scale - overscale - finer - state - pins { return [set ::core::$verb] }
            building - withdrawn - waiting { return [set ::core::$verb] }
            remembered { return $::core::remembered }
            follow - courseup { if {$args eq ""} { return [set ::core::$verb] } }
            place { {*}[lindex $args end] ok $::core::at }
            pin { dict set ::core::pins [lindex $args 0] $::core::pinned }
            pan {
                # With a "late" the chart moves with the next picture.
                if {[info exists ::core::late]} { lappend ::core::late {*}$args; return }
                Pan {*}$args
            }
            unpin { dict unset ::core::pins [lindex $args 0] }
            refused {
                if {$args eq ""} { return [expr {[llength $::core::refused] / 2}] }
                {*}[lindex $args end] ok $::core::refused
            }
            faults {
                # The core gives another number when its lists have other files.
                if {$::core::faulty ne [list $::core::refused $::core::lacking]} {
                    set ::core::faulty [list $::core::refused $::core::lacking]
                    incr ::core::faults
                }
                return $::core::faults
            }
            water - outdated - lacking - loading { {*}[lindex $args end] ok [set ::core::$verb] }
        }
        return
    }
    does boat {verb args} {
        if {$verb eq "position"} { return $::core::fix }
        lmap path $args { dict getdef $::core::values $path {state none} }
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
            category standard far-out 0 simple-symbols 0 boundaries symbolized sectors 0 depth-unit meters shades 4 shallow-contour 2.0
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
            shown { return $scheme }
            boat {
                if {$args eq ""} { return $::core::hull }
                set ::core::hull [lrange $args 0 1]
                foreach {name value} [lrange $args 2 end] { dict set mariner $name $value }
                if {[llength $args] > 2} { event generate . <<LookoutMariner>> -when tail }
            }
            byhand { return $::core::byhand }
            depthplan { return [plan {*}$args] }
            color { return [dict get {LANDA #bfbe8f DEPVS #61b7ff DEPMS #82caff DEPMD #a7d9fb DEPDW #c9edff} [lindex $args 0]] }
        }
        return
    }
    does setup {verb args} { if {$verb eq "damaged"} { return [expr {[info exists ::core::damaged] ? $::core::damaged : ""}] }; if {$args ne ""} { set ::core::setup_$verb [lindex $args 0] }; return [set ::core::setup_$verb] }
    does alert {verb args} {
        switch $verb {
            list { return $::core::alerts }
            place { {*}[lindex $args end] ok [expr {[dict exists $::core::danger [lindex $args 0]] ? [dict get $::core::danger [lindex $args 0]] : $::core::danger}] }
        }
    }
    does plugin {verb args} {
        if {$verb eq "config" && [llength $args] == 4} {
            foreach {key value} [lindex $args 1] { dict set ::core::config [lindex $args 0] $key $value }
        }
        set id [lindex $args 0]
        switch $verb {
            open { {*}[lindex $args end] {*}[switch [file extension $id] .grib2 { list ok 1 } .two { list error "two plugins read it" } default { list ok 0 }]; return }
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
                {key name label Ship type text} {key mmsi label MMSI type text} {key range label Range type distance} {key brg label Bearing type bearing}
                {key sog label SOG type speed} {key cpa label CPA type distance} {key tcpa label TCPA type duration} {key pass label Pass type text} {key state label {} type flag}}}}}]
            return
        }
        set rows [expr {$::core::open ? $::core::table : ""}]
        {*}[lindex $args end] ok [expr {[dict getdef [lrange $args 0 end-2] -down 0] ? [lreverse $rows] : $rows}]
    }
    # The core gives each key of a set, and a test only those that it is about.
    does library {verb args} {
        if {$verb eq "list"} { return [lmap s $::core::sets { dict merge {path /d name d on 1 read 1 charts 0 pictures 0 unprepared 0 refused 0 outdated 0 noaa 0 size 0 bands {}} $s }] }
        if {$verb eq "boxes"} { return [lmap c $::core::charts { dict getdef $::core::boxes $c "" }] }
        if {$verb in {charts progress}} { return [set ::core::$verb] }
        if {$verb eq "switch"} {
            lassign $args path on
            set ::core::sets [lmap s $::core::sets { if {[dict getdef $s path /d] eq $path} { dict set s on $on }; set s }]
            event generate . <<LookoutLibrary>> -when tail
        }
    }
    # The state is the default with the changes in ::core::online. A new chart is
    # there at once, and a link with "wrong" in it has a problem. ::core::pictures
    # says for a URL what the core answers, and the default is none.
    does online {verb args} {
        set url [lindex $args 0]
        switch $verb {
            state { return [dict merge {active "" credit "" problem "" busy 0 missing 0 lacks "" added 0 links {}} $::core::online] }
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
                foreach id {d1 d5 d7 d8 d9 d11 d13 d14 d17} { dict set waters $id [expr {$id in $::core::here ? {charts 118 here 118 chosen 1 ordered 1 absent {} newer 0 waiting 0 older 0 ahead 0 unknown 0 same 1700000000} : {charts 118 here 0 chosen 0 ordered 0 absent {} newer 0 waiting 0 older 0 ahead 0 unknown 0 same 0}}] }
                return [dict merge [list catalog 1 reading 0 problem {} work none loading 0 done 0 total 0 failed 0 bytes 0 size 0 preparing 0 prepared 0 toprepare 0 left -1 waits 0 bands {} reason {} run 0 removing 0 check daily checking 0 checked 0 outdated 0 withdrawn 0 looks 0 look off listed [clock seconds] lacks 0 again 0 own 0 from noaa seen 0 updatesize 0 behind {} unloaded {} cancelled {} waters $waters] $::core::noaa]
            }
            origin { {*}[lindex $args end] ok [lmap p [lindex $args 0] { set ::core::origin }] }
            looks { dict set ::core::noaa looks [lindex $args 0]; event generate . <<LookoutNoaa>> -when tail }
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
            select { set i -1; set ::core::layers [lmap p $::core::layers { incr i; dict replace $p active [expr {$i == $args}] shown [expr {$i == $args}] }] }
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

# A Mac has its menu bar in place of some entries and keys, so a few tests are only for the others.
::tcltest::testConstraint mac [expr {[tk windowingsystem] eq "aqua"}]
# A key with Ctrl, or with Command on a Mac
set ctrl [expr {[tk windowingsystem] eq "aqua" ? 8 : 4}]

proc screen_on {device args} {
    drive::reset
    array unset ::app::listeners
    set ::app::listeners {}
    core::screen
    foreach {name value} $args { set ::core::$name $value }
    after cancel $::plugin::next
    after cancel plugin::Hear
    after cancel $::table::next
    after cancel $::pick::next
    after cancel $::tip::next
    foreach {name value} {all {} rows {} known 0 at {} next ""} { set ::table::$name $value }
    foreach {name value} {all {} known 0 next ""} { set ::plugin::$name $value }
    set ::noaa::aim ""
    set ::noaa::seen {0 0}
    proc ::screen::insets {} { tk insets . }
    # The most tests are about the controls, so they show and stay. `at_rest`
    # gives the window that a person sees.
    screen::open
    # With no window ztk draws the menu bar of a Mac inside it, 32 points high or more. A person
    # has it at the top of the screen. A test of the bar itself makes it anew.
    if {[tk windowingsystem] eq "aqua"} { . configure -menu {} }
    drive::device $device
}

# 1 for a part that stands in the bar of a wide window
proc inbar {w} { expr {[winfo manager $w] in {grid pack}} }
# The words at the right of the line in the bar, or "" with none
# The loss of the position at the top of a phone, or ""
proc gone {} { expr {[winfo ismapped .bar.lost] ? [.bar.lost cget -text] : ""} }
proc strip {} { expr {[winfo ismapped .bar.words] ? [.bar.words cget -text] : ""} }
# What is too small for a finger. The two controls in the thin line of the bar have all of
# its height, which is 31 points: Jeremy wants that line small, and what they do is also
# in the menu and on the pages.
# A low arrow belongs to its row, which takes the press as a whole. So the row counts.
proc small {} {
    set rows {}
    foreach w [drive::Controls] { if {"low" in [ztk::class $w] && min([winfo width [winfo parent $w]], [winfo height [winfo parent $w]]) >= 44} { lappend rows [list [drive::Name $w] [winfo width $w] [winfo height $w]] } }
    lmap is [drive::small] {
        if {$is in $rows} continue
        # The press place of the line on a phone goes eight points further up over the chart.
        if {[lindex $is 2] >= 36 && [string match "Chart: *" [lindex $is 0]] && $::hud::narrow} continue
        if {[lindex $is 2] >= 31 && [lindex $is 0] in [list [strip] [gone]]} continue; set is }
}

proc at_rest {} { drive::Settle }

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

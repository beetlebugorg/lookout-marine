# Each state of the app that a person can reach, for the tests of the names
# (names.test) and of the words (words.test). The core is a stand-in.
#
#   walk $::states ?CHECK? ?SIZES?     goes through all of them

source [file join [file dirname [file normalize [info script]]] screen.tcl]

# Nothing moves, so each state is there at once.
proc motion::less {} { return 1 }
proc wait {ms} { after $ms { set ::waited 1 }; vwait ::waited; drive::Settle }
proc tk_getOpenFile {args} { return "" }

# The roles of the widgets of ztk. Those of `drawn` are no controls.
set ::pressed {button {check box} {radio button} {text field} {text area} {combo box} {spin button} slider listbox tablist tree terminal}
set ::drawn {label group separator window menu canvas {scroll bar} {progress bar} progressbar image status alert}

# Each widget of the window that the page or the chart shows, also one that a
# person must scroll to.
proc shown {} { lmap w [drive::Widgets] { if {![winfo viewable $w]} continue; set w } }

# The controls, as PATH ROLE ...: what a finger or a key can press.
proc controls {} {
    set out {}
    foreach w [shown] {
        set role [drive::Role $w]
        set key [expr {[drive::Option $w -takefocus] eq "1" || $w eq [focus]}]
        if {$role in $::pressed || $role ni $::drawn || $key} { lappend out $w $role }
    }
    return $out
}

# The lines of the menus that are open, as MENU LABEL ...
proc lines {} {
    set out {}
    foreach row [ztk::tree .] {
        lassign $row m class
        if {$class ne "Menu" || ![winfo ismapped $m] || [$m index end] in {none -1 {}}} continue
        for {set i 0} {$i <= [$m index end]} {incr i} { if {[$m type $i] ne "separator"} { lappend out $m [$m entrycget $i -label] } }
    }
    return $out
}

# 1 for a name with a word or a number in it. An arrow alone is no name.
proc says {name} { regexp {[[:alnum:]]} $name }

proc faults {} {
    drive::Settle
    set out {}
    set seen {}
    foreach {w role} [controls] {
        set name [drive::Name $w]
        if {![says $name]} { lappend out "$w ($role) has no name" }
        if {$role ni $::pressed && $role ni $::drawn} { lappend out "$w has the role \"$role\", which ztk does not pass on" }
        # The bar and a page can both have a way to the charts.
        set key [list [lindex [split $w .] 1] $name]
        if {[dict exists $seen $key]} { lappend out "$w has the name \"$name\", and so has [dict get $seen $key]" }
        dict set seen $key $w
    }
    foreach {m label} [lines] { if {![says $label]} { lappend out "$m has a line with no name" } }
    return $out
}

# ---- What the core has in a state

proc danger {id severity body} { dict create id $id severity $severity title "AIS CPA alarm" body "$body is closing inside your CPA limit" plugin ais raised 0 acknowledged 0 }
proc thing {title args} { dict merge [list title $title subtitle "" chip "" class BOYLAT cell US5MD1MC empty "" notes {} rows {} source {} footnote "" raw {}] $args }
set ::light [thing "Harbor Light 5" rows {{label Light value "Green, flashes each 4 s" depth 0 file ""}} source {{label CATLIT value 4 depth 0}}]
set ::water [thing "1.8 m–3.6 m" class DEPARE subtitle "Depth Area"]
set ::sets {
    {path /d/Annapolis name Annapolis on 1 read 1 charts 1 pictures 0 unprepared 0 refused 0 outdated 0 noaa 0 size 2400000 bands {Harbor 1}}
    {path "/d/The Bay.zip" name "The Bay" on 0 read 1 charts 42 pictures 1 unprepared 3 refused 2 outdated 1 noaa 0 size 96000000 bands {Coastal 10 Harbor 30}}
    {path /n name "NOAA ENC" on 1 read 1 charts 118 pictures 0 unprepared 0 refused 0 outdated 0 noaa 1 size 96000000 bands {Harbor 118}}
}
set ::ships {{899000001 ANNE -76.45 38.99 4.1 92.6 250 3} {899000002 "" NaN NaN NaN NaN NaN 0}}
set ::map https://maps.example.org/style.json
set ::harbor [list active $::map credit "© The mappers" links [list $::map "Harbor map"]]
set ::tides {id org.example.tides name Tides version 1.0 rights {"Draw on the chart"}}
unpacked
set ::work {state working path /c/charts.zip done 12 total 42 chart US5MD1MC reason {} left 170}
set ::boat {org.beetlebug.nmea0183 {connections {{id a name Mast host gw.local port 10110 enabled 1}}}}

# ---- The states

# state NAME SEES SCRIPT ?VARIABLE VALUE ...?     SCRIPT brings a person there, with
# the variables of ::core. SEES is the name of a control of this state, so a state
# that a change of the app moves away does not pass in silence.
set ::states {}
proc state {name sees script args} { lappend ::states $name $sees $script $args }

proc at {page args} { page::open {*}$page; foreach p $args { page::go {*}$p }; drive::Settle }
proc report {args} { pick::ask 200 300; drive::Settle; {*}$args }
proc cross {} { at_rest; event generate .chart <<ChartMoved>> -data touch; drive::Settle; wait 200; .what.name invoke; drive::Settle }
proc hold {} { event generate .chart <<ChartMenu>> -x 200 -y 300 -data touch; drive::Settle }
proc start {source args} { set ::noaa::agreed 0; start::show; drive::Settle; if {$source ne ""} { setup::from $source }; foreach p $args { page::go {*}$p }; drive::Settle }

# The chart and the bar
state "the chart" Settings {}
state "the position large" "Close the position" here::show
state "the choice of the numbers" Done { change::show }
state "the chart at rest" Settings at_rest
state "with no boat" "North is up" {} fix {state none}
state "with a lost boat" "Boat position unknown" {} fix {state lost}
state "away from the boat" "Back to boat" {} follow off
state "away from the boat, at rest" "Back to boat" { at_rest; core::tell Follow } follow off view {-76.4 38.9 14 40}
state "that follows the boat" "North is up" { core::tell Follow } follow on
state "a turned chart" "The chart is turned" { core::tell View } view {-76.4 38.9 14 40}
state "at night" Settings { core::tell Mariner } scheme night
state "a picture under the chart" "The picture under the chart: Bing" { change::Mark chart 0; core::tell Raster } layers {{name Bing here 1 shown 1 active 1}}
state "a picture that is off" "The picture under the chart: Bing, off" { change::Mark chart 0; core::tell Raster } layers {{name Bing here 1 shown 0 active 0}}
state "an online chart" "" { core::tell Online } online $::harbor
state "a fault" "Close the message" { screen::note "The marker did not change." 1 }
state "old charts" "" { core::tell Library } sets $::sets
state "the work on charts" "" { core::tell Library } progress $::work

# The report
state "a report with nothing" "Close the report" report
state "a report with one object" Copy report objects [list $::light]
state "a report with more objects" "Next: 2 of 2" report objects [list $::light $::water]
state "a report that is copied" Copied { report pick::Copy } objects [list $::light $::water]
state "a report with its data" "Hide the data of the chart" { report pick::Fold } objects [list $::light]
state "the report of the cross" "Close the report" cross follow off objects [list $::light]
state "the report of the cross with more" "Next: 2 of 2" cross follow off objects [list $::light $::water]
state "the same, copied" Copied { cross; pick::Copy } follow off objects [list $::light $::water]
state "the same, after the copy" "Copy the report" { cross; pick::Copy; after cancel [list pick::Copied .report.copy]; pick::Copied .report.copy } follow off objects [list $::light $::water]

# An alarm
state "an alarm" "OK, Thunder Bay passes very close" { core::tell Alerts } alerts [list [danger 1 alarm "Thunder Bay"]]
# A low window shows only the first one.
state "a long alarm" "OK, The position is not right" { core::tell Alerts } alerts [list [dict merge [danger 1 alarm ""] {title "The position is not right" body "The boat is about 500 m from its true place on the chart. Set the datum of the GPS to WGS 84."}]]
state "more alarms" "OK, Thunder Bay passes very close" { core::tell Alerts } alerts [list [danger 1 alarm "Thunder Bay"] [danger 2 warning Anne] [danger 3 notice Bob]]

# The menu of a place, and the small panels
state "a finger that rests" "Drop a marker" hold objects [list $::light]
state "a finger on a marker" "Copy the position" hold on {200 300} marks {{id 1 name Reef lon -76.4 lat 38.9}}
state "the menu of a place" "What is here?" { chart::menu 200 300; update }
state "the menu of a marker" "Remove “Reef”" { chart::menu 200 300; update } on {200 300} marks {{id 1 name Reef lon -76.4 lat 38.9}}
state "go to a place" "Close the place" goto::place
state "go to a place, on the bar" "Close the place" {hud::Pressed}
state "the card of the bar" "Edit this bar" {change::menu speed 180}
state "the page of the bar" "Let Lookout choose" {page::open Settings; page::Choose "Boat bar"}
state "the scale" "Close the scale" goto::scale
proc facts {args} { set ::facts::cell ""; set ::choose::here US5MD1MC; choose::show; drive::Settle; {*}$args; drive::Settle }
set ::known {name US5MD1MC edition 12 update 3 from list at 1766000000 hash ab title {Approaches to Annapolis Harbor and the Severn River} scale 12000 issued 20251114 loaded 1766000000 newer behind}
state "the choice of the chart" "Close the choice of the chart" facts charts /n/US5MD1MC.pmtiles origin $::known layers {{name NOAA_RNC_1.kap here 1 shown 0 active 0}} sets {{path /m name Maps pictures 1}}
state "the choice of the chart with the sets off" "All charts" choose::show objects {} sets {{path /n name "NOAA ENC" on 0 read 1 charts 44 noaa 1 size 11000000}}
state "the choice of the chart with no chart" "Charts from NOAA" choose::show objects {}
state "the facts of a chart" "Close the facts of the chart" { facts facts::show } charts /n/US5MD1MC.pmtiles origin $::known scale 5000
state "the facts of a person's own chart" "Close the facts of the chart" { facts facts::show } charts /n/US5MD1MC.pmtiles origin [dict replace $::known from person issued {} loaded 0 newer {} title {}]
state "the name of a marker" "Close the name" { goto::name 1 Reef }

# The pages
state "the settings" "" { at Settings }
foreach {page sees} {Display Dusk Depths "Safety line: more" Text Lights Advanced "Seasonal objects" Date "Year: more" About Licenses Licenses "Find a part" Plugins "Install a plugin…" Waters Northeast Terms "I agree"} {
    state "the page $page" $sees [list at Settings $page]
}
state "the page Ships" "Ships around you" { at Settings Ships }
state "the page Alarms" "" { at Settings Alarms }
state "the page Text with a language" Japanese { at Settings Text } languages jpn
state "the languages" Chinese { at Settings Text Language } languages {jpn zho}
state "the boat" "Draft in meters" { at Settings Depths Boat }
state "the boat with a draft" "Use these depths" { at Settings Depths Boat } hull {2.5 0.6}
state "a license" "Copy the address" { at Settings About Licenses {License tile57} }
state "a plugin" "" { at Plugins {Plugin org.beetlebug.ais} }
state "a plugin that a person installed" Uninstall { dict set ::guest::all org.beetlebug.ais origin installed; at Plugins {Plugin org.beetlebug.ais} }
state "an installed plugin with no file" Uninstall { set ::package::lost {org.example.tides {Tides "Its file is gone."}}; at Plugins {Lost org.example.tides} }
state "the panel of a plugin" "" { set ::guest::stopped {}; set ::guest::allowed {}; guest::offer {id a name Wind panel {height 300}} [module wind]; guest::open a; drive::Settle }
state "the question of a plugin with a panel" Allow { guest::offer {id b name Tides rights read-boat panel {height 300} origin installed} x; set ::guest::allowed {}; guest::open b; drive::Settle }
state "what a plugin with a panel may do" "Read your instruments: position, heading, depth, wind." { guest::offer {id b name Tides rights read-boat panel {height 300} origin installed} x; guest::allow b read-boat; page::open Plugin b; drive::Settle }
state "what a plugin did" "" { guest::offer {id b name Tides rights read-boat panel {height 300} origin installed} x; record::did b did read-boat navigation.position; record::check b list; page::open Record b; drive::Settle }
state "the panel of a plugin with a fault" "Start it again" { guest::offer {id a name Wind panel {height 300}} x; guest::open a; drive::Settle }
state "a plugin of a file" Install { plugin::Offer /d/Tides.lkplug; drive::Settle } file $::tides

state "the charts with none" "Add a file" { at Charts }
state "the charts" "NOAA: more" { at Charts } sets $::sets
state "the charts at work" Stop { at Charts } sets $::sets progress $::work
state "a file that did not open" "Try again" { charts::Failed /d/bad.000 "it is cut off"; at Charts }
state "a file that is not on the list" "one.pmtiles: add to the list" { set ::chart::loose /d/one.pmtiles; at Charts }
state "a set of charts" "Remove" { at Charts {Set "/d/The Bay.zip"} } sets $::sets
state "the online charts" "Harbor map: more" { at Charts Shown } online $::harbor
state "one online chart" "Reload" [list at Charts Shown [list Online $::map]] online $::harbor
state "a new online chart" "Add it" { at Charts Shown {{Add online}} }
state "the kept parts of online charts" "Remove them" { set ::kept::room 184000000; at Charts Kept }
state "the charts from NOAA" "Download all again" { at Charts Waters } here d5 sets $::sets
state "NOAA at work" Stop { at Charts Waters } noaa {work running loading 1 done 12 total 118 bytes 9800000 size 96000000}
state "NOAA with no answer" "Try again" { at Charts Waters } noaa {catalog 0 problem "no connection"}

# The charts from a store
state "the store, up to date" "Get more charts" { at Charts } sets $::sets noaa [list from store catalog 1 seen [clock seconds]]
state "the store, with updates" "Download 3 updates, 2 MB" { at Charts } sets $::sets noaa [list from store catalog 1 seen [clock seconds] outdated 3 updatesize 2000000]
state "the store, not checked for days" "Get more charts" { at Charts } sets $::sets noaa [list from store catalog 1 seen [expr {[clock seconds] - 12 * 86400}]]
state "the store, behind NOAA" "2 of your charts are out of date" { at Charts } sets $::sets noaa [list from store catalog 1 seen [clock seconds] behind {US5MD1MC US5MD1ND}]
state "the store, with charts that did not load" "1 chart did not load" { at Charts } sets $::sets noaa [list from store catalog 1 seen [clock seconds] unloaded US5MD1MC]
state "the store, with a missing chart" "1 chart is missing here" { noaa::open; drive::Settle } here d5 sets $::sets noaa [list from store catalog 1 seen [clock seconds] waters [dict create {*}[concat {*}[lmap id {d1 d5 d7 d8 d9 d11 d13 d14 d17} { list $id [dict create charts 118 here [expr {$id eq "d5" ? 118 : 0}] chosen [expr {$id eq "d5"}] ordered [expr {$id eq "d5"}] absent [expr {$id eq "d5" ? "US5MD1MD" : ""}] newer 0 waiting 0 older 0 ahead 0 unknown 0 same 0] }]]]]
state "the names of such charts" "" { at Charts {Names behind} } sets $::sets noaa [list from store catalog 1 seen [clock seconds] behind {US5MD1MC US5MD1ND}]
state "the store of a test" "Get charts" { at Charts } noaa [list from tests catalog 1 seen [clock seconds]]
state "the terms of the copies" "I agree" { start noaa Terms } noaa [list from store catalog 1 seen [clock seconds]]

# The boat data
state "the boat data" "Add connection" { page::open "Boat data"; drive::Settle }
state "a connection" "Mast: more" { page::open "Boat data"; drive::Settle } chosen $::boat
state "a server on the network" "Gateway: add" { page::open "Boat data"; drive::Settle; lan::server _nmea-0183._tcp Gateway gw.local. 10110; drive::Settle }
state "a new connection" Connect { page::open "Boat data"; drive::Settle; plugin::Edit org.beetlebug.nmea0183 connections ""; drive::Settle }
state "one connection" Save { page::open "Boat data"; drive::Settle; plugin::Edit org.beetlebug.nmea0183 connections a; drive::Settle } chosen $::boat
state "the ships" ANNE { sea $::ships; page::open Table; wait 80 }
state "with no ships" "Boat data" { set ::table::patience 0; sea {}; page::open Table; wait 80 }
state "with ships and nobody who looks for a collision" Plugins { set ::table::patience 0; sea $::ships 0; page::open Table; wait 80 }

# The first start
state "the beetle of the start" "" { splash::show; drive::Settle }
state "the first page" "Set up later" { start "" }
state "the first page with charts" "Show my charts" { start "" } sets $::sets charts /d/a.pmtiles
state "the first start, NOAA" Later { start noaa }
state "the first start, the terms" "I agree" { start noaa Terms }
state "the first start, the charts" Later { start device }
state "the first start, an online chart" Seamap { start online }
state "the first start, the boat" "Go on" { start noaa Boat }
state "the first start, the work" "Show the chart" { start noaa Preparing } noaa {work running preparing 1 done 118 total 118 prepared 4 toprepare 118 bands {Harbor {done 4 total 118}}}

# Each state, and then the window with each size, as {SIZE, STATE: FAULT}. CHECK
# gives the faults of the window now. A window that gets another size can take the
# word from a button, as a turned phone does.
proc walk {states {check faults} {sizes {390x844 800x480 1280x800}}} {
    set out {}
    foreach {name sees script core} $states {
        foreach {variable value} {::charts::failed {} ::chart::loose {} ::table::patience 1500 ::depths::typed "" ::depths::half {} ::page::guide {} ::noaa::agreed 0 ::package::lost {}} { set $variable $value }
        screen_on phone {*}$core
        set way $script
        foreach size $sizes {
            if {[catch {
                wm geometry . $size
                drive::Settle
                uplevel #0 $way
                foreach f [$check] { lappend out "$size, $name: $f" }
                set names [concat [lmap {w role} [controls] { drive::Name $w }] [lmap {m label} [lines] { set label }]]
                if {$sees ne "" && $sees ni $names} { lappend out "$size, $name: it has no control \"$sees\", but [join $names {, }]" }
            } why]} { lappend out "$size, $name: $why" }
            set way ""
        }
        foreach p $::page::trail { dict set ::visited [lindex $p 0] 1 }
        foreach row [ztk::tree .] { lassign $row m class; if {$class eq "Menu" && [winfo exists $m] && [winfo ismapped $m]} { $m unpost } }
        splash::End
    }
    join $out \n
}
set ::visited {}


# The pages of the settings, the ships, the scale, and the screen at rest: at the
# Golden Gate, as in guide-bay.tcl, with the same boat and at the same scale.
go 37.8165 -122.4800 60000
go 37.8165 -122.4800 21500
foreach {name page} {
    settings-display Display settings-text Text settings-boat-data "Boat data"
    settings-ships Ships settings-alarms Alarms settings-advanced Advanced
} { page $name $page }
table::open
wait 0 2500
take ships
page::close
page::open Boat
depths::Type 1.8
take your-boat
page::close
goto::scale
set goto::text 25,000
take scale
goto::close

go 37.8165 -122.4800 21500
rest::watch 1
proc rest::Full {} { return 1 }
::lookout::chart follow on
need {$rest::on} "the screen did not come to rest"
take rest
rest::watch 0
rename rest::Full {}
::lookout::chart follow off

# A release gets its charts from our server, and this build has none. The pictures need
# no internet, so both are made up: the server, and its count of the new editions. The
# charts of HOME stand for the ones that came from it.
namespace eval ::lookout {}
set charts [llength [::lookout::library charts]]
set new 0
rename ::lookout::library real_library
proc ::lookout::library {verb args} {
    set out [real_library $verb {*}$args]
    if {$verb ne "list"} { return $out }
    lmap set $out { dict set set noaa 1 }
}
rename ::lookout::noaa real_noaa
proc ::lookout::noaa {verb args} {
    if {$verb ne "state"} { return [real_noaa $verb {*}$args] }
    set s [real_noaa state]
    dict set s from store; dict set s catalog 1; dict set s outdated $::new; dict set s updatesize 2400000; dict set s withdrawn 0; dict set s work none
    dict set s failed 0; dict set s problem ""; dict set s reading 0; dict set s checking 0; dict set s checked [clock seconds]; dict set s seen [clock seconds]
    foreach id [dict keys [dict get $s waters]] { dict set s waters $id chosen [expr {$id eq "d11"}]; dict set s waters $id here [expr {$id eq "d11" ? $::charts : 0}] }
    return $s
}
page settings-charts Charts
set new 3
set noaa::picked d11
set noaa::cost [list d11 [list charts 0 here $charts size 0 gone {}]]
proc noaa::Count {} {}
page::open Charts
page::go Waters
take new-editions
page::close

# The depths for the draft in `your-boat`, so that the two pictures agree
page::open Boat
depths::Type 1.8
wait 0 500
depths::Use
page::close
wait 0 500
page settings-depths Depths

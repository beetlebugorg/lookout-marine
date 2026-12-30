go 38.9690 -76.4590 12000
take chart
size tall
go 38.9760 -76.4590 12000
take chart-tall
# The same water on a tablet and on a phone, for the page of the app on the website
# of beetlebug. `chart` is the computer there.
foreach size {tablet phone} { size $size; go 38.9700 -76.4590 12000; take device-$size }
size desktop
go 38.9690 -76.4590 12000
screen::scheme night
take night
screen::scheme day
# The picture of a shared link: 2 to 1, as GitHub and the apps of messages show
# it, at 1:20,000. docs/pictures.sh makes share.jpg of 1280 x 640 from it.
size share
go 38.9690 -76.4590 20000
take share
size desktop
foreach {name page} {
    settings-display Display settings-text Text settings-charts Charts settings-boat-data "Boat data"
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

go 38.9690 -76.4590 12000
rest::watch 1
proc rest::Full {} { return 1 }
::lookout::chart follow on
need {$rest::on} "the screen did not come to rest"
take rest
rest::watch 0
rename rest::Full {}
::lookout::chart follow off

# A report leaves its ring on the chart, so the pictures with a clean one are above.
report 38.9745 -76.4600 9264 "depth area" report

# The core counts the new editions from the list of NOAA. The picture needs no
# internet, so this count is made up.
namespace eval ::lookout {}
rename ::lookout::noaa real_noaa
proc ::lookout::noaa {verb args} {
    if {$verb ne "state"} { return [real_noaa $verb {*}$args] }
    set s [real_noaa state]
    dict set s catalog 1; dict set s outdated 3; dict set s withdrawn 0; dict set s work none
    dict set s failed 0; dict set s problem ""; dict set s reading 0; dict set s checking 0; dict set s checked [clock seconds]
    foreach id [dict keys [dict get $s waters]] { dict set s waters $id chosen [expr {$id eq "d5"}]; dict set s waters $id here [expr {$id eq "d5" ? 941 : 0}] }
    return $s
}
set noaa::picked d5
set noaa::cost {d5 {charts 0 here 941 size 0 gone {}}}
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

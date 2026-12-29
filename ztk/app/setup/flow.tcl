# The steps of the first start, after its first page (app/start.tcl): the source of
# the charts, the boat, its instruments, and the work on the charts. Each step is a page of the
# panel. Back works at each of them, "Later" ends the setup, and the app asks one
# time only.
#
#   setup::from SOURCE   noaa, device, or online: the page of this source
#   setup::next          the step after the page that is open, inside the setup
#   setup::over          the setup is done, or a person wants none

namespace eval setup {}

proc setup::on {} { expr {$::page::guide ne ""} }

proc setup::from {source} {
    start::close
    page::close
    set ::page::guide {back {start::show 1} left setup::over foot setup::Foot close setup::Word}
    switch $source {
        noaa {
            noaa::Look
            # NOAA's agreement comes before the first chart, and so before the overview.
            if {$::noaa::agreed || [noaa::here]} { page::open Waters } else { noaa::agree setup::Agreed page::open }
        }
        online { page::open Shown }
        device { page::open Charts; chart::choose }
    }
}

# The overview charts come while the person chooses the waters. Back leads from there
# to the first page, as the agreement needs no second look.
proc setup::Agreed {} {
    looks::Overview
    page::go Waters
    set ::page::trail [lrange $::page::trail end end]
}

proc setup::over {} { depths::Drop; ::lookout::setup done 1; looks::Moved }

proc setup::next {} {
    if {![on]} return
    switch [page::at] {
        Shown - Online {
            # The depths of the boat do not change an online chart.
            page::go "Boat data"
        }
        Boat {
            if {[depths::Mine] eq ""} return
            depths::Use
            page::go "Boat data"
        }
        "Boat data" {
            # The core may not have begun with what a person ordered just now.
            if {[Working] || $::ready::ordered == 1} { page::go Preparing } else page::close
        }
        default { page::go Boat }
    }
}

proc setup::Working {} { expr {[dict get [ready::Now] state] in {reading working}} }

# The word in the place of the cross. The last page has nothing for later.
proc setup::Word {page} { expr {$page eq "Preparing" ? "" : "Later"} }

# The button to go on. It is off until the page has what the next step needs.
proc setup::Foot {page} {
    switch $page {
        Waters { if {![noaa::Ready]} return; set can 1 }
        Shown - Online { set can [online::shown] }
        Charts { set can [expr {[::lookout::library list] ne "" || $::chart::loose ne "" || [Working]}] }
        "Boat data" { set can 1 }
        Boat { set can [expr {[depths::Wrong $::depths::typed [depths::Plan]] eq ""}] }
        default return
    }
    if {$::page::foot eq ""} page::foot
    page::buttons [list [list "Go on" [expr {$can ? "setup::next" : ""}] main]]
}

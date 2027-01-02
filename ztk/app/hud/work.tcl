# The work on the charts, for the words and the thin line in the cell of the chart
# (hud/choose.tcl): charts that load or get ready, and the tiles of an online chart.
#
#   hud::working WHO SHARE ?WORDS? ?SHORT?
#                                WHO works now. SHARE is how much is done, from 0
#                                to 1, or -1 when nobody knows. WORDS say it, and
#                                SHORT is for the cell of a phone. "" ends the work
#   hud::tiles                   counts the tiles that are open and missing again
#   hud::load                    what the cell shows now: {WHO SHARE WORDS SHORT},
#                                or "" with nothing
#   hud::making                  1 while a chart is being made or drawn
#
# WHO is one of "ready", "tiles", "missing", and "chart". Work of a moment does not
# show, and between two works the words stay for a moment: they never blink.

namespace eval hud {
    # WHO to SHARE, and WHO to {WORDS SHORT}
    variable busywith {}
    variable busywords {}
    # The ones that show, and WHO to the timer that changes it
    variable worked {}
    variable workturns {}
    # The milliseconds before each one shows, and before it goes
    variable workwaits {ready {500 2000} tiles {500 500} missing {500 500} chart {1000 2000}}
    # The most tiles that were open since there was none, and how much of them is done
    variable tilecount 0
    variable tileshare 0
    # What the line for warnings says about the tiles
    variable lacking ""
}

proc hud::work {} {
    variable workturns
    dict for {who turn} $workturns { after cancel $turn }
    foreach v {busywith busywords worked workturns lacking} { variable $v {} }
    variable tilecount 0
    variable tileshare 0
    app::on . <<LookoutTiles>> hud::tiles
}

proc hud::working {who share {words ""} {short ""}} {
    variable busywith
    variable busywords
    variable worked
    variable workturns
    variable workwaits
    if {$share eq ""} { dict unset busywith $who } else {
        dict set busywith $who $share
        dict set busywords $who [list $words $short]
    }
    set up [expr {$who in $worked}]
    if {[dict exists $busywith $who] == $up} {
        after cancel [dict getdef $workturns $who ""]
        dict unset workturns $who
    } elseif {![dict exists $workturns $who]} {
        dict set workturns $who [after [lindex [dict get $workwaits $who] $up] [list hud::Work $who]]
    }
    if {$up} choose::Load
}

proc hud::Work {who} {
    variable worked
    variable workturns
    dict unset workturns $who
    if {$who in $worked} { set worked [lsearch -all -inline -exact -not $worked $who] } else { lappend worked $who }
    if {$who eq "missing"} Lacks
    choose::Load
}

# Work that goes on comes before work that is over. That one stands as it was until it goes.
proc hud::load {} {
    variable busywith
    variable busywords
    variable worked
    foreach on {1 0} {
        foreach who {missing ready tiles chart} {
            if {$who ni $worked || [dict exists $busywith $who] != $on} continue
            # The tiles that are on their way can be more than the missing ones.
            if {$who eq "missing" && $on && "tiles" in $worked && [dict exists $busywith tiles]} continue
            return [list $who [dict getdef $busywith $who 1] {*}[dict get $busywords $who]]
        }
    }
}

# Tiles do not count: a picture with holes can be all that comes.
proc hud::making {} {
    variable busywith
    expr {[dict size [dict remove $busywith tiles missing]] > 0}
}

proc hud::Tiles {n} { return "$n [expr {$n == 1 ? "tile" : "tiles"}]" }

proc hud::tiles {} {
    variable tilecount
    variable tileshare
    variable lacking
    lassign [::lookout::online tiles] open missing
    if {$open eq ""} { lassign {0 0} open missing }
    # A tile that is tried again counts in both.
    if {$open > $missing} {
        set tilecount [expr {max($tilecount, $open)}]
        set tileshare [expr {max($tileshare, 1 - double($open) / $tilecount)}]
        working tiles $tileshare [Tiles $open] [Tiles $open]
    } else {
        lassign {0 0} tilecount tileshare
        working tiles ""
    }
    if {$missing} {
        set why [expr {[noaa::Offline] ? "No network" : [kept::silent] ? "No answer" : ""}]
        set lacking [expr {$why eq "" ? "[Tiles $missing] missing" : "$why, [Tiles $missing] missing"}]
        working missing -1 [expr {$why eq "" ? $lacking : "$why, $missing missing"}]
    } elseif {[dict get [online::State] missing]} {
        # Nobody counts the holes in a chart of Lookout.
        set lacking "Parts missing"
        working missing -1 $lacking
    } else { working missing "" }
    Lacks
}

# The line for warnings says it too (hud::Status).
proc hud::Lacks {} {
    variable worked
    variable lacking
    variable statuses
    set text [expr {"missing" in $worked ? $lacking : ""}]
    if {[lindex [dict getdef $statuses tiles ""] 0] ne $text} { status tiles $text {page::open Charts} }
}

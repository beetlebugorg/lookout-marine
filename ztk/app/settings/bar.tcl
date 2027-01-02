# The page "Boat bar" of the settings: a switch for each part of the bar at the foot. The
# drag of a part to another place is on the bar itself (app/hud/change.tcl).

namespace eval bar {
    variable about {
        fix "A tap goes to a place"
        chart "A tap shows other charts"
        scale "A tap sets another scale"
        ships "A tap shows all ships"
        light "A tap changes between day, dusk, and night"
        north "Comes back when the chart is turned"
    }
}

page::define "Boat bar" bar::Page

proc bar::Page {} {
    variable about
    page::say "Hold the bar, or right-click it, to change it there too."
    page::head "What the bar shows"
    foreach id [change::All] {
        set waits [change::Waits $id]
        page::on [hud::title $id] [expr {$waits ? "No room in this window" : [dict getdef $about $id ""]}] [expr {$waits || [change::In $id]}] [list bar::Set $id]
        page::apart on [hud::title $id] "[hud::title $id] in the bar"
    }
    page::head "How it looks"
    page::on "Words under the symbols" "In a wide window. The numbers keep their names" [hud::words] bar::Words
    page::buttons {{"Let Lookout choose" bar::Auto}}
}

# The last number stays, so the switch goes back then.
proc bar::Set {id on} {
    if {$on} { change::Add $id wait } else { change::Take $id }
    page::refresh
}
proc bar::Words {on} { hud::words $on; page::refresh }
proc bar::Auto {} { change::Keep {}; page::refresh }
# What the list of the settings shows beside the name
proc bar::Now {} { expr {[hud::chosen] eq "" ? "Automatic" : "Your choice"} }

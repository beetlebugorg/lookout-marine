# The step "Connect" of the first start: the page "Boat data" with fewer words. It
# says if a position comes, shows what the search finds, and has one row for each kind
# of address. The same page in the settings has all of it (app/plugins.tcl).

namespace eval connect {}

proc connect::Page {} {
    set lists {}
    foreach p $::plugin::all {
        foreach s [dict get $p settings] {
            if {[dict get $s section] eq "connections" && [dict get $s kind] eq "list"} { lappend lists $p $s }
        }
    }
    set linked 0
    set rows {}
    foreach {p s} $lists {
        foreach item [dict get $s value] {
            set state [plugin::State $p $item [expr {![dict exists $item [dict get $s switch]] || [dict get $item [dict get $s switch]]}]]
            set good [string match Connected* $state]
            incr linked $good
            # The app comes with a connection to this device. Nobody made it, so it
            # is no fault when nothing answers there.
            if {!$good && [dict get $item host] in {localhost 127.0.0.1}} continue
            lappend rows [plugin::Called $item] $state $good
        }
    }
    lassign [Position $linked] word good
    page::state Position $word "" $good
    foreach {name state good} $rows { page::state $name $state "" [expr {$good ? "good" : "none"}] }
    # A full list takes no more, as on the page in the settings.
    set lists [concat {*}[lmap {p s} $lists {
        if {[dict get $s max] && [llength [dict get $s value]] >= [dict get $s max]} continue
        list $p $s
    }]]
    if {$lists eq ""} return
    page::head "Found on this network"
    set any 0
    foreach {p s} $lists {
        foreach one [nearby::Of [lmap w [dict get $s services] { dict get $w type }]] {
            if {[nearby::Has [dict get $s value] $one]} continue
            incr any
            page::to [dict get $one name] "[dict get $p name], [dict get $one host]" Connect [list nearby::Add [dict get $p id] [dict get $s key] $one] 0 ""
        }
    }
    if {!$any} { page::say [expr {$::nearby::why ne "" ? "This device can't search the network. Add your instruments below." : "Looking for NMEA 0183 and Signal K…"}] }
    page::head "By address"
    foreach {p s} $lists { page::to [dict get $p name] "" Add [list plugin::Edit [dict get $p id] [dict get $s key] ""] }
}

# A connection alone is no position: many gateways send only wind and depth.
proc connect::Position {linked} {
    switch [dict get [::lookout::boat position] state] {
        live { return {"Your boat is on the chart" good} }
        lost { return {"The position of your boat is lost" bad} }
    }
    list [expr {$linked ? "Connected, waiting for a position" : "Nothing connected yet"}] none
}

proc connect::Changed {} { if {[setup::on] && [page::at] eq "Boat data"} { page::refresh "Boat data" } }

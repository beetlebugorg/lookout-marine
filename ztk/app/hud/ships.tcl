# The ships in the bar: how close the next one passes, in how long, and how many there
# are. In a wide window it is a cell beside the position, and in a narrow one a line
# above the numbers. A press opens the list (app/boat/tables.tcl).
#
#   ships::part W        makes it
#   ships::shows         1 when it belongs into the bar
#   ships::form NARROW ?PAD?   its form for the bar, with PAD points above and below
#   ships::now           what it says: {STATE NAME TEXT SUB COUNT}
#
# It never reads like an all clear, so each reason for no ship has words of its own:
#   nodata    "No AIS data"      nobody was heard since the start
#   none      "No AIS targets"   reports come, and none of them is a ship
#   lost      "AIS lost" and for how long
#   off       "Ships are off"    the plugin that knows them does not run
#
# A ship counts with the distance at which it passes, and one with no pass ahead with
# its distance now. The least of them stands here, but an alarm goes before all others.
# So a ship close by whose course nobody knows is not hidden by one that passes far away.
# A distance that is only expected has the word "Pass" in each form.

namespace eval ships {
    variable part ""
    variable narrow 0
    # The path with the number of ships and the age of the last report
    variable path ais.reports
    # {PLUGIN KEY} of the list, its columns, and its rows
    variable list {org.beetlebug.ais targets}
    variable keys {name mmsi range brg sog cpa tcpa pass state heard}
    variable rows {}
    # wait before the first answer, then ok, or off
    variable known wait
    variable opened 0
    variable patience 1500
    variable next ""
    variable turn 0
    variable now {nodata "" "" "" ""}
}

proc ships::part {w} {
    variable part $w
    variable now {}
    variable known wait
    variable rows {}
    frame $w
    ztk::class $w add fix
    label $w.icon -image icon-ships
    foreach {name class} {who name text place sub far count far} { label $w.$name -anchor w; ztk::class $w.$name add $class }
    $w.text configure -takefocus 1
    ztk::class $w add ships
    foreach p [list $w {*}[winfo children $w]] { bindtags $p [linsert [bindtags $p] 1 HudShips]; $p configure -cursor hand2 }
    app::on $w <<LookoutBoat>> ships::Look
    app::on $w <<LookoutPlugins>> ships::Look
    Look
}
bind HudShips <ButtonRelease-1> { if {%x >= 0 && %y >= 0 && %x < [winfo width %W] && %y < [winfo height %W]} ships::Pressed }
bind HudShips <Key-space> ships::Pressed
bind HudShips <Key-Return> ships::Pressed

proc ships::Pressed {} {
    variable part
    variable now
    if {![change::free]} return
    if {[page::shown]} { set was [lindex $::page::trail 0 0]; page::close; if {$was in {Table}} return }
    motion::end .page
    motion::from .page $part
    switch [lindex $now 0] {
        nodata { page::open "Boat data" }
        off { page::open Plugins }
        default { table::open }
    }
}

# ---- What the core says

proc ships::Reports {} { variable path; lindex [::lookout::boat value $path] 0 }

# With no choice of a person it comes with the first ship, as the numbers of the boat do.
proc ships::shows {} {
    set marks [hud::marks]
    expr {"noships" ni $marks && ("ships" in $marks || [dict get [Reports] state] ne "none")}
}

# The plugin sends its rows only while its list is open, and the page of the list closes
# it. So this asks for both, and only while the part shows.
proc ships::Look {} {
    variable next
    variable list
    variable turn
    variable part
    after cancel $next
    set next ""
    incr turn
    if {![winfo exists $part]} return
    # The part comes or goes.
    if {[shows] != ([winfo manager $part] ne "")} { set ::screen::form ""; screen::layout }
    Write
    if {![needs]} return
    set next [after 1000 ships::Look]
    ::lookout::table open {*}$list 1
    variable opened
    if {!$opened} { set opened [clock milliseconds] }
    ::lookout::table rows {*}$list -command [list ships::Got $turn]
}
# 1 while the plugin must keep its list
proc ships::needs {} { expr {[shows] && [dict get [Reports] state] ne "none"} }

proc ships::Got {mine status value args} {
    variable turn
    variable rows
    variable known
    variable opened
    variable patience
    if {$mine != $turn} return
    if {$status ne "ok"} { set known off; set rows {}; set opened 0 } else {
        # A list that opened a moment ago is empty, and that says nothing yet.
        if {$value eq "" && [clock milliseconds] - $opened < $patience} return
        set known ok
        set rows $value
    }
    Write
}

# ---- What it says

# {DISTANCE AHEAD SECONDS FLAG KIND HEARD} of each ship, and of each signal of distress.
# HEARD has the seconds since the last report of one that went silent. A buoy and a station
# on land are none of them.
proc ships::Ships {} {
    variable rows
    variable keys
    set out {}
    foreach row $rows {
        lassign [dict get $row cells] {*}$keys
        set kind [expr {[string is digit -strict $mmsi] ? [table::Kind $mmsi] : "Ship"}]
        if {$kind in {"Buoy or beacon" "Coast station"}} continue
        set ahead [expr {$pass eq "ahead" && $cpa ne "" && $state ne "old" && $heard eq "" && ![table::Distress $kind]}]
        lappend out [list [expr {$ahead ? $cpa : $range}] $ahead $tcpa $state $kind $heard]
    }
    return $out
}

# The nearest one of LIST. One whose distance nobody knows is the last.
proc ships::Nearest {list} {
    set best [lindex $list 0]
    foreach one $list {
        if {[lindex $one 0] ne "" && ([lindex $best 0] eq "" || [lindex $one 0] < [lindex $best 0])} { set best $one }
    }
    return $best
}

# {STATE WHO TEXT SUB COUNT SAID} of one in distress, or of a ship that went silent in an
# alarm. It is never "a ship" when it is a person, and its age says when its place was true.
proc ships::Last {one} {
    variable narrow
    lassign $one far - - - kind heard
    set where [expr {$far eq "" ? "distance unknown" : [hud::Miles $far]}]
    set ago [expr {$heard eq "" ? "" : "[hud::Age [expr {int($heard)}]] ago"}]
    set said "$kind, $where[expr {$ago eq {} ? {} : {, heard }}]$ago"
    if {!$narrow} { return [list alarm $kind $where [expr {$ago eq "" ? "" : "heard $ago"}] "" $said] }
    set short [dict getdef {"Person in the water" Person "Rescue transmitter" Rescue "Emergency beacon" Emergency} $kind $kind]
    # With little room the distance goes, and the age stays.
    list alarm $kind [string trim "$short $ago"] $where "" $said
}

proc ships::now {} {
    variable known
    set reports [Reports]
    set state [dict get $reports state]
    if {$state eq "none"} { return {nodata Ships "No AIS data" "" ""} }
    if {$known eq "off"} { return {off Ships "Ships are off" "" ""} }
    set all [Ships]
    # One that must be met comes first, then somebody in need, then the last place of a ship
    # that went silent in an alarm. Silence ends none of them.
    set urgent [lsearch -all -inline -exact -index 3 $all alarm]
    set need [lmap one $urgent { if {![table::Distress [lindex $one 4]]} continue; set one }]
    set close [lmap one $urgent { if {[table::Distress [lindex $one 4]] || [lindex $one 5] ne ""} continue; set one }]
    if {$close eq "" && $need ne ""} { return [Last [Nearest $need]] }
    if {$close eq "" && $urgent ne ""} { return [Last [Nearest $urgent]] }
    set fresh [lsearch -all -inline -not -exact -index 3 $all old]
    # A ship at anchor sends each 3 minutes, so its silence is shorter than its limit.
    if {$state eq "lost" && $fresh eq ""} { return [list lost Ships "AIS lost" [hud::Age [expr {int([dict get $reports age])}]] ""] }
    if {$known eq "wait"} { return {wait Ships "– –" "" ""} }
    if {$all eq ""} { return {none Ships "No AIS targets" "" ""} }
    # A beacon in a test is no ship, and nobody waits there.
    set ships [lmap one $all { if {[table::Distress [lindex $one 4]]} continue; set one }]
    if {$ships eq ""} { return {ships "Only a test" "Test beacon" "" ""} }
    set count [llength $ships]
    # An old report says where a ship was. It counts, and its distance is no news.
    set best [Nearest [expr {$close ne "" ? $close : [lmap one $ships { if {[lindex $one 3] eq "old"} continue; set one }]}]]
    set state [expr {$close ne "" ? "alarm" : "ships"}]
    # With no position of the boat nobody knows how far they are.
    if {[lindex $best 0] eq ""} { return [list $state Ships "$count ship[expr {$count == 1 ? "" : "s"}]" "distance unknown" ""] }
    lassign $best far ahead seconds
    if {$ahead} { return [list $state Ships "Pass [hud::Miles $far]" [table::text duration $seconds] $count] }
    list $state "Closest ship" [hud::Miles $far] "" $count
}

proc ships::Write {} {
    variable part
    variable now
    variable narrow
    if {![winfo exists $part]} return
    set new [now]
    if {$new eq $now} return
    set now $new
    lassign $now state who text sub count
    hud::Set $part.who -text $who
    hud::Set $part.text -text $text
    # In the bar of a wide window the last line has both.
    if {$narrow} { hud::Set $part.count -text $count } else {
        if {$sub ne "" && $count ne ""} { set sub "in $sub · $count" } elseif {$count ne ""} { set sub "$count [expr {$count == 1 ? {ship} : {ships}}]" }
    }
    hud::Set $part.sub -text $sub
    foreach w {icon who text sub} {
        app::class $part.$w [expr {$state in {lost alarm} ? "add" : "remove"}] danger
        app::class $part.$w [expr {$state in {nodata none off wait} ? "add" : "remove"}] words
    }
    lassign $now - - text sub count full
    set said $text
    if {[string match Pass* $text]} { set said "Closest pass [string range $text 5 end], in $sub" } elseif {$count ne ""} { set said "Closest ship, $text" } elseif {$sub ne ""} { append said ", $sub" }
    if {$count ne ""} { append said ", $count ship[expr {$count == 1 ? "" : "s"}]" }
    if {$full ne ""} { set said $full }
    if {$state eq "alarm"} { set said "Alarm. $said" }
    if {[dict get [ztk::accessible $part.text] -name] ne $said} { ztk::accessible $part.text -role button -name $said }
    Fit
}

proc ships::form {is {pad 0}} {
    variable part
    variable narrow
    foreach w [winfo children $part] { grid forget $w }
    set narrow $is
    app::class $part.text [expr {$is ? "add" : "remove"}] foot
    if {$is} {
        grid $part.icon -row 0 -column 0 -padx {11 7}
        grid $part.text -row 0 -column 1
        grid $part.sub -row 0 -column 2 -padx {8 0}
        grid $part.count -row 0 -column 4 -padx {8 13}
        grid columnconfigure $part 1 -weight 0
        grid columnconfigure $part 3 -weight 1
        grid rowconfigure $part 0 -weight 1
    } else {
        # The edges are in it, so that the color of the open list fills all of its cell.
        foreach {w row y} [list who 0 [list $pad 0] text 1 0 sub 2 [list 0 $pad]] { grid $part.$w -row $row -column 1 -sticky w -padx {12 6} -pady $y }
        grid columnconfigure $part 1 -weight 1
        grid columnconfigure $part 3 -weight 0
        grid rowconfigure $part 0 -weight 0
    }
    variable now {}
    Write
}

# In a line with no room for all of it the minutes go. The distance with its word stays.
proc ships::Fit {} {
    variable part
    variable narrow
    if {!$narrow || [winfo width $part] <= 1} return
    grid $part.sub
    set need [expr {[winfo reqwidth $part.icon] + [winfo reqwidth $part.text] + [winfo reqwidth $part.sub] + [winfo reqwidth $part.count] + 55}]
    if {$need > [winfo width $part]} { grid remove $part.sub }
}

# Blue while its list is open
proc ships::Lit {on} {
    variable part
    foreach w [list $part {*}[winfo children $part]] { app::class $w [expr {$on ? "add" : "remove"}] chosen }
}

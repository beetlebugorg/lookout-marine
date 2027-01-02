# The connections that a person keeps in a list of the settings, as plugins/lookout/links.zig has
# them for Zig: it dials each one, tries again, and says how it goes. The plugin reads the lines.
#
#     lookout::links connections -line read      "connections" is the key in the manifest
#     proc read {id line} { ... }
#
# ID is the one of the item in the list, and the source for `publish` too. These may be there:
#
#     -data CMD      ID BYTES, each piece as it comes, in place of whole lines
#     -opened CMD    ID
#     -closed CMD    ID
#     -changed CMD   ID: the person changed a field, or the list began
#     -gone CMD      ID: the person switched it off, changed its address, or removed it
#     -note CMD      ID, and it gives words after the rate
#     -beat CMD      every 2 seconds, after the state of each one
#     -dial CMD      ID SCRIPT, and it gives the handle: in another way than TCP to host and port
#     -address LIST  the fields that say where it is. A change of one of them dials again.
#     -counts WORD   what is counted, "msg"
#     -none TEXT     the words for an empty list
#
# lookout::link send ID BYTES, field ID KEY, count ID ?N?, drop ID. Each whole line counts as one,
# and with -data the plugin counts.
namespace eval lookout {
    variable linked {}
    # ID to: on, where, h (the connection), retry (its timer), up, fails, heard, n (counted), rest, skip
    variable links {}
}
proc lookout::links {list args} {
    variable linked
    if {$linked ne ""} { return -code error "a plugin has one \"lookout::links\"" }
    set o [Options {-line {} -data {} -opened {} -closed {} -changed {} -gone {} -note {} -beat {} -dial {} -address {host port} -counts msg -none "It has no connection"} $args]
    if {([dict get $o -line] eq "") == ([dict get $o -data] eq "")} { return -code error "\"lookout::links\" needs -line or -data" }
    set linked [dict create list $list {*}$o]
    settings-watch ::lookout::LinksSet
    timer 2 1 ::lookout::LinksBeat
    LinksSet
}
proc lookout::link {what id args} {
    variable linked
    variable links
    if {$what eq "field"} { return [setting "[dict get $linked list]/$id/[lindex $args 0]"] }
    if {$what ni {send count drop}} { return -code error "unknown \"$what\": it is send, field, count, or drop" }
    if {![dict exists $links $id]} { return 0 }
    switch -- $what {
        send { expr {[dict get $links $id up] && [send [dict get $links $id h] [lindex $args 0]]} }
        count { dict set links $id n [expr {[dict get $links $id n] + ([llength $args] ? [lindex $args 0] : 1)}]; return }
        drop { LinkHang $id; LinkEnded $id }
    }
}
# One of the commands of the plugin, when it is there
proc lookout::LinkCall {what args} {
    variable linked
    set cmd [dict get $linked $what]
    if {$cmd ne ""} { uplevel #0 [list {*}$cmd {*}$args] }
}
proc lookout::LinksSet {} {
    variable linked
    variable links
    set items [lrange [setting-items [dict get $linked list]] 0 7]
    foreach id $items {
        if {![dict exists $links $id]} { dict set links $id {on 0 where {} h 0 retry 0 up 0 fails 0 heard 0 n 0 rest {} skip 0} }
        set where [lmap key [dict get $linked -address] { string trim [link field $id $key] }]
        set known [expr {"" ni $where}]
        set on [expr {$known && [link field $id enabled] ne "0"}]
        set same [expr {[dict get $links $id on] == $on && [dict get $links $id where] eq $where}]
        if {!$same} {
            LinkHang $id
            if {[dict get $links $id on]} { LinkCall -gone $id }
            foreach {key value} [list on $on where $where fails 0] { dict set links $id $key $value }
        }
        LinkCall -changed $id
        if {$same} continue
        if {$on} { LinkDial $id } else { status $id waiting [expr {$known ? "It is off" : "It has no address"}] }
    }
    foreach id [dict keys $links] {
        if {$id in $items} continue
        LinkHang $id
        if {[dict get $links $id on]} { LinkCall -gone $id }
        dict unset links $id
    }
    LinksSum
}
proc lookout::LinkDial {id} {
    variable linked
    variable links
    dict set links $id retry 0
    set then [list ::lookout::LinkEvent $id]
    if {[dict get $linked -dial] ne ""} { set h [LinkCall -dial $id $then] } else {
        set port [link field $id port]
        set h [tcp [link field $id host] [expr {[string is integer -strict $port] ? $port : 0}] $then]
    }
    dict set links $id h $h
    if {!$h} { LinkEnded $id }
}
proc lookout::LinkHang {id} {
    variable links
    foreach key {h retry} { if {[set h [dict get $links $id $key]]} { end $h; dict set links $id $key 0 } }
    set was [dict get $links $id up]
    dict set links $id up 0
    if {$was} { LinkCall -closed $id }
}
# It has no connection, and tries again after a moment.
proc lookout::LinkEnded {id} {
    variable links
    dict set links $id fails [set n [expr {[dict get $links $id fails] + 1}]]
    # Three times is six seconds with no answer.
    status $id [expr {$n < 3 ? "waiting" : "stopped"}] ""
    dict set links $id retry [timer 2 0 [list ::lookout::LinkDial $id]]
}
proc lookout::LinkEvent {id} {
    variable linked
    variable links
    switch -- [event-net] {
        opened {
            # Half a line of the last connection has nothing to do with this one.
            foreach {key value} [list up 1 fails 0 heard [clock] n 0 rest {} skip 0] { dict set links $id $key $value }
            status $id running ""
            LinkCall -opened $id
        }
        data {
            dict set links $id heard [clock]
            if {[dict get $linked -data] ne ""} { LinkCall -data $id [event-data] } else { LinkLines $id [event-data] }
        }
        closed {
            dict set links $id h 0
            LinkHang $id
            LinkEnded $id
        }
    }
}
# A stream comes in pieces of any length. The rest after the last line end waits for the next one.
proc lookout::LinkLines {id piece} {
    variable links
    set h [dict get $links $id h]
    set lines [split [dict get $links $id rest]$piece \n]
    set rest [lindex $lines end]
    set skip [dict get $links $id skip]
    # A source with no line end must not fill the memory: that line goes away up to its end.
    set long [expr {[string length $rest] > 4096}]
    # No `expr` with the text: it makes the number 3.0 of half a "3.9".
    if {$long} { set rest "" }
    dict set links $id rest $rest
    dict set links $id skip [expr {$long || ($skip && [llength $lines] == 1)}]
    foreach line [lrange $lines $skip end-1] {
        link count $id
        LinkCall -line $id [string trimright $line \r]
        # The plugin can end the connection in the middle.
        if {![dict exists $links $id] || [dict get $links $id h] != $h} return
    }
}
proc lookout::LinksBeat {} {
    LinksSum
    LinkCall -beat
}
# The state of each connection, and of all of them
proc lookout::LinksSum {} {
    variable linked
    variable links
    set noun [dict get $linked -counts]
    set ups 0
    set sum 0
    foreach id [dict keys $links] {
        if {![dict get $links $id up]} continue
        set quiet [expr {[clock] - [dict get $links $id heard]}]
        # A source that loses its power closes nothing. A GPS sends each second and a ship of class B every 30.
        if {$quiet > 30} { link drop $id; continue }
        incr ups
        # Rounded up: one ship in two seconds is not nothing.
        incr sum [set each [expr {int(ceil([dict get $links $id n] / 2.0))}]]
        dict set links $id n 0
        # Two empty rounds are not a gap: the source stopped. The app looks for these words.
        set text [expr {$quiet >= 4 ? "no data" : "$each $noun/s"}]
        set note [LinkCall -note $id]
        status $id running [expr {$note eq "" ? $text : "$text, $note"}]
    }
    set all [dict size $links]
    if {!$all} { status main waiting [dict get $linked -none]; return }
    status main [expr {$ups ? "running" : "waiting"}] "$ups of $all connected, $sum $noun/s"
}

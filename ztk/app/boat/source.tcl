# Where the numbers of the boat come from: a Signal K server or an NMEA 0183
# gateway. The first choice is Signal K on this computer, with one press.
#
#   boat::open       shows the panel
#   boat::close
#
# The panel changes one connection of each plugin: the first one that is there.
# The others stay as they are. One of the two is on at a time, so that the boat
# does not come from two places.

namespace eval boat {
    # KIND, the plugin, its setting, the name, the address, the port
    variable kinds {
        signalk org.beetlebug.signalk servers "Signal K" localhost 3000
        nmea org.beetlebug.nmea0183 connections "NMEA 0183" "" 10110
    }
    variable kind signalk
    variable host ""
    variable port ""
    # KIND to all its connections, as the plugin has them
    variable items {}
    # KIND to {ID STATE ...}
    variable states {}
    variable filled 0
    variable turn 0
    variable next ""
    variable error ""
}

proc boat::open {} {
    variable filled 0
    variable error ""
    variable items {}
    variable states {}
    variable kind signalk
    close
    goto::close
    page::close
    set w .source
    frame $w
    ztk::class $w add card
    label $w.title -text "Numbers of the boat"
    label $w.sub -text "Where do speed, course, and depth come from?" -justify left
    button $w.close -image icon-close -width 44 -height 44 -command boat::close
    ztk::accessible $w.close -name "Close the numbers of the boat"
    variable kinds
    foreach {id plugin key name address number} $kinds { button $w.$id -text $name -command [list boat::Choose $id] }
    label $w.hostname -text Address
    label $w.portname -text Port
    entry $w.host -textvariable ::boat::host
    entry $w.port -textvariable ::boat::port -width 6
    ztk::accessible $w.host -name Address
    ztk::accessible $w.port -name Port
    label $w.state -justify left -anchor w
    button $w.go -text Connect -command boat::Go
    foreach {part class} {title title sub sub signalk press nmea press hostname name portname name host field port field state now go main} { ztk::class $w.$part add $class }
    grid $w.title -row 0 -column 0 -columnspan 2 -sticky w -padx 18 -pady {16 0}
    grid $w.close -row 0 -column 1 -sticky ne -padx 8 -pady {8 0}
    grid $w.sub -row 1 -column 0 -columnspan 2 -sticky w -padx 18
    grid $w.signalk -row 2 -column 0 -sticky ew -padx {18 5} -pady {14 0}
    grid $w.nmea -row 2 -column 1 -sticky ew -padx {5 18} -pady {14 0}
    grid $w.hostname -row 3 -column 0 -sticky w -padx {18 5} -pady {12 2}
    grid $w.portname -row 3 -column 1 -sticky w -padx {5 18} -pady {12 2}
    grid $w.host -row 4 -column 0 -sticky ew -padx {18 5}
    grid $w.port -row 4 -column 1 -sticky ew -padx {5 18}
    grid $w.state -row 5 -column 0 -columnspan 2 -sticky w -padx 18 -pady {12 0}
    grid $w.go -row 6 -column 0 -columnspan 2 -sticky ew -padx 18 -pady {12 18}
    grid columnconfigure $w {0 1} -weight 1 -uniform half
    foreach e {host port} { bind $w.$e <Return> boat::Go; bind $w.$e <Escape> boat::close }
    Fill
    Ask
    screen::layout
}

proc boat::close {} {
    variable next
    variable turn
    incr turn
    after cancel $next
    destroy .source
}

# A plugin does not say when its state changes, so the open panel asks.
proc boat::Ask {} {
    variable turn
    variable next
    after cancel $next
    ::lookout::plugin list -command [list boat::Got [incr turn]]
}

proc boat::Got {mine status value args} {
    variable turn
    variable next
    variable kinds
    variable items
    variable states
    variable kind
    variable filled
    if {$mine != $turn || ![winfo exists .source]} return
    set next [after 1000 boat::Ask]
    if {$status ne "ok"} { set value {} }
    foreach {id plugin key name address number} $kinds {
        dict unset items $id
        foreach p $value {
            if {[dict get $p id] ne $plugin} continue
            dict set items $id {}
            foreach s [dict get $p settings] { if {[dict get $s key] eq $key} { dict set items $id [dict get $s value] } }
            dict set states $id [concat {*}[lmap i [dict get $p items] { list [dict get $i id] [dict get $i state] }]]
        }
    }
    if {!$filled} {
        set filled 1
        # First comes the one that is connected, then one that a person made.
        # The core has an NMEA connection of its own that is always on.
        set best 0
        foreach {id plugin key name address number} $kinds {
            if {![On $id]} continue
            set rank [expr {[Linked $id] eq "connected" ? 2 : [dict get [First $id] id] ne "lookout-nmea"}]
            if {$rank > $best} { set kind $id; set best $rank }
        }
        Fill
    }
    State
}

proc boat::First {id} {
    variable items
    if {[dict exists $items $id]} { return [lindex [dict get $items $id] 0] }
}
proc boat::On {id} {
    set c [First $id]
    expr {$c ne "" && [dict get $c enabled]}
}

# The state of the first connection, such as connected.
proc boat::Linked {id} {
    variable states
    set c [First $id]
    if {$c ne "" && [dict exists $states $id [dict get $c id]]} { return [dict get $states $id [dict get $c id]] }
}

proc boat::Choose {id} {
    variable kind $id
    variable error ""
    Fill
    State
}

proc boat::Fill {} {
    variable kinds
    variable kind
    variable host
    variable port
    foreach {id plugin key name address number} $kinds {
        ztk::class .source.$id [expr {$id eq $kind ? "add" : "remove"}] on
        if {$id ne $kind} continue
        set c [First $id]
        set host [expr {$c eq "" ? $address : [dict get $c host]}]
        set port [expr {$c eq "" ? $number : [Port [dict get $c port]]}]
    }
    State
}

# The core gives a number as 3000.0.
proc boat::Port {p} { if {[string is double -strict $p]} { return [expr {round($p)}] }; return $p }

proc boat::State {} {
    variable kind
    variable items
    variable filled
    variable error
    set go Connect
    if {$error ne ""} { set text $error } elseif {!$filled} { set text "…" } elseif {![dict exists $items $kind]} {
        set text "This build has no part for it."
    } elseif {![On $kind]} { set text "Not connected." } else {
        set go Disconnect
        set c [First $kind]
        if {[Linked $kind] ne "connected"} {
            set text "No answer yet from [dict get $c host], port [Port [dict get $c port]]. The app tries again by itself."
        } elseif {[dict get [::lookout::boat position] state] ne "live"} {
            set text "Connected. No position of the boat yet."
        } else { set text "Connected. The boat is on the chart." }
    }
    if {[Changed]} { set go Connect }
    if {[.source.state cget -text] ne $text} { .source.state configure -text $text; screen::layout }
    if {[.source.go cget -text] ne $go} { .source.go configure -text $go }
}

# 1 when the person typed another address than the connection has.
proc boat::Changed {} {
    variable kind
    variable host
    variable port
    set c [First $kind]
    expr {$c ne "" && ([dict get $c host] ne [string trim $host] || [Port [dict get $c port]] ne [string trim $port])}
}

proc boat::Go {} {
    variable kind
    variable kinds
    variable host
    variable port
    variable error ""
    set on [expr {![On $kind] || [Changed]}]
    set name [string trim $host]
    set number [string trim $port]
    if {$name eq ""} { set error "Write the address of the server first."; State; return }
    if {![string is integer -strict $number] || $number < 1 || $number > 65535} { set error "The port is a number from 1 to 65535."; State; return }
    foreach {id plugin key label address standard} $kinds {
        set c [First $id]
        if {$id eq $kind} {
            if {$c eq ""} { set c [dict create id boat name ""] }
            dict set c host $name
            dict set c port $number
            dict set c enabled $on
            # A Signal K server has its plain stream at 8375, and else WebSocket.
            if {$id eq "signalk"} { dict set c websocket [expr {$number != 8375}] }
        } elseif {$on && [On $id]} { dict set c enabled 0 } else continue
        variable items
        if {![dict exists $items $id]} continue
        ::lookout::plugin config $plugin [list $key [list $c {*}[lrange [dict get $items $id] 1 end]]] -command boat::Set
    }
}

proc boat::Set {status value args} {
    variable error
    if {$status ne "ok"} { set error $value }
    if {[winfo exists .source]} { Ask }
}

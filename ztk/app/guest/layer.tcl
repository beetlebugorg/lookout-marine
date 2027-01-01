# What a plugin draws on the chart: lines, areas, symbols, and texts. Its page and the
# work thread draw into one layer.
#
#   guest::do::layer-* , item-* and view, as `guests/lookout.wit` says it
#
# The chart draws them (charttable), in the same frame as the water below them, so they
# never lag behind it. This file keeps each item and sends what changed, 30 times each
# second at most. The core has the names of the colors, so they change at night with no
# word of the plugin.
#
# The work thread runs the procs of `drawing` itself. It keeps its items, makes their JSON,
# and gives the window one batch for the chart (`Drawn`). So 200 ships that move hold up no
# frame of the window.

namespace eval guest {
    # ID -> N -> its fields, and ID,N -> 1 for what changed since the last batch
    variable items {}
    variable changed
    array set changed {}
    variable item_next 0
    # ID -> the `after` of the next batch
    variable sends {}
    # What the thread has of this file too
    variable drawing {Item Within Points Field Json Pick Quote Edge}
    # The number of the core: another one has none of the drawings
    variable cores ""
    # The color of an item -> the name of the core
    variable tokens {boat ownship ship target danger target_danger track track port layline_port starboard layline_stbd warning warning own track}
    # A symbol -> what the core draws, and the same for an old one
    variable symbols {
        boat {ownship ownship_old} ship {target target_old} aid {aton aton_old}
        virtual-aid {aton_virtual aton_old} distress {distress distress}
    }
    # What a plugin may have on the chart
    variable most_items 2000
    variable most_points 5000
}

proc guest::do::layer-line {id points color width dash} {
    guest::Item $id [dict create kind line points [guest::Points $points 2] color $color width [guest::Within $width .5 20] dash $dash]
}
proc guest::do::layer-area {id points color opacity} {
    guest::Item $id [dict create kind area points [guest::Points $points 3] color $color opacity [guest::Within $opacity 0 1]]
}
proc guest::do::layer-symbol {id symbol lat lon turn color} {
    guest::Item $id [dict create kind symbol points [guest::Points [list $lat $lon] 1] color $color symbol $symbol turn [guest::Within $turn -1e6 1e6]]
}
proc guest::do::layer-text {id lat lon text color} {
    guest::Item $id [dict create kind text points [guest::Points [list $lat $lon] 1] color $color text [string range $text 0 79]]
}

proc guest::Item {id fields} {
    variable items
    variable item_next
    variable most_items
    if {[dict exists $items $id] && [dict size [dict get $items $id]] >= $most_items} { return -code error "a plugin has $most_items items on the chart at most" }
    variable part
    dict set items $id [incr item_next] [dict merge {old 0 follow 0 callback "" ship 0 title "" lines ""} [list part $part {*}$fields]]
    Changes $id $item_next
    return $item_next
}

proc guest::Within {value low high} {
    # NaN is in no range.
    if {!($value >= $low && $value <= $high)} { return -code error "$value is not from $low to $high" }
    return $value
}
# LAT LON LAT LON ... as the text of {[lon,lat],[lon,lat],...}
proc guest::Points {points least} {
    variable most_points
    set n [expr {[llength $points] / 2}]
    if {[llength $points] % 2 || $n < $least} { return -code error "this item has $least points or more, each with LAT LON" }
    if {$n > $most_points} { return -code error "an item has $most_points points at most" }
    set out {}
    foreach {lat lon} $points { lappend out "\[[Within $lon -540 540],[Within $lat -90 90]\]" }
    return $out
}

# ---- A change of an item

proc guest::Field {id item args} {
    variable items
    if {![dict exists $items $id $item]} { return -code error "it has no item $item" }
    foreach {field value} $args { dict set items $id $item $field $value }
    Changes $id $item
}
proc guest::do::item-coords-set {id item points} {
    if {![dict exists $::guest::items $id $item]} { return -code error "it has no item $item" }
    set least [dict get {line 2 area 3 symbol 1 text 1} [dict get $::guest::items $id $item kind]]
    guest::Field $id $item points [guest::Points $points $least]
}
proc guest::do::item-old {id item on} { guest::Field $id $item old $on }
proc guest::do::item-turn {id item turn} { guest::Field $id $item turn [guest::Within $turn -1e6 1e6] }
proc guest::do::item-color {id item color} { guest::Field $id $item color $color }
proc guest::do::item-follow {id item on} { guest::Field $id $item follow $on }
proc guest::do::item-ship {id item mmsi} { guest::Field $id $item ship [expr {int([guest::Within $mmsi 0 999999999])}] }
proc guest::do::item-bind {id item callback} { guest::Field $id $item callback $callback }
proc guest::do::item-card {id item title lines} {
    guest::Field $id $item title [string range $title 0 79] lines [lmap l [lrange $lines 0 11] { string range $l 0 119 }]
}
proc guest::do::item-delete {id item} {
    variable ::guest::items
    if {![dict exists $items $id $item]} return
    dict unset items $id $item
    guest::Changes $id $item
}

# ---- The way to the chart

proc guest::Changes {id item} {
    variable changed
    variable sends
    set changed($id,$item) 1
    if {![dict exists $sends $id]} { dict set sends $id [after 33 [list guest::Send $id]] }
}

# One batch of the thread is ready for the chart. The window keeps only the names of its
# items: NEWS has N CALLBACK SHIP for each one that is new or has another of these, and GONE
# has each N that is not there any more.
proc guest::Drawn {id thread batch news gone} {
    variable works
    variable items
    # The last words of a thread that ended
    if {![dict exists $works $id] || [dict get $works $id] ne $thread} return
    foreach {n callback ship} $news { dict set items $id $n [dict create part work callback $callback ship $ship] }
    foreach n $gone { dict unset items $id $n }
    ::lookout::chart draw plugin:$id $batch
    record::did $id did draw ""
}

proc guest::Soon {id thread ms} { after $ms [list guest::Wake $id $thread] }
proc guest::Wake {id thread} {
    variable works
    if {[dict exists $works $id] && [dict get $works $id] eq $thread} { thread::send -async $thread Later }
}

proc guest::Send {id} {
    variable items
    variable changed
    variable sends
    dict unset sends $id
    set set {}
    set del {}
    set from [string length $id,]
    # The ID of a plugin has only letters, digits, and "." "-" "_" (`offer`).
    foreach key [lsort -dictionary [array names changed $id,*]] {
        unset changed($key)
        set n [string range $key $from end]
        if {[dict exists $items $id $n]} { lappend set [Json $id $n [dict get $items $id $n]] } else { lappend del "\"$n\"" }
    }
    if {![llength $set] && ![llength $del]} return
    ::lookout::chart draw plugin:$id "{\"set\":\[[join $set ,]\],\"del\":\[[join $del ,]\]}"
}

# One item as the core takes it (`src/overlay.zig`)
proc guest::Json {id n item} {
    variable tokens
    variable symbols
    set color [dict get $tokens [dict get $item color]]
    set points [dict get $item points]
    set old [dict get $item old]
    set all [list "\"id\":\"$n\""]
    if {[dict get $item follow]} { lappend all {"anchor":"ownship"} }
    if {[dict get $item title] ne "" || [dict get $item callback] ne ""} { lappend all [Pick $id $item] }
    set kind [dict get $item kind]
    if {$kind eq "line"} {
        lappend all {"kind":"polyline"} "\"pts\":\[[join $points ,]\]" "\"color\":\"$color\"" "\"width_pt\":[dict get $item width]" \
            "\"dash\":[expr {[dict get $item dash] || $old ? "true" : "false"}]" "\"alpha\":[expr {$old ? .5 : 1}]"
    } elseif {$kind eq "area"} {
        # An old one has its edge and no color in it.
        if {$old} {
            lappend all {"kind":"polyline"} "\"pts\":\[[join [list {*}$points [lindex $points 0]] ,]\]" "\"color\":\"$color\"" {"width_pt":1.5,"dash":true,"alpha":0.5}
        } else {
            lappend all {"kind":"polygon"} "\"ring\":\[[join $points ,]\]" "\"color\":\"$color\"" "\"alpha\":[dict get $item opacity]"
        }
    } elseif {$kind eq "symbol" && [dict exists $symbols [dict get $item symbol]]} {
        lappend all {"kind":"symbol"} "\"sym\":\"[lindex [dict get $symbols [dict get $item symbol]] [expr {!!$old}]]\"" "\"at\":[lindex $points 0]" "\"rot_deg\":[dict get $item turn]" "\"color\":\"$color\""
    } else {
        # The core has no picture for these. A light edge keeps them clear on land and
        # on water, as with the marks of the person.
        set edge [Edge]
        lappend all {"kind":"canvas","space":"points"} "\"at\":[lindex $points 0]"
        if {$kind eq "text"} {
            set text [Quote [dict get $item text]]
            set cmds [list {["sa"]} {["font",12,"bold"]} {["ta","center"]} "\[\"fs\",$edge\]"]
            foreach {x y} {-1 3 1 3 -1 5 1 5} { lappend cmds "\[\"T\",$x,$y,$text\]" }
            lappend cmds "\[\"fs\",\"$color\"\]" "\[\"T\",0,4,$text\]"
        } elseif {[dict get $item symbol] eq "ring"} {
            # The end of a line of the boat, in its width
            set cmds [list "\[\"ss\",\"$color\"\]" {["lw",1.5]} {["P"]} {["A",0,0,4,0,360]} {["S"]}]
        } elseif {[dict get $item symbol] eq "dot"} {
            set cmds [list "\[\"fs\",$edge\]" {["P"]} {["A",0,0,5,0,360]} {["F"]} "\[\"fs\",\"$color\"\]" {["P"]} {["A",0,0,3.5,0,360]} {["F"]}]
        } else {
            set cmds [list "\[\"ss\",$edge\]" {["lw",4]} {["P"]} {["A",0,0,7,0,360]} {["S"]} "\[\"ss\",\"$color\"\]" {["lw",2]} {["P"]} {["A",0,0,7,0,360]} {["S"]}]
            if {!$old} { lappend cmds "\[\"fs\",\"$color\"\]" {["P"]} {["A",0,0,2.2,0,360]} {["F"]} }
        }
        lappend all "\"cmds\":\[[join $cmds ,]\]"
    }
    return "{[join $all ,]}"
}

proc guest::Edge {} {
    scan [Shade card] #%2x%2x%2x r g b
    return "\[[expr {$r / 255.}],[expr {$g / 255.}],[expr {$b / 255.}],0.9\]"
}

# The card of an item. With no title it has the name of the plugin, so a person knows
# who drew it. A line "Speed: 5 kn" is a row with a name.
proc guest::Pick {id item} {
    set title [dict get $item title]
    if {$title eq ""} { set title [Name $id] }
    set rows [lmap l [dict get $item lines] {
        if {![regexp {^([^:]{1,30}): +(.*)$} $l -> name value]} { lassign [list "" $l] name value }
        string cat \[ [Quote $name] , [Quote $value] \]
    }]
    return "\"pick\":{\"title\":[Quote $title],\"rows\":\[[join $rows ,]\]}"
}
proc guest::Quote {text} {
    # Each control character is a space.
    return "\"[string map {\\ \\\\ \" \\\"} [regsub -all {[\x00-\x1f\x7f]} $text " "]]\""
}

# All items once more: after another chart, and in the colors of another look
proc guest::Redraw {} {
    variable items
    variable works
    dict for {id thread} $works { thread::send -async $thread [list Redraw [Shade card]] }
    dict for {id all} $items { dict for {n item} $all { if {[dict get $item part] eq "panel"} { Changes $id $n } } }
}
proc guest::Charts {} {
    variable cores
    set now [::lookout::guest cores]
    if {$now ne $cores} { set cores $now; Moved; Redraw }
}

# A part of the plugin ends, and nothing of it stays on the chart. It goes at once.
proc guest::Erase {id part} {
    variable items
    variable sends
    if {![dict exists $items $id]} return
    dict for {n item} [dict get $items $id] { if {[dict get $item part] eq $part} { do::item-delete $id $n } }
    if {[dict exists $sends $id]} { after cancel [dict get $sends $id]; Send $id }
}

# ---- A tap on an item

# NAME is the one of the core: "plugin:ID/N".
proc guest::Tapped {name} {
    variable items
    if {![regexp {^plugin:(.*)/(\d+)$} $name -> id n] || ![dict exists $items $id $n]} return
    set item [dict get $items $id $n]
    if {[dict get $item callback] eq ""} return
    Once $id [dict get $item part] [dict get $item callback]
}

# The core's name of the symbol that is this ship, or "" when no plugin draws it
proc guest::Ship {mmsi} {
    variable items
    dict for {id all} $items { dict for {n item} $all { if {[dict get $item ship] == $mmsi} { return plugin:$id/$n } } }
}

# ---- What the chart shows

# WEST SOUTH EAST NORTH and the scale. A turned view has the box of its four corners.
proc guest::do::view {id} {
    set view [::lookout::chart view]
    if {[llength $view] < 4} { return -code error "no chart is open" }
    lassign $view lon lat zoom turn
    set pi [expr {acos(-1)}]
    # The world has 512 points at zoom 0, and `y` goes down.
    set world [expr {512 * 2 ** $zoom}]
    set y [expr {(1 - asinh(tan($lat * $pi / 180)) / $pi) / 2}]
    set c [expr {abs(cos($turn * $pi / 180))}]
    set s [expr {abs(sin($turn * $pi / 180))}]
    set w [expr {([winfo width .chart] * $c + [winfo height .chart] * $s) / $world / 2}]
    set h [expr {([winfo width .chart] * $s + [winfo height .chart] * $c) / $world / 2}]
    set edges [lmap v [list [expr {min($y + $h, 1)}] [expr {max($y - $h, 0)}]] { expr {atan(sinh($pi * (1 - 2 * $v))) * 180 / $pi} }]
    return [list [expr {$lon - $w * 360}] [lindex $edges 0] [expr {$lon + $w * 360}] [lindex $edges 1] [::lookout::chart scale]]
}
proc guest::do::view-watch {id callback} { guest::Watch $id view $callback }

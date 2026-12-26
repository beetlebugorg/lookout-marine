# The page "Ships around you". The core has the ships, and the plugin that looks for a
# collision says how near each one comes (`ships-judge` in guests/lookout.wit). With no such
# plugin the ships still show, and the page says that nobody looks for a collision.
#
# A phone has no room for eight columns, so each row is a name with a line of text, and what
# the list is sorted by stands at its right side. One with an alarm stays at the top.
#
#   table::open              opens the page
#   table::Called NAME       the name of a ship for a person
#   table::text TYPE VALUE   a value for a person

namespace eval table {
    # The rows: {id MMSI at {LON LAT} name NAME range M bearing DEG speed MPS cpa M tcpa S flag WORD},
    # and "" for what nobody knows
    variable rows {}
    # What the rows are sorted by, and which way
    variable sort cpa
    variable down 0
    variable next ""
    # When the page opened. The ships come a moment later, so for this many milliseconds an
    # empty list says nothing.
    variable opened 0
    variable patience 1500
    variable early 1
    # Somebody looks for a collision
    variable watched 0
    # What a person can sort by, and the words of each value in a row
    variable choices {name Name range Distance cpa Passes tcpa Time}
    variable phrases {range distance "%s away" bearing bearing "at %s" speed speed "%s" cpa distance "passes at %s" tcpa duration "in %s"}
}

page::define Table table::Page table::Title
proc table::Title {} { return "Ships around you" }

proc table::open {} { page::open Table }

# What sends with this number, the MMSI. Not each one is a ship: a person in the
# water sends too. The first digits say it, by ITU-R M.585. The number of a coast
# station begins with 00, and the core gives it as a number of seven digits.
proc table::Kind {number} {
    switch -glob [format %09d [scan $number %d]] {
        970* { return "Rescue transmitter" }
        972* { return "Person in the water" }
        974* { return "Emergency beacon" }
        99* { return "Buoy or beacon" }
        111* { return "Rescue aircraft" }
        00* { return "Coast station" }
    }
    return Ship
}

# If the words are the kind of a distress signal, which the plugin says in place of a
# name (plugins/ais/distress.zig)
proc table::Distress {words} { expr {$words in [lmap n {970000000 972000000 974000000} { Kind $n }]} }

# One with no name has its number. The list, the report, and the alarm say it in
# one way.
proc table::Called {name} {
    if {![regexp {^(?:MMSI |AtoN )?(\d{7,9})$} $name - number]} { return $name }
    string cat [Kind $number] " " [format %09d [scan $number %d]]
}

# ---- The ships

# Once each second, while the page is open
proc table::Ask {} {
    variable next
    variable rows
    after cancel $next
    set next ""
    if {[page::at] ne "Table"} { set rows {}; return }
    set next [after 1000 table::Ask]
    variable opened
    variable patience
    variable watched
    variable early
    set was [list $rows $watched $early]
    set rows [Read]
    set early [expr {[clock milliseconds] - $opened < $patience}]
    # The first ships show as soon as they are here.
    if {$early && ($rows eq "" || !$watched)} { after cancel $next; set next [after 60 table::Ask] }
    if {[list $rows $watched $early] ne $was} { page::refresh Table }
}

proc table::Read {} {
    variable watched
    lassign [::lookout::guest ships] fields names
    # MMSI -> METERS SECONDS STATE. More than one plugin can look, and the worst word counts.
    set judged {}
    dict for {id list} $::guest::judged {
        foreach {mmsi cpa tcpa state} $list {
            set mmsi [expr {int($mmsi)}]
            if {![dict exists $judged $mmsi] || [lindex [dict get $judged $mmsi] 2] < $state} { dict set judged $mmsi [list $cpa $tcpa $state] }
        }
    }
    set watched [expr {[dict size $::guest::judged] > 0}]
    set boat [::lookout::boat position]
    set here [expr {[dict get $boat state] eq "live" ? [list [dict get $boat lon] [dict get $boat lat]] : ""}]
    set all {}
    foreach {mmsi lat lon speed course heading age kind aid virtual off distress test} $fields {
        set mmsi [expr {int($mmsi)}]
        lassign [dict getdef $judged $mmsi {NaN NaN 0}] cpa tcpa state
        # The plugin leaves out what is gone for long, and what the person hides.
        if {$watched && ![dict exists $judged $mmsi]} continue
        set row [dict create id $mmsi at "" name [dict getdef $names $mmsi ""] range "" bearing "" speed [Known $speed] cpa "" tcpa "" flag [lindex {"" Old Warning Alarm} [expr {int($state)}]]]
        if {$distress == 1} { dict set row name [Kind $mmsi][expr {$test == 1 ? ", only a test" : ""}] }
        if {$lat == $lat && $lon == $lon} {
            dict set row at [list $lon $lat]
            if {$here ne ""} { lassign [hud::Range {*}$here $lon $lat] range bearing; dict set row range $range; dict set row bearing $bearing }
        }
        # A pass that is over is no news.
        if {$tcpa >= 0} { dict set row cpa [Known $cpa]; dict set row tcpa $tcpa }
        lappend all $row
    }
    return [Sorted $all]
}
proc table::Known {value} { expr {$value == $value && $value ni {Inf -Inf} ? $value : ""} }

# What nobody knows is at the end, whichever way the list goes.
proc table::Sorted {all} {
    variable sort
    variable down
    set with {}
    set without {}
    foreach row $all { if {[dict get $row $sort] eq ""} { lappend without $row } else { lappend with $row } }
    set how [expr {$sort eq "name" ? "-dictionary" : "-real"}]
    set all [concat [lmap pair [lsort $how [expr {$down ? "-decreasing" : "-increasing"}] -index 0 [lmap row $with { list [dict get $row $sort] $row }]] { lindex $pair 1 }] $without]
    set first {}
    set rest {}
    foreach row $all { if {[dict get $row flag] eq "Alarm" || [Distress [dict get $row name]]} { lappend first $row } else { lappend rest $row } }
    return [concat $first $rest]
}

# ---- The page

proc table::Page {} {
    variable next
    variable rows
    variable sort
    variable choices
    variable down
    variable watched
    variable opened
    variable early
    if {$next eq ""} { set early 1; set opened [clock milliseconds]; set next [after idle table::Ask] }
    if {$rows eq "" && $early} return
    if {!$watched && !$early} {
        page::state "Nobody looks for a collision" "Is the plugin \"Ships (AIS)\" on, and may it raise alarms?" Off bad
        page::to Plugins "" "" {page::go Plugins}
    }
    if {$rows eq ""} {
        page::say "Nothing to show yet. The ships come from the AIS of your boat, see \"Boat data\"."
        page::to "Boat data" "" [plugin::Linked] {page::go "Boat data"}
        return
    }
    if {[llength $rows] > 1} {
        page::pick "" "" [dict map {key text} $choices { string cat $text [expr {$key ne $sort ? "" : $down ? " ↓" : " ↑"}] }] $sort table::Sort
    }
    foreach row $rows { Row $row }
}

# A second press on the same one turns the order.
proc table::Sort {key} {
    variable sort
    variable down
    set down [expr {$key eq $sort && !$down}]
    set sort $key
    variable rows [Sorted $::table::rows]
    page::refresh Table
}

proc table::Row {row} {
    variable phrases
    variable sort
    set number [dict get $row id]
    set name [Called [expr {[dict get $row name] eq "" ? $number : [dict get $row name]}]]
    set parts {}
    foreach {key type form} $phrases { if {[dict get $row $key] ne ""} { lappend parts [format $form [text $type [dict get $row $key]]] } }
    if {[string first [format %09d $number] $name] < 0} { lappend parts "MMSI $number" }
    set right [dict get $row flag]
    if {$right eq "" && $sort ne "name" && [dict get $row $sort] ne ""} { set right [text [dict get {range distance cpa distance tcpa duration} $sort] [dict get $row $sort]] }
    set at [dict get $row at]
    page::to $name [join $parts ", "] $right [expr {$at eq "" ? "" : [list table::Go $number {*}$at]}] [expr {[dict get $row flag] ne ""}]
}

# Shows it on the chart, with its card. The page goes on a narrow window, where it covers
# the chart.
proc table::Go {mmsi lon lat} {
    if {[screen::beside] eq ""} page::close
    motion::go $lon $lat
    pick::object [guest::Ship $mmsi] [expr {[winfo width .chart] / 2}] [expr {[winfo height .chart] / 2}]
}

# The core gives meters, meters per second, degrees, and seconds.
proc table::text {type value} {
    # A plugin can send a word in place of a number.
    if {$type eq "text" || ![string is double -strict $value]} { return $value }
    switch $type {
        distance { hud::Miles $value }
        speed { format "%.1f kn" [expr {$value * 1.9438445}] }
        bearing { format "%03d°" [expr {round($value) % 360}] }
        duration {
            if {$value < 0} { return "the past" }
            if {$value < 60} { return "[expr {round($value)}] s" }
            set m [expr {round($value / 60.0)}]
            expr {$m < 60 ? "$m min" : [format "%d h %02d min" [expr {$m / 60}] [expr {$m % 60}]]}
        }
        default { plugin::Short $value }
    }
}

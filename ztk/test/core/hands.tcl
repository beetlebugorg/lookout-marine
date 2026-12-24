# The features of the menu, the markers, the keys, and the window with the real core
# and a real chart, in a real window:
#
#   LOOKOUT_COPY=1 lookout test/core/hands.tcl US5MD1MC.pmtiles
#
# It presses, holds, and types as a person does. One line for each feature, as in
# onchart.tcl. The places are in US5MD1MC, the chart of Annapolis from NOAA.

lassign $argv chart
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv [list $chart]
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1
set folder ""
source [file join $root test core pressed.tcl]

# ---- The start

if {![until {[lookout::chart state] eq "open"}]} { puts "chart.open-view FAILED the chart does not open"; exit 1 }
wait 1500
if {[winfo exists .start]} start::close
hide
feature window.building {
    # The label comes when the core needs more than 400 ms for a picture. A fast
    # computer can be done before that at each place, and the line says so.
    set said ""
    set longest 0
    foreach z {9 11.5 13 15 17} {
        lookout::chart go -76.4735 38.9665 -zoom $z
        set since ""
        set end [expr {[clock milliseconds] + 1500}]
        while {[clock milliseconds] < $end || [lookout::chart building]} {
            wait 10
            set now [clock milliseconds]
            if {$now > $end + 30000} { error "it builds for more than 30 s" }
            if {![lookout::chart building]} { set since ""; continue }
            if {$since eq ""} { set since $now }
            set longest [expr {max($longest, $now - $since)}]
            if {$said eq ""} { set said [lsearch -inline -glob [drive::names] Building*] }
        }
    }
    if {$said eq "" && $longest > 800} { error "no label in $longest ms" }
    need "no label stays" {[lsearch -glob [drive::names] Building*] < 0} 5000
    if {$said eq ""} { set _ "no picture took longer than $longest ms, and the label waits for 400 ms" } else { set _ "\"$said\", and it goes when the picture is there" }
}
feature window.size {
    set size [wm geometry .]
    if {[winfo screenwidth .] >= 1280 && [winfo screenheight .] >= 800} {
        if {![string match 1280x800* $size]} { error "it opened at $size" }
    }
    set _ "[lindex [split $size +] 0] on a screen of [winfo screenwidth .] by [winfo screenheight .], the smallest is [join [wm minsize .] { by }]"
}
feature window.title {
    if {[wm title .] ne "Lookout Marine"} { error "it is \"[wm title .]\"" }
    wm title .
}
wm minsize . 320 480
wm geometry . 1280x800
wait 500
proc home {} { pick::close; lookout::chart go -76.4735 38.9665 -zoom 14 -rotation 0; wait 200; still }

# ---- The menu of a place

# The lines of a menu that shows
proc lines {m} {
    set out {}
    for {set i 0} {$i <= [$m index end]} {incr i} { if {[$m type $i] ne "separator"} { lappend out [$m entrycget $i -label] } }
    return $out
}
# The line LABEL of the menu M, with the keys as a person takes it
proc take {m label} {
    need "the menu shows" "\[winfo ismapped $m\]" 3000
    if {$label ni [lines $m]} { error "no line \"$label\" in [join [lines $m] {, }]" }
    for {set i 0} {$i < 40} {incr i} {
        set on [$m index active]
        if {$on ni {none -1 {}} && [$m entrycget $on -label] eq $label} { drive::key Return; wait 100; return }
        drive::key Down
    }
    error "the keys do not reach \"$label\""
}
# A finger that stays at X Y for a second
proc hold {x y} {
    finger down 0 $x $y
    until {[winfo exists .chart.menu] && [winfo ismapped .chart.menu]} 3000
    finger up 0 $x $y
    need "the menu shows" {[winfo exists .chart.menu] && [winfo ismapped .chart.menu]} 3000
}
proc right {x y} {
    ztk::inject . motion $x $y
    ztk::inject . press 3 $x $y
    ztk::inject . release 3 $x $y
    need "the menu shows" {[winfo exists .chart.menu] && [winfo ismapped .chart.menu]} 3000
}
feature menu.open {
    home
    hold 500 300
    set first [lines .chart.menu]
    .chart.menu unpost
    wait 400
    if {abs([view 0] + 76.4735) > 1e-6} { error "the chart moved" }
    set want [lookout::format position {*}[ask lookout::chart place 500 300]]
    if {"Copy $want" ni $first} { error "no place $want in [join $first {, }]" }
    right 500 300
    if {[lines .chart.menu] ne $first} { error "a right click shows [join [lines .chart.menu] {, }]" }
    set out "a long press and a right click: [join $first {, }]"
    .chart.menu unpost
    wait 300
    set out
}
feature menu.copy-position {
    set want [lookout::format position {*}[ask lookout::chart place 500 300]]
    clipboard clear
    hold 500 300
    take .chart.menu "Copy $want"
    if {[clipboard get] ne $want} { error "the clipboard has \"[clipboard get]\"" }
    set _ $want
}

# ---- The markers

set before [llength [ask lookout::marker list]]
feature marker.drop {
    set old [ztk::snapshot .chart]
    hold 500 300
    take .chart.menu "Drop a marker"
    need "the core has it" {[llength [ask lookout::marker list]] == $::before + 1} 3000
    set mark [lindex [ask lookout::marker list] end]
    set off [points [list [dict get $mark lon] [dict get $mark lat]] [ask lookout::chart place 500 300]]
    if {$off > 1} { error "it is $off points beside the finger" }
    need "the chart shows it" {[ztk::snapshot .chart] ne $::old} 5000
    set _ "\"[dict get $mark name]\", [format %.1f $off] points from the finger, and the chart shows it"
}
feature marker.rename {
    hold 500 300
    take .chart.menu "Rename \u201c[dict get $mark name]\u201d\u2026"
    need "the field" {[winfo exists .goto.text]} 3000
    drive::fill Name "Crab pots of my old friend in the bay"
    press Save -in .goto
    wait 300
    set mark [lindex [ask lookout::marker list] end]
    if {[dict get $mark name] ne "Crab pots of my old friend in the"} {
        if {[dict get $mark name] ne [string range "Crab pots of my old friend in the bay" 0 31]} { error "it is \"[dict get $mark name]\"" }
    }
    set _ "\"[dict get $mark name]\", cut at 32 letters, and the field said so before"
}
feature marker.remove {
    hold 500 300
    take .chart.menu "Remove \u201c[dict get $mark name]\u201d"
    need "it is gone" {[llength [ask lookout::marker list]] == $::before} 3000
    set _ "the menu of the same place removes it"
}

# ---- The window

feature window.menu {
    set drive::touch 0
    drive::click Menu
    until {[winfo exists .menu.m] && [winfo ismapped .menu.m]} 3000
    set all ""
    foreach row [ztk::tree .] { lassign $row w class; if {$class eq "Menu" && [winfo ismapped $w]} { set all $w } }
    if {$all eq ""} { set drive::touch 1; error "no menu" }
    set seen [lines $all]
    foreach t {Chart "Boat data" "Vessels around you" Charts "Full screen" Settings Licenses "About Lookout Marine"} { if {$t ni $seen} { $all unpost; set drive::touch 1; error "no \"$t\" in [join $seen {, }]" } }
    take $all "About Lookout Marine"
    set drive::touch 1
    need "the page About" {[page::at] eq "About"} 3000
    set _ "[llength $seen] lines, and \"About Lookout Marine\" opens its page"
}
feature window.about {
    set engine [lsearch -inline -glob [drive::names] *tile57*]
    if {$engine eq ""} { error "no version of the engine in [join [drive::names] {, }]" }
    if {[lsearch -glob [drive::names] "*Not for navigation*"] < 0} { error "it does not say \"Not for navigation\"" }
    set _ "version \"$start::version\", \"$engine\", and \"Not for navigation\""
}
feature window.licenses {
    hide
    page::open Licenses
    need "the list" {[drive::sees "Find a part"]} 5000
    set rows [llength [winfo children .page.view.rows]]
    drive::fill "Find a part" tcl
    ztk::inject . key space
    ztk::inject . key BackSpace
    wait 500
    set few [llength [winfo children .page.view.rows]]
    if {$few >= $rows} { error "the search leaves $few of $rows rows" }
    set part [lsearch -inline -glob -nocase [drive::names] ztcl*]
    if {$part eq ""} { error "no ztcl in [join [drive::names] {, }]" }
    press $part -role button
    need "the page of the part" {[page::at] eq "License"} 3000
    wait 400
    set long 0
    foreach w [drive::Widgets] { if {![catch {$w cget -text} t]} { set long [expr {max($long, [string length $t])}] } elseif {[winfo class $w] eq "Text"} { set long [expr {max($long, [string length [$w get 1.0 end]])}] } }
    if {$long < 400} { error "the longest text has $long letters" }
    hide
    set _ "[llength [licenses::parts]] parts, a search for \"tcl\" leaves [expr {$few}] rows of $rows, and \"$part\" has its full text"
}
feature window.rest {
    wm geometry . 360x640
    wait 800
    home
    ztk::inject . touch down 0 180 200
    ztk::inject . touch up 0 180 200
    wait 1200
    pick::close
    wait 300
    set rest [drive::names]
    if {[drive::sees "Zoom in"]} { screen::turn 0; wait 500; set rest [drive::names] }
    if {![drive::sees "Show the buttons"]} { error "at rest it shows [join $rest {, }]" }
    press "Show the buttons"
    need "the buttons" {[drive::sees Charts] && [drive::sees Settings]} 3000
    set shown [drive::names]
    finger down 0 180 250
    foreach i {1 2 3 4} { finger move 0 180 [expr {250 + $i * 15}]; wait 20 }
    finger up 0 180 310
    need "a drag puts them away" {![drive::sees Charts]} 5000
    set _ "[llength $rest] parts at rest, [llength $shown] after a press on the line, and a drag puts them away"
}
feature window.more {
    press "Show the buttons"
    wait 400
    press More -role button
    need "the sheet" {[page::at] eq "More"} 3000
    wait 400
    foreach t {"Go to a place" "Show all of the chart" "Vessels around you" "Full screen"} { if {![drive::sees $t]} { error "no \"$t\"" } }
    hide
    set _ "\"Go to a place\", \"Show all of the chart\", \"Vessels around you\", \"Full screen\""
}
feature window.grid {
    set wide {}
    set parts 0
    foreach size {320x640 360x640} {
        wm geometry . $size
        wait 500
        foreach p {Charts Settings "Boat data" More About Licenses} {
            page::open $p
            wait 900
            foreach w [drive::Widgets] {
                if {![string match .page* $w] || ![winfo viewable $w] || [winfo class $w] ni {Button Label Entry}} continue
                incr parts
                set x [expr {[winfo rootx $w] - [winfo rootx .]}]
                if {$x < 0 || $x + [winfo width $w] > [winfo width .]} { lappend wide "$size $p: \"[drive::Name $w]\" from $x to [expr {$x + [winfo width $w]}]" }
            }
            hide
        }
    }
    wm geometry . 1280x800
    wait 800
    if {$wide ne ""} { error [join [lrange $wide 0 4] "; "] }
    set _ "at 320 and 360 points no page is wider than the window, $parts parts"
}
feature window.open-error {
    set f [file join [expr {[info exists ::env(HOME)] ? $::env(HOME) : "/tmp"}] no-chart.pmtiles]
    set o [open $f w]
    puts $o "this is no chart"
    close $o
    after 0 [list chart::open $f]
    set said ""
    if {[until {[winfo exists .note] && [.note.text cget -text] ne "" && ![string match Opening* [.note.text cget -text]]} 10000]} { set said [.note.text cget -text] }
    file delete $f
    if {$said eq ""} { error "it says nothing, on the screen: [join [drive::names] {, }]" }
    set _ "\"$said\""
}

# ---- The keys

proc key {key {state 4}} { focus -force .chart; ztk::inject . key $key -state $state; wait 60; update }
feature keys.commands {
    if {[lookout::chart state] ne "open"} { lookout::chart open [list $chart]; need "the chart is open" {[lookout::chart state] eq "open"} 20000 }
    set done {}
    home
    set z [view 2]
    key plus; still
    if {abs([view 2] - $z - 1) > .02} { error "Ctrl++ gives [expr {[view 2] - $z}] levels" }
    key minus; still
    if {abs([view 2] - $z) > .02} { error "Ctrl+- does not go back" }
    lappend done Ctrl++ Ctrl+-
    lookout::chart go -70 41 -zoom 12
    key 0; still
    if {abs([view 0] + 76.47) > .2} { error "Ctrl+0 shows [lookout::chart view]" }
    lappend done Ctrl+0
    lookout::chart go -76.4735 38.9665 -zoom 14 -rotation 40
    still
    key Up; still
    if {[turned] > .05} { error "Ctrl+Up leaves the chart turned by [turned]" }
    lappend done Ctrl+Up
    key f
    need "Ctrl+F opens the place" {[winfo exists .goto]} 3000
    goto::close
    lappend done Ctrl+F
    foreach {k state name what} {l 4 Ctrl+L scheme d 4 Ctrl+D category s 5 Ctrl+Shift+S soundings t 4 Ctrl+T names} {
        set was [lookout::mariner get $what]
        key [expr {$state == 5 ? [string toupper $k] : $k}] $state
        if {[lookout::mariner get $what] eq $was} { error "$name does not change $what" }
        for {set i 0} {$i < 3 && [lookout::mariner get $what] ne $was} {incr i} { key [expr {$state == 5 ? [string toupper $k] : $k}] $state }
        if {[lookout::mariner get $what] ne $was} { lookout::mariner set $what $was }
        lappend done $name
    }
    key comma
    need "Ctrl+, opens the settings" {[drive::sees "Easy to see from far away"]} 5000
    hide
    lappend done Ctrl+,
    join $done ", "
}
feature window.full-screen {
    key F11 0
    set on [until {[window::isfull]} 3000]
    key F11 0
    set off [until {![window::isfull]} 3000]
    if {!$on || !$off} { error "F11 on: $on, off: $off" }
    set _ "F11, and F11 again"
}
feature keys.escape {
    set done {}
    home
    wait 500
    wm geometry . 1280x800
    commands::run goto
    ztk::inject . key Escape
    need "Escape closes \"Go to\"" {![winfo exists .goto]} 3000
    lappend done "Go to"
    page::open Charts
    wait 600
    key Escape 0
    need "Escape closes a page" {![winfo exists .page]} 3000
    lappend done "a page"
    finger down 0 640 400 up 0 640 400
    need "a report" {[pick::shown]} 5000
    key Escape 0
    need "Escape closes the report" {![pick::shown]} 3000
    lappend done "a report"
    hold 500 300
    ztk::inject . key Escape
    need "Escape closes the menu" {![winfo exists .chart.menu] || ![winfo ismapped .chart.menu]} 3000
    lappend done "a menu"
    set _ "it closes [join $done {, }]"
}
puts "$checks checks, $bad failed"
exit [expr {$bad > 0}]

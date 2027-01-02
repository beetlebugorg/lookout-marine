# The facts of one chart, in the card of the chart (hud/choose.tcl): its scale, edition,
# and age, if there is a newer one, and what was checked of it.
#
#   facts::about CELL   the line of the card that leads to the facts of this chart
#   facts::show         opens them, and "back" leads to the card again
#   facts::shown        1 while they are open

namespace eval facts {
    variable cell ""
    # The answer of the core for `cell`, and the number of the question
    variable known {}
    variable turn 0
    variable page https://charts.beetlebug.org
}

proc facts::shown {} { expr {$::goto::kind eq "facts" && [motion::here .goto]} }

# The question goes out one time for each chart, while the card is open. The answer can come
# after the card is gone.
proc facts::about {name} {
    variable cell
    if {$name eq $cell} { Line; return }
    Forget
    set cell $name
    Line
    Ask
}

# A check belongs to the file, and another file can come under the same name. So nothing of
# the answer stays for the next time.
proc facts::Forget {} {
    variable cell ""
    variable known {}
    variable turn
    incr turn
    after cancel facts::Ask
}

# The charts on this device changed (LIBRARY 1), or what NOAA has. An answer that is on its
# way is of the time before. With other charts the old check goes at once.
proc facts::Changed {library} {
    variable known
    variable turn
    if {![choose::shown] && ![shown]} return
    incr turn
    if {$library} {
        set known {}
        if {[choose::shown]} Line else Wait
    }
    after cancel facts::Ask
    after idle facts::Ask
}

proc facts::Ask {} {
    variable cell
    variable turn
    incr turn
    if {$cell eq ""} return
    foreach path [::lookout::library charts] {
        if {[file rootname [file tail $path]] ne $cell} continue
        ::lookout::noaa origin [list $path] -command [list facts::Got $turn]
        return
    }
    Got $turn ok {}
}
proc facts::Got {n ok answer} {
    variable turn
    variable known
    if {$n != $turn} return
    set now [expr {$ok eq "ok" ? [lindex $answer 0] : ""}]
    if {$now eq $known && $now ne ""} return
    set known $now
    Line
    if {![shown]} return
    # The chart is gone, or nobody knows it: the card has the rest.
    if {$known ne ""} show else { goto::close; choose::show }
}

# The open facts while the answer is on its way
proc facts::Wait {} {
    set b .goto.view.facts
    foreach w [winfo children $b] { if {$w ni [list $b.word $b.name]} { destroy $w } }
    $b.word configure -text "Checking this chart again" -image ""
    focus .goto.back
    screen::layout
}

# The words of the line: the number of the chart, and its name if there is ROOM
proc facts::Words {room} {
    variable cell
    variable known
    if {!$room} { return $cell }
    set name [dict getdef $known title ""]
    return "$cell\n[expr {$name eq "" ? "About this chart" : $name}]"
}
proc facts::Line {} {
    variable cell
    variable known
    if {![choose::shown]} return
    set w .goto
    if {$known eq ""} { destroy $w.chart; return }
    if {![winfo exists $w.chart]} {
        button $w.chart -justify left -anchor w -command facts::show
        ztk::class $w.chart add ofchart
        # Above the pictures, so they keep their place when it comes. The Tab key goes the same way.
        grid $w.chart -row 1 -column 0 -columnspan 3 -sticky ew
        lower $w.chart $w.row
        # The arrow stands at the edge, and a press on it is one on the line.
        label $w.chart.more -image icon-next
        ztk::accessible $w.chart.more -name "Opens the facts"
        bindtags $w.chart.more [linsert [bindtags $w.chart.more] 1 OfChart]
        place $w.chart.more -relx 1 -x -16 -rely .5 -anchor e
    }
    $w.chart configure -text [Words 1]
    ztk::accessible $w.chart -name "About the chart $cell"
    screen::layout
}

bind OfChart <ButtonRelease-1> { if {%x >= 0 && %y >= 0 && %x < [winfo width %W] && %y < [winfo height %W]} facts::show }

proc facts::Day {seconds} { string trim [clock format $seconds -format "%e %B %Y"] }
proc facts::Old {seconds} {
    set days [expr {([clock seconds] - $seconds) / 86400}]
    if {$days < 1} { return "new today" }
    foreach {unit size} {year 365 month 30 week 7 day 1} {
        set n [expr {$days / $size}]
        if {$n >= ($unit eq "day" ? 1 : 2)} { return "$n $unit[expr {$n == 1 ? "" : "s"}] old" }
    }
}

# Pairs of a name and a value. What nobody knows has no line.
proc facts::Lines {} {
    variable known
    set out {}
    set scale [dict get $known scale]
    if {$scale > 0} {
        set text "1:[Thousands $scale]"
        set now [::lookout::chart scale]
        if {$now > 0 && $scale / double($now) >= 1.5} { append text ", shown [string map {.0 ""} [format %.1f [expr {$scale / double($now)}]]] times larger now" }
        lappend out "Made for" $text
    }
    set edition [dict get $known edition]
    if {$edition > 0} { lappend out Edition "$edition[expr {[dict get $known update] > 0 ? ", update [dict get $known update]" : ""}]" }
    if {![catch { clock scan [dict get $known issued] -format %Y%m%d } day] && [dict get $known issued] ne ""} { lappend out Issued "[Day $day], [Old $day]" }
    if {[dict get $known loaded] > 0} { lappend out "On this device" "since [Day [dict get $known loaded]]" }
    switch [dict get $known newer] {
        none { lappend out "Newer version" None }
        here { lappend out "Newer version" "Yes, download it in Charts" }
        behind { lappend out "Newer version" "NOAA has one. You can download it here soon" }
    }
    return $out
}
proc facts::Thousands {n} { while {[regsub {^(\d+)(\d{3})} $n {\1,\2} n]} {}; return $n }

# What was checked, in a word and a sentence
proc facts::Checked {} {
    variable known
    switch [dict get $known from] {
        list { return [list "Checked on [Day [dict get $known at]]" "The same file as at NOAA" 1] }
        app { return [list "Downloaded from NOAA" "Not compared with our signed list" 0] }
        default { return [list "Not from our list" "You added this chart, and Lookout did not check it" 0] }
    }
}

proc facts::show {} {
    variable cell
    variable known
    if {$known eq ""} return
    screen::Alone .goto
    goto::close
    motion::end .goto
    set ::goto::kind facts
    set w .goto
    frame $w
    foreach class {card docked} { ztk::class $w add $class }
    button $w.back -image icon-back -width 44 -height 44 -command {goto::close; choose::show}
    ztk::accessible $w.back -name Back
    label $w.title -text $cell -anchor w
    ztk::class $w.title add title
    button $w.close -image icon-close -width 44 -height 44 -command goto::close
    ztk::accessible $w.close -name "Close the facts of the chart"
    # In a low window, or with large text, the facts scroll and the head stays.
    set v [frame $w.view]
    ztk::class $v add view
    set b [frame $v.facts]
    ztk::class $b add facts
    grid $w.back -row 0 -column 0 -sticky w -pady {12 8}
    grid $w.title -row 0 -column 1 -sticky ew -padx {4 0} -pady {12 8}
    grid $w.close -row 0 -column 2 -sticky e -padx [list 0 $::screen::inside] -pady {12 8}
    grid $v -row 1 -column 0 -columnspan 3 -sticky nsew
    grid columnconfigure $w 1 -weight 1
    grid rowconfigure $w 1 -weight 1
    set row -1
    if {[dict get $known title] ne ""} { Say $b.name [dict get $known title] sub [incr row] {0 10} }
    # Side by side while there is room for both
    set stacked [letters::huge]
    set n -1
    foreach {name value} [Lines] {
        incr n
        label $b.n$n -text $name -anchor w
        ztk::class $b.n$n add word
        label $b.v$n -text $value -justify left -anchor w
        ztk::class $b.v$n add fact
        if {$stacked} {
            grid $b.n$n -row [incr row] -column 0 -columnspan 2 -sticky w
            grid $b.v$n -row [incr row] -column 0 -columnspan 2 -sticky w -pady {0 8}
        } else {
            grid $b.n$n -row [incr row] -column 0 -sticky nw -padx {0 16} -pady {2 6}
            grid $b.v$n -row $row -column 1 -sticky w -pady {0 6}
        }
    }
    grid columnconfigure $b 1 -weight 1
    lassign [Checked] word says good
    label $b.word -text $word -justify left -anchor w
    if {$good} { $b.word configure -image icon-checked -compound left }
    ztk::class $b.word add row
    grid $b.word -row [incr row] -column 0 -columnspan 2 -sticky w -pady {12 0}
    Say $b.says $says sub [incr row] {0 12}
    if {$good} {
        button $b.web -text "Where this chart comes from" -command facts::Web
        ztk::class $b.web add press
        grid $b.web -row [incr row] -column 0 -columnspan 2 -sticky ew -pady {0 8}
        Say $b.not "This copy comes from us, and not from NOAA. It is not an official NOAA chart." word [incr row] {0 0}
    }
    flex $b
    screen::layout
    focus $w.back
}
proc facts::Say {w text class row pady} {
    label $w -text $text -justify left -anchor w
    ztk::class $w add $class
    grid $w -row $row -column 0 -columnspan 2 -sticky w -pady $pady
}
proc facts::Web {} {
    variable page
    if {[catch { ztcl::open $page }]} { screen::note "Can't open a browser. The page is at $page" 1 }
}

# The lines break at the width of the card (screen::layout).
proc facts::wrap {room} {
    letters::whole .goto.title [expr {$room - 134}] 20
    set b .goto.view.facts
    set most [expr {$room - 40}]
    set names 0
    foreach w [winfo children $b] { if {[string match *.n* [string range $w [string length $b] end]] && [string is digit [string range [winfo name $w] 1 end]]} { set names [expr {max($names, [winfo reqwidth $w])}] } }
    foreach w [winfo children $b] {
        if {[winfo class $w] eq "Button"} { $w configure -wraplength [expr {$most - 24}]; continue }
        set beside [expr {[string match {v[0-9]*} [winfo name $w]] && ![letters::huge]}]
        $w configure -wraplength [expr {$beside ? $most - $names - 28 : $most - ([winfo name $w] eq "word" ? 34 : 4)}]
    }
}

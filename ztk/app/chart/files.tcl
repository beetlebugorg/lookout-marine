# Opens a chart from a file. The core draws a prepared chart (.pmtiles). Of
# each other file it makes one first, see library/ready.tcl.
#
#   chart::choose            asks for files, and adds them to the list
#   chart::folder            the same for a folder
#   chart::Dropped PATHS     the same for what a person drops on the window
#   chart::Given PATHS       the files of a start of the app
#   chart::open PATHS        opens them and shows all of the chart

namespace eval chart {
    variable fitting 0
    # The prepared charts that a person opened as files
    variable loose {}
    # Those of them that open just now, for the words when they do not
    variable tried {}
    # All charts, the view before the new ones came into view, the view of
    # them, and the end of the wait for it
    variable all {}
    variable from {}
    variable place {}
    variable late {}
    # The first view can go closer.
    variable closer 0
    # The number of the last fit
    variable fits 0
    # Those of them that an older Lookout made. They can miss a danger.
    variable old {}
    # The chart files that did not open, or failed while they were drawn: PATH REASON
    variable bad {}
    # The open chart files that lack an update. They draw as complete ones do.
    variable lacking {}
    # The number of the core for both lists when the app asked last
    variable faults 0
    # 1 after the first chart opened
    variable seen 0
    # The parts of the world whose charts are there while the others open, each as LON
    # LAT REACH, or nothing when all open at once
    variable rounds {}
    # Those that open behind it and are in the line, the place whose charts left the
    # line to come sooner, as LON LAT REACH, and the timer that looks at the place
    variable far {}
    variable due {}
    variable soon {}
    # The place of the boat whose charts were looked for last, as LON LAT REACH
    variable aboard {}
    # 1 in a Flatpak, which sees only the files that a person gives it
    variable sandbox [file exists /.flatpak-info]
}

proc chart::choose {} {
    set files [tk_getOpenFile -title "Open a chart" -multiple 1 -filetypes {{"Charts" {.000 .zip .pmtiles .kap .mbtiles}} {"All files" *}}]
    if {$files ne ""} { Dropped $files }
}

proc chart::folder {} { Add [list [tk_chooseDirectory -title "Add a folder with charts" -mustexist 1]] }

# What a person chose goes on the list, so it is there again at the next start.
proc chart::Add {files} {
    screen::note ""
    foreach f [Whole $files] { if {$f ne ""} { ready::add $f } }
}

# 1 for a chart file that came into a Flatpak with none of the files beside it. Its
# updates (.001 and so on) are such files, and Lookout cannot see that they are
# missing. The desktop gives a single file a folder of its own, doc/ID/NAME, and a
# file in a folder that a person gave lies deeper.
proc chart::Alone {path} {
    variable sandbox
    if {!$sandbox || [string tolower [file extension $path]] ne ".000"} { return 0 }
    if {[regexp {^/run/(?:user/[0-9]+|flatpak)/doc/(?:by-app/[^/]+/)?[^/]+/(.+)$} $path -> name]} {
        return [expr {"/" ni [split $name {}] && ![file isdirectory $path]}]
    }
    # A file dropped from the desktop can have a path that is not in the sandbox.
    expr {![file exists $path]}
}

# FILES with no chart that came alone. For those, Lookout asks for the folder.
proc chart::Whole {files} {
    set alone [lmap f $files { if {![Alone $f]} continue; set f }]
    if {$alone ne ""} { after idle [list chart::AskFolder $alone] }
    lmap f $files { if {$f in $alone} continue; set f }
}

proc chart::AskFolder {files} {
    set one [expr {[llength $files] == 1}]
    set name [expr {$one ? [file tail [lindex $files 0]] : "these charts"}]
    if {[tk_messageBox -type okcancel -default ok -icon question -title "Choose the folder" \
        -message "Choose the folder of $name" \
        -detail "From a single file, Lookout cannot see the updates of the chart, and a new danger could be missing."] ne "ok"} return
    set folder [tk_chooseDirectory -title "Add a folder with charts" -mustexist 1]
    if {$folder ne ""} { Dropped [list $folder] }
}

# Files or folders that a person drops on the window go the same way.
proc chart::Dropped {files} {
    screen::note ""
    if {[winfo exists .start]} { start::close }
    foreach f $files { if {[plugin::Is $f]} { plugin::Offer $f } }
    set files [lmap f $files { if {[plugin::Is $f]} continue; set f }]
    if {$files ne ""} { List $files }
}

proc chart::List {files} {
    if {[page::at] ne "Charts"} { page::open Charts }
    Add $files
}

# 1 for a folder and for a kind of file that is a chart for sure. Each other file
# is a plugin, or the page Charts says what is wrong with it.
proc chart::IsChart {path} {
    if {[string tolower [file extension $path]] in {"" .000 .zip .pmtiles .kap .mbtiles}} { return 1 }
    # A disk that says no is no folder.
    try { file isdirectory $path } on error {} { return 0 }
}

proc chart::Given {files} {
    set others [lmap f $files { if {[IsChart $f]} continue; set f }]
    # The start page stays when a chart asks for its folder first.
    set charts [Whole [lmap f $files { if {![IsChart $f]} continue; set f }]]
    if {$charts ne ""} {
        if {[winfo exists .start]} { start::close }
        open $charts
    }
    if {$others ne ""} { Dropped $others }
}

proc chart::open {files} {
    variable loose
    set new {}
    set old {}
    foreach f [Whole $files] {
        if {[string tolower [file extension $f]] eq ".pmtiles"} { lappend new $f } else { ready::add $f }
    }
    if {$new eq ""} return
    # Those that were opened before stay, behind the new ones.
    foreach f $loose { if {$f ni $new} { lappend old $f } }
    set loose [list {*}$new {*}$old]
    Show [list {*}$loose {*}[::lookout::library charts]] $new
}

# The list of the charts changed. The view stays with the person, who can move it while
# the charts open, or it goes to {LON LAT ZOOM ROTATION}.
proc chart::Reload {{at ""}} {
    variable loose
    variable fitting 0
    variable tried {}
    variable all ""
    variable place $at
    if {$at eq ""} { set at [::lookout::chart view] }
    lassign [Near $at [::lookout::library charts] [::lookout::library boxes]] near behind
    Line [expr {$behind eq "" ? "" : [Round $at]}] $behind
    ::lookout::chart open [list {*}$loose {*}$near] {*}[expr {$behind eq "" ? "" : [list -behind $behind]}]
}

# The charts of the place ROUND open now, and those of PATHS behind them.
proc chart::Line {round paths} {
    variable soon
    after cancel $soon
    set soon ""
    set ::chart::rounds [expr {$round eq "" ? "" : [list $round]}]
    variable due ""
    variable aboard ""
    variable far {}
    foreach p $paths { dict set far $p 1 }
}

proc chart::Round {place} { list {*}[lrange $place 0 1] [Reach $place] }

# The person looks at a place whose charts are still in the line, so these come before
# the others.
proc chart::Sooner {} {
    variable soon ""
    variable far
    variable due
    if {![Waits]} return
    Before [::lookout::chart view]
}

# Lookout looks ahead for dangers on the way of the boat, and a wide chart can miss a rock
# that the detailed one has. So the charts around the boat come before the others too.
proc chart::Aboard {} {
    variable far
    variable due
    variable aboard
    # Its size, and not `eq ""`: that makes a text of thousands of paths for each position.
    if {[dict size $far] == 0 || $due ne "" || ![::lookout::chart waiting]} return
    set boat [::lookout::boat position]
    if {[dict get $boat state] ne "live"} return
    set place [list [dict get $boat lon] [dict get $boat lat] 13]
    # The way that Lookout looks ahead is much shorter than this.
    if {$aboard ne "" && [Covers $aboard {*}[lrange $place 0 1] [expr {[Reach $place] / 2}]]} return
    set aboard [Round $place]
    Before $place
}

# The charts of the place VIEW leave the line.
proc chart::Before {view} {
    variable far
    variable due
    lassign [Near $view [::lookout::library charts] [::lookout::library boxes]] near others
    # None is near, or all are.
    if {$others eq ""} return
    set paths [lmap p $near { if {![dict exists $far $p]} continue; set p }]
    if {$paths eq ""} {
        if {$due eq ""} { Known [Round $view]; Tell }
        return
    }
    set far [dict remove $far {*}$paths]
    set due [Round $view]
    ::lookout::chart sooner $paths
}

# The charts of the place FOR came sooner. A later place asks again.
proc chart::Arrived {for state loading} {
    variable due
    if {$state ne "ok" || $loading || $due ne $for} return
    Known $due
    set due ""
    Tell
    pick::Whole
}

# The charts of one more part are there. The parts inside of it say nothing more.
proc chart::Known {round} {
    variable rounds
    set rounds [list {*}[lmap r $rounds { if {[Covers $round [lindex $r 0] [lindex $r 1] [lindex $r 2]]} continue; set r }] $round]
}

# 1 when all that is as far as FAR from LON LAT is in the part ROUND
proc chart::Covers {round lon lat far} {
    lassign $round x y reach
    expr {abs(fmod($x - $lon + 900, 360) - 180) + $far <= $reach * 1.001 && abs($y - $lat) + $far <= $reach * 1.001}
}

# A chart that draws from its own file takes time to open. So those around the view
# PLACE open first, see `chart::Reach`, and the others when these are on the
# screen. BOXES has WEST SOUTH EAST NORTH for each of CHARTS, or nothing for one that
# opens at once. The answer is NEAR FAR.
proc chart::Near {place charts boxes} {
    if {[llength $place] < 3 || [llength $boxes] != [llength $charts]} { return [list $charts {}] }
    lassign $place lon lat zoom
    # At a place just outside of all charts, those around it are a little farther away.
    foreach wider {1 4 16} {
        set reach [expr {$wider * [Reach $place]}]
        set near {}
        set far {}
        foreach c $charts b $boxes {
            if {$b ne ""} {
                lassign $b west south east north
                # The way to the middle of the chart, the short way around the world
                set away [expr {abs(fmod($lon - ($west + $east) / 2 + 900, 360) - 180)}]
                if {$away > $reach + ($east - $west) / 2 || $lat < $south - $reach || $lat > $north + $reach} { lappend far $c; continue }
            }
            lappend near $c
        }
        if {$near ne ""} break
    }
    # With none here either, all open at once.
    expr {$near eq "" ? [list $charts {}] : [list $near $far]}
}

# How far around PLACE the charts are that open first, in degrees: half as far again as
# the corner of the window, so they are enough for a small move and for each turn
proc chart::Reach {place} {
    expr {0.75 * hypot([winfo width .], [winfo height .]) * 360 / (256 * 2 ** [lindex $place 2])}
}

# 1 when the view shows water whose charts can be among those that still open
proc chart::Waits {} {
    variable rounds
    variable due
    # The last ones do not wait any more, and the picture has them a moment later.
    if {$rounds eq "" || $due eq "" && ![::lookout::chart waiting]} { return 0 }
    set view [::lookout::chart view]
    lassign $view lon lat
    set corner [expr {[Reach $view] / 1.5}]
    foreach r $rounds { if {[Covers $r $lon $lat $corner]} { return 0 } }
    return 1
}

# Draws these prepared charts, and shows all of them. With NEW it shows only
# those: they open alone, and the others come behind them.
proc chart::Show {paths {new {}}} {
    # What the chart before this one still waits for has no meaning now. The view
    # is still the old one, and it would count as that of the new charts.
    variable late
    after cancel $late
    variable from ""
    variable closer 0
    variable fits
    incr fits
    variable fitting 1
    # A chart from the list is no file of the person.
    variable loose
    variable tried [lmap f $new { if {$f ni $loose} continue; set f }]
    variable all [expr {$new ne "" && [llength $new] < [llength $paths] ? $paths : ""}]
    variable place ""
    Line "" {}
    ::lookout::chart open [expr {$all ne "" ? $new : $paths}]
}

# All of a harbor chart is often at 1:40,000, and there the chart itself hides
# its buoys and lights. So the first view goes on to 1:20,000. A chart of a
# coast stays as it is, as its middle would be open water.
proc chart::Closer {} {
    variable closer
    variable from
    set view [::lookout::chart view]
    if {!$closer || $view eq $from} return
    set closer 0
    set scale [::lookout::chart scale]
    if {$scale <= 20000 || $scale > 100000} return
    set from $view
    lassign $view lon lat zoom turn
    ::lookout::chart go $lon $lat -zoom [expr {$zoom + log($scale / 20000.0) / log(2)}] -rotation $turn -ease 0
}

# The new charts are in view, so now all charts open at the same place.
proc chart::Behind {} {
    variable all
    variable from
    variable late
    Closer
    if {$from eq "" || [llength $all] == 0 || [::lookout::chart view] eq $from} return
    after cancel $late
    set paths $all
    set all ""
    ::lookout::chart open $paths
}

# The state of the chart changed.
proc chart::State {} {
    variable fitting
    variable place
    lassign [::lookout::chart state] state reason
    Look
    variable due
    if {$due ne ""} { ::lookout::chart loading -command [list chart::Arrived $due] }
    pick::Whole
    switch $state {
        opening Tell
        failed {
            set fitting 0
            if {$reason eq "no graphics"} { hud::status chart ""; nodraw::show; return }
            hud::status chart ""
            screen::note [Unopened $reason] 1
            page::refresh Charts
        }
        open {
            variable tried {}
            Tell
            variable loose
            if {$loose ne ""} { ::lookout::chart outdated -command chart::Outdated }
            # An open chart starts as an overview of the world.
            if {$fitting} {
                set fitting 0
                variable all
                variable from [::lookout::chart view]
                variable closer 1
                variable late
                after cancel $late
                ::lookout::chart fit -detail 1 -ease 0
                # The chart does its work in order, so this answer comes after
                # the fit. A slow device can take many seconds for its first one.
                variable fits
                ::lookout::chart place 0 0 -command [list chart::Fitted [incr fits]]
            } elseif {$place ne ""} {
                lassign $place lon lat zoom turn
                set place ""
                ::lookout::chart go $lon $lat -zoom $zoom -rotation $turn -ease 0
            }
            if {$::ready::opening} { ready::Read }
            if {[winfo exists .start]} screen::layout
        }
        default Tell
    }
}

# A chart that draws from its own file can also fail later, when its first piece is
# drawn. The core leaves it out then, and the others go on.
proc chart::Look {} {
    variable faults
    set n [::lookout::chart faults]
    if {$n == $faults || [lindex [::lookout::chart state] 0] ne "open"} return
    set faults $n
    ::lookout::chart refused -command chart::Bad
    ::lookout::chart lacking -command chart::Lacks
}

proc chart::Lacks {state paths} {
    variable lacking
    if {$state ne "ok" || $paths eq $lacking} return
    set lacking $paths
    ready::Old
    page::refresh Charts
    page::refresh Set
}

proc chart::Bad {state paths} {
    variable bad
    if {$state ne "ok"} return
    set new [dict remove $paths {*}[dict keys $bad]]
    set bad $paths
    page::refresh Charts
    page::refresh Set
    if {$new eq ""} return
    set names [lmap f [dict keys $new] { charts::Fit [file tail $f] }]
    if {[llength $names] == 1} { screen::note "$names is not on the chart: [string trimright [lindex $new 1] .]." 1; return }
    set more [expr {[llength $names] - 2}]
    screen::note "[join [lrange $names 0 1] [expr {$more > 0 ? ", " : " and "}]][expr {$more > 0 ? ", and [charts::Count $more {more chart}]" : ""}] are not on the chart. \"Charts\" has the reasons." 1
}

# The bad files of a set, as FILE REASON
proc chart::BadOf {set} {
    variable bad
    dict filter $bad script {f why} { Inside $set $f }
}

# The names of the open charts of a set that lack an update
proc chart::LackingOf {set} {
    variable lacking
    lmap f $lacking { if {![Inside $set $f]} continue; file rootname [file tail $f] }
}

# 1 for a file in the folder of a set, or in the one where the app put the files of a ZIP
proc chart::Inside {set f} {
    foreach path [list [dict get $set path] [dict getdef $set made ""]] {
        set n [string length $path]
        if {$n && [string equal -length $n $path $f] && [string index $f $n] in {"" / "\\"}} { return 1 }
    }
    return 0
}

# The open charts that an older Lookout made. The list of the library says it of
# its own, so only the loose files count here.
proc chart::Outdated {state paths} {
    variable loose
    variable old [expr {$state eq "ok" ? [lmap f $loose { if {$f ni $paths} continue; set f }] : ""}]
    ready::Old
    page::refresh Charts
}

# 1 when there is a chart. After an open that failed, the one of before stays.
proc chart::There {} {
    set state [lindex [::lookout::chart state] 0]
    expr {$state eq "open" || $state eq "failed" && [::lookout::chart scale] > 0}
}

# Why the chart did not open, in words. A file that a person opened is not on the
# chart then, and the chart of before stays.
proc chart::Unopened {reason} {
    variable tried
    variable loose
    variable all ""
    set names [join [lmap f $tried { charts::Fit [file tail $f] }] " and "]
    set many [expr {[llength $tried] > 1}]
    set loose [lmap f $loose { if {$f in $tried} continue; set f }]
    # The core has no reason for a file that it cannot read.
    set none [expr {$reason in {"the chart did not open" "the charts did not open"}}]
    if {$names eq ""} { return "This chart did not open.[expr {$none ? "" : " [string trimright [string toupper $reason 0 0] .]."}]" }
    if {$none} {
        return "$names did not open. [expr {$many ? "They are no charts, or a part of them is missing." : "It is no chart, or a part of it is missing."}]"
    }
    return "$names did not open: [string trimright $reason .]."
}

# The fit is done. The view can be the right one already, and then no event
# comes for it.
proc chart::Fitted {fit args} {
    variable fits
    variable late
    if {$fit == $fits} { set late [after 2000 { set ::chart::from none; chart::Behind; set ::chart::closer 0 }] }
}

# A chart that its producer withdrew still draws, when it is open alone. A person
# must know it for as long as it is there, so this message has no button to close.
proc chart::Warning {} {
    if {[::lookout::chart withdrawn] ne 1} return
    return "This chart is withdrawn by its producer.\nDo not use it to navigate."
}

# What the app does now. Before the first chart is open the line at the top says it. After
# that, the cell of the chart in the bar shows that the chart is not whole yet.
proc chart::Tell {} {
    variable seen
    set state [lindex [::lookout::chart state] 0]
    # The map of the world at the start is no chart. With one chart seen this asks
    # no more: the list of all charts of NOAA has 7236 paths, and a chart that
    # moves tells of itself for each picture.
    variable loose
    if {!$seen && $state eq "open" && ![ready::finding] && ($loose ne "" || [::lookout::library charts] ne "")} { set seen 1 }
    hud::working chart [expr {$state eq "opening" || [Waits] || [::lookout::chart building] ? -1 : ""}] Drawing Drawing
    hud::status chart [Step]
    screen::note ""
}

# The view moved. As long as charts open behind the picture, it can lie where theirs are.
proc chart::Elsewhere {} {
    variable rounds
    variable soon
    variable due
    if {$rounds eq "" || $due eq "" && ![::lookout::chart waiting]} return
    Tell
    if {$soon eq "" && [Waits]} { set soon [after 150 chart::Sooner] }
}

proc chart::Step {} {
    lassign [::lookout::chart state] state what
    if {$state eq "opening" && $what eq "symbols"} { return "Preparing the symbols…" }
    if {[ready::finding]} { return "Finding your charts…" }
    variable seen
    if {$state eq "opening" && !$seen} { return "Opening the chart…" }
    if {[Waits]} { return "Opening the charts here…" }
}

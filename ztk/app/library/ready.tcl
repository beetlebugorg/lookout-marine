# The core makes a chart of a file from a chart office. The person can use the
# chart behind it. The line at the top says how far the work on the first charts
# is, and a press on it opens "Charts", which has "Stop". With a chart open, only
# the thin line at the bar shows the work.
#
#   ready::watch             follows the work
#   ready::prepare PATH      makes the chart of a cell, a zip, or a folder
#   ready::add PATH          the same, with the ZIP files in a folder too
#   ready::open              opens the charts of this device
#   ready::finding           1 until the core has read the list of them

namespace eval ready {
    variable busy 0
    # What a person asked for, in its order, until the core is done with it. The
    # work on a small file can begin and end between two looks of the app.
    variable asked {}
    variable opening 0
    # The ZIP files that came with a folder. A person did not choose each one.
    variable inside {}
    # The last message about files that did not open, and their names
    variable lost {{}}
    # Who does the work: the chart sets, or the service of NOAA
    variable from library
    # The charts before the work
    variable had {}
    # 1 when a person ordered the work, and 2 when that work has ended. Work that
    # an earlier start left goes on by itself, and then the place of the map stays.
    variable ordered 0
    # The new charts of the last work are not on the list yet
    variable late 0
    # A person switched a set or removed one, and the chart does not know yet
    variable turned 0
    # 1 while the work is for the first charts
    variable first 0
    # The damaged charts that were left out before this work
    variable bad {0 0}
    # 1 when the wide charts of this work are on the screen, before the others
    variable early 0
}

proc ready::watch {} {
    variable busy 0
    variable asked {}
    variable opening 0
    app::on . <<LookoutLibrary>> ready::Read
    app::on . <<LookoutNoaa>> ready::Read
    Read
}

# A person orders charts now.
proc ready::order {} {
    variable ordered 1
    variable busy
    # The core counts a file that is cut off before the work begins.
    if {!$busy} { variable bad [charts::Bad] }
}

proc ready::prepare {path} {
    # With nothing before it, it does not belong to the last message.
    if {$::ready::asked eq ""} { set ::ready::lost {{}} }
    variable asked
    variable busy
    if {$path ni $asked} { lappend asked $path }
    variable had
    order
    if {!$busy} { set had [::lookout::library charts] }
    ::lookout::library prepare $path
}

# The core reads the charts of a folder, and not the ZIP files in it. NOAA gives
# its charts only as ZIP files, so each of them comes before the folder.
proc ready::add {path} {
    variable inside
    # A person who chooses one of them by itself hears when it has no chart.
    set inside [lmap f $inside { if {$f eq $path} continue; set f }]
    foreach zip [Zips $path] {
        if {$zip ni $inside} { lappend inside $zip }
        prepare $zip
    }
    prepare $path
}

# The ZIP files in the folder at PATH. A disk that cannot be read has none here,
# and the core says why.
proc ready::Zips {path} {
    try {
        if {![file isdirectory $path]} { return {} }
        lsort [lmap f [glob -nocomplain -types f -directory $path *] { if {[string tolower [file extension $f]] ne ".zip"} continue; set f }]
    } on error {} { return {} }
}

# 1 when a person need not hear that PATH has no chart: it is any ZIP file in a
# folder, or a folder with a ZIP file that opened, or that has its own message.
proc ready::Quiet {path reason} {
    variable inside
    if {$reason ne "there is no chart in it"} { return 0 }
    if {$path in $inside} { return 1 }
    foreach zip [Zips $path] { if {$zip in $inside && ([charts::Find $zip] ne "" || [dict exists $::charts::failed $zip])} { return 1 } }
    return 0
}

# A person does not want PATH any more, or none of them.
proc ready::forget {{path ""}} {
    variable asked
    set asked [expr {$path eq "" ? {} : [lmap a $asked { if {$a eq $path} continue; set a }]}]
}

# The core ends the work on this file, and takes none of those that wait.
proc ready::stop {} {
    forget
    ::lookout::library stop
}

# The core works on PATH now, or did so last. Those that a person asked for
# before it ended with nobody looking, and WHY has the reasons of the core.
proc ready::Passed {path {why {}}} {
    variable asked
    variable had
    set at [lsearch -exact $asked $path]
    if {$at < 1} return
    set before [lrange $asked 0 $at-1]
    set asked [lrange $asked $at end]
    set new {}
    set good 0
    foreach f $before {
        set s [charts::Find $f]
        if {$s ne "" && [dict get $s charts] + [dict get $s pictures]} { set good 1; lappend new {*}[Of $f]; continue }
        Refused $f [dict getdef $why $f [expr {$s ne "" && [dict get $s refused] ? "the chart could not be read" : "there is no chart in it"}]]
    }
    if {!$good} return
    if {$new eq ""} { set new [New] }
    if {$new eq ""} {
        # Pictures alone say where to look, when there is no chart.
        foreach f $before { if {[Only $f]} { Pictures 1; break } }
        return
    }
    # More comes that the person asked for too.
    variable ordered
    variable early
    set keep $ordered
    Came $new
    set ordered $keep
    set early 0
    # A chart is there now, so the line at the top is for other things.
    variable first
    if {$first} { hud::status ready "" }
    set first 0
    set had [::lookout::library charts]
}

# The charts with the name of this file. One cell has its name.
proc ready::Of {path} {
    set name [file rootname [file tail $path]]
    lmap c [::lookout::library charts] { if {![string equal -nocase [file rootname [file tail $c]] $name]} continue; set c }
}

proc ready::Refused {path reason} {
    if {[Quiet $path $reason]} return
    charts::Failed $path $reason
    # The page says it, when a person looks at it.
    if {[page::at] eq "Charts"} return
    # With a folder, several can come one after the other, and each of them counts.
    variable lost
    if {![motion::here .note] || [.note.text cget -text] ne [lindex $lost 0]} { set lost {{}} }
    set names [lsearch -all -inline -exact -not [lrange $lost 1 end] [file tail $path]]
    lappend names [file tail $path]
    set n [llength $names]
    set words "[lindex $names 0] did not open: $reason."
    if {$n > 1} { set words "$n files did not open: [join [lrange $names 0 2] {, }][expr {$n > 3 ? ", and [expr {$n - 3}] more" : ""}]. The page Charts has the reason for each." }
    set lost [list $words {*}$names]
    screen::note $words 1
}

# The core reads the sets first. Until then there is only the map of the world.
# With no last place the core begins in the Arctic, which looks like a fault. This
# is the Atlantic, with the coasts of America and Europe.
proc ready::open {} {
    variable opening 1
    ::lookout::chart open {}
    if {![::lookout::chart remembered] && [::lookout::library list] eq ""} { set ::chart::place {-72 36 3 0} }
    Read
}

# Until the map of the world is open nobody knows the last place either: chart::State
# calls again then.
proc ready::finding {} {
    variable opening
    if {!$opening} { return 0 }
    if {[::lookout::chart remembered] && [lindex [::lookout::chart state] 0] eq "opening"} { return 1 }
    foreach s [::lookout::library list] { if {![dict get $s read]} { return 1 } }
    return 0
}

# The work of the sets, or else of NOAA. One of them keeps the card to its end.
proc ready::Now {} {
    variable busy
    variable from
    set p [::lookout::library progress]
    if {$busy && $from eq "library" || [dict get $p state] in {reading working}} { set from library; return $p }
    set n [noaa::Progress]
    if {$busy || [dict get $n state] eq "working"} { set from noaa; return $n }
    set from library
    return $p
}

# The charts that came since the start of the work
proc ready::New {} {
    variable had
    # A dict, as `in` compared each chart with each chart that was there:
    # with thousands of them that kept a core busy at each step of a
    # download (#146).
    set was [dict create]
    foreach c $had { dict set was $c {} }
    lmap c [::lookout::library charts] { if {[dict exists $was $c]} continue; set c }
}

proc ready::Read {} {
    variable early
    variable ordered
    variable late
    variable from
    variable busy
    variable opening
    variable had
    variable asked
    Old
    set p [Now]
    set state [dict get $p state]
    if {$from eq "library"} { Passed [dict get $p path] [dict getdef $p failed {}] }
    if {$state in {reading working}} {
        variable first
        if {!$busy} {
            set had [::lookout::library charts]
            if {$ordered == 2} { set ordered 0 }
            set late 0
            set early 0
            set first [expr {$had eq "" && $::chart::loose eq ""}]
            if {!$ordered} { variable bad [charts::Bad] }
            ztk::announce "Getting charts ready"
        }
        set busy 1
        # At a start the charts that are ready do not wait for the others.
        if {[First]} { set had [::lookout::library charts] }
        if {$first} { hud::status ready [Words $p] {page::open Charts} }
        set total [dict get $p total]
        hud::working ready {*}[Load $p]
        # The core reads the list again when a scale is whole. With much more to
        # come, a person sees the coast now, and the harbors come into it. A new
        # list starts the picture again, so it waits until the last one is there.
        if {!$opening && ![::lookout::chart building] && $total - [dict get $p done] > 20 && [New] ne ""} {
            # Another file that the person asked for can come after this one.
            set keep $ordered
            Came [New]
            set ordered $keep
            set early 1
            set had [::lookout::library charts]
        }
        page::refresh
        return
    }
    if {$busy || ($state ne "idle" && $from eq "library" && [dict get $p path] in $asked)} {
        set busy 0
        if {$ordered} { set ordered 2 }
        if {$from eq "library"} { forget [dict get $p path] }
        hud::status ready ""
        hud::working ready ""
        # A stop keeps the charts that are ready.
        if {$from eq "noaa"} {
            if {$state eq "failed" && [page::at] ne "Waters"} { screen::note "The charts from NOAA did not come. [noaa::Sentence [dict get $p reason]]" 1 }
        } elseif {$state eq "failed"} {
            Refused [dict get $p path] [dict get $p reason]
        }
        # The work ends well, and a chart of it was damaged: its file did not
        # pass the check. The others are on the screen, so a person must hear
        # that one is not. The page Charts says it in the row of the set, and at
        # a start of the app only there: a person heard it when it happened.
        variable bad
        lassign [lmap now [charts::Bad] before $bad { expr {$now - $before} }] damaged unknown
        set told {}
        if {$damaged > 0} { lappend told "[charts::Damaged $damaged]. Get the file again." }
        if {$unknown > 0} { lappend told "[charts::Unknown $unknown]." }
        if {$told ne "" && !$opening && $state ne "failed" && [page::at] ne "Charts"} { screen::note [join $told " "] 1 }
        set bad [charts::Bad]
        if {$state eq "done" || $from eq "noaa" || ($state eq "stopped" && [dict get $p done] > 0)} {
            set new {}
            # At the start the other charts can be new to the app too, and a
            # cell that was ready before is not new.
            if {$from ne "noaa"} { set new [Of [dict get $p path]] }
            if {$new eq ""} { set new [New] }
            if {$new eq "" && $from eq "noaa"} {
                # The set can come to the list after the end of the work. And a
                # new edition of a chart has the name of the old one. Those that came
                # before a stop are here too.
                set late 1
                if {$had ne "" && ($state eq "done" || [dict getdef [::lookout::noaa state] done 0] > 0)} { set ::ready::turned 1 }
            } else {
                if {$new eq "" && [Only [dict get $p path]]} { Pictures 1 } else { Came $new }
                page::refresh
                return
            }
        }
    }
    if {$late && [New] ne ""} {
        set late 0
        Came [New]
        page::refresh
        return
    }
    if {$opening} {
        chart::Tell
        if {[finding]} return
        if {![First]} {
            set opening 0
            start::charts
            Pictures
        }
    } elseif {$::ready::turned} {
        set ::ready::turned 0
        chart::Reload
    }
    page::refresh
}

# An older Lookout did not mark each danger, and a new file can have a new one.
# So can a chart that lacks an update. Such charts draw until they are made again, and as long as one of them is on, the line at the top says so.
proc ready::Old {} {
    set n [expr {[llength $::chart::old] + [llength $::chart::lacking]}]
    # New editions from NOAA are here some seconds before their charts are ready,
    # and a person has nothing to do then.
    set noaa [::lookout::noaa state]
    set busy [expr {$noaa ne "" && [noaa::Busy $noaa]}]
    foreach s [::lookout::library list] {
        if {![dict get $s on]} continue
        # No new edition loads by itself for a chart that lacks an update.
        incr n [llength [dict getdef $s incomplete ""]]
        if {!($busy && [dict get $s noaa])} { incr n [dict get $s outdated] }
    }
    hud::status old [expr {$n ? "Old charts may be missing a danger" : ""}] {page::open Charts}
}

# Opens the charts of this device at a start. 0 when there are none, or when the
# core has not read all of the sets yet.
proc ready::First {} {
    variable opening
    if {!$opening || [finding] || [::lookout::library charts] eq ""} { return 0 }
    if {![::lookout::chart remembered]} { All; return 1 }
    # The map of the world is at the last place already, so the charts there open first.
    set opening 0
    start::charts
    chart::Reload
    return 1
}

# NEW charts are ready. A person who ordered them wants to see them.
proc ready::Came {new} {
    variable ordered
    variable had
    variable early
    variable from
    variable opening
    set see [expr {!$early && ($ordered || $had eq "" || ![::lookout::chart remembered])}]
    # Charts that load by themselves are for the place that the person looks at.
    if {!$ordered && $from eq "noaa" && [dict get [::lookout::noaa state] own]} { set see 0 }
    # A person who chose a water sees all of it.
    set at [expr {$ordered && $from eq "noaa" ? [noaa::Whole] : ""}]
    set ordered 0
    set ::noaa::aim ""
    if {!$see} { chart::Reload; return }
    if {$at eq ""} { All $new; return }
    set opening 0
    start::charts
    chart::Reload $at
}

# Opens the charts of this device, with NEW in view.
proc ready::All {{new {}}} {
    variable opening 0
    set charts [::lookout::library charts]
    if {$charts eq "" && $::chart::loose eq ""} return
    start::charts
    chart::Show [list {*}$::chart::loose {*}$charts] $new
}

# 1 when the set at PATH has pictures and no charts
proc ready::Only {path} {
    foreach s [::lookout::library list] { if {[dict get $s path] eq $path} { return [expr {[dict get $s pictures] && ![dict get $s charts]}] } }
    return 0
}

# A picture lies under the chart that is open, and the place stays. With no
# chart at all the pictures say where to look, for a NEW one or at a first start.
proc ready::Pictures {{new 0}} {
    set all 0
    foreach s [::lookout::library list] { if {[dict get $s on]} { incr all [dict get $s pictures] } }
    if {!$all || [::lookout::library charts] ne "" || $::chart::loose ne ""} return
    start::charts
    if {$new || ![::lookout::chart remembered]} { ::lookout::chart fit }
}

# The same for the line at the top
proc ready::Words {p} {
    if {[dict get $p state] eq "reading"} { return "Looking at the files…" }
    if {[dict get $p total] < 2} { return "Preparing the chart…" }
    # A download counts its bytes.
    if {[string match Download* [dict getdef $p text ""]]} { return "Getting charts, [expr {100 * [dict get $p done] / [dict get $p total]}] %" }
    return "Preparing charts, [dict get $p done] of [dict get $p total]"
}

# The same for the cell of the chart: {SHARE WORDS SHORT}. A download says its chart, or how
# many it has.
proc ready::Load {p} {
    set total [dict getdef $p total 0]
    if {[dict get $p state] eq "reading" || $total < 2} { return {0 "Getting ready"} }
    set share [expr {double([dict get $p done]) / $total}]
    set percent "[expr {int(100 * $share)}] %"
    set what "Getting ready"
    if {[dict getdef $p loads 0]} {
        set s [::lookout::noaa state]
        set what [expr {[dict get $s chart] ne "" ? [dict get $s chart] : [charts::Count [dict get $s total] chart]}]
    }
    list $share "$what, $percent" $percent
}

# How far the work is, in words
proc ready::Far {p} {
    if {[dict exists $p text]} { return [dict get $p text] }
    if {[dict get $p state] eq "reading"} { return "Looking at the files…" }
    if {[dict get $p total] < 2} { return "This can take a minute." }
    set text "[dict get $p done] of [dict get $p total]"
    if {[dict exists $p left]} { append text ", [Left [dict get $p left]]" }
    return $text
}

proc ready::Left {seconds} {
    if {$seconds < 60} { return "less than a minute left" }
    set m [expr {round($seconds / 60.0)}]
    if {$m == 1} { return "about 1 minute left" }
    if {$m < 90} { return "about $m minutes left" }
    return "about [expr {round($m / 60.0)}] hours left"
}

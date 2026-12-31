# The page "Charts": the charts on this device.
#
# A set is what a person added at one time: a file, a zip, or a folder. A
# switch takes it from the chart, and "Remove" takes it from the list. Neither
# touches a file of the person.

namespace eval charts {
    # What did not open: PATH to the reason
    variable failed {}
}

page::define Charts charts::Page
page::define Set charts::One charts::Name
page::section Charts charts::Short charts

proc charts::Short {} {
    set n [llength [::lookout::library list]]
    if {$n} { return [expr {$n == 1 ? "1 set" : "$n sets"}] }
    set n [llength [Loose]]
    expr {$n == 1 ? "1 file" : $n ? "$n files" : "None"}
}

# The files that a person opened with the app and that are not on the list. They
# are gone at the next start.
proc charts::Loose {} {
    set all [lmap s [::lookout::library list] { dict get $s path }]
    lmap f $::chart::loose { if {$f in $all} continue; set f }
}

proc charts::Page {} {
    variable failed
    set sets [::lookout::library list]
    set copies [noaa::Copies]
    choose::Row
    if {$copies} {
        noaa::Section
        set sets [lmap s $sets { if {[dict get $s noaa]} continue; set s }]
    }
    page::head [expr {$copies ? "Your own charts" : "Your charts"}]
    foreach f [Loose] { page::to [Fit [file tail $f]] "Open, not in your list[expr {$f in $::chart::old || $f in $::chart::lacking ? ". It may be missing a danger" : ""}]" "Add to the list" [list ready::prepare $f] 0 "" }
    if {!$copies && $sets eq "" && $failed eq "" && [Loose] eq ""} { page::say "No charts yet. Add S-57 or S-101 charts, or a .pmtiles file." }
    foreach s $sets {
        set path [dict get $s path]
        page::on [Name $path] [Says $s] [dict get $s on] [list charts::Switch $path] [expr {[dict get $s noaa] ? "noaa::open" : [list page::go Set $path]}]
        page::parts [dict get $s bands]
    }
    if {!$copies || [dict get [::lookout::library progress] state] in {reading working}} { Work }
    dict for {path reason} $failed {
        page::state "[Fit [file tail $path]] did not open" "[string toupper $reason 0 0]." "" bad
        page::buttons [list [list "Try again" [list charts::Again $path]] [list "Remove" [list charts::Forget $path]]]
    }
    if {!$copies && ![noaa::here]} { page::to "Charts from NOAA" "Free, U.S. waters only" "" noaa::open }
    page::buttons [list [list "Add a file" chart::choose {*}[expr {$copies ? "" : "main"}]] {"Add a folder" chart::folder}]
    page::say "Lookout makes its own copies. Your files stay where they are."
    page::head "Online, from others"
    page::to "Add an online chart" "" "" [list page::go "Add online"]
    page::to Favorites "The charts in the row at the top" "" {page::go Shown}
    kept::Row
}

# The work on new charts, also of a set that is not on the list yet
proc charts::Work {} {
    set p [::lookout::library progress]
    if {[dict get $p state] ni {reading working}} {
        set p [noaa::Progress]
        if {[dict get $p state] ne "working"} return
        page::bar [dict get $p done] [dict get $p total] [dict get $p text]
        page::buttons [list [list Stop [dict get $p stop]]]
        return
    }
    page::bar [dict get $p done] [dict get $p total] "Getting ready: [Fit [file tail [dict get $p path]]], [ready::Far $p]"
    page::buttons {{Stop ready::stop}}
}

proc charts::Find {path} {
    foreach s [::lookout::library list] { if {[dict get $s path] eq $path} { return $s } }
}
# The core names a set after the office that made it, so two can have one name.
# Then the name of the file comes too, and for the same file in two folders the
# last part of the folder that is not the same.
proc charts::Name {path} {
    set s [Find $path]
    if {$s eq ""} { return Charts }
    if {[dict get $s noaa]} { return NOAA }
    set name [dict get $s name]
    set others {}
    foreach x [::lookout::library list] {
        if {[dict get $x name] eq $name && [dict get $x path] ne $path} { lappend others [dict get $x path] }
    }
    set short [Fit $name]
    if {$others eq ""} { return $short }
    set tail [file tail $path]
    if {$tail ne $name} { append short ", [Fit $tail]" }
    set at [file dirname $path]
    set others [lmap o $others { if {[file tail $o] ne $tail} continue; file dirname $o }]
    if {$others eq ""} { return $short }
    while {[file dirname $at] ne $at && [file tail $at] in [lmap o $others { file tail $o }]} {
        set at [file dirname $at]
        set others [lmap o $others { file dirname $o }]
    }
    return "$short, in [expr {[file tail $at] eq "" ? $at : [Fit [file tail $at]]}]"
}
# A long word has dots in the middle. A line would break inside of it, such as
# in the ending of a file, because it has no space.
proc charts::Fit {text} {
    join [lmap word [split $text " "] {
        expr {[string length $word] > 24 ? "[string range $word 0 12]…[string range $word end-9 end]" : $word}
    }] " "
}

# The line below the name of a set. One that is off is still on this device, and what is
# wrong with it stays in the line.
proc charts::Says {s} {
    set about [About $s]
    if {[dict get $s on] || ![dict get $s read]} { return $about }
    set n [expr {[dict get $s charts] ? [dict get $s charts] : [dict get $s pictures]}]
    set wrong [string first ". " $about]
    return "Off. [Count $n [expr {[dict get $s charts] ? "chart" : "picture"}]] [expr {$n == 1 ? "is" : "are"}] on this device[expr {$wrong < 0 ? "" : [string range $about $wrong end]}]"
}
# "42 charts, 96 MB", and what is wrong with it. With EDITIONS 0 the page says the new and
# the withdrawn ones by itself.
proc charts::About {s {editions 1}} {
    dict with s {}
    if {!$read} { return "Looking at the files…" }
    set out {}
    if {$charts || !$pictures} { lappend out [Count $charts chart] }
    if {$pictures} { lappend out [Count $pictures picture] }
    if {$size} { lappend out [Size $size] }
    set out [join $out ", "]
    if {$unprepared} { append out ". [Count $unprepared file] not ready" }
    if {$outdated} { append out ". [Count $outdated chart] may be missing a danger" }
    if {[set n [llength [Incomplete $s]]]} { append out ". [Lacks $n]" }
    if {$refused} { append out ". [Damaged $refused]" }
    if {[set n [dict size [chart::BadOf $s]]]} { append out ". [Count $n chart] [expr {$n == 1 ? "is" : "are"}] not on the chart" }
    if {[set n [dict getdef $s unknown 0]]} { append out ". [Unknown $n]" }
    if {$noaa && $editions} {
        lassign [noaa::Old] new gone
        if {$new} { append out ". NOAA has [Count $new {new edition}]" }
        if {$gone} { append out ". NOAA has withdrawn [Count $gone chart]" }
    }
    return $out
}
# A chart that the check of its file refused is not on the screen, and a person
# must not believe that it is. NOAA takes a withdrawn chart from its list, so
# that one is not among these.
proc charts::Damaged {n} { expr {$n == 1 ? "1 chart is damaged and was left out" : "$n charts are damaged and were left out"} }
# A chart that a person bought is often encrypted, and to get it again changes nothing.
proc charts::Unknown {n} { return "Lookout cannot read [Count $n chart], and [expr {$n == 1 ? "it" : "they"}] can be encrypted" }
# The charts of all sets that were left out: the damaged ones and the unknown ones
proc charts::Bad {} {
    lmap key {refused unknown} { tcl::mathop::+ {*}[lmap s [::lookout::library list] { dict getdef $s $key 0 }] }
}
# A chart without one of its updates draws as a complete one does
proc charts::Lacks {n} { expr {$n == 1 ? "1 chart is missing an update" : "$n charts are missing an update"} }
# Their names: the prepared ones, and those that draw from their own file
proc charts::Incomplete {s} { list {*}[dict getdef $s incomplete ""] {*}[chart::LackingOf $s] }
# The charts of a set that lack an update, each by its name, and what to do
proc charts::Lacking {s way} {
    set names [Incomplete $s]
    if {$names eq ""} return
    # A person must know which files to get, but a list of hundreds is no help.
    set named [join [lrange $names 0 9] ", "][expr {[llength $names] > 10 ? ", and [expr {[llength $names] - 10}] more" : ""}]
    if {[llength $names] == 1} {
        page::say "$named lacks an update. Its file is damaged or missing, so a new danger may not be on the chart. $way."
    } else {
        page::say "[Lacks [llength $names]]: $named. Their files are damaged or missing, so new dangers may not be on the charts. $way."
    }
}
proc charts::Count {n what} { expr {$n == 1 ? "1 $what" : "$n ${what}s"} }
proc charts::Size {bytes} {
    if {$bytes >= 1000000000} { return "[format %.1f [expr {$bytes / 1e9}]] GB" }
    if {$bytes >= 1000000} { return "[expr {round($bytes / 1e6)}] MB" }
    return "[expr {max(1, round($bytes / 1e3))}] kB"
}

# One set
proc charts::One {path} {
    set s [Find $path]
    if {$s eq ""} { page::say "This is not on the list any more."; return }
    page::on "Show on the chart" "" [dict get $s on] [list charts::Switch $path]
    page::state "Contents" [About $s] "" [expr {[dict get $s refused] || [dict getdef $s unknown 0] || [Incomplete $s] ne "" || [dict get $s outdated] || [chart::BadOf $s] ne "" ? "bad" : "good"}]
    dict for {f why} [chart::BadOf $s] { page::state [file tail $f] "[string toupper $why 0 0]" "Not on the chart" bad }
    if {[dict get $s refused]} { page::say "Get the damaged file again and add it. The other charts are fine." }
    set scales [lmap {name n} [dict get $s bands] { if {!$n} continue; set _ "$name $n" }]
    if {$scales ne ""} {
        page::state "Scales" [join $scales ", "] "" good
        page::parts [dict get $s bands]
    }
    page::state "Location" $path "" off
    if {[dict get $s unprepared] && [dict get [::lookout::library progress] state] ni {reading working}} {
        page::buttons [list [list "Get [charts::Count [dict get $s unprepared] file] ready" [list ready::prepare $path] main]]
    }
    if {[dict get $s outdated]} {
        if {[dict get $s unprepared]} {
            page::say "Newer files or a newer Lookout came after [charts::Count [dict get $s outdated] chart]. Get the files ready to see what is new."
        } else {
            page::say "An older Lookout made [charts::Count [dict get $s outdated] chart] of these. Some dangers may be missing. Get these charts again."
        }
    }
    Lacking $s "Get the files again and add them"
    Work
    page::buttons [list [list "Remove" [list charts::Remove $path]]]
    page::say "Your own files stay."
}

proc charts::Switch {path on} {
    set ::ready::turned 1
    ::lookout::library switch $path $on
    # A person who turns charts on wants to see them, and another chart would hide them.
    set s [Find $path]
    if {$on && $s ne "" && [dict get $s charts] && [dict get [choose::Now] group] ne "own"} { choose::Own; choose::Again }
}

proc charts::Remove {path} {
    set answer [tk_messageBox -type okcancel -default cancel -icon question -title "Remove" \
        -message "Remove \"[Name $path]\" from the list?" -detail "Lookout deletes its copies. Your own files stay."]
    if {$answer ne "ok"} return
    set ::ready::turned 1
    ready::forget $path
    ::lookout::library remove $path
    page::back
}

# The sets with pictures and no charts
proc charts::WithPictures {} {
    lmap s [::lookout::library list] {
        if {![dict get $s read] || ![dict get $s pictures] || [dict get $s charts]} continue
        dict get $s path
    }
}

# A set that also has charts stays, as the core removes only a whole one.
proc charts::ForgetPictures {} {
    set paths [WithPictures]
    set n [tcl::mathop::+ {*}[lmap path $paths { dict get [Find $path] pictures }]]
    set answer [tk_messageBox -type okcancel -default cancel -icon question -title "Forget" \
        -message "Forget [expr {$n == 1 ? "the picture" : "all $n pictures"}]?" -detail "Your own files stay where they are."]
    if {$answer ne "ok"} return
    set ::ready::turned 1
    foreach path $paths { ready::forget $path; ::lookout::library remove $path }
}

proc charts::Again {path} { Forget $path; ready::add $path }
proc charts::Forget {path} { variable failed; dict unset failed $path; page::refresh }
proc charts::Failed {path reason} { variable failed; dict set failed $path $reason }

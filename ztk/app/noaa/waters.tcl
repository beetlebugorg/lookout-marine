# The page "Charts from NOAA": a person chooses the waters, and the app gets the
# charts and makes them ready. The core has the service (`lookout::noaa`).
#
#   noaa::open        the page
#   noaa::start       gives the core the network, one time at the start
#   noaa::here        1 when charts from NOAA are on this device
#   noaa::Progress    the work, for the line at the top

namespace eval noaa {
    # The waters that a person chose on the page, and 1 when they did
    variable picked {}
    variable touched 0
    # The waters of the last order
    variable ordered {}
    # What `picked` costs: {FOR DICT}, and the choice that the core counts now
    variable cost {}
    variable asked {}
    # 1 when the charts changed after the count, and 1 when a count takes long
    variable stale 0
    variable slow 0
    variable agreed 0
    # What a person wanted to do, before the three rules
    variable agrees noaa::Get
    # The counts of new editions and withdrawn charts that a person has seen on the page
    variable seen {0 0}
    # The water that a person ordered last, to look at when its charts are here
    variable aim ""
    # The water of the place that the chart shows when the page opens
    variable near ""
    variable about {
        d1 "Maine to New Jersey" d5 "New Jersey to North Carolina" d7 "South Carolina to Florida, Puerto Rico"
        d8 "Florida to Texas, and the rivers" d9 "All five, and the St Lawrence" d11 "The whole coast"
        d13 "Oregon and Washington" d14 "Hawaii, Guam, American Samoa" d17 "All of Alaska"
    }
    variable agreement https://www.charts.noaa.gov/ENCs/ENC_Agreement.shtml
}

page::define Waters noaa::Page noaa::Title
page::define Terms noaa::Terms noaa::Title
page::define Names noaa::ShowNames noaa::NamesTitle
lappend ::page::parts Waters

proc noaa::Title {} { return "Charts from NOAA" }

proc noaa::start {} {
    # Before the loader, which looks for new editions at once
    looks::Save
    ::lookout::noaa loader noaa::Load
    app::on . <<LookoutNoaa>> noaa::Changed
    app::on . <<LookoutLibrary>> noaa::Changed
}

# The core asks for a file, or needs it no more.
proc noaa::Load {ok words} {
    if {$ok ne "ok"} return
    lassign $words what id url
    if {$what eq "cancel"} { net::cancel $id } else { net::get $id $url [list ::lookout::noaa give $id] }
}

proc noaa::open {} {
    Look
    if {[page::at] eq ""} { page::open Charts }
    page::go Waters
}
# The page begins with the waters that this device has.
proc noaa::Look {} {
    variable picked
    variable touched
    variable near [Near]
    set s [::lookout::noaa state]
    # The core calls a water chosen when all of its charts are here or on their way.
    # A choice of this person stays while the app works on it.
    if {!$touched || ![Busy $s]} { set touched 0; set picked [Chosen $s] }
    # When some charts of a water did not come, it is not whole, and so not chosen.
    # It stays on, so that `Download` gets the rest.
    variable ordered
    if {$s ne "" && ![Busy $s] && ![dict get $s own] && [dict get $s failed]} {
        foreach id $ordered { if {$id ni $picked} { lappend picked $id; set touched 1 } }
        set picked [InOrder $picked]
    }
    if {$s ne "" && ![dict get $s catalog] && ![looks::Costly]} { ::lookout::noaa refresh }
}

proc noaa::Chosen {s} {
    if {$s eq ""} return
    # A water that lacks a chart stays chosen, so the rest can come.
    lmap {id w} [dict get $s waters] { if {![dict get $w chosen] && !([Copies] && [dict get $w ordered])} continue; set id }
}
proc noaa::here {} {
    foreach s [::lookout::library list] { if {[dict get $s noaa]} { return 1 } }
    return 0
}
# Charts that load by themselves give way to what a person orders.
proc noaa::Busy {s} { expr {$s ne "" && [dict get $s work] eq "running" && ![dict get $s own]} }

# 1 when there is nothing to order: the work has begun, or all is here.
proc noaa::Ready {} {
    variable picked
    variable cost
    if {[Busy [::lookout::noaa state]]} { return 1 }
    expr {$picked ne "" && [lindex $cost 0] eq $picked && ![dict get [lindex $cost 1] charts] && [dict get [lindex $cost 1] gone] eq ""}
}

proc noaa::Changed {} {
    variable picked
    variable touched
    # The work on other charts tells this many times. So the page has the old
    # count until the new one is here, and nothing on it jumps.
    variable stale 1
    if {!$touched} { set picked [Chosen [::lookout::noaa state]] }
    page::refresh Waters
    page::refresh Charts
    Tell
}

# The charts here that NOAA has in a new edition, and those that it withdrew
proc noaa::Old {} {
    set s [::lookout::noaa state]
    if {$s eq "" || [Busy $s]} { return {0 0} }
    list [expr {[looks::Comes $s] ? 0 : [dict get $s outdated]}] [dict get $s withdrawn]
}

# The line at the top says it until a person has seen it on the page.
proc noaa::Tell {} {
    variable seen
    lassign [Old] new gone
    lassign $seen new_seen gone_seen
    # While work runs, the counts are not known.
    if {![Busy [::lookout::noaa state]]} {
        set all [expr {[page::at] eq "Waters"}]
        if {$all || $new < $new_seen} { set new_seen $new }
        if {$all || $gone < $gone_seen} { set gone_seen $gone }
        set seen [list $new_seen $gone_seen]
    }
    hud::status editions [expr {$gone > $gone_seen ? "NOAA has withdrawn charts" : $new > $new_seen ? "NOAA has new editions" : ""}] noaa::open
}

# ---- The page

proc noaa::Page {} {
    variable picked
    variable about
    set s [::lookout::noaa state]
    if {$s eq ""} { page::say "Lookout has no folder for charts on this device."; return }
    set old [lindex [Old] 0]
    after idle noaa::Tell
    if {$old && ![Busy $s]} {
        if {[Copies]} { Newer $s } else {
            page::state "NOAA has new editions" "Of [charts::Count $old chart] on this device" "" none
            page::buttons [list [list "Get [charts::Count $old {new edition}]" noaa::Update main]]
        }
    }
    if {![Busy $s]} { Gone $s }
    foreach set [::lookout::library list] {
        if {[dict get $set noaa] && ![Busy $s]} { charts::Lacking $set {Press "Download all again" at the end of the page} }
    }
    set split [page::Split]
    if {!$split} { looks::Switch $s }
    page::head "Download an area"
    lassign [expr {$split ? [page::beside map] : [page::own map]}] w new
    if {$new} { Map $w }
    Marks $w
    foreach r [Nearest] {
        set id [dict get $r id]
        set n [expr {[dict exists $s waters $id] ? [dict get $s waters $id here] : 0}]
        set sub [expr {[dict exists $about $id] ? [dict get $about $id] : ""}]
        # What is here takes the place of the words: a row keeps its height.
        if {$n} { set sub "[charts::Count $n chart] here" }
        page::on [dict get $r name] $sub [expr {$id in $picked}] [list noaa::Pick $id]
    }
    if {$split} { looks::Switch $s }
    if {[here]} {
        page::head "Check for updates"
        page::pick "" "" {never Never start "Each start" daily "Each day"} [dict get $s check] {::lookout::noaa check}
        page::say "[Looked $s][expr {[dict get $s check] ne "never" && [looks::Costly] ? " Paused: this network may cost money." : ""}]"
        if {![Busy $s] && [dict get $s catalog]} { page::buttons [list [list "Check now[Large]" {::lookout::noaa refresh}] {"Download all again" noaa::Again}] }
    }
    page::foot
    Foot $s
}

# The water at the place of the chart is the first one, and the others keep their order:
# a person mostly wants the charts of where the boat is.
proc noaa::Nearest {} {
    variable near
    set all [::lookout::noaa regions]
    if {$near eq ""} { return $all }
    set first [lsearch -all -inline -index [lsearch [lindex $all 0] id]+1 -exact $all $near]
    list {*}$first {*}[lmap r $all { if {[dict get $r id] eq $near} continue; set r }]
}
# The water with the middle of the chart in its box
proc noaa::Near {} {
    lassign [::lookout::chart view] lon lat
    if {![string is double -strict $lon] || ![string is double -strict $lat]} { return "" }
    foreach r [::lookout::noaa regions] {
        lassign [dict get $r box] west south east north
        if {$lon >= $west && $lon <= $east && $lat >= $south && $lat <= $north} { return [dict get $r id] }
    }
}

# How fresh the copies of the store are: {STATE NAME SUB}. The day is the one when the store
# looked at NOAA, and never the one when this device asked the store.
proc noaa::Fresh {s} {
    if {![dict get $s catalog]} {
        if {[dict get $s reading] || [dict get $s problem] eq ""} { return {ok "Getting the list of charts…" ""} }
        return [list old "Can't get the list of charts" "Connect to the internet to check."]
    }
    set days [Days [dict get $s seen]]
    set checked [expr {$days < 1 ? "Checked today" : $days == 1 ? "Checked yesterday" : "Checked $days days ago"}]
    if {[set n [dict get $s outdated]]} { return [list new "[charts::Count $n update] from NOAA" $checked] }
    if {$days > 7} {
        return [list old "Last checked $days days ago" "NOAA may have newer charts.[expr {[Offline] ? " Connect to the internet to check." : ""}]"]
    }
    list ok "Up to date" $checked
}
# The four ways in which a chart is not as NOAA has it: {NAMES TITLE SUB}. KIND is
# `behind`, `absent`, `unloaded`, or `cancelled`.
proc noaa::Lacks {s kind} {
    variable picked
    if {$kind eq "absent"} {
        # Also in a water that is off now, as long as its charts are here
        set names [lsort -unique [concat {*}[lmap {id w} [dict get $s waters] { if {$id ni $picked && ![dict get $w ordered]} continue; dict get $w absent }]]]
    } else { set names [dict get $s $kind] }
    set one [expr {[llength $names] == 1}]
    set charts [charts::Count [llength $names] chart]
    list $names {*}[switch $kind {
        behind { list "[llength $names] of your charts [expr {$one ? "is" : "are"}] out of date" \
            [expr {$one ? "NOAA has a newer one. Our server doesn't have it yet." : "NOAA has newer ones. Our server doesn't have them yet."}] }
        absent { list "$charts [expr {$one ? "is" : "are"}] missing here" \
            "Our server doesn't have [expr {$one ? "it" : "them"}] yet. The map may show less detail there, and fewer dangers." }
        cancelled { list "NOAA has withdrawn $charts" "Lookout does not draw [expr {$one ? "it" : "them"}] any more. The map may show less detail there." }
        unloaded { list "$charts did not load" "The map may show less detail there, and fewer dangers." }
    }]
}
# The row of such charts, and a press on it names them. 1 when there are any.
proc noaa::Lack {s kind} {
    lassign [Lacks $s $kind] names title sub
    if {$names eq ""} { return 0 }
    page::to $title $sub "" [list page::go Names $kind] early
    return 1
}
# The charts that NOAA took back. A store names them, and they draw no more.
proc noaa::Gone {s} {
    if {[Lack $s cancelled] || ![set n [dict get $s withdrawn]]} return
    page::state "NOAA has withdrawn [charts::Count $n chart]" "New charts of the same water can have other names." "" bad
}
proc noaa::NamesTitle {kind} { dict get {behind "Out of date" absent "Missing charts" unloaded "Did not load" cancelled "Withdrawn"} $kind }
proc noaa::ShowNames {kind} {
    lassign [Lacks [::lookout::noaa state] $kind] names title sub
    if {$names eq ""} { page::say "All of these charts are here now."; return }
    page::say "$title. $sub"
    page::say [join $names ", "]
}

# The days of the calendar since then. A clock that is slow says 0.
proc noaa::Days {at} {
    set day {{t} { clock scan [clock format $t -format %Y-%m-%d] -format %Y-%m-%d }}
    expr {max(0, round(([apply $day [clock seconds]] - [apply $day $at]) / 86400.0))}
}
# A device that cannot say it has a network
proc noaa::Offline {} { expr {![catch { ::ztcl::device network } n] && [string is dict $n] && ![dict getdef $n connected 1]} }

# How fresh the copies are, and the button for the updates
proc noaa::Newer {s} {
    lassign [Fresh $s] state name sub
    page::state $name $sub "" [expr {$state eq "old" ? "early" : "none"}]
    if {$state eq "new"} { page::buttons [list [list "Download [charts::Count [dict get $s outdated] update], [charts::Size [dict get $s updatesize]]" noaa::Update main]] }
}
# The part "Charts from NOAA" of the page "Charts"
proc noaa::Section {} {
    set s [::lookout::noaa state]
    page::head "Charts from NOAA"
    if {[dict get $s from] eq "tests"} { page::state "Test charts" "This is a test build. Do not use its charts." "" bad }
    if {[dict get [::lookout::library progress] state] ni {reading working}} { charts::Work }
    if {[here] && ![Busy $s]} {
        Newer $s
        Lack $s behind
        if {[Lack $s unloaded]} { page::buttons {{"Try again" noaa::Rest}} }
        Gone $s
    }
    foreach set [::lookout::library list] {
        if {![dict get $set noaa]} continue
        set path [dict get $set path]
        page::on "On this device" [charts::About $set 0] [dict get $set on] [list charts::Switch $path] noaa::open
        page::parts [dict get $set bands]
    }
    page::to [expr {[here] ? "Get more charts" : "Get charts"}] "Free, U.S. waters only" "" noaa::open
}

proc noaa::Looked {s} {
    if {[dict get $s checking]} { return "Looking now…" }
    set at [dict get $s checked]
    if {!$at} { return "Not checked yet." }
    set day [clock format $at -format %Y-%m-%d]
    return "The app looked [expr {$day eq [clock format [clock seconds] -format %Y-%m-%d] ? "today at" : "on $day at"}] [clock format $at -format %H:%M]."
}

# What the choice costs, or how far the work is, and the button for it
proc noaa::Foot {s} {
    variable picked
    variable cost
    if {[Busy $s]} {
        # The count from before the work is wrong after it.
        set cost {}
        lassign [Far $s] done total text
        page::bar $done $total $text
        page::buttons {{Stop looks::Stop}}
        return
    }
    if {![dict get $s catalog]} {
        if {![dict get $s reading] && [dict get $s problem] eq "" && [looks::Costly]} {
            page::say "This network may cost money, so Lookout has not asked [Source] for the list."
            page::buttons [list [list "Get the list[Large]" {::lookout::noaa refresh} main]]
            return
        }
        if {[dict get $s reading] || [dict get $s problem] eq ""} { page::say "Asking [Source] for the list of charts…"; return }
        page::state "Can't get the list of charts" "[Sentence [dict get $s problem]] Check your internet connection." "" bad
        page::buttons [list [list "Try again[Large]" {::lookout::noaa refresh} main]]
        return
    }
    if {[dict get $s own]} {} elseif {[dict get $s work] in {failed refused}} { page::state "Download failed" [Sentence [dict get $s reason]] "" bad } \
    elseif {[dict get $s failed]} { page::state "[charts::Count [dict get $s failed] chart] did not come" "Press Download for the rest." "" bad }
    if {[Copies]} { Lack $s absent }
    Count
    # The count of the choice before stays for a moment. Most counts are done then,
    # and the page does not jump at each press. `Get` waits for the right count.
    variable slow
    if {$cost eq "" || ([lindex $cost 0] ne $picked && $slow)} { page::say "Counting the charts…"; return }
    set c [lindex $cost 1]
    set gone [dict get $c gone]
    if {[dict get $c charts]} {
        set text "[charts::Count [dict get $c charts] chart], [charts::Size [dict get $c size]]"
        if {[dict get $c here]} { append text ". [dict get $c here] more [expr {[dict get $c here] == 1 ? "is" : "are"}] here already" }
        page::say $text
        page::buttons {{"Download" noaa::Get main}}
    } elseif {$gone ne ""} {
        page::say "[Names $gone] will be removed"
        page::buttons {{"Remove" noaa::Get main}}
    } elseif {$picked eq ""} {
        page::say "Choose an area. The charts are free."
        page::buttons {{"Download" "" main}}
    } elseif {![Copies] || [lindex [Lacks $s absent] 0] eq ""} {
        # With a chart missing, the row above has it, and each water its count.
        page::say "[charts::Count [dict get $c here] chart], all here"
    }
}
# How much the list of NOAA is, where that can cost money
proc noaa::Large {} { expr {[looks::Costly] ? [Copies] ? ", 1 MB" : ", 10 MB" : ""} }
proc noaa::Sentence {text} {
    if {$text eq ""} { return "" }
    string cat [string toupper $text 0 0] [expr {[string index $text end] in {. !} ? "" : "."}]
}
proc noaa::Names {ids} {
    set names [lmap r [::lookout::noaa regions] { if {[dict get $r id] ni $ids} continue; dict get $r name }]
    if {[llength $names] < 2} { return [lindex $names 0] }
    return "[join [lrange $names 0 end-1] {, }] and [lindex $names end]"
}

proc noaa::Pick {id on} {
    variable picked
    variable touched 1
    set picked [InOrder [expr {$on ? [list {*}$picked $id] : [lsearch -all -inline -not -exact $picked $id]}]]
    page::refresh Waters
}
# The waters in the order of the list, so one choice has one text
proc noaa::InOrder {ids} {
    lmap r [::lookout::noaa regions] { if {[dict get $r id] ni $ids} continue; dict get $r id }
}

proc noaa::Count {} {
    variable picked
    variable cost
    variable asked
    variable stale
    if {(!$stale && $cost ne "" && [lindex $cost 0] eq $picked) || $asked eq [list $picked]} return
    set asked [list $picked]
    set stale 0
    variable slow 0
    after cancel noaa::Slow
    after 500 noaa::Slow
    ::lookout::noaa cost $picked -command [list noaa::Counted $picked]
}
proc noaa::Slow {} { variable slow 1; page::refresh Waters }
proc noaa::Counted {ids ok answer} {
    after cancel noaa::Slow
    variable cost
    variable asked {}
    # With an error the next change asks again.
    if {$ok ne "ok"} return
    set cost [list $ids $answer]
    after idle {page::refresh Waters}
}

# ---- What the buttons do

proc noaa::Get {} {
    variable picked
    variable cost
    variable agreed
    if {[lindex $cost 0] ne $picked} return
    if {[dict get [lindex $cost 1] charts] && !$agreed && ![here]} { agree noaa::Get; return }
    set gone [dict get [lindex $cost 1] gone]
    if {$gone ne ""} {
        set answer [tk_messageBox -type okcancel -default cancel -icon question -title "Remove" -message "Remove [Names $gone]?" \
            -detail "The charts that only [expr {[llength $gone] == 1 ? "this area needs" : "these areas need"}] are deleted from this device. You can download them again."]
        if {$answer ne "ok"} return
        set ::ready::turned 1
    }
    Apply
}
proc noaa::Apply {args} {
    variable picked
    variable touched 1
    variable aim
    set here [Chosen [::lookout::noaa state]]
    set aim [lindex [lmap id $picked { if {$id in $here} continue; set id }] 0]
    ready::order
    variable ordered $picked
    ::lookout::noaa apply $picked {*}$args
    if {[page::at] eq "Waters"} setup::next
}
# Loads what did not come of the waters that a person ordered.
proc noaa::Rest {} {
    variable picked
    set picked [Chosen [::lookout::noaa state]]
    Apply
}
proc noaa::Update {} { variable aim ""; ready::order; ::lookout::noaa update }

# {LON LAT ZOOM ROTATION} that shows all of the water that a person ordered, or nothing
proc noaa::Whole {} {
    variable aim
    foreach r [::lookout::noaa regions] {
        if {[dict get $r id] ne $aim} continue
        lassign [dict get $r box] west south east north
        set wide [expr {($east - $west) / 360.0}]
        set high [expr {[Up $south] - [Up $north]}]
        # The world is 256 points wide at zoom 0.
        set zoom [expr {log(min([winfo width .] / $wide, [winfo height .] / $high) / 256) / log(2) - .2}]
        return [list [expr {($west + $east) / 2.0}] [expr {($south + $north) / 2.0}] $zoom 0]
    }
}
proc noaa::Again {} {
    variable picked
    set picked [Chosen [::lookout::noaa state]]
    ::lookout::noaa cost $picked -command noaa::AgainFor
}
proc noaa::AgainFor {ok answer} {
    if {$ok ne "ok"} return
    set n [expr {[dict get $answer charts] + [dict get $answer here]}]
    set size [charts::Size [expr {[dict get $answer size] + [dict get $answer again]}]]
    if {[tk_messageBox -type okcancel -default cancel -icon question -title "Get again" -message "Get [charts::Count $n chart] again, $size?" -detail "This helps when a chart is damaged."] eq "ok"} { Apply -again 1 }
}

# ---- The three rules, before the first download

# 1 when this build has a store of its own with copies of NOAA's charts
proc noaa::Copies {} {
    set s [::lookout::noaa state]
    expr {$s ne "" && [dict get $s from] ne "noaa"}
}
# Who gives the list and the charts
proc noaa::Source {} { expr {[Copies] ? "our server" : "NOAA"} }

# The agreement in the words of NOAA, as its ZIPs have it: {HEAD|LINE TEXT} for each line.
proc noaa::Agreement {} {
    variable terms
    set out {}
    foreach line [split $terms \n] {
        if {$line eq ""} continue
        lappend out [expr {[regexp {^\d\. } $line] && [string length $line] < 80 ? "head" : "line"}] $line
    }
    return $out
}
# NOAA asks of everybody who gives its charts on: this text is shown and accepted, and says
# where the charts are from.
proc noaa::CopyTerms {} {
    page::say "Lookout loads free copies of NOAA's charts from our own server."
    page::to "The originals at NOAA" "charts.noaa.gov" "" noaa::Read
    page::head "NOAA's agreement"
    foreach {kind line} [Agreement] { if {$kind eq "head"} { page::state $line "" "" none } else { page::say $line } }
    page::foot
    page::state "These copies are not official NOAA charts" "" "" none
    page::buttons {{"No, go back" page::back} {"I agree" noaa::Agree main}}
}

proc noaa::Terms {} {
    if {[Copies]} { CopyTerms; return }
    page::say "The charts are free, and they come with three rules."
    page::state "Keep them new" "NOAA has new editions each week. You are the one who must have the newest." "" none
    page::state "Many depths are old" "Much of the depth information comes from surveys made before 1940." "" none
    page::state "The full text counts" "This page is only a summary." "" none
    page::buttons {{"Read the full agreement" noaa::Read}}
    page::foot
    page::buttons {{"No, go back" page::back} {"I agree" noaa::Agree main}}
}
# STEP is page::open when the agreement is the first page.
proc noaa::agree {next {step page::go}} { variable agrees $next; $step Terms }
proc noaa::Agree {} {
    variable agreed 1
    variable agrees
    if {[llength $::page::trail] > 1} page::back
    $agrees
}
proc noaa::Read {} {
    variable agreement
    if {[catch { ztcl::open $agreement }]} { screen::note "This device opened no browser. The agreement is at $agreement" 1 }
}

# ---- How far the work is

# DONE TOTAL TEXT
proc noaa::Far {s} {
    dict with s {}
    if {$loading || !$preparing} {
        if {!$size} { return [list 0 1 "Asking [Source] for the charts…"] }
        return [list $bytes $size "Download: $done of $total, [charts::Size $bytes] of [charts::Size $size][expr {$waits ? ", waiting for the network" : [Left $left]}]"]
    }
    list $prepared $toprepare "Getting ready: $prepared of $toprepare[Left $left]. The wide charts come first."
}

# The core knows it after a few seconds.
proc noaa::Left {seconds} { expr {$seconds < 0 ? "" : ", [ready::Left $seconds]"} }

proc noaa::Progress {} {
    set s [::lookout::noaa state]
    if {$s eq ""} { return {state idle} }
    set p [dict create state [dict get {none idle running working done done empty done stopped stopped failed failed refused failed} [dict get $s work]] \
        path "Charts from NOAA" reason [dict get $s reason] stop looks::Stop]
    # Charts that an earlier start left, or that a new version makes again, belong to no download.
    if {[dict get $s preparing] && [dict get $s work] in {none empty done}} { dict set p state working }
    lassign [Far $s] done total text
    dict set p loads [string match Download* $text]
    if {[dict get $s own]} {
        # Nobody ordered it, so an end without charts is no news. The page says it.
        if {[dict get $p state] eq "failed"} { dict set p state stopped }
        if {[dict get $s lacks]} { set text "Getting [charts::Count [dict get $s lacks] chart] for this place" }
    }
    dict set p done $done
    dict set p total $total
    dict set p text $text
    dict set p waits [dict get $s waits]
    if {[dict get $s left] >= 0} { dict set p left [dict get $s left] }
    return $p
}

# ---- The map: the coast in the colors of the chart, and a box for each water

proc noaa::Map {w} {
    # A map beside the rows has the same path each time.
    variable laid
    unset -nocomplain laid($w)
    foreach part {states alaska hawaii} {
        canvas $w.$part -width 10 -height 10 -highlightthickness 0 -borderwidth 0
        dict with ::noaa::coast $part {}
        foreach {kind list} [list land $land lake $lake] {
            foreach points $list { $w.$part create polygon $points -outline {} -tags $kind }
        }
        $w.$part configure -scrollregion {}
    }
    foreach r [::lookout::noaa regions] {
        dict with r {}
        set b $w.$panel.$id
        frame $b
        ztk::class $b add water
        label $b.mark -image icon-check
        ztk::class $b.mark add watermark
        foreach x [list $b $b.mark] { bind $x <ButtonRelease-1> [list noaa::Touch $id %W %x %y]; $x configure -cursor hand2 }
    }
    place $w.states -x $::screen::inside -y 6
    # These are never shown. They tell `Lay` how high the foot is with its button.
    label $w.line -text "1 chart"
    ztk::class $w.line add sub
    button $w.get -text "Download" -takefocus 0
    ztk::class $w.get add main
    grid columnconfigure $w 0 -weight 1
    bind $w <Configure> { noaa::Lay %W }
}

# Each part has the size that the page leaves for the map.
proc noaa::Lay {w} {
    variable coast
    variable laid
    # Beside the rows it has half of the page, and as much as its height allows.
    set beside [expr {$w eq ".page.beside"}]
    # The page can be on its way: the map has the size of the end from the first picture on.
    set at [expr {$beside ? [motion::at .page] : ""}]
    if {$beside && ($at eq "" || [dict get $at -height] eq "")} return
    # The foot has a button or none, as a person chooses. The map keeps the room of one.
    # The line and the button have 16 points around them each.
    set foot [expr {max([winfo reqheight .page.foot], [winfo reqheight $w.line] + [winfo reqheight $w.get] + 32)}]
    set wide [expr {$beside ? min([dict get $at -width] * 49 / 100, ([dict get $at -height] - [winfo reqheight .page.top] - $foot - 40) * 1000 / [dict get $coast states high]) : [winfo width .page.view] - 40}]
    if {$wide < 100 || ([info exists laid($w)] && $laid($w) == $wide)} return
    set laid($w) $wide
    set high [expr {round([dict get $coast states high] * $wide / 1000.0)}]
    $w configure -height [expr {$high + 14}]
    if {$beside} { $w configure -width [expr {$wide + 20}] }
    # Alaska and Hawaii stand where the map has Mexico and the sea, below California and
    # left of the Gulf, so they cover no water.
    set small [expr {round($high * .28)}]
    set boxes [Apart [::lookout::noaa regions]]
    set x 0
    foreach part {states alaska hawaii} {
        set size [expr {$part eq "states" ? $wide : round($small * 1000 / [dict get $coast $part high])}]
        set h [expr {$part eq "states" ? $high : $small}]
        set c $w.$part
        $c configure -width $size -height $h
        set n 0
        foreach points [list {*}[dict get $coast $part land] {*}[dict get $coast $part lake]] { $c coords [incr n] [lmap v $points { expr {$v * $size / 1000.0} }] }
        if {$part ne "states"} { place $c -x [expr {$::screen::inside + $x}] -y [expr {6 + $high - $small}]; raise $c; incr x [expr {$size + 3}] }
        foreach r [::lookout::noaa regions] {
            if {[dict get $r panel] ne $part} continue
            lassign [dict get $boxes [dict get $r id]] west south east north
            lassign [Point $part $west $north $size] x0 y0
            lassign [Point $part $east $south $size] x1 y1
            place $c.[dict get $r id] -x [expr {round($x0)}] -y [expr {round($y0)}] -width [expr {round($x1) - round($x0)}] -height [expr {round($y1) - round($y0)}]
        }
    }
}
# The box of each region as the map draws it. Two that lie over each other a little share
# one edge, in the middle of what they share. The charts of a region come from the
# catalog and not from its box, so none is lost.
proc noaa::Apart {regions} {
    set boxes {}
    foreach r $regions {
        set id [dict get $r id]
        dict set boxes $id [dict get $r box]
        foreach other $regions {
            set o [dict get $other id]
            if {$o eq $id} break
            if {[dict get $other panel] ne [dict get $r panel]} continue
            set a [dict get $boxes $id]
            set b [dict get $boxes $o]
            set shared [lmap low {0 1} high {2 3} { expr {min([lindex $a $high], [lindex $b $high]) - max([lindex $a $low], [lindex $b $low])} }]
            if {min([lindex $shared 0], [lindex $shared 1]) <= 0} continue
            # Along the side where they share less
            set low [expr {[lindex $shared 0] > [lindex $shared 1]}]
            set edge [expr {(max([lindex $a $low], [lindex $b $low]) + min([lindex $a $low+2], [lindex $b $low+2])) / 2.0}]
            foreach {name box} [list $id $a $o $b] {
                lset box [expr {[lindex $box $low] < [lindex [expr {$name eq $id ? $b : $a}] $low] ? $low + 2 : $low}] $edge
                dict set boxes $name $box
            }
        }
    }
    return $boxes
}
proc noaa::Up {lat} { expr {(1 - asinh(tan($lat * acos(-1) / 180)) / acos(-1)) / 2} }
proc noaa::Point {part lon lat size} {
    lassign [dict get $::noaa::coast $part box] west south east north
    list [expr {($lon - $west) / ($east - $west) * $size}] [expr {([Up $lat] - [Up $north]) * 360 / ($east - $west) * $size}]
}

proc noaa::Marks {w} {
    variable picked
    foreach part {states alaska hawaii} {
        $w.$part configure -background [::lookout::mariner color DEPDW]
        $w.$part itemconfigure land -fill [::lookout::mariner color LANDA]
        $w.$part itemconfigure lake -fill [::lookout::mariner color DEPDW]
    }
    foreach r [::lookout::noaa regions] {
        dict with r {}
        set b $w.$panel.$id
        set on [expr {$id in $picked}]
        ztk::class $b [expr {$on ? "add" : "remove"}] picked
        if {$on} { place $b.mark -relx .5 -rely .5 -anchor center; raise $b } else { place forget $b.mark }
        ztk::accessible $b -role {check box} -name "$name on the map"
    }
}
proc noaa::Touch {id w x y} {
    variable picked
    if {$x >= 0 && $y >= 0 && $x < [winfo width $w] && $y < [winfo height $w]} { Pick $id [expr {$id ni $picked}] }
}

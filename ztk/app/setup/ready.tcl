# The last page of the setup: how far the work on the charts is, for each scale. The
# wide charts come first, so a stop leaves charts that cover the whole way.

namespace eval preparing {
    # Who did the last work: the page still says it when the work is done.
    variable from library
}
page::define Preparing preparing::Page preparing::Title

proc preparing::Title {} { expr {[setup::Working] ? "Getting your charts ready" : "Your charts"} }

proc preparing::Page {} {
    variable from
    set p [ready::Now]
    set works [setup::Working]
    if {$works} { set from $::ready::from }
    if {$from eq "noaa"} {
        set p [noaa::Progress]
        set s [::lookout::noaa state]
        set loads [expr {$works && ![dict get $s preparing]}]
        set n [dict get $s total]
        Phase Download [expr {$loads ? 1 : 2}] [expr {$n ? "[dict get $s done] of $n" : ""}]
        set made [list [dict get $s prepared] [dict get $s toprepare]]
        set bands [expr {$loads ? "" : [dict get $s bands]}]
        set text [expr {$loads && [dict get $s size] ? "[charts::Size [dict get $s bytes]] of [charts::Size [dict get $s size]]" : ""}]
        set at [expr {$loads ? 0 : 1 + !$works}]
    } else {
        set reads [expr {[dict get $p state] eq "reading"}]
        Phase "Looking at the files" [expr {$reads ? 1 : 2}] ""
        set made [list [dict get $p done] [dict get $p total]]
        set bands [dict getdef $p bands {}]
        set text ""
        set at [expr {$reads ? 0 : 1 + !$works}]
    }
    if {[dict exists $p left]} {
        set left [ready::Left [dict get $p left]]
        set text [expr {$text eq "" ? [string toupper $left 0 0] : "$text, $left"}]
    }
    if {[dict getdef $p waits 0]} { append text [expr {$text eq "" ? "Waiting" : ", waiting"}] " for the network" }
    lassign $made done total
    Phase "Making the charts" $at [expr {$at && $total ? "$done of $total" : ""}]
    if {$works} { page::bar [dict get $p done] [dict get $p total] [expr {$text ne "" ? $text : "This can take some minutes."}]; page::say "You can use the chart now. The work goes on." } else {
        page::say [switch [dict get $p state] {
            failed { string cat "The work stopped. " [noaa::Sentence [dict get $p reason]] }
            stopped { string cat "You stopped the work. The charts that are ready are on the chart." }
            default { string cat "All charts are ready." }
        }]
    }
    if {$bands ne ""} {
        page::head "Each scale, the wide charts first"
        dict for {name band} $bands {
            dict with band {}
            page::state $name "" "$done of $total" [expr {$done == $total ? "good" : "off"}]
        }
    }
    page::foot
    set stop [dict getdef $p stop ready::stop]
    page::buttons [list {*}[expr {$works ? [list [list Stop $stop]] : ""}] {"Show the chart" page::close main}]
}

# 0 has not begun, 1 is at work, and 2 is done.
proc preparing::Phase {name at text} {
    page::state $name "" [expr {$text ne "" ? $text : [lindex {Waits Now Done} $at]}] [lindex {off none good} $at]
}

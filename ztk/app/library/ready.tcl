# "Getting the chart ready": the core makes a chart of a file from a chart
# office. The person can use the chart behind it, and can stop it.
#
#   ready::watch COMMAND     follows the work, and runs COMMAND when the panel
#                            has another size
#   ready::prepare PATH      makes the chart of a cell, a zip, or a folder
#   ready::open              opens the charts of this device
#   ready::finding           1 until the core has read the list of them

namespace eval ready {
    variable changed ""
    variable busy 0
    # What a person asked for last, until it is on the chart. A chart that is
    # ready already is done at once, and nobody sees the work on it.
    variable asked ""
    variable opening 0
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
    # 1 while the panel is there. It is for the first chart only. With a chart
    # open, the thin line at the bar shows the work, and "Charts" has the count.
    variable first 0
}

proc ready::watch {command} {
    variable changed $command
    variable busy 0
    variable asked ""
    variable opening 0
    app::on . <<LookoutLibrary>> ready::Read
    app::on . <<LookoutNoaa>> ready::Read
    Read
}

# A person orders charts now.
proc ready::order {} { variable ordered 1 }

proc ready::prepare {path} {
    variable asked $path
    variable busy
    variable had
    order
    if {!$busy} { set had [::lookout::library charts] }
    ::lookout::library prepare $asked
}

# The core reads the sets first. Until then there is only the map of the world.
proc ready::open {} {
    variable opening 1
    ::lookout::chart open {}
    Read
}

proc ready::finding {} {
    variable opening
    if {!$opening} { return 0 }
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
    lmap c [::lookout::library charts] { if {$c in $had} continue; set c }
}

proc ready::Read {} {
    variable ordered
    variable late
    variable from
    variable busy
    variable opening
    variable had
    variable asked
    set p [Now]
    set state [dict get $p state]
    if {$state in {reading working}} {
        variable first
        if {!$busy} {
            set had [::lookout::library charts]
            if {$ordered == 2} { set ordered 0 }
            set late 0
            set first [expr {$had eq "" && $::chart::loose eq ""}]
            if {!$first} { ztk::announce "Getting charts ready" }
        }
        set busy 1
        # At a start the charts that are ready do not wait for the others.
        if {[First]} { set had [::lookout::library charts] }
        if {$first} { Show $p } else {
            set total [dict get $p total]
            hud::working ready [expr {$total < 2 ? 0 : double([dict get $p done]) / $total}]
        }
        page::refresh
        return
    }
    if {$busy || ($asked ne "" && $state ne "idle" && [dict get $p path] eq $asked)} {
        set busy 0
        if {$ordered} { set ordered 2 }
        if {[dict get $p path] eq $asked} { set asked "" }
        destroy .ready
        hud::working ready ""
        {*}$::ready::changed
        # A stop keeps the charts that are ready.
        if {$from eq "noaa"} {
            if {$state eq "failed" && [page::at] ne "Waters"} { screen::note "The charts from NOAA did not come. [noaa::Sentence [dict get $p reason]]" 1 }
        } elseif {$state eq "failed"} {
            charts::Failed [dict get $p path] [dict get $p reason]
            # The page says it, when a person looks at it.
            if {[page::at] ne "Charts"} { screen::note "[file tail [dict get $p path]] did not open: [dict get $p reason]." 1 }
        }
        if {$state eq "done" || $from eq "noaa" || ($state eq "stopped" && [dict get $p done] > 0)} {
            set new {}
            set name [file rootname [file tail [dict get $p path]]]
            # One cell has its name. At the start the other charts can be new
            # to the app too, and a cell that was ready before is not new.
            if {$from ne "noaa"} { foreach c [::lookout::library charts] { if {[string equal -nocase [file rootname [file tail $c]] $name]} { lappend new $c } } }
            if {$new eq ""} { set new [New] }
            if {$new eq "" && $from eq "noaa"} {
                # The set can come to the list after the end of the work. And a
                # new edition of a chart has the name of the old one.
                set late 1
                if {$state eq "done" && $had ne ""} { set ::ready::turned 1 }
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

# Opens the charts of this device at a start. 0 when there are none, or when the
# core has not read all of the sets yet.
proc ready::First {} {
    variable opening
    if {!$opening || [finding] || [::lookout::library charts] eq ""} { return 0 }
    All
    # The core goes to the last place by itself.
    if {[::lookout::chart remembered]} { set ::chart::fitting 0 }
    return 1
}

# NEW charts are ready. A person who ordered them wants to see them.
proc ready::Came {new} {
    variable ordered
    variable had
    set see [expr {$ordered || $had eq "" || ![::lookout::chart remembered]}]
    set ordered 0
    if {$see} { All $new } else { chart::Reload }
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

proc ready::Show {p} {
    variable changed
    set w .ready
    set new [expr {![winfo exists $w]}]
    if {$new} {
        frame $w
        ztk::class $w add card small
        label $w.title -text "Getting the chart ready"
        label $w.name -justify left
        frame $w.bar -width 240 -height 8
        frame $w.bar.done
        ztk::class $w.bar.done add done
        ztk::accessible $w.bar -role progressbar -name "Getting the chart ready"
        label $w.now -justify left
        button $w.stop -text Stop
        foreach {part class} {title title name sub bar track now now stop press} { ztk::class $w.$part add $class }
        grid $w.title -columnspan 2 -sticky w -padx 20 -pady {14 0}
        grid $w.name -columnspan 2 -sticky w -padx 20 -pady {2 0}
        grid $w.bar -columnspan 2 -sticky ew -padx 20 -pady {12 0}
        grid $w.now $w.stop -sticky w -padx {20 0} -pady {8 14}
        grid configure $w.stop -sticky e -padx {12 20}
        grid columnconfigure $w 0 -weight 1
        $w.stop configure -width 7
    }
    set done [dict get $p done]
    set total [dict get $p total]
    set text [Far $p]
    set name [file tail [dict get $p path]]
    # With one chart there is nothing to count.
    if {$total < 2} { if {[winfo manager $w.bar] ne ""} { grid remove $w.bar; set new 1 } } else {
        if {[winfo manager $w.bar] eq ""} { grid $w.bar; set new 1 }
        place $w.bar.done -x 0 -y 0 -relheight 1 -relwidth [expr {double($done) / $total}]
    }
    if {[$w.name cget -text] ne $name} { $w.name configure -text $name; set new 1 }
    $w.now configure -text $text
    $w.stop configure -command [dict getdef $p stop {::lookout::library stop}]
    if {$new} { {*}$changed }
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

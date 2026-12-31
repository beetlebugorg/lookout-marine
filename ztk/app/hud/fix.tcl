# The position in the bar: that of the boat, and if a person can trust it, or that of
# the cross while it shows. The word "Boat" or "Cross" stands above it, because the one
# must never look like the other.
#
#   hud::fix W                     makes the frame W with .who, .far (the way from the
#                                  boat to the cross), and .text with the two lines
#   hud::lost                      "No position for 40 s", or "" when it is not lost
#   hud::written                   the position as the core writes it, or ""
#
# The position is a table, so a person reads down as well as across: the degrees stand
# below the degrees, the minutes below the minutes, and the letters below each other.
# All of it is one text, so a screen reader says it as one: the digits of Inter are all
# as wide as the space U+2007, which fills a place with no digit.
#
# A press on it opens "Go to a place" (app/chart/goto.tcl). When the source is
# silent, the time since then stands in its place, and never an old position: a boat
# length matters here. With no source a press opens "Boat data".

namespace eval hud {
    variable fix ""
    # none, lost, or live, and "" before the first look
    variable fixed ""
    variable written ""
    # When the last position came, on two clocks
    variable since {0 0}
    # 1 in a narrow window: the position is one small line at the foot of the bar
    variable narrow 0
    # 1 while the longitude in the bar has three digits, as in California
    variable hundred 0
    # The least age of a position that is lost: the core waits that long.
    variable silent 5
    variable clock ""
}

proc hud::fix {w} {
    variable fix $w
    variable fixed ""
    variable written ""
    frame $w
    ztk::class $w add fix
    foreach {part class} {who name far far} { label $w.$part; ztk::class $w.$part add $class }
    label $w.text -justify left -anchor w -takefocus 1
    ztk::class $w.text add place
    # Never on the screen: it says how high two lines are.
    label $w.high -text "0\n0"
    ztk::class $w.high add place
    grid $w.who -row 0 -column 0 -sticky w
    grid $w.far -row 0 -column 1 -sticky w -padx {8 0}
    grid $w.text -row 1 -column 0 -columnspan 2 -sticky w
    grid columnconfigure $w 1 -weight 1
    foreach p [list $w $w.who $w.far $w.text] { bindtags $p [linsert [bindtags $p] 1 HudFix]; $p configure -cursor hand2 }
    app::on $w <<LookoutBoat>> hud::Fix
    app::on $w <<HudCross>> hud::Fix
    Fix
}
# A finger that slides away from it and lifts there wants something else.
bind HudFix <ButtonRelease-1> { if {%x >= 0 && %y >= 0 && %x < [winfo width %W] && %y < [winfo height %W]} hud::Pressed }
bind HudFix <Key-space> hud::Pressed
bind HudFix <Key-Return> hud::Pressed

proc hud::Pressed {} {
    variable written
    if {![change::free]} return
    if {[goto::shown] && $::goto::bar eq ".bar.fix"} { goto::close; return }
    if {$written eq ""} { page::open "Boat data" } else { goto::place .bar.fix }
}
# Blue while the panel of the position is open
proc hud::Lit {on} {
    variable fix
    foreach w [list $fix {*}[winfo children $fix]] { app::class $w [expr {$on ? "add" : "remove"}] chosen }
}
proc hud::written {} { variable written; return $written }

# Seconds of a clock that nobody can set. It can stand still while the computer
# sleeps, so the time with no position is what the longer of the two clocks gives.
proc hud::Even {} { expr {[clock monotonic] / 1000000} }
proc hud::Away {} {
    variable since
    lassign $since seconds even
    expr {max([clock seconds] - $seconds, [Even] - $even)}
}

# When the last position came. The core knows its age, so this is right too when
# the window stood still and heard of the loss late.
proc hud::Last {age} {
    variable silent
    set age [expr {max($silent, int($age))}]
    list [expr {[clock seconds] - $age}] [expr {[Even] - $age}]
}

proc hud::lost {} {
    variable fixed
    expr {$fixed eq "lost" ? "No position for [Age [Away]]" : ""}
}

# "38°58.212'N  076°27.978'W" in two lines with columns. A chart has the zero before 76,
# and here it only moves the numbers apart. Another text of the core stays as it is.
proc hud::Table {text} {
    if {![regexp {^(\d+)°([\d.]+)'([NS])\s+(\d+)°([\d.]+)'([EW])$} $text -> a b c d e f]} { return $text }
    set a [scan $a %d]
    set d [scan $d %d]
    set most [expr {max([string length $a], [string length $d])}]
    set lines [lmap {deg min side} [list $a $b $c $d $e $f] { string cat [string repeat \u2007 [expr {$most - [string length $deg]}]] "$deg° $min' $side" }]
    join $lines \n
}

# One small line for a narrow window, or the table. The screen says it at each new form.
proc hud::Narrows {on} {
    variable fix
    variable narrow
    variable stacked
    # On a phone the position has two lines between the buttons: one line would have small letters.
    set two [expr {$on && [winfo width .] < 440}]
    if {$on == $narrow && $two == $stacked} return
    set narrow $on
    set stacked $two
    app::class $fix.text [expr {$on ? "add" : "remove"}] foot
    foreach w [winfo children $fix] { grid forget $w }
    if {$on} {
        grid $fix.who -row 0 -column 0 -padx {0 5} -pady 0 -sticky e
        grid $fix.text -row 0 -column 2 -sticky ns -padx {0 10} -pady 0
    } else {
        grid $fix.who -row 0 -column 0 -sticky w -padx 0
        grid $fix.far -row 0 -column 1 -sticky w -padx {8 0}
        grid $fix.text -row 1 -column 0 -columnspan 2 -sticky w
    }
    $fix.who configure -image [expr {$on ? "icon-cross" : ""}]
    $fix.text configure -font TkDefaultFont
    set ::hud::fitted ""
    grid rowconfigure $fix 0 -weight $on
    grid columnconfigure $fix 0 -weight $on
    grid columnconfigure $fix 1 -weight [expr {!$on}]
    Fix
    Strip
}

proc hud::Fix {} {
    variable narrow
    variable stacked
    variable fix
    variable fixed
    variable since
    variable clock
    variable written
    after cancel $clock
    set now [::lookout::boat position]
    # Each time, as the core gives a value only from the second ask on.
    set last [lindex [::lookout::boat value navigation.position] 0]
    set before $fixed
    set fixed [dict get $now state]
    if {$fixed eq "lost" && $before ne "lost"} {
        set since [Last [dict getdef $last age 0]]
        ztk::announce "No position"
    } elseif {$fixed eq "live" && $before eq "lost"} { ztk::announce "The position is back" }
    set who Boat
    set far ""
    set at ""
    set state $fixed
    switch $fixed {
        live {
            set at [::lookout::format position [dict get $now lon] [dict get $now lat]]
            set name "Position of the boat, $at"
        }
        lost {
            set text [string map {" for" "\nfor"} [lost]]
            set name "No position of the boat"
            # The next look is when the age in words changes, not each second.
            set old [Away]
            set step [expr {$old < 60 ? 5 : $old < 3600 ? 60 : 3600}]
            set clock [after [expr {($step - $old % $step) * 1000}] hud::Fix]
        }
        none {
            set text [expr {[bare] ? "Connect a GPS" : "Connect\na GPS"}]
            set name "Connect a GPS"
        }
    }
    if {$::hud::where ne ""} {
        lassign $::hud::where at far
        # A boat with no position has no distance, for the eye and for a screen reader.
        if {$fixed ne "live"} { set far "" }
        set who Cross
        set state cross
        set name "Position of the cross, $at[expr {$far eq "" ? "" : ", $far from the boat"}]"
        if {$fixed eq "lost"} { set far "Boat unknown" }
    }
    set written $at
    Set $fix.who -text $who
    Set $fix.far -text $far
    if {$at ne ""} {
        set text [Table $at]
        # Three digits need more room in a small window. It stays while the position is lost.
        set three [regexp {\s1\d\d°} $at]
        if {$three != $::hud::hundred} { set ::hud::hundred $three; after idle {if {[winfo exists .bar]} screen::layout} }
    }
    # In one line the position of the cross has the sign of the cross.
    if {$narrow} {
        # The time since the loss stands at the top of the bar.
        if {$at eq "" && $fixed eq "lost"} { set text "–" }
        set text [string map [list \u2007 "" \n [expr {$at eq "" ? " " : $stacked ? "\n" : "   "}]] $text]
        if {$who eq "Boat"} { grid remove $fix.who } else { grid $fix.who }
    }
    Set $fix.text -text $text
    if {$narrow} Strip
    if {[dict get [ztk::accessible $fix.text] -name] ne $name} { ztk::accessible $fix.text -role button -name $name }
    foreach c {cross lost none} { foreach w [list $fix.who $fix.far $fix.text] { app::class $w [expr {$state eq $c ? "add" : "remove"}] $c } }
    # A position that somebody took out of the bar comes back while it is lost.
    if {($fixed eq "lost") != ($before eq "lost") && ![fixes]} screen::layout
    if {$at ne "" && [here::shown]} here::Again
    if {$fixed ne $before} connect::Changed
}

# The height of the bar in a wide window, with PAD points above and below the position
proc hud::Tall {pad} {
    variable fix
    expr {[winfo reqheight $fix.who] + [winfo reqheight $fix.high] + 2 * $pad}
}

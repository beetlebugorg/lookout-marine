# The banner of an alarm, at the top of the chart. It shows what nobody has
# answered, the most urgent first. "OK" answers one of them: the core keeps
# its danger in the list, and the banner comes back when it gets worse.
#
# It never hides what it warns about. It stands at the foot while the vessel of an
# alarm that it shows, or the boat, is under its place at the top. It moves only for
# that, and never under a finger.
#
# A long name of the thing under the cross pushes it down (app/screen.tcl). It does not
# go up again while an alarm waits for its answer, so OK stays where the eye saw it.
#
#   alarm::watch COMMAND         reads the alerts, and runs COMMAND when the
#                                banner has another size
#   alarm::place X Y WIDTH ROWS FOOT  shows at most ROWS of them with the middle at
#                                X, below Y or above FOOT, and gives the height that
#                                it takes at the top
#
# It says where the vessel is, as seen from the boat: "0.3 nm, ahead to port".
#
# A tap on the words of an alarm shows its vessel and the boat together on the chart. It
# does not answer the alarm. An arrow stands at each row that can do that.
#
# An alarm sounds (alarm/sound.tcl). A warning and a notice do not.
#
# An alarm whose danger is over still sounds until its answer, as a person below must
# learn of it. But it says that it is over, and since when, and it is never red: below
# a danger that is there, it has the ground of the card. So red always means "now".

namespace eval alarm {
    variable changed ""
    # {ID SEVERITY TITLE BODY ENDED PLACE} of each alert with no answer. ENDED is 1 when
    # its danger is over, and PLACE when the core knows where its vessel is.
    variable open {}
    variable told {}
    variable shown ""
    # top or foot, and the two places as {X0 Y0 X1 Y1}
    variable side top
    variable places {top {} foot {}}
    # The looks in a row with no finger and no pointer on it
    variable quiet 0
    # Where the pointer is, and for how many looks
    variable rests {{} 0}
    # True until the banner that just came has its place
    variable fresh 1
    # The number of the last look, the alarms with no answer yet, and the places
    variable turn 0
    variable waits 0
    variable seen {}
    # True while a finger is on the glass
    variable finger 0
    variable next ""
    # True while something is down on the banner
    variable pressed 0
    # The timer while OK answers nothing
    variable moved ""
    # The words for the place of the vessel of each alert, by the id of the alert
    variable wheres {}
    # The alerts whose place a screen reader has said
    variable said {}
    # The room around the vessel and the boat that stays free, in points
    variable free 28
}

proc alarm::watch {command} {
    variable changed $command
    variable open {}
    variable told {}
    variable said {}
    variable shown ""
    app::on . <<LookoutAlerts>> alarm::Read
    set ::siren::changed alarm::Heard
    bind all <<TouchBegan>> {+set ::alarm::finger 1}
    bind all <<TouchEnded>> {+set ::alarm::finger 0; alarm::Up}
    bind all <ButtonPress-1> {+alarm::Down %W}
    bind all <ButtonRelease-1> {+alarm::Up}
    variable pressed 0
    Read
}

# While a finger or a mouse button is down on the banner, the screen keeps its places
# (app/screen.tcl). So the OK that a person pressed is still there when it goes up.
proc alarm::Down {w} {
    variable pressed [string match .alert* $w]
}
proc alarm::Up {} {
    variable pressed
    if {!$pressed} return
    set pressed 0
    # The press does its work first.
    after idle screen::Free
}
proc alarm::pressed {} { variable pressed; expr {$pressed && [winfo exists .alert]} }

proc alarm::Read {} {
    variable open
    variable told
    variable said
    variable changed
    set new {}
    foreach a [::lookout::alert list] {
        # One that comes back after its answer got worse, so it is news again.
        if {[dict get $a acknowledged]} { dict unset told [dict get $a id]; continue }
        set ended [dict getdef $a ended 0]
        set words [if {$ended} { Over [dict get $a title] [dict get $a body] [dict get $a raised] $ended } else { Words [dict get $a title] [dict get $a body] }]
        lappend new [list [dict get $a id] [dict get $a severity] {*}$words [expr {$ended != 0}] [dict getdef $a place 0]]
    }
    set before [siren::works]
    # The danger that is there comes first in the list.
    siren::sound [expr {[lindex $new 0 1] ne "alarm" ? [lsearch -exact -index 1 $new alarm] >= 0 ? "over" : "" : [lindex $new 0 4] ? "over" : "alarm"}]
    if {$new eq $open && $before == [siren::works]} return
    Moved $open $new
    set open $new
    # A screen reader says each one when it comes, when it is over, when it comes back,
    # and when it gets worse.
    foreach a $open {
        lassign $a id severity title body ended
        set rank [lsearch -exact {notice warning alarm} $severity]
        if {[dict exists $told $id]} {
            lassign [dict get $told $id] before high
            if {$before == $ended && $rank <= $high} continue
        }
        dict set told $id [list $ended $rank]
        set said [lsearch -all -inline -exact -not $said $id]
        ztk::announce "$title. $body" -politeness assertive
    }
    {*}$changed
}

# The sound came or went. The banner is made anew for that, so not under a finger.
proc alarm::Heard {} {
    variable finger
    variable changed
    if {$finger} { after 200 alarm::Heard } else { {*}$changed }
}

# The words of a plugin say "AIS CPA alarm" and "AtoN off position". These say
# the same to a person who does not know the letters. Other words stay.
proc alarm::Words {title body} {
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) is closing inside your CPA limit$} $body -> who]} {
        if {[string is digit $who]} {
            set kind [table::Kind $who]
            return [list [expr {$kind eq "Ship" ? "A ship passes very close" : "$kind, very close"}] "[table::Called $who] comes inside your safe distance."]
        }
        return [list [expr {[table::Distress $who] ? "$who, very close" : "$who passes very close"}] "It comes inside your safe distance."]
    }
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) is inside your CPA limit and sends no course$} $body -> who]} {
        if {[string is digit $who]} {
            set kind [table::Kind $who]
            return [list [expr {$kind eq "Ship" ? "A ship is very close" : "$kind, very close"}] "[table::Called $who] is inside your safe distance and does not send its course."]
        }
        return [list [expr {[table::Distress $who] ? "$who, very close" : "$who is very close"}] "It is inside your safe distance and does not send its course."]
    }
    if {$title eq "AIS distress signal" && [regexp {^(.+) sends a distress signal( and no position)?$} $body -> who lost]} {
        return [list $who "[expr {$who eq "Person in the water" ? "A beacon" : "It"}] calls for help.[expr {$lost eq "" ? "" : " Its place is not known yet."}]"]
    }
    if {$title eq "AtoN off position" && [regexp {^(.+) reports itself off position$} $body -> who]} {
        return [list "A buoy is not in its place" $who]
    }
    if {$title eq "" } { return [list $body ""] }
    list $title $body
}

# From when to when, with the day when it was not today: somebody can come back to the
# boat after a week.
proc alarm::When {raised ended {now ""}} {
    if {$now eq ""} { set now [clock seconds] }
    set from [clock format $raised -format %H:%M]
    set to [clock format $ended -format %H:%M]
    foreach part {raised ended now} { set day($part) [string trim [clock format [set $part] -format "%e %B"]] }
    if {$day(raised) ne $day(ended)} { return "From $day(raised), $from, to $day(ended), $to." }
    set when [expr {$from eq $to ? "At $from." : "From $from to $to."}]
    expr {$day(raised) eq $day(now) ? $when : "On $day(raised) [string tolower $when 0 0]"}
}

# The same for a danger that is over: what it was, and when.
proc alarm::Over {title body raised ended} {
    set when [When $raised $ended]
    # The line can stay for hours, so its title names the moment and not "now".
    set at [clock format $ended -format %H:%M]
    if {$title eq "AIS CPA alarm" && [regexp {^(.+) (is closing|is inside|came inside) } $body -> who how]} {
        set name [expr {[string is digit $who] ? [table::Called $who] : $who}]
        return [list "$name was clear at $at" "[expr {$how eq "is closing" ? "It was on its way into your safe distance." : "It came inside your safe distance."}] $when"]
    }
    if {$title eq "AtoN off position" && [regexp {^(.+) reports itself off position$} $body -> who]} {
        return [list "A buoy was back in its place at $at" "$who. $when"]
    }
    if {$title eq "The position was lost"} { return [list $title "$body $when"] }
    lassign [Words $title $body] title body
    if {[string is alnum -strict [string index $body end]]} { append body . }
    list "Over: $title" [string trim "$body $when"]
}

# "0.3 nm, ahead to port", or "" when nobody knows. With no direction of the bow it
# says "0.3 nm to the northwest". A report of AGE seconds that is a minute old or more
# says so: "0.3 nm, ahead, 2 min ago".
proc alarm::Where {lon lat {age 0}} {
    set boat [::lookout::boat position]
    if {[dict get $boat state] ne "live"} { return "" }
    lassign [hud::Range [dict get $boat lon] [dict get $boat lat] $lon $lat] meters degrees
    set miles [expr {$meters / 1852.0}]
    set far [expr {$miles < 0.0995 ? [hud::Miles $meters] : "[format %.1f $miles] nm"}]
    set old [expr {$age < 60 ? "" : ", [expr {int($age / 60)}] min ago"}]
    # So near, the errors of both places are larger than the way between them.
    if {$meters < 30} { return "Under 30 m$old" }
    set bow [Bow]
    if {$bow eq ""} {
        set names {north northeast east southeast south southwest west northwest}
        return "$far to the [lindex $names [expr {round($degrees / 45) % 8}]]$old"
    }
    set sides {ahead "ahead to starboard" "to starboard" "astern to starboard" astern "astern to port" "to port" "ahead to port"}
    return "$far, [lindex $sides [expr {round(($degrees - $bow) / 45) % 8}]]$old"
}

# The direction of the bow, or "". The course over the ground says it from one knot on,
# as for the sign of the boat (plugins/ownship/bow.zig).
proc alarm::Bow {} {
    lassign [::lookout::boat value navigation.headingTrue navigation.courseOverGroundTrue navigation.speedOverGround] heading course speed
    if {[dict get $heading state] eq "live"} { return [dict get $heading value] }
    if {[dict get $course state] eq "live" && [dict get $speed state] eq "live" && [dict get $speed value] >= 0.51} { return [dict get $course value] }
    return ""
}

# The second sentence of an alarm with the place of its vessel in it. The first one
# says already that the vessel comes too close.
proc alarm::Placed {body where} {
    if {$where eq "" || ![regexp {^(It|.+ \d+) (?:comes|is) inside your safe distance( and does not send its course)?\.$} $body -> who silent]} { return $body }
    set out "$where."
    if {$who ne "It"} { set out "$who: [string tolower $where 0]." }
    if {$silent ne ""} { append out " It does not send its course." }
    return $out
}

# A row can get another alarm under a finger that is on its way to OK. So for a
# moment after that, OK answers nothing.
proc alarm::OK {id} {
    variable moved
    if {$moved eq ""} { ::lookout::alert ack $id }
}

# The free part of the chart is between the banner and what stands at the other end.
proc alarm::Press {id w x y} {
    if {$x >= 0 && $y >= 0 && $x < [winfo width $w] && $y < [winfo height $w]} { Show $id }
}

proc alarm::Show {id} {
    variable moved
    variable side
    variable places
    variable free
    if {$moved ne ""} return
    if {[page::shown] && [screen::beside] eq ""} page::close
    lassign [dict get $places top] x0 y0 x1 y1
    set foot [lindex [dict get $places foot] [expr {$side eq "top" ? 3 : 1}]]
    if {$side eq "top"} { set y0 $y1 }
    # A small phone on its side has no room beside the banner.
    if {$foot - $y0 < 4 * $free} { set y0 0; set foot [winfo height .chart] }
    ::lookout::alert show $id $x0 $y0 $x1 $foot
}

proc alarm::Moved {before now} {
    variable moved
    foreach a $before b $now {
        if {$a eq "" || $b eq "" || [lindex $a 0] eq [lindex $b 0]} continue
        after cancel $moved
        set moved [after 700 {set ::alarm::moved ""}]
        return
    }
}

proc alarm::place {x y width rows foot} {
    variable open
    variable shown
    variable side
    variable places
    variable fresh
    if {$open eq ""} { destroy .alert; set shown ""; set side top; set fresh 1; return 0 }
    # A new banner only when it says something else: the finger can be on it.
    set want [list $open $rows [siren::works]]
    set new [expr {[Bones $want] ne [Bones $shown] || ![winfo exists .alert]}]
    if {$new} { Make $rows } elseif {$want ne $shown} Reword
    set shown $want
    set n 0
    foreach a [lrange $open 0 $rows-1] {
        set row .alert.r[incr n]
        # With the largest text OK stands below the words, and they have the whole width.
        set below [expr {[letters::huge] && $width < 484}]
        if {$below} {
            grid $row.ok -row 2 -column 0 -columnspan 5 -rowspan 1 -sticky ew -padx 18 -pady {8 4}
        } elseif {[dict get [grid info $row.ok] -row] == 2} {
            # The person made the text smaller again.
            grid $row.ok -row 0 -column 4 -columnspan 1 -rowspan 2 -sticky {} -padx {8 18} -pady 0
        }
        # The largest words need the width more than the symbol needs its distance.
        grid configure $row.icon -padx [list 18 [expr {$below ? 6 : 12}]]
        Row $row [expr {$below ? $width - 72 - 24 * [winfo exists $row.show] : $width - 195 - 24 * [winfo exists $row.show]}] [lindex $a 3] [expr {$width < 484}]
    }
    foreach part {.alert.more .alert.mute} { if {[winfo exists $part]} { $part configure -wraplength [expr {$width - 78}] } }
    Put $side $x $y $width $foot
    raise .alert
    update idletasks
    set high [winfo reqheight .alert]
    set left [expr {$x - $width / 2.0}]
    set places [list top [list $left $y [expr {$left + $width}] [expr {$y + $high}]] foot [list $left [expr {$foot - $high}] [expr {$left + $width}] $foot]]
    # A low window has no place at the foot.
    if {$side eq "foot" && $foot - $high < $y} { set side top; Put top $x $y $width $foot }
    update idletasks
    if {$new} Look
    expr {$side eq "top" ? $high : 0}
}

# Where its upper edge is when it stands at the foot, also while it still glides there
proc alarm::upper {} {
    variable places
    lindex [dict get $places foot] 1
}

# What a banner says, without the second sentences. The depth below the boat changes in
# one each second, and a new banner would take OK away from under a finger.
proc alarm::Bones {what} {
    if {$what eq ""} { return "" }
    lset what 0 [lmap a [lindex $what 0] { lreplace $a 3 3 [expr {[lindex $a 3] ne ""}] }]
}

proc alarm::Reword {} {
    variable open
    variable wheres
    set n 0
    foreach a $open {
        set label .alert.r[incr n].body
        set id [lindex $a 0]
        if {[winfo exists $label]} { $label configure -text [Placed [lindex $a 3] [expr {[dict exists $wheres $id] ? [dict get $wheres $id] : ""}]] }
    }
}

# If it stands at the foot
proc alarm::low {} {
    variable side
    expr {$side eq "foot" && [winfo exists .alert]}
}

# The first alarm stands at the edge that does not move, so a second one never
# pushes its OK away from under a finger.
proc alarm::Put {side x y width foot} {
    set edge [expr {$side eq "top" ? "top" : "bottom"}]
    set parts [lsearch -all -inline [winfo children .alert] .alert.r*]
    set last [lsearch -all -inline [winfo children .alert] .alert.mute]
    set more [lsearch -all -inline [winfo children .alert] .alert.more]
    # That there is no sound stands below all others in both places.
    set parts [expr {$side eq "top" ? [concat $parts $more $last] : [concat $last $parts $more]}]
    if {[winfo manager .alert.r1] eq "" || [dict get [pack info .alert.r1] -side] ne $edge} {
        pack forget {*}$parts
        foreach part $parts { pack $part -fill x -side $edge -pady 4 }
        if {[Bad]} { Paint $parts $side }
    }
    # Its place changes when a page opens or closes below it, and when it goes to the
    # other edge: it glides there. With the same edge and height it follows at once.
    set at [expr {$side eq "top" ? $y : $foot}]
    motion::put .alert $side,$at -x $x -y $at -anchor [expr {$side eq "top" ? "n" : "s"}] -width $width -height {}
}

# The second sentence stands in the line of the first one when there is room. On a
# phone it goes below OK too, so the banner is less high. The room is that of its
# longest words, by their letters, so OK stays in its place when the vessel goes around
# the boat.
proc alarm::Row {row room body phone} {
    if {[winfo exists $row.body]} {
        set now [$row.body cget -text]
        set long [Placed $body "Under 30 m, astern to starboard, 10 min ago"]
        $row.body configure -text [expr {[string length $long] > [string length $body] ? $long : $body}]
        Fit $row $room $phone
        grid rowconfigure $row 1 -minsize [expr {[dict get [grid info $row.body] -row] == 1 ? [winfo reqheight $row.body] : 0}]
        $row.body configure -text $now
    } else { Fit $row $room $phone }
}

proc alarm::Fit {row room phone} {
    letters::whole $row.title $room 18
    if {![winfo exists $row.body]} { $row.title configure -wraplength $room; return }
    foreach part {title body} { $row.$part configure -wraplength 0 }
    if {[winfo reqwidth $row.title] + [winfo reqwidth $row.body] + 12 <= $room} {
        grid $row.body -row 0 -column 2 -rowspan 1 -columnspan 1 -sticky w -padx {12 0}
    } else {
        $row.title configure -wraplength $room
        $row.body configure -wraplength [expr {$phone ? $room + ([letters::huge] ? 0 : 114) + 24 * [winfo exists $row.show] : $room}]
        grid $row.body -row 1 -column 1 -columnspan [expr {$phone ? 4 : 2}] -sticky nw -padx 0
        foreach w [list {*}[expr {$phone && [letters::huge] ? "" : "$row.ok"}] $row.show] { if {[winfo exists $w]} { grid $w -rowspan [expr {$phone ? 1 : 2}] } }
    }
}

# ---- Its place

# Asks each second where the vessel and the boat are.
proc alarm::Look {} {
    variable open
    variable turn
    variable next
    variable waits
    variable seen
    after cancel $next
    set next ""
    if {$open eq "" || ![winfo exists .alert]} return
    set next [after 1000 alarm::Look]
    incr turn
    set seen {}
    set all [lrange $open 0 [llength [lsearch -all [winfo children .alert] .alert.r*]]-1]
    set waits [llength $all]
    foreach a $all { ::lookout::alert place [lindex $a 0] -command [list alarm::Stands $turn [lindex $a 0]] }
}

proc alarm::Stands {mine id result data} {
    variable open
    variable turn
    variable waits
    variable seen
    variable side
    variable quiet
    variable changed
    variable places
    variable fresh
    if {$mine != $turn || $result ne "ok" || ![winfo exists .alert]} return
    # The core can learn of a place later, and forget a vessel that is silent.
    set n [lsearch -exact -index 0 $open $id]
    if {$n >= 0 && [lindex $open $n 5] != [dict exists $data vessel]} { lset open $n 5 [dict exists $data vessel] }
    Say $id $data
    lappend seen {*}$data
    if {[incr waits -1] > 0} return
    set data $seen
    variable shown
    if {[Held]} { set quiet 0 } else {
        incr quiet
        if {[lindex $shown 0] ne $open} { {*}$changed }
    }
    set first $fresh
    set fresh 0
    set other [expr {$side eq "top" ? "foot" : "top"}]
    if {[Hides [dict get $places $side] $data] <= [Hides [dict get $places $other] $data]} return
    if {[lindex [dict get $places foot] 1] < [lindex [dict get $places top] 1]} return
    if {$quiet < 2 && !$first} return
    set side $other
    {*}$changed
}

# Writes where the vessel of an alarm is now. A screen reader hears it one time.
proc alarm::Say {id data} {
    variable open
    variable wheres
    variable said
    set where [expr {[dict exists $data at] ? [Where {*}[dict get $data at] [expr {[dict exists $data age] ? [dict get $data age] : 0}]] : ""}]
    if {$where eq ""} { dict unset wheres $id } else { dict set wheres $id $where }
    set n [lsearch -exact -index 0 $open $id]
    set label .alert.r[expr {$n + 1}].body
    if {$n < 0 || ![winfo exists $label]} return
    set body [lindex $open $n 3]
    set text [Placed $body $where]
    if {[$label cget -text] ne $text} { $label configure -text $text }
    if {$text eq $body || $id in $said} return
    lappend said $id
    # With two alarms the ear needs the name too. It is in one of the two sentences.
    ztk::announce [expr {[string match "It *" $body] ? "[lindex $open $n 2]. $text" : $text}] -politeness assertive
}

# What a banner at this place would hide: 4 for each vessel and 1 for the boat, which
# each alarm names
proc alarm::Hides {box data} {
    variable free
    lassign $box x0 y0 x1 y1
    set n 0
    foreach {key at} $data {
        if {$key ni {vessel boat}} continue
        lassign $at x y
        if {$x > $x0 - $free && $x < $x1 + $free && $y > $y0 - $free && $y < $y1 + $free} { incr n [expr {$key eq "vessel" ? 4 : 1}] }
    }
    return $n
}

# A mouse that lies still for five looks was left there, and holds nothing. A finger
# holds as long as it is there.
proc alarm::Held {} {
    variable rests
    variable finger
    set at [winfo pointerxy .]
    if {$at ne [lindex $rests 0]} { set rests [list $at 0] } else { lset rests 1 [expr {[lindex $rests 1] + 1}] }
    expr {[string match .alert* [winfo containing {*}$at]] && ($finger || [lindex $rests 1] < 5)}
}

proc alarm::Make {rows} {
    variable open
    variable wheres
    variable said
    foreach id [dict keys $wheres] { if {[lsearch -exact -index 0 $open $id] < 0} { dict unset wheres $id } }
    set said [lmap id $said { if {[lsearch -exact -index 0 $open $id] < 0} continue; set id }]
    destroy .alert
    frame .alert -pady 4
    ztk::class .alert add alert
    if {[Bad]} { ztk::class .alert add alarm }
    set n 0
    foreach a [lrange $open 0 $rows-1] {
        lassign $a id severity title body ended place
        if {$ended} { set severity notice }
        set row .alert.r[incr n]
        frame $row
        ztk::class $row add clear
        label $row.icon -image icon-[expr {$severity in {warning notice} ? $severity : "alarm"}]
        label $row.title -text $title -justify left -anchor w
        label $row.body -text [Placed $body [expr {[dict exists $wheres $id] ? [dict get $wheres $id] : ""}]] -justify left -anchor w
        button $row.ok -text OK -command [list alarm::OK $id]
        foreach {part class} {icon alerticon title alerttitle body alertbody ok ok} { ztk::class $row.$part add $class }
        # Two of these buttons can show, so each has the title of its alarm.
        ztk::accessible $row.ok -name "OK, $title"
        ztk::accessible $row.icon -name [string totitle $severity]
        grid $row.icon -row 0 -column 0 -rowspan 2 -padx {18 12}
        grid $row.title -row 0 -column 1 -sticky w
        if {$body eq ""} { destroy $row.body }
        grid $row.ok -row 0 -column 4 -rowspan 2 -padx {8 18}
        if {$place} {
            button $row.show -image icon-next -width 24 -height 44 -command [list alarm::Show $id]
            ztk::class $row.show add show
            ztk::accessible $row.show -name "Show on the chart" -description $title
            grid $row.show -row 0 -column 3 -rowspan 2
            foreach w [list $row $row.icon $row.title $row.body] { if {[winfo exists $w]} { bind $w <ButtonRelease-1> [list alarm::Press $id %W %x %y] } }
        }
        grid columnconfigure $row 2 -weight 1
    }
    set words {}
    if {[llength $open] > $rows} { lappend words more "[expr {[llength $open] - $rows}] more" }
    if {[lsearch -exact -index 1 $open alarm] >= 0 && ![siren::works]} { lappend words mute "This device makes no sound." }
    foreach {part text} $words {
        label .alert.$part -text $text -anchor w -justify left
        ztk::class .alert.$part add alertbody alertnote
    }
}

# If the most urgent one, which is the first, is an alarm and its danger is there. Then
# the banner is red.
proc alarm::Bad {} {
    variable open
    expr {[lindex $open 0 1] eq "alarm" && ![lindex $open 0 4]}
}

# The colors of a red banner. PARTS go from the edge of the first alarm outward, so all
# from the first one that is over have the ground of the card.
proc alarm::Paint {parts side} {
    variable open
    set over 0
    foreach part $parts {
        if {[regexp {^\.alert\.r(\d+)$} $part -> n]} { set over [lindex $open $n-1 4] }
        ztk::class $part remove overend overtop
        foreach w [concat [list $part] [winfo children $part]] { ztk::class $w [expr {$over ? "remove" : "add"}] onbad }
        ztk::class $part [expr {$over ? "add" : "remove"}] over
    }
    if {!$over} return
    # Two grounds: the air between the parts is in them.
    ztk::class $part add [expr {$side eq "top" ? "overend" : "overtop"}]
    .alert configure -pady 0
    foreach part $parts {
        if {[winfo class $part] eq "Frame"} { pack configure $part -pady 0; $part configure -pady 7 } else { pack configure $part -pady 0 -ipady 6 }
    }
}

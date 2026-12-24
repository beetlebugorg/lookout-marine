# The app of test/sim/one.py. Ten times a second it writes what a person sees:
#   saw MILLISECONDS STATE LONGITUDE LATITUDE SPEED COURSE TEXT
#   ships MILLISECONDS JSON                  the list of the vessels
#   middle MILLISECONDS LONGITUDE LATITUDE   where a chart that follows the boat shows it
#   alarm MILLISECONDS JSON                  {number of the vessel, answered} of each alarm,
#                                            and the words of the banner
#   picture MILLISECONDS JSON                each fifth second, for each symbol: the number
#                                            of its vessel or 0, its place, and how many
#                                            points of the color dark, red, and violet are
#                                            there, before the bow, and behind it
# TEXT is the readout on the screen. The judge is one.py, not this.
set argv [lassign $argv last beat ships follow]
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
proc say {text} { puts $text; flush stdout }
proc bgerror {text} { say "error $text" }
wm geometry . 1024x760
start::close
set asked 0
# When the last picture began, and its symbols: {number longitude latitude course}
set drawn [clock milliseconds]
set pinned {}
set listed {}
proc Symbols {} {
    set p [lookout::boat position]
    set out {}
    if {[dict get $p state] eq "live"} {
        lappend out [list 0 [dict get $p lon] [dict get $p lat] [dict get [lindex [lookout::boat value navigation.courseOverGroundTrue] 0] value]]
    }
    concat $out $::listed
}
proc Look {} {
    if {$::follow} return
    set ::drawn [clock milliseconds]
    # The boat and the ships of the trip stay inside this. Not at the start, as a
    # new chart flies to its own place.
    lookout::chart go -76.437 38.9645 -scale 40000 -ease 0
    set ::pinned [Symbols]
    foreach s $::pinned {
        lassign $s id lon lat course
        set a [expr {$course * acos(-1) / 180}]
        # 500 m before the bow, and 500 m behind it
        foreach {name d} {at 0 bow .0045 stern -.0045} {
            lookout::chart pin $name$id [expr {$lon + $d * sin($a) / cos($lat * acos(-1) / 180)}] [expr {$lat + $d * cos($a)}]
        }
    }
}
proc Picture {} {
    set pins [lookout::chart pins]
    image create photo picture -data [ztk::snapshot .chart]
    set by [expr {[image width picture] / double([winfo width .chart])}]
    set out {}
    foreach s $::pinned {
        # A symbol that moved in this time says nothing.
        if {$s ni [Symbols]} continue
        lassign $s id lon lat
        # On a busy computer the chart has not placed each pin yet.
        if {![dict exists $pins stern$id]} continue
        set counts {}
        foreach name {at bow stern} {
            set n {dark 0 red 0 violet 0}
            lassign [dict get $pins $name$id] x y
            # A bar or an alarm over it hides it from a person too.
            set free 1
            foreach {i j} {-6 -6 6 -6 -6 6 6 6} {
                if {![string match .chart* [winfo containing [expr {[winfo rootx .chart] + round($x + $i)}] [expr {[winfo rooty .chart] + round($y + $j)}]]]} { set free 0 }
            }
            if {!$free} continue
            if {$x < 5 || $y < 5 || $x > [winfo width .chart] - 6 || $y > [winfo height .chart] - 6} continue
            for {set i -4} {$i <= 4} {incr i} { for {set j -4} {$j <= 4} {incr j} {
                lassign [picture get [expr {round(($x + $i) * $by)}] [expr {round(($y + $j) * $by)}]] r g b
                if {$r < 70 && $g < 70 && $b < 80} { dict incr n dark }
                if {$r > 170 && $g < 110 && $b < 110} { dict incr n red }
                if {$r > 90 && $r < 190 && $g < 110 && $b > 120} { dict incr n violet }
            } }
            lappend counts {*}[dict values $n]
        }
        lappend out [list $id $lon $lat {*}$counts]
    }
    image delete picture
    set ::pinned {}
    if {$out ne ""} { say "picture [clock milliseconds] [json $out]" }
}
# Where the chart shows a boat that it follows: in the middle, at three quarters of
# the height (src/root.zig, anchor). The world has 256 points at zoom 0.
proc Followed {} {
    lassign [lookout::chart view] lon lat zoom
    set pi [expr {acos(-1)}]
    set y [expr {log(tan($pi / 4 + $lat * $pi / 360)) - 2 * $pi * 0.25 * [winfo height .chart] / (256 * 2 ** $zoom)}]
    list $lon [expr {(2 * atan(exp($y)) - $pi / 2) * 180 / $pi}]
}
proc look {} {
    if {$::follow} {
        if {$::follow == 1 && [dict get [lookout::boat position] state] eq "live"} {
            set ::follow 2
            lookout::chart go -76.437 38.9645 -scale 5000 -ease 0
            lookout::chart follow 1
        }
        if {[lookout::chart follow] eq "on"} { say "middle [clock milliseconds] [Followed]" }
        # The rest ten times a second
        if {[incr ::looks] % 5} return
    }
    set p [lookout::boat position]
    set at {- -}
    if {[dict exists $p lon]} { set at [list [dict get $p lon] [dict get $p lat]] }
    set text [expr {$hud::fix ne "" && [winfo exists $hud::fix.value] ? [$hud::fix.value cget -text] : ""}]
    set way [lmap v [lookout::boat value navigation.speedOverGround navigation.courseOverGroundTrue] {
        expr {[dict get $v state] eq "live" ? [dict get $v value] : "-"}
    }]
    say "saw [clock milliseconds] [dict get $p state] $at $way [string map {\n " "} $text]"
    if {[clock milliseconds] - $::drawn >= 5000} Look
    if {$::pinned ne "" && [clock milliseconds] - $::drawn >= 150} Picture
    # Once a second, as the page of the vessels does. More costs a whole processor.
    if {$::ships && [clock milliseconds] - $::asked >= 1000} {
        set ::asked [clock milliseconds]
        ::lookout::table open org.beetlebug.ais targets 1
        ::lookout::table rows org.beetlebug.ais targets -command listed
    }
    set alarms [lmap a [::lookout::alert list] { list [dict get $a body] [dict get $a acknowledged] }]
    say "alarm [clock milliseconds] [json $alarms] [json [list [words .alert]]]"
}
# A list of lists as JSON
proc json {rows} {
    return "\[[join [lmap r $rows { set _ "\[[join [lmap v $r { set _ "\"[string map {\\ \\\\ \" \\\" \n " "} $v]\"" }] ,]\]" }] ,]\]"
}
proc listed {status rows args} {
    if {$status ne "ok"} return
    set ::listed {}
    foreach r $rows {
        set id [lindex [dict get $r cells] 1]
        # The course is on the card of a ship, and not in the list.
        lookout::pick symbol -id org.beetlebug.ais/t$id -command [list carded $id]
        if {[info exists ::courses($id)]} { lappend ::listed [list $id {*}[dict get $r at] $::courses($id)] }
    }
    say "ships [clock milliseconds] [json [lmap r $rows { concat [dict get $r at] [lrange [dict get $r cells] 1 end] }]]"
}
proc carded {id status card args} {
    foreach row [expr {$status eq "ok" && $card ne "" ? [dict get $card rows] : ""}] {
        if {[lindex $row 0] eq "COG" && [regexp {[0-9.]+} [lindex $row 1] course]} { set ::courses($id) $course }
    }
}
# What a person can read in a part of the window
proc words {w} {
    if {![winfo exists $w] || ![winfo ismapped $w]} return
    set out {}
    if {[winfo class $w] eq "Label"} { lappend out {*}[$w cget -text] }
    foreach child [winfo children $w] { lappend out {*}[words $child] }
    return $out
}
# In a procedure, as a loop at the top of a script does not wait in ztk beta 28
if {$beat} { set beats [socket 127.0.0.1 $beat] }
proc watch {last} {
    set begin [clock milliseconds]
    while {[clock milliseconds] - $begin < $last * 1000} {
        # With no window the timers of the app do not wait for the clock: each wait
        # moves them on at once. So one.py gives the beat, and each beat is one wait
        # of the same length. An "update" alone would never fire a timer.
        if {$::beat && [gets $::beats line] < 0} break
        after [expr {$::follow ? 20 : 100}] {set ::tick 1}
        vwait ::tick
        look
    }
}
watch $last
say "end [clock milliseconds]"
exit

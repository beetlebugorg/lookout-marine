# Goes through the list of the interactions in the true app and writes, for each
# one, what the recorder found and six pictures of it. test/smooth/walk.sh runs this.
#
#     lookout test/smooth/walk.tcl SIZE FOLDER ?-window? ?-numbers? ?-near=FILE? ?NAME ...?
#
# With -numbers it makes no pictures, which takes half the time. While FILE exists, the
# vessel of the server comes near and raises an alarm: only alarm-ok wants one. An alarm
# that comes while a page opens makes the page lower, and each run is another one.
set argv [lassign $argv size out]
# The word -window says that the window is a true one (walk.sh gives it).
set window_true [expr {"-window" in $argv}]
set numbers [expr {"-numbers" in $argv}]
set only [lsearch -all -inline -not -regexp $argv {^-(window|numbers|near=.*)$}]
set near [string range [lsearch -inline $argv -near=*] 6 end]
set argv ""
set here [file dirname [file normalize [info script]]]
# With no display `after` runs much faster than the clock: what the app does each five
# seconds then comes some 60 times in one second, and its work takes the time of the
# pictures. So the timers of half a second and more wait by the clock. All names are in a
# namespace of their own, as the app has short names such as `soon`.
if {!$window_true} {
    namespace eval byclock { variable waits {} count 0 }
    rename after byclock::after
    proc after {what args} {
        upvar #0 byclock::waits waits
        set script [expr {[llength $args] == 1 ? [lindex $args 0] : [concat {*}$args]}]
        if {[string is integer -strict $what] && $what >= 500 && [llength $args]} {
            set id byclock#[incr byclock::count]
            byclock::Wait $id [expr {[clock milliseconds] + $what}] $script
            return $id
        }
        if {$what eq "cancel"} {
            # By its name, or by its script
            dict for {id one} $waits {
                if {$id eq $script || [lindex $one 1] eq $script} {
                    byclock::after cancel [lindex $one 0]
                    dict unset waits $id
                    return
                }
            }
        }
        uplevel 1 [list ::byclock::after $what {*}$args]
    }
    proc byclock::Wait {id at script} {
        variable waits
        set left [expr {max(1, $at - [clock milliseconds])}]
        dict set waits $id [list [::byclock::after $left [list ::byclock::Ring $id $at]] $script]
    }
    proc byclock::Ring {id at} {
        variable waits
        set script [lindex [dict get $waits $id] 1]
        if {[clock milliseconds] < $at} { Wait $id $at $script; return }
        dict unset waits $id
        uplevel #0 $script
    }
}
source [file join $here ../../app/main.tcl]
source [file join $here smooth.tcl]
# On a slow computer the app leaves some motions out (motion::Measure). The report
# judges the motions, so here they are always on: else a busy runner gives another
# report than a free one.
proc motion::Measure {args} {}
set ::motion::slow 0
# With no display the pictures do not come at the beat of the clock.
if {!$window_true} { set ::motion::pictures 0 }
# With no display `after` runs much faster than the clock, so the cross of a small
# screen would be gone in a moment and not after its four seconds.
proc hud::Tired {} {}
wm minsize . 1 1
wm geometry . $size
file mkdir $out

proc wait {ms} { smooth::wait $ms }
# The widget that a person means with WORDS: a path, or the words on a control
proc control {words} {
    if {[string index $words 0] eq "."} { return $words }
    foreach row [ztk::tree .] {
        lassign $row w class - - - - mapped
        if {!$mapped} continue
        foreach option {-text -label} { if {![catch { $w cget $option } text] && $text eq $words} { return $w } }
        if {![catch { ztk::accessible $w -name } name] && $name eq $words} { return $w }
    }
    error "no control with the words \"$words\""
}
# A finger on it, as test/drive.tcl does it
proc press {words} {
    set w [control $words]
    update idletasks
    set x [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}]
    set y [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}]
    ztk::inject . touch down 0 $x $y
    ztk::inject . touch up 0 $x $y
}
# The control number N of the open page, from its top: its rows have no fixed names
proc inpage {n} {
    set all {}
    foreach row [ztk::tree .page.view] {
        lassign $row w class - - - - mapped
        if {$mapped && $class in {Button Checkbutton}} { lappend all $w }
    }
    if {$n > [llength $all]} { error "the page has [llength $all] controls, and not $n" }
    lindex $all $n-1
}
# If the part W shows a number of the chart or the boat. PATTERNS is the last word of `act`.
proc theirs {patterns w} {
    foreach p $patterns { if {[string match $p $w]} { return 1 } }
    return 0
}
proc gone {} {
    if {$::near ne "" && [file exists $::near]} { file delete $::near; wait 1500; catch { press OK }; wait 1500 }
    if {[winfo exists .page]} { page::close; wait 600 }
    if {[here::shown]} { goto::close; wait 600 }
}
# A short touch at a place of the window
proc finger {x y} {
    lassign [list [expr {round($x)}] [expr {round($y)}]] x y
    ztk::inject . touch down 0 $x $y
    ztk::inject . touch up 0 $x $y
}
# A finger on another place of the chart brings that place under the cross. An alarm
# is answered first, as no finger reaches the chart under it, and the first touch of a
# screen at rest only wakes it.
proc aside {} {
    pick::close
    foreach try {1 2 3 4} {
        if {![catch { press OK }]} { wait 1500 }
        lassign [hud::Middle] x y
        finger [expr {$x - 60}] [expr {$y + 60}]
        wait 1200
        if {$::hud::shown && ![winfo exists .report]} return
    }
    error "a finger touched the chart, and the cross is not there"
}
# Waits until the button with the word WANT is there. A press on OTHER brings it, and the
# word on the button changes a moment after the colors.
proc offers {want other} {
    foreach try {1 2 3} {
        set end [expr {[clock milliseconds] + 5000}]
        while {[clock milliseconds] < $end} { if {![catch { control $want }]} { wait 300; return }; wait 100; if {![catch { control $other }] && [clock milliseconds] > $end - 2000} break }
        catch { press $other }
    }
    error "no button $want"
}
# Waits for an alarm, MS at most
proc alarm {ms} {
    if {$::near ne ""} { close [open $::near w] }
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end && [catch { control OK }]} { wait 100 }
}
proc picture {file} {
    update
    set f [open $file wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f
}

set acts {}
proc act {name words before do {ms 900} {chart ""}} { lappend ::acts [list $name $words $before $do $ms $chart] }
source [file join $here list.tcl]

splash::done
# The numbers of the boat and the first alarm come in this time.
wait 4000
if {[winfo exists .start]} { .start.look invoke; wait 800 }

set report [open [file join $out found.tsv] w]
foreach a $acts {
    lassign $a name words before do ms chart
    if {[llength $only] && $name ni $only} continue
    # When the app stops here, walk.sh says in which interaction.
    set f [open [file join $out now.txt] w]; puts $f $name; close $f
    # First the numbers, with nothing else that takes time.
    if {[catch { uplevel #0 $before; wait 300 } why]} { puts $report "$name\t$words\tnot tried\t$why"; puts "$name: not tried: $why"; continue }
    smooth::start
    wait 120
    if {[catch { uplevel #0 $do } why]} { smooth::stop; puts $report "$name\t$words\tnot tried\t$why"; puts "$name: not tried: $why"; continue }
    wait $ms
    set got [smooth::stop]
    # A part that shows a number of the chart changes with the chart, and the chart has
    # its own time.
    set found [lmap f [smooth::judge [dict get $got looks]] { if {[theirs $chart [lindex $f 2]]} continue; set f }]
    # The beat of the pictures has a meaning only with a true window.
    if {$window_true} {
        foreach f [smooth::beat [dict get $got looks] [dict get $got times]] { if {[theirs $chart [lindex $f 2]]} continue; lappend found $f }
    }
    lassign [smooth::pictures [dict get $got frames]] count longest
    puts $report "$name\t$words\tpictures\t$count\t$longest"
    foreach f $found { puts $report "$name\t$words\t[join $f \t]" }
    dict for {key all} [smooth::ways [dict get $got looks]] { if {[theirs $chart [lindex $key 0]]} continue; foreach way $all { puts $report "$name\t$words\tway\t[join $key \t]\t[join [lmap s $way { join $s , }] { }]" } }
    puts "$name: [llength $found] not even, $count pictures, the longest [format %.1f $longest] ms"
    if {$numbers} continue
    # Then the same again for the eye: a picture takes long, so this run has no numbers.
    catch { uplevel #0 $before; wait 300 }
    picture [file join $out $name-0.png]
    catch { uplevel #0 $do }
    set n 0
    foreach at {30 80 160 300 800} { wait [expr {$at - [expr {$n ? [lindex {30 80 160 300 800} $n-1] : 0}]}]; picture [file join $out $name-[incr n].png] }
}
close $report
exit 0

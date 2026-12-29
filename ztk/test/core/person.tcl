# test/core/person.py runs this: one start of Lookout with a person who does the
# steps of NAME below, and then stops, or loses the app at once.
lassign $argv step cells folder seed count end
set argv ""
source [file join [file dirname [file normalize [info script]]] ../../app/main.tcl]
source [file join [file dirname [file normalize [info script]]] ../drive.tcl]

namespace eval person {
    variable step $::step cells $::cells folder $::folder seed $::seed count $::count end $::end
}
proc chart::choose {} { chart::Add [list $::person::cells] }

# Timers of the app and answers of the core come only while something waits.
proc person::Beat {{ms 20}} {
    set until [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $until} { set ::tick 0; after 5 {set ::tick 1}; vwait ::tick }
}
rename drive::Settle drive::Settle0
proc drive::Settle {} { person::Beat; Settle0 }
proc person::Until {condition} {
    set until [expr {[clock milliseconds] + 60000}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $until} { error "a minute, and still not: $condition" }
        Beat
    }
}
proc person::Say {what value} { puts "$what\t$value" }
proc person::At {} { expr {[winfo exists .start] ? "Start" : [page::at]} }
proc person::Can {text} {
    foreach w [drive::Widgets .] {
        if {[winfo class $w] eq "Button" && [winfo ismapped $w] && [$w cget -text] eq $text} { return [expr {[$w cget -state] ne "disabled"}] }
    }
    return 0
}
proc person::Feet {} { expr {[settings::get depth-unit] eq "feet"} }
proc person::Draft {text} { drive::fill "Draft in [settings::get depth-unit]" $text }
proc person::Enter {} { focus -force [depths::Field]; ztk::inject . key Return; drive::Settle }

# The water of the boat that this device has, in the depths of its chart. The rule
# is that of the page: the draft and the water under the keel, in whole units.
proc person::Depths {when} {
    set boat [::lookout::mariner boat]
    if {$boat eq ""} return
    set need [expr {[lindex $boat 0] + [lindex $boat 1]}]
    foreach {name word} {safety-depth "bold depths up to" safety-contour "the safety line at"} {
        if {[settings::get $name] < $need - 1e-3} { Say BAD "$when: a boat of {$boat} needs [format %.2f $need] m, and the chart has $word [format %.2f [settings::get $name]] m" }
    }
}

# ---- The steps

# The list of the charts, a boat of 1.8 m, and the end of the setup
proc person::setup {} {
    drive::click "Open charts on this device"
    Until {[::lookout::library charts] ne "" && [dict get [::lookout::library progress] state] ni {reading working}}
    drive::click "Go on"
    Beat 500
    Draft 1.8
    drive::click "Go on"
    Beat 800
}
# A larger boat. The runner stops the app at a write of settings.json after WATCH.
proc person::larger {} {
    page::open Boat
    Beat 500
    Draft 5.5
    Beat 300
    puts WATCH
    Beat 200
    Enter
    Beat 3000
}
proc person::look {} {
    Beat 300
    Depths "after the next start"
    if {[winfo exists .note]} { Say NOTE [join [split [.note.text cget -text] \n]] }
}

# 1 m under the keel, and then a change to feet
proc person::unit {} {
    page::open Boat
    Beat 500
    drive::click "1 m"
    Beat 300
    Depths "in meters"
    drive::click Feet
    Beat 500
    Depths "in feet"
}

# A folder with some charts. The app ends when COUNT of them are ready.
proc person::folder {} {
    drive::click "Open charts on this device"
    Until {[dict get [::lookout::library progress] done] >= $::person::count}
}
# The next start: the other charts are made, or a word on the chart says so.
#: test library.go-on-1 {after a hard stop with three of eight charts, the next start makes the rest by itself}
proc person::rest {} {
    Beat 3000
    if {[At] eq "Start"} { drive::click [.start.look cget -text] }
    Beat 1000
    set files 0
    foreach s [::lookout::library list] { incr files [dict get $s unprepared] }
    set state [dict get [::lookout::library progress] state]
    if {$files && $state ni {reading working} && ![string match "*not ready*" [drive::names]]} {
        Say BAD "$files charts of the person are not there, the work on them is \"$state\", and the screen does not say it"
    }
}

# A person who comes from 0.3.0: the marks, one more, and nothing else
proc person::old {} {
    variable marks ""
    ::lookout::marker list -command {apply {{status value} { set ::person::marks $value }}}
    Until {$::person::marks ne ""}
    Say MARKS [llength $marks]
    variable new ""
    ::lookout::marker add -76.45 38.95 -command {apply {{status value} { set ::person::new $value }}}
    Until {$::person::new ne ""}
    Say NEW $new
}

# COUNT steps of a person who types nonsense and goes back and forth. The model has
# the draft that this person last gave with a clear end: Enter, a button, or Back.
proc person::Any {list} { lindex $list [expr {int(rand() * [llength $list])}] }
proc person::Meant {text} {
    set text [string map {, .} [string trim $text]]
    if {![regexp {^([0-9]+\.?[0-9]*|\.[0-9]+)$} $text]} return
    scan $text %f x
    set x [expr {$x * ([Feet] ? 0.3048 : 1)}]
    if {$x > 0 && $x <= 30.0001} { return $x }
}
proc person::Compare {when model} {
    set bad {}
    set boat [::lookout::mariner boat]
    dict with model {
        if {($boat eq "") != ($draft eq "") || ($boat ne "" && abs([lindex $boat 0] - $draft) > 1e-3)} { lappend bad "the boat is {$boat}, and the person gave \"$draft\"" }
        if {$boat ne "" && abs([lindex $boat 1] - $water) > 0.02} { lappend bad "[lindex $boat 1] m under the keel, and the person chose $water m" }
        if {[settings::get depth-unit] ne $unit} { lappend bad "the unit is [settings::get depth-unit], and the person chose $unit" }
        if {[::lookout::setup done] != $done} { lappend bad "setup done is [::lookout::setup done], and must be $done" }
    }
    foreach what {list charts} { if {[llength [::lookout::library $what]] > 1} { lappend bad "a chart is there twice: [::lookout::library $what]" } }
    return $bad
}
proc person::Done {} {
    variable model
    variable fresh
    if {[At] eq "Boat" && $fresh} {
        set x [Meant [[depths::Field] get]]
        if {$x ne ""} { dict set model draft $x }
    }
    set fresh 0
}
proc person::walk {} {
    variable model
    variable folder
    variable fresh 0
    expr {srand($::person::seed)}
    set models {{draft {} water 0.6 unit meters done 0}}
    set file $folder/model
    if {[file exists $file]} { set f [open $file]; set models [split [string trim [read $f]] \n]; close $f }
    # What a person did in the last moment before a hard stop can be on the disk or not.
    set all [lmap m $models { Compare "at the start" $m }]
    set n [lsearch -exact $all {}]
    if {$n < 0} { foreach b [lindex $all end] { Say BAD "at the start: $b" }; set n end }
    set model [lindex $models $n]
    if {[winfo exists .start] == [::lookout::setup done]} { Say BAD "setup done is [::lookout::setup done], and the first page is [expr {[winfo exists .start] ? {} : {not }}]there" }
    if {[::lookout::setup done]} { page::open Boat; Beat 300 }
    set walk {}
    for {set n 0} {$n < $::person::count} {incr n} {
        switch [At] {
            Start { set can device }
            Charts { set can {go go again back later} }
            Boat { set can {type type type nonsense slow enter feet meters water go go back later} }
            Preparing { set can back }
            "" { page::open Boat; Beat 300; set can {type nonsense enter feet} }
        }
        set did [Any $can]
        if {$did eq "later" && rand() < .7} continue
        set before $model
        switch $did {
            device { drive::click "Open charts on this device" }
            again { chart::Add [list $::person::cells] }
            go {
                if {![Can "Go on"]} continue
                Done
                drive::click "Go on"
                Beat 100
                if {[At] eq ""} { dict set model done 1 }
            }
            back { if {![drive::sees Back]} continue; Done; drive::click Back }
            later { if {![drive::sees Later]} continue; set fresh 0; drive::click Later; dict set model done 1 }
            enter { Done; Enter }
            feet - meters {
                Done
                drive::click [string totitle $did]
                dict set model unit $did
            }
            water {
                set x [Any [dict get [depths::Plan] clearances]]
                Done
                depths::Keep $x
                dict set model water [format %.6f $x]
                append did " $x"
            }
            type - nonsense {
                set text [Any [expr {$did eq "type" ? {1.8 1,8 2 2.5 12 " 3 " 0.9 5.5 .7 29} : {1.8m -1 0 abc 999 "" 1..2 1e1 "6 ft" 1/2 nan}}]]
                Draft $text
                set fresh 1
                append did " \"$text\""
            }
            slow {
                focus -force [depths::Field]
                ztk::inject . key End
                for {set k [expr {int(rand() * 4)}]} {$k >= 0} {incr k -1} { ztk::inject . key BackSpace; drive::Settle }
                set fresh 1
            }
        }
        lappend walk $did
        set f [open $file w]
        puts $f $before
        puts $f $model
        close $f
        Beat [expr {$did in {device go back later} ? 450 : 30}]
        if {!$fresh} { foreach b [Compare "" $model] { Say BAD "after [join $walk {, }]: $b" } }
    }
    Say WALK [join $walk {, }]
}

splash::done
person::Until {![winfo exists .splash]}
person::Beat 300
if {[catch { person::$step } why options]} { person::Say BAD "the steps ended: [dict get $options -errorinfo]" }
# The runner stops the app at this word, in the middle of what it does.
if {$person::end eq "kill"} { puts STOP; while 1 {} }
exit

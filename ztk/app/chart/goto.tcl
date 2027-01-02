# Three small panels: go to a position that a person types, show the chart at a
# scale, and give a marker another name.
#
#   goto::place ?PART?   asks for the position. It rises out of the PART of the bar, which is
#                        the button "Go to", or the position (.bar.fix). It has
#                        rows for the boat and for the position in the bar
#   goto::shown          1 while `place` is open
#   goto::scale          asks for the scale
#   goto::name ID NAME   asks for the new name of the marker ID
#   goto::close
#
# The core reads both texts (lookout::parse), so each form that worked in the
# old apps works here. A wrong text says so and moves nothing.

namespace eval goto {
    # position, scale, or name
    variable kind ""
    variable text ""
    # A person pressed Go with a wrong text, so the panel says what is wrong.
    variable wrong 0
    # The part of the bar that it rises out of, or "" for the scale
    variable bar ""
    variable scales {Berthing 2000 Harbor 12000 Approach 50000 Coastal 150000 General 700000}
}

proc goto::place {{from .bar.goto}} {
    set at [here::Now]
    Make position "Go to a place" Position "Close the place"
    variable bar $from
    # "Go" stands beside the field, so an open keyboard covers none of the two, and no row moves
    # when somebody writes.
    button .goto.go -text Go -command goto::Go
    ztk::class .goto.go add main
    grid columnconfigure .goto {0 1 2 3 4 5} -weight 0 -uniform "" -minsize 0
    grid columnconfigure .goto 0 -weight 1
    grid columnconfigure .goto 5 -minsize 80
    grid configure .goto.text -columnspan 5 -padx {19 8}
    grid .goto.go -row 1 -column 5 -sticky nsew -padx {0 19}
    grid configure .goto.sub -pady {1 15}
    grid configure .goto.title -padx {19 0}
    set rows {}
    ztk::class .goto add docked
    if {$at ne ""} {
        set boat [::lookout::boat position]
        if {$::hud::where ne "" && [dict get $boat state] eq "live"} { lappend rows boat "Where the boat is" [::lookout::format position [dict get $boat lon] [dict get $boat lat]] {::lookout::chart follow 1} }
        lappend rows copy "Copy this position" [lindex $at 0] [list chart::CopyText [lindex $at 0]] send "Send this position" "Or show it to the camera of a phone" [list here::show $at]
    }
    if {[commands::can fit]} { lappend rows fit [commands::text fit] "" {commands::run fit} }
    set row 4
    foreach {id name sub command} $rows {
        set b [button .goto.$id -text $name -anchor w -command "goto::close; $command"]
        foreach class {way place} { ztk::class $b add $class }
        ztk::accessible $b -name $name -description $sub
        grid $b -row [incr row] -column 0 -columnspan 6 -sticky ew -padx 2 -pady {0 8}
    }
    Show
}
# The button in the bar
proc goto::Pressed {} {
    variable bar
    if {![change::free]} return
    if {[shown] && $bar eq ".bar.goto"} close else place
}
proc goto::shown {} { variable kind; expr {$kind eq "position" && [motion::here .goto]} }

proc goto::scale {{from ""}} {
    variable scales
    Make scale "Scale of the chart" Scale "Close the scale"
    # From the bar it stands above the scale there, and else at the top.
    variable bar $from
    if {$from ne ""} { ztk::class .goto add docked }
    # Three in the first line, and two in the second one. Larger words have two in
    # each line.
    set three [expr {[font measure [letters 15 bold] Approach] < 84}]
    frame .goto.scales
    ztk::class .goto.scales add clear
    grid .goto.scales -row 3 -column 0 -columnspan 6 -sticky ew -padx 15 -pady {11 4}
    grid columnconfigure .goto.scales {0 1 2 3 4 5} -weight 1 -uniform sixth
    set i 0
    foreach {name n} $scales {
        set b [button .goto.scales.b$n -width 1 -text "$name\n[::lookout::format scale $n]" -command [list goto::To $n]]
        ztk::class $b add press two
        ztk::accessible $b -name "$name, [::lookout::format scale $n]"
        set wide [expr {$three && $i < 3 ? 2 : !$three && $i == 4 ? 6 : 3}]
        set line [expr {$three ? 3 : 2}]
        grid $b -row [expr {$i / $line}] -column [expr {$i % $line * $wide}] -columnspan $wide -sticky ew -padx 4 -pady 4
        incr i
    }
    grid [button .goto.go -text Show -command goto::Go] -row 5 -column 0 -columnspan 6 -sticky ew -padx 19 -pady {0 19}
    ztk::class .goto.go add main
    Show
}

proc goto::name {id name} {
    variable text
    variable marker $id
    Make name "Name of the marker" Name "Close the name"
    set text $name
    grid [button .goto.go -text Save -command goto::Go] -row 3 -column 0 -columnspan 6 -sticky ew -padx 19 -pady {15 19}
    ztk::class .goto.go add main
    Show
    # The first letter that a person writes replaces the old name.
    .goto.text selection range 0 end
    .goto.text icursor end
}

proc goto::close {} {
    if {[motion::here .goto]} { motion::out .goto; focus .chart; variable bar ""; hud::Lit 0; choose::Lit 0; scales::Lit 0 }
}

proc goto::Make {what title field shut} {
    variable kind $what
    variable text ""
    variable wrong 0
    variable bar ""
    # One panel at a time
    screen::Alone .goto
    motion::end .goto
    destroy .goto
    set w .goto
    frame $w
    ztk::class $w add card
    label $w.title -text $title -wraplength [expr {min(262, [winfo width .] - 118)}] -justify left
    button $w.close -image icon-close -width 44 -height 44 -command goto::close
    ztk::accessible $w.close -name $shut
    entry $w.text -textvariable ::goto::text
    ztk::accessible $w.text -name $field
    # The keyboard for a finger: a scale needs the digits alone. ztk remembers
    # the kind by the name of the field, so the position says its own too.
    ztk::keyboard field $w.text -inputtype [dict get {scale number position position name text} $what]
    label $w.sub -justify left -anchor w
    foreach {part class} {title title text field sub sub} { ztk::class $w.$part add $class }
    # The cross ends where the field and the buttons end, and it has free room below it.
    grid $w.title -row 0 -column 0 -columnspan 5 -sticky w -padx {19 8} -pady {15 8}
    grid $w.close -row 0 -column 5 -sticky ne -padx {0 19} -pady {15 8}
    grid $w.text -row 1 -column 0 -columnspan 6 -sticky ew -padx 19
    grid $w.sub -row 2 -column 0 -columnspan 6 -sticky w -padx 19 -pady {1 0}
    grid columnconfigure $w {0 1 2 3 4 5} -weight 1 -uniform sixth
    bind $w.text <Return> goto::Go
    bind $w.text <KP_Enter> goto::Go
    bind $w.text <Escape> { goto::close; break }
}

# A person writes again, so the text is not wrong yet.
proc goto::Typed {args} {
    variable wrong 0
    if {[winfo exists .goto.sub]} { Read; if {[shown]} screen::layout }
}
trace add variable ::goto::text write goto::Typed

proc goto::Show {} {
    Read
    screen::layout
    # On a phone the keyboard would cover the rows, so it comes with a press on the field.
    variable bar
    if {$bar ne ".bar.fix" || !$::app::finger} { focus .goto.text }
}

# What the text means, before a person presses Go.
proc goto::Read {} {
    variable kind
    variable text
    variable wrong
    if {$kind eq "name"} {
        # The core cuts the name there, and an empty one keeps the old name.
        set got [string range [string trim $text] 0 31]
        .goto.sub configure -text [expr {[string length [string trim $text]] > 32 ? "The name will be \u201c$got\u201d" : "Up to 32 letters"}]
        return $got
    }
    set got [expr {[string trim $text] eq "" ? "" : [::lookout::parse $kind $text]}]
    if {$kind eq "position"} {
        set line "Such as 38 58.3 N 76 27.7 W\nor 38.9717, -76.4617"
        if {$got ne ""} {
            set line [::lookout::format position {*}$got]
            set boat [::lookout::boat position]
            if {[dict get $boat state] eq "live"} {
                lassign [hud::Range [dict get $boat lon] [dict get $boat lat] {*}$got] meters degrees
                append line "\n[hud::Miles $meters] from the boat, [expr {round($degrees) % 360}]°"
            }
        } elseif {$wrong} { set line "This is not a position. $line" }
    } else {
        set line "Such as 25,000 or 1:25k"
        if {$got ne ""} { set line "[::lookout::format scale $got] [::lookout::format band $got]" } elseif {$wrong} { set line "This is not a scale. $line" }
    }
    .goto.sub configure -text $line
    ztk::class .goto.sub [expr {$wrong && $got eq "" ? "add" : "remove"}] warn
    return $got
}

proc goto::Go {} {
    variable kind
    variable wrong 1
    set got [Read]
    if {$kind eq "name"} {
        variable marker
        if {$got ne ""} { ::lookout::marker rename $marker $got -command chart::Marked }
        close
        return
    }
    if {$got eq ""} { screen::layout; return }
    if {$kind eq "scale"} { To $got; return }
    motion::go {*}$got
    close
}

# The turn of the chart stays, and the place under the cross, or in the middle.
proc goto::To {n} {
    set now [::lookout::chart scale]
    if {$now > 0} { hud::Zoom [expr {log($now / double($n)) / log(2)}] }
    close
}

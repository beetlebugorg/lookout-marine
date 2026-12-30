# Drives a window of ztk as a person does, for the tests of `ztk test`.
#
# A test names a control by the name that a person reads or hears: the name of
# ztk::accessible, else its text. Each input goes through ztk::inject, so the hit
# test, the focus, and the grab are the real ones. A control that a person cannot
# reach (hidden, covered, outside the window, or disabled) is an error.
#
#   drive::device phone|phone-wide|tablet|computer   size and kind of input
#   drive::sees NAME              1 when a person can see it
#   drive::find NAME ?-role R? ?-in PATH?            its widget path
#   drive::click NAME ?...?       a click, or a tap on a touch device
#   drive::fill NAME TEXT         replace the text of a field
#   drive::choose NAME LABEL      open the menu of a button, and take a line
#   drive::drag NAME DX DY        drag from the middle of a control
#   drive::pinch NAME FACTOR      two fingers: a factor above 1 spreads them
#   drive::wheel NAME DELTA       the wheel: 120 is one step up
#   drive::key KEYSYM ?STATE?
#   drive::until EXPR ?MS?        wait until EXPR is true
#   drive::frames ?MS?            the frames that an idle window draws
#   drive::color NAME ?X Y?       the color of a pixel, as RRGGBB
#   drive::small ?POINTS?         the controls that are too small for a finger
#   drive::unnamed                the controls with no name
#   drive::names                  each name that a person can see
#   drive::reset                  an empty window

namespace eval drive {
    variable touch 0
    # The errors of commands and bindings of the app.
    variable errors {}
    # The controls that a person uses, by the role that a screen reader says.
    variable controls {button {check box} {radio button} {text field} {text area} slider {combo box}
        {menu button} {pop-up button} {spin box} switch link}
    variable sizes {phone {390 844 1} phone-wide {844 390 1} tablet {1024 768 1} computer {1280 800 0}}
}

# An error in a command of a button or in a binding does not reach the test by
# itself. drive::Settle runs what waits, and gives the first such error.
proc drive::Error {message options} { lappend ::drive::errors $message }
interp bgerror {} ::drive::Error

proc drive::Settle {} {
    variable errors
    update
    if {![llength $errors]} return
    set first [lindex $errors 0]
    set errors {}
    error "the app had an error: $first"
}

proc drive::device {name} {
    variable sizes
    variable touch
    if {![dict exists $sizes $name]} { error "no device \"$name\": must be [join [dict keys $sizes] {, }]" }
    lassign [dict get $sizes $name] w h touch
    wm geometry . ${w}x$h
    Settle
}

proc drive::reset {} {
    variable touch 0
    variable errors {}
    foreach w [winfo children .] { destroy $w }
    wm geometry . {}
    Settle
}

# An entry has no -text, and `cget -text` gives its -textvariable.
proc drive::Option {w option} {
    if {[catch { $w cget $option } value] || [lindex [$w configure $option] 0] ne $option} { return "" }
    return $value
}

# drive::Name PATH: the name that a person reads or hears.
proc drive::Name {w} {
    set name [dict get [ztk::accessible $w] -name]
    if {$name ne ""} { return $name }
    set class [winfo class $w]
    # The text of these is what a person typed, and not a name.
    if {$class ni {Entry TEntry TCombobox Spinbox TSpinbox Text}} {
        set var [Option $w -textvariable]
        if {$var ne "" && [info exists ::$var]} { return [set ::$var] }
    }
    set name [Option $w -text]
    if {$name eq ""} { set name [Option $w -label] }
    return $name
}

proc drive::Role {w} { dict get [ztk::accessible $w] -role }

# drive::Widgets ?PATH?: each widget below PATH, with no window and no menu.
proc drive::Widgets {{top .}} {
    lmap row [ztk::tree $top] {
        set w [lindex $row 0]
        if {[winfo toplevel $w] eq $w || [winfo class $w] eq "Menu"} continue
        set w
    }
}

# drive::Why PATH: why a person cannot reach the middle of the widget, or "".
proc drive::Why {w} {
    if {![winfo viewable $w]} { return "it is not shown" }
    if {[winfo width $w] < 2 || [winfo height $w] < 2} { return "it has no size" }
    set x [expr {[winfo rootx $w] + [winfo width $w] / 2}]
    set y [expr {[winfo rooty $w] + [winfo height $w] / 2}]
    set at [winfo containing $x $y]
    if {$at eq ""} { return "it is outside the window" }
    if {$at ne $w && ![string match $w.* $at]} {
        if {[string match $at.* $w]} { return "it is cut off by $at" }
        return "$at covers it"
    }
    return ""
}

proc drive::names {} {
    Settle
    set out {}
    foreach w [Widgets] {
        set name [Name $w]
        if {$name ne "" && [Why $w] eq "" && $name ni $out} { lappend out $name }
    }
    return $out
}

proc drive::sees {name} { expr {$name in [names]} }

proc drive::find {name args} {
    set in .
    set role ""
    foreach {k v} $args {
        switch -- $k {
            -in { set in $v }
            -role { set role $v }
            default { error "bad option \"$k\": must be -in or -role" }
        }
    }
    Settle
    set found {}
    set why {}
    foreach w [Widgets $in] {
        if {[Name $w] ne $name || $role ni [list "" [Role $w]]} continue
        set reason [Why $w]
        if {$reason eq ""} { lappend found $w } else { lappend why "$w: $reason" }
    }
    if {[llength $found] == 1} { return [lindex $found 0] }
    if {[llength $found]} { error "[llength $found] controls have the name \"$name\": $found. Give -role or -in" }
    if {[llength $why]} { error "a person cannot reach \"$name\" ([join $why {; }])" }
    error "no control has the name \"$name\". On the screen: [join [names] {, }]"
}

# drive::Middle PATH: {TOPLEVEL X Y} of its middle, in the window.
proc drive::Middle {w} {
    set top [winfo toplevel $w]
    list $top [expr {[winfo rootx $w] - [winfo rootx $top] + [winfo width $w] / 2}] \
        [expr {[winfo rooty $w] - [winfo rooty $top] + [winfo height $w] / 2}]
}

# drive::Use NAME ARGS: find a control that is not disabled.
proc drive::Use {name args} {
    set w [find $name {*}$args]
    if {[Option $w -state] eq "disabled" || (![catch { $w instate disabled } off] && $off)} { error "\"$name\" is disabled" }
    return $w
}

proc drive::Press {w} {
    variable touch
    lassign [Middle $w] top x y
    if {$touch} {
        ztk::inject $top touch down 0 $x $y
        ztk::inject $top touch up 0 $x $y
    } else {
        ztk::inject $top motion $x $y
        ztk::inject $top press 1 $x $y
        ztk::inject $top release 1 $x $y
    }
    Settle
}

proc drive::click {name args} { Press [Use $name {*}$args] }

proc drive::fill {name text} {
    # The label above a field has the same name.
    set w [Use $name -role "text field"]
    Press $w
    set top [winfo toplevel $w]
    ztk::inject $top key End
    ztk::inject $top key Home -state 1
    ztk::inject $top key BackSpace
    ztk::inject $top text $text
    Settle
}

proc drive::key {key {state 0}} {
    ztk::inject . key $key -state $state
    Settle
}

# The place of a posted menu is not known to a script, so the keyboard takes the line.
proc drive::choose {name label} {
    click $name
    set menu ""
    foreach row [ztk::tree .] {
        lassign $row w class
        if {$class eq "Menu" && [winfo ismapped $w]} { set menu $w }
    }
    # The menu of the app is a card of buttons.
    if {$menu eq "" && [winfo exists .menucard]} { click $label -in .menucard; return }
    if {$menu eq ""} { error "\"$name\" opens no menu" }
    set lines {}
    for {set i 0} {$i <= [$menu index end]} {incr i} {
        if {[$menu type $i] ni {separator tearoff}} { lappend lines [$menu entrycget $i -label] }
    }
    if {$label ni $lines} { $menu unpost; update; error "the menu of \"$name\" has no line \"$label\": [join $lines {, }]" }
    for {set i 0} {$i <= [llength $lines]} {incr i} {
        set on [$menu index active]
        if {$on ni {none -1 {}} && [$menu entrycget $on -label] eq $label} {
            ztk::inject . key Return
            Settle
            return
        }
        ztk::inject . key Down
        Settle
    }
    $menu unpost
    Settle
    error "the line \"$label\" of \"$name\" is disabled"
}

proc drive::drag {name dx dy} {
    variable touch
    lassign [Middle [Use $name]] top x y
    if {$touch} { ztk::inject $top touch down 0 $x $y } else {
        ztk::inject $top motion $x $y
        ztk::inject $top press 1 $x $y
    }
    foreach part {0.25 0.5 0.75 1} {
        set px [expr {$x + $dx * $part}]
        set py [expr {$y + $dy * $part}]
        if {$touch} { ztk::inject $top touch move 0 $px $py } else { ztk::inject $top motion $px $py -state 256 }
        Settle
    }
    if {$touch} { ztk::inject $top touch up 0 $px $py } else { ztk::inject $top release 1 $px $py }
    Settle
}

proc drive::pinch {name factor} {
    lassign [Middle [Use $name]] top x y
    set far [expr {$factor > 1 ? 40.0 : 40.0 / $factor}]
    ztk::inject $top touch down 0 [expr {$x - $far}] $y
    ztk::inject $top touch down 1 [expr {$x + $far}] $y
    foreach part {0.25 0.5 0.75 1} {
        set d [expr {$far * (1 + ($factor - 1) * $part)}]
        ztk::inject $top touch move 0 [expr {$x - $d}] $y
        ztk::inject $top touch move 1 [expr {$x + $d}] $y
        Settle
    }
    ztk::inject $top touch up 0 [expr {$x - $d}] $y
    ztk::inject $top touch up 1 [expr {$x + $d}] $y
    Settle
}

proc drive::wheel {name delta} {
    lassign [Middle [find $name]] top x y
    ztk::inject $top wheel $x $y $delta
    Settle
}

proc drive::Wait {ms} {
    variable waited 0
    after $ms { set ::drive::waited 1 }
    vwait ::drive::waited
}

proc drive::until {condition {ms 2000}} {
    for {set t 0} {$t <= $ms} {incr t 20} {
        Settle
        if {[uplevel 1 [list expr $condition]]} return
        Wait 20
    }
    error "after $ms ms it is still not true: $condition"
}

proc drive::frames {{ms 300}} {
    Settle
    ztk::debug trace start -kinds frame
    Wait $ms
    set n [llength [ztk::debug trace records]]
    ztk::debug trace stop
    return $n
}

proc drive::color {name {x ""} {y ""}} {
    set w [find $name]
    if {$x eq ""} { set x [expr {[winfo width $w] / 2}]; set y [expr {[winfo height $w] / 2}] }
    set shot [image create photo -data [ztk::snapshot $w]]
    try { format %02x%02x%02x {*}[lrange [$shot get $x $y] 0 2] } finally { image delete $shot }
}

# drive::Controls: the controls that a person can reach.
proc drive::Controls {} {
    variable controls
    Settle
    lmap w [Widgets] { if {[Role $w] ni $controls || [Why $w] ne ""} continue; set w }
}

proc drive::small {{points 44}} {
    lmap w [Controls] {
        if {min([winfo width $w], [winfo height $w]) >= $points} continue
        list [Name $w] [winfo width $w] [winfo height $w]
    }
}

proc drive::unnamed {} { lmap w [Controls] { if {[Name $w] ne ""} continue; set w } }

# The settings of the chart: the pages "Display", "Depths", and "Text", and the
# commands that also the page "Advanced" uses.
#
# lookout::mariner has each setting, its limits, and its default. A change is on
# the chart and in the settings file at once, so there is no button "Save".

namespace eval settings {}

page::define Display settings::Display
page::define Depths settings::Depths
page::define Text settings::Text
page::define Language settings::Languages {string cat "Language of the names"}
page::section Display settings::Scheme day
page::section Depths settings::Safety depth
page::section Text "" text

proc settings::get {name} { ::lookout::mariner get $name }
proc settings::Set {name value} { ::lookout::mariner set $name $value }

# A switch for one setting, and a choice of one
proc settings::On {text sub name} { page::on $text $sub [get $name] [list settings::Set $name] }
proc settings::Pick {text sub name choices} { page::pick $text $sub $choices [get $name] [list settings::Set $name] }

# ---- Display

proc settings::Scheme {} { string totitle [get scheme] }

proc settings::Display {} {
    online::Note
    page::head Colors
    Schemes
    page::head "How much the chart shows"
    Pick "" "" category {base Base standard Standard other All}
    page::say [dict get {
        base "Not enough to navigate. Many marks and dangers are hidden."
        standard "Right for most trips."
        other "Everything in the chart."
    } [get category]]
    On "Small details when zoomed out" "The chart can get crowded" far-out
    Size "Symbols and text" "How large they are" size
    page::head Symbols
    On "Simple symbols" "Easy to see from far away" simple-symbols
    On "Long light sectors" "Drawn to the range of the light" sectors
    page::on "Symbols along boundaries" "" [expr {[get boundaries] eq "symbolized"}] settings::Boundaries
    page::head Mouse
    page::on "Long lines at the cursor" "From the cross to the edges of the chart" [pointer::long] pointer::long
    page::head "This view"
    page::buttons {{"Scale…" {commands::run scale}} {"Add a picture…" {commands::run pictures}}}
    if {[commands::can forget]} { page::buttons {{"Remove all pictures…" {commands::run forget}}} }
    plugin::Section display
}

proc settings::Boundaries {on} { Set boundaries [expr {$on ? "symbolized" : "plain"}] }

# The three color schemes, each with a small picture of land and water
proc settings::Schemes {} {
    lassign [page::own schemes] w new
    set n 0
    foreach {key text} {day Day dusk Dusk night Night} {
        if {$new} {
            canvas $w.$key -height 56 -width 80 -highlightthickness 0 -borderwidth 0 -background [::lookout::mariner color DEPDW $key]
            foreach {token points} {LANDA {0 0 .35 0 .2 1 0 1} DEPVS {.35 0 .65 0 .5 1 .2 1}} {
                $w.$key create polygon 0 0 0 0 0 0 -outline {} -tags $token -fill [::lookout::mariner color $token $key]
                bind $w.$key <Configure> +[list settings::Stretch %W %w %h $token $points]
            }
            # The picture and its name are one tile, with one border.
            frame $w.t$key
            ztk::class $w.t$key add tile
            button $w.b$key -text $text -command [list settings::Set scheme $key]
            ztk::class $w.b$key add name
            ztk::accessible $w.$key -role image -name "$text colors"
            bind $w.$key <ButtonRelease-1> [list $w.b$key invoke]
            set side [lindex {{20 4} {12 12} {4 20}} $n]
            grid $w.t$key -row 0 -rowspan 2 -column $n -sticky nsew -padx $side -pady 8
            lassign $side left right
            set in [list [expr {$left + 3}] [expr {$right + 3}]]
            grid $w.$key -row 0 -column $n -sticky ew -padx $in -pady {11 0}
            grid $w.b$key -row 1 -column $n -sticky ew -padx $in -pady {0 11}
            raise $w.$key
            raise $w.b$key
            grid columnconfigure $w $n -weight 1 -uniform one
        }
        incr n
        set is [expr {[get scheme] eq $key}]
        foreach part [list $w.t$key $w.b$key] { ztk::class $part [expr {$is ? "add" : "remove"}] chosen }
        ztk::accessible $w.b$key -description [expr {$is ? "Chosen" : ""}]
    }
}

# Puts the points, which are parts of the size, into a canvas of W by H.
proc settings::Stretch {c w h tag points} {
    $c coords $tag [concat {*}[lmap {x y} $points { list [expr {$x * $w}] [expr {$y * $h}] }]]
}

# A size in percent. The steps are those of the core.
proc settings::Size {text sub name} {
    page::step $text $sub "[expr {round([get $name] * 100)}] %" [list settings::Step $name]
}

# One step up or down, to a whole step, inside the limits
proc settings::Step {name by} {
    set i [::lookout::mariner info $name]
    dict with i {}
    set n [expr {$value / $step}]
    set n [expr {$by > 0 ? floor($n + 1e-6) + 1 : ceil($n - 1e-6) - 1}]
    # The highest whole step that the core takes
    Limited $name [expr {min(floor($max / $step + 1e-6), max(ceil($min / $step - 1e-6), $n)) * $step + 0.0}]
}

# ---- Depths

# Shallow water ends at the safety line or before it, and deep water begins there
# or after it. The safety line takes the other two with it. They never move the
# safety line.
proc settings::Limited {name value} {
    switch $name {
        safety-contour {
            Set2 safety-contour $value shallow-contour [expr {min($value, [get shallow-contour])}] deep-contour [expr {max($value, [get deep-contour])}]
            return
        }
        shallow-contour { set value [expr {min($value, [get safety-contour])}] }
        deep-contour { set value [expr {max($value, [get safety-contour])}] }
    }
    Set $name $value
}
proc settings::Set2 {args} { ::lookout::mariner set {*}$args }

# Meters as text in the unit of the person. A depth that was set in the other
# unit gets one decimal.
proc settings::Depth {meters} {
    set feet [expr {[get depth-unit] eq "feet"}]
    set n [expr {$feet ? $meters / 0.3048 : $meters}]
    set whole [expr {abs($n - round($n)) < 0.05}]
    return "[format [expr {$whole ? "%.0f" : "%.1f"}] $n] [expr {$feet ? "ft" : "m"}]"
}

proc settings::Safety {} { Depth [get safety-contour] }

proc settings::Depths {} {
    online::Note
    set four [expr {[get shades] == 4}]
    Water $four
    page::to "Your boat" "Sets all depths from its draft" [depths::Short] {page::go Boat}
    foreach {text sub name} {
        "Safety line" "Shallower is not safe" safety-contour
        "Shallow water" "Up to this depth" shallow-contour
        "Deep water" "From this depth" deep-contour
        "Bold numbers" "Up to this depth" safety-depth
    } {
        # With two colors the chart does not use these two.
        if {!$four && $name in {shallow-contour deep-contour}} continue
        page::step $text $sub [Depth [get $name]] [list settings::Step $name]
    }
    page::say "Charts have lines only at some depths. If yours has no line at your number, Lookout uses the next deeper one."
    Pick Unit "" depth-unit {meters Meters feet Feet}
    Pick "Colors of the water" "" shades {2 Two 4 Four}
    page::head "Depth numbers"
    Pick "" "" soundings {category "In All" on Always off Never}
    if {[get soundings] eq "category"} { page::say "Shown when the page Display has All." }
}

# The picture of the water, with the colors and the numbers of now
proc settings::Water {four} {
    lassign [page::own water] w new
    set c $w.c
    if {$new} {
        canvas $c -height 88 -width 200 -highlightthickness 0 -borderwidth 0
        grid $c -sticky ew -padx $::screen::inside -pady {8 10}
        grid columnconfigure $w 0 -weight 1
        bind $c <Configure> settings::Draw
        ztk::accessible $c -role image
    }
    variable water [list $c $four]
    Draw
}

proc settings::Draw {} {
    variable water
    lassign $water c four
    if {![winfo exists $c]} return
    set say [list $four [::lookout::mariner shown] [Depth [get shallow-contour]] [Depth [get safety-contour]] [Depth [get deep-contour]] [winfo width $c]]
    variable drawn
    # A still picture draws nothing.
    if {[info exists drawn] && $drawn eq [list $c $say] && [$c find all] ne ""} return
    set drawn [list $c $say]
    lassign $say - - shallow safety deep w
    set h 88
    $c delete all
    # FROM TO TOKEN WORD, in parts of the width
    set bands [expr {$four
        ? {0 .1 LANDA {} .1 .28 DEPVS {} .28 .54 DEPMS Shallow .54 .77 DEPMD Safe .77 1 DEPDW Deep}
        : {0 .1 LANDA {} .1 .54 DEPVS Shallow .54 1 DEPDW Safe}}]
    foreach {a b token word} $bands {
        set color [::lookout::mariner color $token]
        $c create rectangle [expr {$a * $w}] 0 [expr {$b * $w}] $h -fill $color -outline {} -width 0
        if {$word ne ""} { $c create text [expr {($a + $b) / 2 * $w}] [expr {$h - 16}] -text $word -font {Inter 13 bold} -fill [Ink $color] }
    }
    foreach {x text wide} [expr {$four ? [list .28 $shallow 1 .54 $safety 4 .77 $deep 1] : [list .54 $safety 4]}] {
        set ink [Ink [::lookout::mariner color DEPMD]]
        $c create line [expr {$x * $w}] 0 [expr {$x * $w}] $h -width $wide -fill $ink
        $c create text [expr {$x * $w + 6}] 16 -text $text -anchor w -font [expr {$wide > 1 ? "Inter 13 bold" : "Inter 13"}] -fill $ink
    }
    ztk::accessible $c -name "Shallow water up to $shallow, the safety line at $safety, deep water from $deep"
}

# Black or light text, which a person can read on COLOR
proc settings::Ink {color} {
    scan $color "#%2x%2x%2x" r g b
    expr {0.3 * $r + 0.59 * $g + 0.11 * $b > 110 ? "#14212b" : "#a9a08f"}
}

# ---- Text

proc settings::Text {} {
    online::Note
    On "Names of places" "" names
    On Lights "Such as Fl G 4s" light-descriptions
    On "Other text" "" other-text
    set all [::lookout::mariner languages]
    set now [get language]
    switch [llength $all] {
        0 {}
        1 { page::on [Tongue [lindex $all 0]] "Names in the language of the chart" [expr {$now eq [lindex $all 0]}] [list settings::Speak [lindex $all 0]] }
        default { page::to "Language of the names" "" [expr {$now in $all ? [Tongue $now] : "English"}] {page::go Language} }
    }
}

# One switch is on at a time.
proc settings::Languages {} {
    set all [::lookout::mariner languages]
    set now [get language]
    page::on English "The names that each chart has" [expr {$now ni $all}] {settings::Speak {}}
    foreach code $all { page::on [Tongue $code] "" [expr {$now eq $code}] [list settings::Speak $code] }
}
proc settings::Speak {code on} { Set language [expr {$on ? $code : ""}]; page::refresh }

# The word for a code of ISO 639-2, or the code
proc settings::Tongue {code} {
    set words {und "National names" zho Chinese chi Chinese jpn Japanese kor Korean fra French fre French deu German ger German
        spa Spanish por Portuguese ita Italian nld Dutch dut Dutch nor Norwegian swe Swedish dan Danish fin Finnish isl Icelandic ice Icelandic
        est Estonian lav Latvian lit Lithuanian pol Polish rus Russian ukr Ukrainian ell Greek gre Greek tur Turkish hrv Croatian
        ara Arabic fas Persian per Persian heb Hebrew hin Hindi tha Thai vie Vietnamese ind Indonesian msa Malay may Malay}
    if {[dict exists $words $code]} { return [dict get $words $code] }
    string toupper $code
}

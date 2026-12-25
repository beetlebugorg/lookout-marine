# The page "Your boat": a person types the draft and the water that must be left
# under the keel, and the chart gets the depths for it. The first start has this
# page, and so do the settings.
#
# The core has the rules (`lookout::mariner depthplan`). The boat stays in meters,
# also when the page shows feet, so a change of the unit does not change the boat.

namespace eval depths {
    # What is in the field, the boat of a person who still types, the water under
    # the keel that a person chose before the draft, and the picture as it is drawn
    variable typed ""
    variable half {}
    variable room ""
    variable drawn {}
}

page::define Boat depths::Page {string cat "Your boat"}

# {DRAFT CLEARANCE} that a person typed, or nothing. The core has an example boat
# for a page with none, but an example is nobody's boat: it is not saved, and the
# page shows no depths of it.
proc depths::Mine {} { variable half; expr {$half ne "" ? $half : [::lookout::mariner boat]} }

# The same, or the example where the core needs a boat
proc depths::Boat {} {
    set boat [Mine]
    if {$boat ne ""} { return $boat }
    set p [::lookout::mariner depthplan 0 0 [settings::get depth-unit]]
    variable room
    list [dict get $p draft] [expr {$room eq "" ? [dict get $p clearance] : $room}]
}
proc depths::Plan {{boat ""}} {
    if {$boat eq ""} { set boat [Boat] }
    ::lookout::mariner depthplan {*}$boat [settings::get depth-unit]
}
proc depths::Unit {} { expr {[settings::get depth-unit] eq "feet" ? 0.3048 : 1.0} }

# Meters for the field, in the unit of the person and without it
proc depths::Bare {meters} {
    set text [format %.2f [expr {$meters / [Unit]}]]
    string trimright [string trimright $text 0] .
}

# The draft of the text in meters, or nothing for a text that is no draft
proc depths::Read {text} {
    set text [string map {, .} [string trim $text]]
    if {![regexp {^\d*\.?\d*$} $text] || ![string is double -strict $text] || $text <= 0} return
    expr {$text * [Unit]}
}

# The draft for a row, when a person typed one
proc depths::Short {} { set b [::lookout::mariner boat]; expr {$b eq "" ? "" : "[Bare [lindex $b 0]] [expr {[Unit] == 1 ? "m" : "ft"}]"} }

# 1 when the chart has the depths of the plan
proc depths::Is {plan} {
    foreach name {safety-depth shallow-contour safety-contour deep-contour} {
        if {abs([settings::get $name] - [dict get $plan $name]) > 1e-6} { return 0 }
    }
    return 1
}

proc depths::Page {} {
    variable typed
    lassign [Boat] draft clearance
    set plan [Plan]
    set feet [expr {[settings::get depth-unit] eq "feet"}]
    # The field has its own text while a person writes in it.
    set now [expr {[Read $typed] ne "" ? [Read $typed] : -1}]
    set mine [expr {[Mine] ne ""}]
    if {[focus] ne [Field] && (!$mine || abs($now - $draft) > 1e-6)} { set typed [expr {$mine ? [Bare $draft] : ""}] }
    set why [Wrong $typed $plan]
    set sub "From the waterline to the lowest point of the keel"
    # An empty field of a new person is no mistake.
    if {!$mine && $typed eq ""} { set why ""; append sub ", such as [Such]" }
    Picture [expr {$mine ? $plan : [dict merge $plan {spots {}}]}]
    page::field "Draft in [expr {$feet ? "feet" : "meters"}]" [expr {$why ne "" ? $why : $sub}] $typed depths::Type {depths::Done; focus .} [expr {$why ne ""}] number
    bind [Field] <FocusOut> depths::Out
    # The page closes. A program that ends does not come to this, so it does not
    # save the "1" of "12".
    bind [Field] <Destroy> {after 0 depths::Done}
    page::pick Unit "" {meters Meters feet Feet} [settings::get depth-unit] depths::Measure
    page::head "Water under the keel"
    set choices {}
    foreach x [dict get $plan clearances] { lappend choices [format %.4f $x] [settings::Depth $x] }
    page::pick "" "" $choices [format %.4f [dict get $plan clearance]] depths::Keep
    page::say "What must be left at the shallowest place of your way."
    if {!$mine} {
        page::say "With no number the safety line stays at [settings::Depth [settings::get safety-contour]]."
        return
    }
    page::head "What the chart shows for it"
    foreach {name sub text} {
        safety-depth "Depth numbers are bold up to here" "Your boat needs"
        safety-contour "Less is not safe" "Safety line"
        deep-contour "From this depth" "Deep water"
    } { page::state $text $sub [settings::Depth [dict get $plan $name]] none }
    page::say "A chart has lines only at some depths. With none at your number, it draws the next deeper one."
    page::say "The depths of a chart have no tide and no waves in them, and a survey can be old. Leave room for that."
    variable half
    if {$::page::guide eq "" && $why eq "" && $half eq "" && ![Is $plan]} { page::foot; page::buttons {{"Use these depths" depths::Use main}} }
}
# The field, or nothing before the page has one
proc depths::Field {} {
    foreach w [dict values $::page::rows] { if {[winfo exists $w.c] && [winfo class $w.c] eq "Entry"} { return $w.c } }
    return none
}

proc depths::Such {} { expr {[Unit] == 1 ? "1.8" : "5.5"} }

proc depths::Wrong {text plan} {
    set draft [Read $text]
    if {$draft eq ""} { return "Type a number, such as [Such]" }
    if {$draft > [dict get $plan max] + 1e-6} { return "[settings::Depth [dict get $plan max]] is the most" }
}

# The page shows the depths for each number at once. The chart gets them when the
# person says that the number is whole: at Enter, at the way out of the field, and
# at "Go on". No clock does it: the "1" of "12", and the "2." of a "2.5" that
# somebody deletes, is another boat, and one that needs less water.
proc depths::Type {text} {
    variable typed
    # The page itself put this text there, such as after a change of the unit.
    if {$text eq $typed} return
    set typed $text
    variable half
    set clearance [lindex [Boat] 1]
    set half [expr {[Wrong $text [Plan]] eq "" ? [list [Read $text] $clearance] : {}}]
    page::refresh Boat
}
proc depths::Done {} {
    variable half
    if {$half ne ""} Use
}
# The field has no focus any more. When the whole window lost it, such as to
# another app, the person is not done with the number.
proc depths::Out {} { if {[focus] ne ""} Done }
# The person wants no setup now: what still stands in the field is not saved.
proc depths::Drop {} { variable half {}; variable room ""; variable typed "" }

proc depths::Keep {clearance} {
    variable half
    variable room [expr {$clearance + 0}]
    if {[Mine] eq ""} { page::refresh Boat; return }
    set half [list [lindex [Boat] 0] $room]
    Use
}

# A plan has whole meters or whole feet, so another unit has other depths.
proc depths::Measure {unit} {
    Done
    if {$unit eq [settings::get depth-unit]} return
    set was [expr {[Mine] ne "" && [Is [Plan]]}]
    variable typed ""
    settings::Set depth-unit $unit
    if {$was} Use
    page::refresh Boat
}

proc depths::Use {} {
    variable half
    set boat [Mine]
    if {$boat eq ""} return
    set half {}
    # In one write: an app that ends between two of them would leave the depths of
    # the boat before.
    set plan [Plan $boat]
    set new {}
    foreach name {safety-depth shallow-contour safety-contour deep-contour} { lappend new $name [dict get $plan $name] }
    ::lookout::mariner boat {*}$boat {*}$new
    page::refresh Boat
}

# At a start: the depths of the file can be too small for the boat of the file,
# such as after an older version that wrote them one after the other. Then the
# deeper ones count, and the screen says so. Depths that a person chose stay.
#
# A person can change the unit on another page and keep the depths. Those of the
# other unit are other whole numbers, and enough water too: too small is only what
# is less than both.
proc depths::Check {} {
    set boat [::lookout::mariner boat]
    if {$boat eq "" || [::lookout::mariner byhand]} return
    set plan [Plan $boat]
    set feet [::lookout::mariner depthplan {*}$boat feet]
    set meters [::lookout::mariner depthplan {*}$boat meters]
    set less 0
    set new {}
    foreach name {safety-depth shallow-contour safety-contour deep-contour} {
        set is [settings::get $name]
        set need [dict get $plan $name]
        if {$is < min([dict get $feet $name], [dict get $meters $name]) - 1e-6} { set less 1 }
        lappend new $name [expr {max($is, $need)}]
    }
    if {!$less} return
    ::lookout::mariner boat {*}$boat {*}$new
    screen::note "The depths on the chart were too small for your boat. A draft of [Short] has the safety line at [settings::Depth [dict get $new safety-contour]] now." 1
}

# ---- The picture: the ground from the shore to deep water, with its depths

proc depths::Picture {plan} {
    lassign [page::own ground] w new
    if {$new} {
        canvas $w.c -height 156 -width 200 -highlightthickness 0 -borderwidth 0
        grid $w.c -sticky ew -padx 20 -pady {8 4}
        grid columnconfigure $w 0 -weight 1
        bind $w.c <Configure> {depths::Draw %W}
        ztk::accessible $w.c -role image
    }
    variable now $plan
    Draw $w.c
}

proc depths::Draw {c} {
    variable now
    variable drawn
    set w [winfo width $c]
    set say [list $c $now $w [::lookout::mariner shown] [settings::get depth-unit]]
    # A still picture draws nothing.
    if {$w < 50 || ($drawn eq $say && [$c find all] ne "")} return
    set drawn $say
    $c delete all
    set high 104
    $c create rectangle 0 0 $w $high -fill [::lookout::mariner color DEPDW] -outline {} -width 0
    # From the deep water to the land, each over the one before
    foreach line [lreverse [dict get $now lines]] token {DEPMD DEPMS DEPVS LANDA} {
        set points [list 0 $high]
        set n 0
        foreach y $line { lappend points [expr {$n / 48.0 * $w}] [expr {$y * $high}]; incr n }
        lappend points $w $high
        $c create polygon {*}$points -fill [::lookout::mariner color $token] -outline {}
        # The safety line is the thick one, as on the chart.
        if {$token eq "DEPMS"} { set safe [lrange $points 2 end-2] }
    }
    $c create line {*}$safe -width 3 -fill [settings::Ink [::lookout::mariner color DEPMD]]
    foreach spot [dict get $now spots] {
        lassign $spot x y depth bold
        set color [::lookout::mariner color [expr {$bold ? "DEPVS" : "DEPDW"}]]
        $c create text [expr {$x * $w}] [expr {min($high - 9, max(9, $y * $high))}] -text $depth -font [expr {$bold ? "Inter 14 bold" : "Inter 13"}] -fill [settings::Ink $color]
    }
    lassign [lmap name {safety-depth safety-contour deep-contour} { settings::Depth [dict get $now $name] }] need safe deep
    # With no draft, numbers would be of nobody's boat. The words say what the
    # colors are, and hold the place for the numbers.
    set known [expr {[dict get $now spots] ne ""}]
    # The key: a part of the water that has no depth of its own is not in it.
    set key [list DEPVS Danger "to $need" DEPMS Shallow "[lindex $need 0]\u2013$safe" DEPMD Safe "[lindex $safe 0]\u2013$deep" DEPDW Deep "from $deep"]
    if {$known && $need eq $safe} { set key [lreplace $key 3 5] }
    set ink [expr {[::lookout::mariner shown] eq "day" ? "#14212b" : "#a9a08f"}]
    set wide [expr {($w + 6.0) / ([llength $key] / 3)}]
    set x 0
    foreach {token word range} $key {
        $c create rectangle $x 112 [expr {$x + $wide - 6}] 118 -fill [::lookout::mariner color $token] -outline {} -width 0
        $c create text $x 130 -text $word -anchor w -font {Inter -14 bold} -fill $ink
        if {$known} { $c create text $x 146 -text $range -anchor w -font {Inter -14} -fill $ink }
        set x [expr {$x + $wide}]
    }
    if {!$known} { $c create text 0 146 -text "Your draft gives the depths." -anchor w -font {Inter -14} -fill $ink }
    ztk::accessible $c -name [expr {$known ? "Your boat needs $need. The safety line is at $safe, and deep water is from $deep." : "Your draft gives the depths of this picture."}]
}

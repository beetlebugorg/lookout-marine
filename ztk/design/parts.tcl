# The screen with a number at each part, made by the real app:
#
#     MOVE=1 QUIET=100 test/core/boat.sh zig-out/bin/lookout design/parts.tcl CHART.pmtiles FOLDER
#
# It writes parts-NAME.svg, which has the picture in it, and parts-NAME.tsv with the
# number, the name, and the sentence of each part, for the list below the picture.
# The app says itself where each part stands. A part that is gone ends the program
# with 1 and its name, so no page has a button that is not there any more.
#
# The numbers stand in the margin and never on the picture, so they hide nothing. A
# thin line goes from each one to its part. The numbers go around: down the left
# side, along the foot, and down the right side. The colors turn with the night.

lassign $argv chart folder
set argv [list $chart]
source [file join [file dirname [file normalize [info script]]] ../app/main.tcl]

# NAME {WIDTH HEIGHT FINGER {WIDGET NAME SENTENCE ...}}
set pictures {
    wide {1100 700 0 {
        .menu        "Menu"          "All commands, each with its key."
        .compass     "Compass"       "The needle points north. Press it, and north is up again."
        .zoom        "Zoom buttons"  "One step closer, or one step away. A small window has none: use two fingers."
        .scale       "Scale"         "The bar is as long as the distance above it. Press the card to choose another scale."
        .follow      "Back to boat"  "Shows your boat, and keeps it on the screen."
        .bar.numbers.fix    "Position"  "Where your boat is. Press it to copy it. With no boat it says \"Connect a position\"."
        .bar.numbers.speed  "Speed"     "Over the ground, in knots."
        .bar.numbers.course "Course"    "Over the ground, in degrees from true north."
        .bar.numbers.depth  "Depth"     "As your depth sounder sends it. Most send the water under the sensor, and not under the keel."
        .bar.buttons        "Buttons"   "Your charts, your instruments, the colors for the night, and all settings."
    }}
    phone {390 720 1 {
        .what        "Lookout line"  "Names what lies under the cross. Press it for the report."
        .compass     "Compass"       "The needle points north. Press it, and north is up again."
        cross        "Cross"         "Move the chart until a thing is under it, or tap the thing."
        .scale       "Scale"         "The bar is as long as the distance beside it. Press the card to choose another scale."
        .follow      "Back to boat"  "Shows your boat, and keeps it on the screen."
        .bar.numbers.fix    "Position"  "Of the cross or of your boat. The word before it says which."
        .bar.numbers.speed  "Speed"     "Over the ground, in knots."
        .bar.numbers.course "Course"    "Over the ground, in degrees from true north."
        .bar.numbers.depth  "Depth"     "As your depth sounder sends it. Most send the water under the sensor, and not under the keel."
        .bar.turn    "Menu button"   "Brings up the other buttons: Charts, Boat data, Night, Settings, and More."
    }}
}

proc wait {condition {ms 20000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        set ::tick 0
        after 5 {set ::tick 1}
        vwait ::tick
    }
    return 1
}
proc stop {text} { puts stderr "parts.tcl: $text"; exit 1 }

# X0 Y0 X1 Y1 of a part
proc box {part} {
    if {$part eq "cross"} {
        set all [lmap w [winfo children .chart] { if {![string match .chart.crossline* $w] || ![winfo ismapped $w]} continue; box $w }]
        if {$all eq ""} { return "" }
        return [list [tcl::mathfunc::min {*}[lmap b $all {lindex $b 0}]] [tcl::mathfunc::min {*}[lmap b $all {lindex $b 1}]] \
            [tcl::mathfunc::max {*}[lmap b $all {lindex $b 2}]] [tcl::mathfunc::max {*}[lmap b $all {lindex $b 3}]]]
    }
    if {![winfo exists $part] || ![winfo ismapped $part]} { return "" }
    set x [winfo rootx $part]
    set y [winfo rooty $part]
    list $x $y [expr {$x + [winfo width $part]}] [expr {$y + [winfo height $part]}]
}
proc xml {s} { string map {& &amp; < &lt; > &gt; \" &quot;} $s }

# Places for the numbers, as near to WANT as they can be with GAP between two
proc spread {want gap low high} {
    set out {}
    set at [expr {$low - $gap}]
    foreach w $want { lappend out [set at [expr {max($w, $at + $gap)}]] }
    set at [expr {$high + $gap}]
    lreverse [lmap w [lreverse $out] { set at [expr {min($w, $at - $gap)}] }]
}

proc draw {name wide high parts} {
    set side 172
    set foot 74
    # Each part goes to the edge that is nearest.
    set at [dict create left {} foot {} right {}]
    foreach {part title text} $parts {
        set b [box $part]
        if {$b eq ""} { stop "the picture \"$name\" has no \"$title\" ($part) any more" }
        lassign $b x0 y0 x1 y1
        set near [lindex [lsort -real -index 0 [list [list $x0 left] [list [expr {$wide - $x1}] right] [list [expr {$high - $y1 + ($part in {.scale .follow .zoom .compass .menu .what} ? 9999 : 0)}] foot]]] 0 1]
        # The line of a part in the bar goes down, and must not cross another part.
        if {[string match .bar* $part]} {
            set near foot
            foreach {other name1 text1} $parts {
                lassign [box $other] left top right low
                if {$left ne "" && $top >= $y1 && $left < $x1 && $right > $x0} { set near left }
            }
        }
        dict lappend at $near [list $title $text {*}$b]
    }
    set list [open $::folder/parts-$name.tsv w]
    fconfigure $list -encoding utf-8
    set n 0
    set body ""
    foreach edge {left foot right} {
        set axis [expr {$edge eq "foot" ? "x" : "y"}]
        set middle [expr {$axis eq "x" ? {{p} { expr {([lindex $p 2] + [lindex $p 4]) / 2.0} }} : {{p} { expr {([lindex $p 3] + [lindex $p 5]) / 2.0} }}}]
        set here [lsort -command [list apply {{f a b} { expr {[apply $f $a] > [apply $f $b] ? 1 : -1} }} $middle] [dict get $at $edge]]
        set want [lmap p $here { apply $middle $p }]
        set places [expr {$axis eq "x" ? [spread $want [expr {$wide > 600 ? 96 : 84}] [expr {$wide > 600 ? 40 : 0}] [expr {$wide > 600 ? $wide - 40 : $wide}]] : [spread $want 40 20 [expr {$high - 20}]]}]
        foreach p $here place $places {
            lassign $p title text x0 y0 x1 y1
            incr n
            puts $list "$n\t$title\t$text"
            set m [apply $middle $p]
            switch $edge {
                left { set line "M -14 $place L -4 $place L [expr {$x0 - 1}] $m"; set c "-28 $place"; set words "<text x=\"-50\" y=\"[expr {$place + 5}]\" text-anchor=\"end\">" }
                right { set line "M [expr {$wide + 14}] $place L [expr {$wide + 4}] $place L [expr {$x1 + 1}] $m"; set c "[expr {$wide + 28}] $place"; set words "<text x=\"[expr {$wide + 50}]\" y=\"[expr {$place + 5}]\">" }
                foot { set line "M $place [expr {$high + 14}] L $place [expr {$high + 4}] L $m [expr {$y1 + 1}]"; set c "$place [expr {$high + 28}]"; set words "<text x=\"$place\" y=\"[expr {$high + 62}]\" text-anchor=\"middle\">" }
            }
            lassign $c cx cy
            set end [lrange $line end-1 end]
            append body "<g><title>[xml "$title. $text"]</title><path class=\"under\" d=\"$line\"/><path class=\"line\" d=\"$line\"/><circle class=\"end\" cx=\"[lindex $end 0]\" cy=\"[lindex $end 1]\" r=\"3.5\"/>"
            append body "<circle class=\"spot\" cx=\"$cx\" cy=\"$cy\" r=\"14\"/><text class=\"number\" x=\"$cx\" y=\"[expr {$cy + 5}]\" text-anchor=\"middle\">$n</text>$words[xml $title]</text></g>\n"
        }
    }
    close $list
    set all [expr {$wide + 2 * $side}]
    set out [open $::folder/parts-$name.svg w]
    fconfigure $out -encoding utf-8
    puts $out "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"-$side -12 $all [expr {$high + $foot + 12}]\" role=\"img\" aria-label=\"The screen of Lookout, with a number at each part\">
<style>text { font: 600 15px Inter, system-ui, sans-serif; fill: #10212e; } .number { font-size: 14px; fill: #fff; font-weight: 700; } .spot { fill: #10212e; } .line { stroke: #10212e; stroke-width: 1.5; fill: none; } .under { stroke: #fff; stroke-width: 4.5; fill: none; } .end { fill: #10212e; stroke: #fff; stroke-width: 1.5; } .frame { fill: none; stroke: #10212e55; }
@media (prefers-color-scheme: dark) { text { fill: #e8eef2; } .spot { fill: #e8eef2; } .number { fill: #10212e; } .frame { stroke: #e8eef255; } }</style>
<clipPath id=\"round-$name\"><rect width=\"$wide\" height=\"$high\" rx=\"14\"/></clipPath>
<image width=\"$wide\" height=\"$high\" clip-path=\"url(#round-$name)\" href=\"data:image/png;base64,[string map [list \n {}] [ztk::snapshot .]]\"/>
<rect class=\"frame\" width=\"$wide\" height=\"$high\" rx=\"14\"/>
$body</svg>"
    close $out
    puts "ok      parts-$name.svg, $n parts"
}

wm minsize . 1 1
splash::done
catch {start::over}
foreach {name picture} $pictures {
    lassign $picture wide high finger parts
    wm geometry . ${wide}x$high
    update
    if {![wait {[lookout::chart state] eq "open" && ![lookout::chart building]}]} { stop "the chart did not open" }
    if {![wait {[dict get [lookout::boat position] state] eq "live"}]} { stop "the boat has no position" }
    wait 0 1500
    foreach a [::lookout::alert list] { ::lookout::alert ack [dict get $a id] }
    if {$finger} {
        # A finger moves the chart, so the cross comes.
        # With no display the timers run at once, and the cross would go again.
        set ::hud::hold 1
        set x [expr {$wide / 2}]
        set y [expr {$high / 2}]
        ztk::inject . touch down 1 $x $y
        foreach step {10 25 45 60} { ztk::inject . touch move 1 [expr {$x - $step}] [expr {$y + $step / 2}]; wait 0 30 }
        wait 0 200
        ztk::inject . touch up 1 [expr {$x - 60}] [expr {$y + 30}]
        # The core says after a moment what lies under it.
        wait {[winfo exists .what] && [winfo ismapped .what]} 8000
        after cancel $::hud::stop
    }
    wait {![lookout::chart building]}
    wait 0 1500
    draw $name $wide $high $parts
}
exit

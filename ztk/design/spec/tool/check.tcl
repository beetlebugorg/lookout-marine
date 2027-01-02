# Takes the picture of one moment from real controls, and checks the rules that it must keep.
# The PDF (make.tcl) and the pages (web.tcl) both use it. They set `out`, `dir`, and `base` first.
foreach f {read real page draw} { source [file join $here $f.tcl] }
set failed 0
# Without a chart the ground is clear, for a picture that lies over a chart.
set chart 1
proc say {ok what} { puts "[expr {$ok ? "pass" : "FAIL"}]  $what"; if {!$ok} { incr ::failed } }
proc num {v} { draw::n $v }
image create photo map-day -file $dir/pictures/map-day.webp; image create photo map-night -file $dir/pictures/map-night.webp
# The small pictures of the charts in a list: a piece of a real chart, and a plain one for a satellite
foreach {n x y} {noaa 700 330 own 60 560} { image create photo pic-$n -width 64 -height 40; pic-$n copy map-day -from $x $y [expr {$x + 64}] [expr {$y + 40}] }
image create photo pic-satellite -width 64 -height 40
for {set y 0} {$y < 40} {incr y} { pic-satellite put [list [lmap x [lsearch -all [lrepeat 64 0] 0] { expr {$x + 14 * sin($y / 6.0) < 26 ? "#5a6a45" : $x + 14 * sin($y / 6.0) < 29 ? "#a99f7c" : "#21485c"} }]] -to 0 $y }
foreach m {map-day map-night} { image create photo $m-s; $m-s copy $m -subsample 1 }

# The rules of the look that need no screen
proc lookRules {} {
    foreach r [dict get $::spec::look rules] {
        lassign [lindex $r 0] rule a b least
        if {$rule ne "contrast"} continue
        foreach s {day dusk night} {
            set c [spec::contrast [spec::color $a $s] [spec::color $b $s]]
            say [expr {$c >= $least}] "contrast of $a on $b, $s: [format %.1f $c], at least $least"
        }
    }
}
# Is NAME a part of a bar, or of what hangs from one? It may use the glass beside the notch.
proc onBar {boxes name} {
    set b [dict get $boxes $name]; set in [dict get $b in]
    expr {[dict get $b kind] in {bar tag strip hang} && ![dict exists $b calm] || [dict exists $boxes $in] && [dict get $boxes $in kind] eq "bar"}
}
# One picture of one moment: {FILE BOXES TEXTS W H}, and the rules that it must keep
# With TALL the window is as high as its page needs, so that nothing of it is hidden.
proc take {screen size moment scheme {tall 0}} {
    set id [dict get $screen name],$size,$moment,$scheme,$tall
    if {[info exists ::taken($id)]} { return $::taken($id) }
    real::style $scheme
    set z [dict get $screen sizes $size]; set hand [dict get $z hand]; set W [dict get $z w]; set H [dict get $z h]
    set want [real::layout $screen $size $moment]
    if {$tall} { dict for {n b} $want { if {[dict exists $b need]} { set H [expr {max($H, $H + [dict get $b need] - [dict get $b h])}] } }; set want [real::layout $screen $size $moment $H] }
    lassign [real::build $want $W $H [expr {$moment eq "" || !$::chart ? "" : $scheme eq "day" ? "map-day" : "map-night"}]] boxes texts
    set png $::out/shots/$::base-[string map {{ } -} [dict get $screen name]]-$size-$moment-$scheme[expr {$tall ? "-tall" : ""}].png
    real::picture $png
    # The system draws its clock in black or white, also at night. An app can't dim it.
    set inset [dict get $z inset]; lassign $inset it ir ib il; set draw::over(shots/[file tail $png]) [draw::device $z $H [expr {$scheme eq "day" ? "#000000" : "#ffffff"}]]
    # What stays free of buttons: below the clock, and from each side to the first button of the bar.
    set off [expr {$il || $ir ? [lindex [lmap b [dict values $want] { if {![dict exists $b from]} continue; dict get $b from }] 0] : 0}]
    set draw::safe(shots/[file tail $png]) [list [expr {[dict get $z clock] ? $it : 0}] $off $ib $off]
    set at [join [lsearch -all -inline -not -exact [list $size $moment $scheme] ""] ", "]; set bad {}; set scrolls {}; set least [lindex [lindex [lsearch -inline -index 0 [dict get $::spec::look rules] {touch *}] 0] 1]
    dict for {n b} $boxes {
        foreach k {x y w h} { if {[dict get $b $k] != [dict get $want $n $k]} { lappend bad "$n has $k [dict get $b $k] and not [dict get $want $n $k]" } }
        # What a page has below its end comes by scrolling. Its width has to fit always.
        if {[dict exists $b need] && [dict get $b need] > [dict get $b h]} { lappend scrolls "the page is [dict get $b need] high and [dict get $b h] are seen, so it scrolls" }
        set paged [expr {[llength $scrolls] && [dict get $b kind] ni {bar window page}}]
        if {[dict get $b x] < 0 || [dict get $b y] < 0 || [dict get $b x] + [dict get $b w] > $W || !$paged && [dict get $b y] + [dict get $b h] > $H} { lappend bad "$n leaves the window" }
        # No button and no number under the notch, a clock, or a round corner, and no window in an inset.
        if {[dict get $b kind] ni {bar page hang strip}} { set why [real::blocked [dict get $b x] [dict get $b y] [dict get $b w] [dict get $b h] [onBar $boxes $n] $paged [expr {[dict get $b state] in {chosen alarm} ? 2 : 0}]]; if {$why ne ""} { lappend bad "$n $why" } }
        if {$hand eq "finger" && [dict get $b kind] in {button row action strip} && min([dict get $b w], [dict get $b h]) < $least} { lappend bad "$n is too small for a finger" }
        dict for {m c} $boxes { if {$m ne $n && [dict get $c in] eq [dict get $b in] && [dict get $c in] ne "" && [dict get $b x] < [dict get $c x] && [dict get $b y] == [dict get $c y] && [dict get $b x] + [dict get $b w] > [dict get $c x]} { lappend bad "$n covers $m" } }
    }
    set lines {}; set last ""; set end 0; set firsts {}; set texted {}
    foreach t $texts { if {![dict exists $firsts [lindex $t 0]]} { dict set firsts [lindex $t 0] [lindex $t 2] } }
    # The value of a row stands on the first line of its name.
    foreach t $texts { if {[lindex $t 5] eq "sub" && [dict get $firsts [lindex $t 0]] == [lindex $t 2]} { dict set texted [lindex $t 0] [lindex $t 2] } }
    foreach t $texts {
        lassign $t box x y wide words
        set b [dict get $boxes $box]
        set item [expr {[dict get $b kind] eq "item"}]
        set cap [expr {.727 * [dict get $::spec::look text [lindex $t 5] size]}]; set why [real::blocked $x [expr {$y - $cap}] $wide $cap [onBar $boxes $box] [llength $scrolls]]
        if {$why ne ""} { lappend bad "\"$words\" $why" }
        if {$item && [dict exists $texted $box] && [dict get $texted $box] != $y && [lindex $t 5] eq "body"} { lappend bad "the name of $box has no room beside its value" }
        if {$item} { dict for {n c} $boxes { if {[dict get $c in] eq $box && $x + $wide + [spec::size small $hand] > [dict get $c x]} { lappend bad "\"$words\" runs into $n" } } }
        if {$box eq $last && (!$item || $y == $lasty) && $x < $end + [spec::size [expr {[dict get $b kind] eq "number" ? "tiny" : "small"}] $hand] && ($y == $lasty || [dict get $b kind] ni {number button strip row})} { lappend bad "\"$words\" has no room beside the words of $box" }
        set last $box; set lasty $y; set end [expr {$x + $wide}]
        if {$x + $wide > [dict get $b x] + [dict get $b w]} { lappend bad "\"$words\" is cut" }
        if {!$item} { dict lappend lines [dict get $b in],[dict get $b y] $y }
    }
    dict for {row y} $lines { set may 1; dict for {n b} $boxes { if {[dict exists $b lines] && ($n eq [lindex [split $row ,] 0] && [dict get $b kind] ne "hang" || "[dict get $b in],[dict get $b y]" eq $row)} { set may 2 } }
        if {[llength [lsort -unique $y]] > $may} { lappend bad "the texts of $row stand on the lines $y" } }
    say [expr {![llength $bad]}] "$at: place, size, text on one line, nothing cut[expr {[llength $bad] ? ": [join $bad {; }]" : [llength $scrolls] ? ". [join $scrolls]" : ""}]"
    return [set ::taken($id) [list shots/[file tail $png] $boxes $texts $W $H]]
}
# Every moment on every size, from the file alone and without a picture: nothing stands in an
# inset, nothing covers its neighbor, and no word is cut.
proc everywhere {screen} {
    set n 0; set bad {}
    foreach size [dict keys [dict get $screen sizes]] {
        set z [dict get $screen sizes $size]; lassign [dict get $z inset] it ir ib il; set W [dict get $z w]; set H [dict get $z h]
        foreach moment [dict keys [dict get $screen moments]] {
            incr n; set boxes [real::layout $screen $size $moment]
            # A button with a fixed width never moves, whatever its neighbors say. On the narrowest
            # phone it may give up 4, when there is only one chart and so one button less.
            dict for {- p} [dict get $screen parts] { dict for {c k} [dict get $p children] { if {[dict get $p kind] eq "bar" && ([dict exists $k width] || [dict exists $k fill]) && [dict exists $boxes $c]} {
                set x [dict get $boxes $c x]
                if {![info exists still($size,$c)]} { set still($size,$c) $x } elseif {abs($still($size,$c) - $x) > 4} { lappend bad "$c on $size at $moment moves from $still($size,$c) to $x" }
            } } }
            dict for {a b} $boxes {
                if {[dict get $b kind] in {bar page hang strip}} continue
                dict with b {
                    set scrolls [expr {[dict exists $boxes $in] && [dict get $boxes $in kind] in {page card item}}]
                    set why [real::blocked $x $y $w $h [onBar $boxes $a] [expr {$scrolls || $kind in {card item}}] [expr {$state in {chosen alarm} ? 2 : 0}]]; if {$why ne ""} { lappend bad "$a on $size at $moment $why" }
                    foreach p $inside { if {[lindex $p 0] eq "text" && [lindex $p 1] + [lindex $p 2] > $w} { lappend bad "a word of $a on $size at $moment is cut" } }
                }
                dict for {c d} $boxes { if {$c ne $a && [dict get $d in] ne "" && [dict get $d in] eq [dict get $b in] && [dict get $d y] == [dict get $b y] && [dict get $d x] >= [dict get $b x] && [dict get $d x] < [dict get $b x] + [dict get $b w]} { lappend bad "$a on $size at $moment covers $c" } }
            }
            # The words of a row that hangs, as the row itself goes to the edge
            dict for {a b} $boxes { if {[dict get $b kind] eq "strip"} { foreach p [dict get $b inside] { set why [real::blocked [expr {[dict get $b x] + [lindex $p 1]}] [expr {[dict get $b y] + 8}] [lindex $p 2] [expr {[dict get $b h] - 16}] [onBar $boxes $a]]; if {$why ne ""} { lappend bad "a word of $a on $size at $moment $why" } } } }
            # What floats stands between the two bars.
            dict for {a b} $boxes {
                if {[dict get $b kind] ni {float hang window}} continue
                dict for {c d} $boxes { if {([dict get $d kind] in {bar float} || [dict get $d kind] eq "ruler" && [dict get $b kind] ne "window") && $c ne $a && [dict get $b y] < [dict get $d y] + [dict get $d h] && [dict get $d y] < [dict get $b y] + [dict get $b h] && [dict get $b x] < [dict get $d x] + [dict get $d w] && [dict get $d x] < [dict get $b x] + [dict get $b w]} { lappend bad "$a on $size at $moment covers $c" } }
            }
        }
    }
    say [expr {![llength $bad]}] "$n layouts, each moment on each size: nothing in an inset, under a notch, or in a round corner, nothing covered, no word cut, and no fixed button moves[expr {[llength $bad] ? ": [join $bad {; }]" : ""}]"
}

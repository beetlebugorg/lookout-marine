# Places the real controls of ztk as a screen file says, and measures them.
namespace eval real { variable scale 2; variable wide; variable foot; variable shot 0 }

foreach {name data} {
    plus "M12 5v14M5 12h14" minus "M5 12h14" search "M10.5 3.5a7 7 0 1 0 0 14a7 7 0 0 0 0-14M16 16l5 5"
    north "M12 3l5 16l-5-3.5l-5 3.5z"
    day "M12 8a4 4 0 1 0 0 8a4 4 0 0 0 0-8M12 2v2.5M12 19.5v2.5M2 12h2.5M19.5 12h2.5M5 5l1.7 1.7M17.3 17.3l1.7 1.7M5 19l1.7-1.7M17.3 6.7l1.7-1.7"
    settings "M4 7h9M17 7h3M4 17h3M11 17h9M15 5a2 2 0 1 0 0 4a2 2 0 0 0 0-4M9 15a2 2 0 1 0 0 4a2 2 0 0 0 0-4"
    close "M6 6l12 12M18 6L6 18" back "M15 5l-7 7l7 7" next "M9 5l7 7l-7 7" check "M6 12.5l4 4l8-9"
    warning "M12 3.500l9.500 16.500h-19zM12 10v4.500M12 17.300v.2" boat "M12 2.5c3.5 4 4.5 8 4.5 12v6.5h-9v-6.5c0-4 1-8 4.5-12z"
    clock "M12 3a9 9 0 1 0 0 18a9 9 0 0 0 0-18M12 7v5l3.5 2"
    ships "M3 14h18l-2.5 6h-13zM7 14v-5h7l3 5M10 9v-4.5" cross "M12 3v6M12 15v6M3 12h6M15 12h6"
    chart "M3 6l6-2.5l6 2.5l6-2.5v14.5l-6 2.5l-6-2.5l-6 2.5zM9 3.5v14.5M15 6v14.5"
    bolt "M13.500 2.500l-8 11h6l-1 8l8-11h-6z"
    turned "M17.2 4.6l-5.1 16l-2.1-5.7l-6.1-.1z"
} { set real::signs($name) $data }

proc real::style {scheme} {
    set css ":root {"
    dict for {n -} [dict get $::spec::look colors] { append css "--c-$n: [spec::color $n $scheme]; " }
    append css "}\n* { transition: none; }\n"
    foreach k {bar window} {
        set p [dict get $::spec::look control $k props]
        append css "Frame.s-$k { background: [spec::color [dict get $p fill] $scheme]; border: 0 solid [spec::color [dict get $p edge] $scheme]; box-shadow: none; }\n"
    }
    set l [spec::size stroke mouse]px; set r [spec::size corner mouse]px
    append css "Frame.s-top { border-width: 0 0 $l 0; }\nFrame.s-foot { border-width: $l 0 0 0; }\nFrame.s-window { border-width: 0 $l $l $l; border-radius: 0 0 $r $r; }\nFrame.s-tab { background: [spec::color card $scheme]; border: 0 solid [spec::color line $scheme]; border-width: 0 $l $l $l; border-radius: 0 0 $r $r; }\nFrame.s-plain { background: var(--c-card); border: 0; }\n"
    append css "Label.s-t { background: transparent; padding: 0; }\nButton.s-b { border: 0; padding: 0; min-width: 0; min-height: 0; box-shadow: none; outline: 0 solid transparent; }\n"
    dict for {n t} [dict get $::spec::look text] { append css "Label.t-$n { font-size: [dict get $t size]px; font-weight: [dict get $t weight]; }\n" }
    dict for {n -} [dict get $::spec::look colors] { append css "Label.i-$n { color: var(--c-$n); }\n" }
    dict for {n -} [dict get $::spec::look colors] { append css "Frame.c-$n { background: var(--c-$n); }\nFrame.e-$n { border: $l solid var(--c-$n); }\n" }
    foreach ctl {button action} {
        dict for {n s} [dict get $::spec::look control $ctl states] {
            set f [dict get $s fill]
            append css "Button.$ctl-$n, Button.$ctl-$n:hover { background: [expr {$f eq "none" ? "transparent" : "var(--c-$f)"}]; [expr {[dict exists $s edge] ? "border: $l solid var(--c-[dict get $s edge]);" : ""}] }\n"
            if {[dict exists $s ring]} { append css "Button.$ctl-$n { outline: [spec::size ring mouse]px solid var(--c-[dict get $s ring]); outline-offset: -[spec::size ring mouse]px; }\n" }
            if {[dict exists $s fade]} { append css "Label.f-$n, Frame.f-$n { opacity: [expr {[dict get $s fade] / 100.0}]; }\n" }
        }
    }
    append css "Frame.s-none { background: transparent; border: 0; }\nFrame.ring { outline: [spec::size ring mouse]px solid var(--c-keys); outline-offset: 0; }\n"
    foreach n {3 6 9 12} { append css "Frame.r-$n { border-radius: ${n}px; }\n" }
    foreach k {page card popup message} {
        set p [dict get $::spec::look control $k props]; set e "$l solid var(--c-[dict get $p edge])"
        append css "Frame.s-$k { background: var(--c-[dict get $p fill]); [expr {$k eq "page" ? "border: 0; border-left: $e" : "border: $e; border-radius: $r"}]; [shadow $p $scheme] }\n"
    }
    append css "Frame.s-strip { background: var(--c-card); border: 0 solid var(--c-line); border-width: 0 $l $l 0; }\n"
    append css "Frame.s-tag { background: var(--c-go); border: 0; border-radius: $r $r 0 0; }\n"
    append css "Frame.s-float { background: var(--c-card); border: $l solid var(--c-line); border-radius: $r; [shadow [dict get $::spec::look control popup props] $scheme] }\n"
    append css "Frame.s-calm { background: var(--c-calm); border: 0; border-radius: $r; }\n"
    append css "Button.s-b { border-radius: [spec::size corner mouse]px; }\n"
    ztk::style add $css
}
# "shadow 4 16 25" is 4 down, 16 soft, and 25 of 100 dark.
proc real::shadow {p scheme} {
    if {![dict exists $p shadow]} { return "box-shadow: none;" }
    lassign [dict get $p shadow] down soft dark
    return "box-shadow: 0 ${down}px ${soft}px rgba(10,25,40,[expr {$dark / 100.0}]);"
}
proc real::new {cmd w classes args} { $cmd $w {*}$args; foreach c $classes { ztk::class $w add $c }; return $w }
proc real::clear {} { foreach c [winfo children .] { destroy $c } }

# How wide each text is, and how far below the top of its label its line is: the lowest
# pixel of an H on the picture, so no number of the font is believed.
proc real::text {style words} {
    variable wide
    if {![info exists wide($style,$words)]} {
        new label .probe [list s-t t-$style] -text $words; update idletasks
        set wide($style,$words) [winfo reqwidth .probe]; destroy .probe
    }
    return $wide($style,$words)
}
proc real::lines {} {
    variable foot; variable scale
    wm geometry . 400x300; clear; set y 10
    dict for {n -} [dict get $::spec::look text] { place [new label .h$n [list s-t t-$n i-ink] -text HHH] -x 20 -y $y; set at($n) $y; incr y 50 }
    place [new frame .back s-bar] -x 0 -y 0 -width 400 -height 300; lower .back
    update; set img [image create photo -data [ztk::snapshot .]]
    foreach n [array names at] {
        set last 0
        for {set p [expr {$at($n) * $scale}]} {$p < ($at($n) + 45) * $scale} {incr p} {
            for {set x [expr {20 * $scale}]} {$x < 34 * $scale} {incr x} { if {[lindex [$img get $x $p] 0] < 120} { set last $p; break } }
        }
        set foot($n) [expr {round(($last + 1) / double($scale)) - $at($n)}]
    }
    image delete $img; clear
}
# The line on which the text of a part stands: its capitals are in the middle.
proc real::line {h style} { expr {round($h / 2.0 + 0.727 * [dict get $::spec::look text $style size] / 2)} }

# What a button has inside: {sign|text X WIDTH VALUE STYLE INK}, X from its left edge, and its width.
proc real::inside {p hand width {control button} {square ""}} {
    set c [dict get $::spec::look control $control props]
    set pad [spec::size [dict get $c pad] $hand]; set gap [spec::size [dict get $c gap] $hand]
    set style [expr {[dict exists $p text] ? [dict get $p text] : [dict get $c text]}]
    set ink [expr {[dict exists $p ink] ? [dict get $p ink] : ""}]
    set sign [spec::size sign $hand]; set x $pad; set out {}
    if {[dict exists $p sign] && ![dict exists $p words]} {
        set w [expr {$square eq "" ? [spec::size touch $hand] : $square}]
        return [list $w [list [list sign [expr {($w - $sign) / 2}] $sign [dict get $p sign] "" $ink]]]
    }
    # What loads stands before the sign, so the sign and the name never move.
    if {[dict exists $p lead]} { set w [text sub [dict get $p lead]]; lappend out [list text $x $w [dict get $p lead] sub soft]; incr x [expr {$w + $gap}] }
    if {[dict exists $p picture]} { lappend out [list picture $x 64 [dict get $p picture] "" ""]; incr x [expr {64 + $gap}] }
    if {[dict exists $p sign]} { lappend out [list sign $x $sign [dict get $p sign] "" $ink]; incr x [expr {$sign + $gap}] }
    set w [text $style [dict get $p words]]; lappend out [list text $x $w [dict get $p words] $style $ink]; incr x $w
    if {[dict exists $p more]} {
        set w [text sub [dict get $p more]]
        set at [expr {$width ? $width - $pad - $w : $x + $gap}]
        lappend out [list text $at $w [dict get $p more] sub [expr {$ink eq "" ? "soft" : $ink}]]; set x [expr {$at + $w}]
    }
    return [list [expr {$width ? $width : $x + $pad}] $out]
}

# Is this size one of LIST? A size that is `like phone` counts as a phone too.
proc real::on {size list} { variable like; expr {$size in $list || $like ne "" && $like in $list} }

# The glass: where the notch is, how round its corners are, and if the system shows a clock there.
# A bar goes around the notch, and all else stays inside the insets.
proc real::glass {z} {
    variable like [dict get $z like]; variable safe [dict get $z inset]; variable notch [dict get $z notch]; variable round [dict get $z round]; variable clock [dict get $z clock]
    variable long [dict get $z h]; variable broad [dict get $z w]
}
# How far a button from Y to Y+H has to stay from the edge, so that GAP is free between its own corner
# and the round one of the glass.
proc real::away {y h least {gap 0}} {
    variable round; variable long; set r [spec::size corner mouse]; set in [expr {$round - $r}]
    foreach edge [list [expr {$y + $r}] [expr {$long - $y - $h + $r}]] {
        set up [expr {$round - $edge}]; if {$in > 0 && $up > 0} { set least [expr {max($least, $up >= $in - $gap ? $in : int(ceil($in - sqrt(($in - $gap) * ($in - $gap) - $up * $up))))}] }
    }
    return $least
}
# Do the lines from Y to Y+H meet the notch?
proc real::beside {y h} { variable notch; if {![llength $notch]} { return 0 }; lassign $notch - ny - nh; expr {$y < $ny + $nh && $ny < $y + $h} }
# Why something may not stand there: "" when it may. What is on a bar, or hangs from it, may use
# the glass beside the notch. All else keeps out of the insets.
proc real::blocked {x y w h bar {scrolls 0} {gap 0}} {
    variable safe; variable notch; variable round; variable clock; variable long; variable broad; lassign $safe it ir ib il
    if {!$bar} { return [expr {$x < $il || $x + $w > $broad - $ir || !$scrolls && ($y < $it || $y + $h > $long - $ib) ? "stands in the inset of the device" : ""}] }
    if {$clock && $y < $it} { return "stands under the clock" }
    if {$y + $h > $long - $ib} { return "stands in the inset at the foot" }
    if {[beside $y $h]} { lassign $notch nx - nw -; if {$x < $nx + $nw && $nx < $x + $w} { return "stands under the notch" } }
    set off [away $y $h 0 $gap]; if {$x < $off || $x + $w > $broad - $off} { return "is cut by a round corner" }
    return ""
}
# What of a part is there on this size, in this moment
proc real::there {p size moment} {
    set kids {}
    dict for {n c} [dict get $p children] {
        if {[dict exists $c only] && ![on $size [dict get $c only]] || [dict exists $c not] && [on $size [dict get $c not]]} continue
        if {[dict exists $c when] && $moment ni [dict get $c when] || [dict exists $c unless] && $moment in [dict get $c unless]} continue
        dict set kids $n $c
    }
    return $kids
}

# The boxes of one screen: {NAME {kind x y w h in state inside}}, from the files alone.
proc real::layout {screen size moment {tall 0}} {
    set z [dict get $screen sizes $size]; set hand [dict get $z hand]; set W [dict get $z w]; set H [expr {$tall ? $tall : [dict get $z h]}]
    glass $z; variable long $H; variable safe; variable clock; variable notch; lassign $safe it ir ib il
    set has [expr {$moment eq "" ? {} : [dict get $screen moments $moment has]}]; set out {}
    set touch [spec::size touch $hand]
    dict for {name p} [dict get $screen parts] {
        set kind [dict get $p kind]
        if {[dict exists $has hide] && $name in [dict get $has hide]} continue
        if {[dict exists $p when] && $moment ni [dict get $p when] || [dict exists $p unless] && $moment in [dict get $p unless]} continue
        set kids [there $p $size $moment]
        if {$kind in {page popup message hang float mark}} { set out [$kind $out $name $p $kids $size $hand $W $H $has]; continue }
        if {$kind eq "window"} {
            set pad [spec::size small $hand]; set w [dict get $p width]
            # The button that opens it can have another name on a phone: the first that is there.
            foreach u [dict get $p under] { if {[dict exists $out $u]} { set b [dict get $out $u]; break } }
            set h [expr {2 * $pad}]; dict for {n c} $kids { incr h [tall $c $hand] }
            set x [expr {round([dict get $b x] + [dict get $b w] / 2.0 - $w / 2.0)}]; set x [expr {max($il, min($x, $W - $ir - $w))}]
            set bar [dict get $out [dict get $b in]]; set y [expr {[dict get $bar y] + [dict get $bar h]}]
            dict set out $name [dict create kind window x $x y $y w $w h $h in "" state "" inside {}]
            set cy [expr {$y + $pad}]
            dict for {n c} $kids {
                dict set out $n [dict create kind row x [expr {$x + $pad}] y $cy w [expr {$w - 2 * $pad}] h [tall $c $hand] in $name state [state $has $n $c] inside [lindex [inside $c $hand [expr {$w - 2 * $pad}]] 1]]
                incr cy [tall $c $hand]
            }
            continue
        }
        # A bar has lower buttons than a list: the chart needs the room.
        set bar [expr {$kind eq "bar"}]; set pad [expr {$bar ? [spec::size hair $hand] : 0}]
        set in [expr {$bar ? [spec::size tool $hand] : $touch}]; set h [expr {$bar ? [spec::size bar $hand] : $touch}]
        set y [expr {[dict exists $p top] ? [dict get $p top] : [dict exists $p at] && [dict get $p at] eq "foot" ? $H - $h - $ib : 0}]
        # At the top a bar stands below the clock. With no clock it begins at the edge, and beside
        # a notch it is as high as the notch needs, with its buttons in the middle of it.
        set tall [expr {$bar ? $h + ($y ? $ib : $clock ? $it : 0) : $h}]; set split [expr {$bar && !$y && !$clock && [beside 0 $h]}]
        if {$split && $hand eq "finger"} { set tall [expr {max($it, $in + 2 * [spec::size tiny $hand])}]; set pad [expr {($tall - $in) / 2}] }
        dict set out $name [dict create kind $kind x 0 y $y w $W h $tall in "" state "" inside {}]
        if {$bar && !$y && $clock} { set y $it }
        # 8 stay free between a button and a round corner, or as much as above it. Beside a notch
        # with little room it is less, so that two buttons fit there.
        set from 0; set gap [spec::size small $hand]; if {$bar && !$y} { set gap [expr {min($gap, $pad)}] }
        if {$bar} { set from [away [expr {$y + $pad}] $in [spec::size hair $hand] $gap]
            if {$split && $hand eq "finger"} { while {$gap && $from + 2 * $in > [lindex $notch 0]} { set from [away [expr {$y + $pad}] $in [spec::size hair $hand] [incr gap -1]] } } }
        set to [expr {$W - $from}]
        # A hole near the corner: all buttons begin right of it.
        if {$split && [lindex $notch 0] < $W / 4} { set from [expr {[lindex $notch 0] + [lindex $notch 2] + [spec::size tiny $hand]}] }
        if {$bar} { dict set out $name from $from; dict set out $name to $to }
        set two [expr {[dict exists $p two] && [on $size [dict get $p two]]}]
        if {$two} { dict set out $name lines 2 }
        foreach side {left center right} { set group($side) [group $kids $side $hand $in $two]; set wide($side) [total $group($side)] }
        # The group in the middle shows as many numbers as have room, and an old one leaves
        # first. Without room in the middle it stands beside the left group, so it never moves.
        # Beside a notch there is no middle. On a phone that group hangs below it as a tab. A row that
        # hangs from the bar would hide it: then the bar fills both sides of it, and the row comes below.
        if {$split && $hand eq "finger"} {
            set tx [expr {round(($W - $wide(center)) / 2.0)}]; set hair [spec::size hair $hand]; set rows 0
            dict for {- q} [dict get $screen parts] { if {[dict get $q kind] eq "hang" && [dict exists $q under] && [dict get $q under] eq $name && !([dict exists $q unless] && $moment in [dict get $q unless]) && [dict size [there $q $size $moment]]} { set rows 1 } }
            if {$rows} { dict set out $name h [expr {$tall + $in + $hair}]; dict set out $name fills [expr {$in + $hair}] } else {
                dict set out $name-tab [box tab [expr {$tx - $hair}] [expr {$tall - 1}] [expr {$wide(center) + 2 * $hair}] [expr {$in + $hair + 1}] "" "" {}]
            }
            set out [dict merge $out [seat $group(center) $tx $tall $in [expr {$rows ? $name : "$name-tab"}] $has]]; set group(center) {}; set wide(center) 0
        }
        set free [expr {$to - $from - $wide(left) - $wide(right)}]
        while {$wide(center) > $free && [lindex $group(center) end-4] eq "number"} { set group(center) [fewer $kids $hand $in $two [lmap {- n - - -} $group(center) { set n }]]; set wide(center) [total $group(center)] }
        # On the narrowest phone a button with a fixed width gives up to 12 of its own edges.
        if {$wide(center) > $free && $wide(center) - $free <= 12} {
            set less [expr {$wide(center) - $free}]; set i 0
            foreach {- n c w parts} $group(center) {
                if {[dict exists $c width]} { lset group(center) $i+3 [expr {$w - $less}]; lset group(center) $i+4 [lmap p $parts { lset p 1 [expr {[lindex $p 1] - $less / 2}] }]; incr wide(center) -$less; break }
                incr i 5
            }
        }
        set x [expr {round(($from + $to - $wide(center)) / 2.0)}]
        if {$x < $from + $wide(left) || $x + $wide(center) > $to - $wide(right)} {
            # A button with a fixed width stays as near to the middle as it can.
            set fixed 0; foreach {- - c - -} $group(center) { if {[dict exists $c width]} { set fixed 1 } }
            set x [expr {max($from + $wide(left), $fixed ? $to - $wide(right) - $wide(center) : 0)}]
        }
        # With a mouse the group in the middle stands left of the notch.
        if {$split && $hand eq "mouse"} { set x [expr {[lindex $notch 0] - $wide(center) - [spec::size small $hand]}] }
        foreach side {left center right} {
            set at [switch $side { left { expr {$from} } center { expr {$x} } right { expr {$to - $wide(right)} } }]
            set out [dict merge $out [seat $group($side) $at [expr {$y + $pad}] $in $name $has]]
        }
    }
    return $out
}
proc real::tall {c hand} { expr {max([spec::size touch $hand], [dict exists $c picture] ? 40 + 2 * [spec::size small $hand] : 0)} }
# The parts of a bar that stand together: {KIND NAME WHAT WIDTH INSIDE ...}. With one number
# among them all words stand on a line between that of a button and that of a number.
proc real::group {kids side hand high two} {
    set out {}; set numbers 0; set seen 0
    dict for {n c} $kids { if {[dict get $c kind] eq "number"} { set numbers 1 } }
    set line [expr {$numbers ? round(([line $high body] + [line $high number]) / 2.0) : [line $high body]}]
    dict for {n c} $kids {
        if {[expr {[dict exists $c side] ? [dict get $c side] : "left"}] ne $side} continue
        set number [expr {[dict get $c kind] eq "number"}]; set shown [expr {[dict get $c kind] in {time battery}}]
        lassign [expr {[dict get $c kind] eq "battery" ? [battery $c $hand $high] : $number ? [number $c $hand $high $two] : $two ? [double $c $hand $high] : [inside $c $hand 0 button $high]}] w in
        if {[dict exists $c width]} {
            set more [expr {([dict get $c width] - $w) / 2}]; set w [dict get $c width]; set in [lmap i $in { lset i 1 [expr {[lindex $i 1] + $more}] }]
        } elseif {[dict exists $c room] && !$number} {
            set style [expr {[dict exists $c text] ? [dict get $c text] : "body"}]; set has [lindex [lsearch -inline -index 0 $in text] 1]
            set w [expr {max($w, $has + [text $style [dict get $c room]] + [spec::size [expr {$two ? "small" : "normal"}] $hand])}]
        }
        if {!$two} { set in [lmap i $in { if {[lindex $i 0] eq "text"} { set i [concat [lrange $i 0 5] $line] }; set i }] }
        if {$number && $seen} { set in [linsert $in 0 [list fill 0 [spec::size stroke $hand] line "" "" [expr {($high - 20) / 2}] 20]] }
        set seen $number
        # What loads: a thin line at the foot of the button, as long as its share.
        if {[dict exists $c done]} {
            set edge [spec::size small $hand]; set all [expr {$w - 2 * $edge}]
            lappend in [list fill $edge $all line "" "" [expr {$high - 3}] 2] [list fill $edge [expr {round($all * [dict get $c done] / 100.0)}] go "" "" [expr {$high - 3}] 2]
        }
        lappend out [expr {$number || $shown ? "number" : "button"}] $n $c $w $in
    }
    return $out
}
# The battery: its number stands in it, and the part that is full is darker. With `sign bolt` it
# charges. It is as wide as 100 with the sign needs, so nothing moves.
proc real::battery {c hand high} {
    set pad [spec::size small $hand]; set v [dict get $c value]; set ink [expr {[dict exists $c ink] ? [dict get $c ink] : "ink"}]
    set top [expr {($high - 22) / 2}]; set w [text body $v]; set sign [expr {[dict exists $c sign] ? 12 : 0}]
    set in [list [list fill $pad 46 $ink "" r-6 $top 22] [list fill [expr {$pad + 46}] 2 $ink "" "" [expr {$top + 7}] 8] [list fill [expr {$pad + 2}] 42 card "" r-3 [expr {$top + 2}] 18]]
    lappend in [list fill [expr {$pad + 2}] [expr {max(2, round(42 * $v / 100.0))}] [expr {$ink eq "ink" ? "line" : $ink}] "" r-3 [expr {$top + 2}] 18]
    set x [expr {$pad + 23 - ($w + $sign) / 2}]
    if {$sign} { lappend in [list sign [expr {$x - 1}] $sign [dict get $c sign] "" $ink] }
    return [list [expr {2 * $pad + 48}] [lappend in [list text [expr {$x + $sign}] $w $v body $ink]]]
}
# The same group without one number: the last that is old, or else the last.
proc real::fewer {kids hand high two names} {
    set out [lindex $names end]
    foreach n $names { if {[dict exists $kids $n age] || [dict exists $kids $n ink]} { set out $n } }
    set some {}; foreach n $names { if {$n ne $out} { dict set some $n [dict get $kids $n] } }
    return [group $some center $hand $high $two]
}
proc real::total {group} { set sum 0; foreach {- - - w -} $group { incr sum $w }; return $sum }
proc real::seat {group x y high in has} {
    set out {}
    foreach {kind n c w inside} $group { dict set out $n [box $kind $x $y $w $high $in [state $has $n $c] $inside]; incr x $w }
    return $out
}
# The two lines of a bar on a phone
proc real::twoLines {high} { list [expr {round($high * .36)}] [expr {round($high * .84)}] }
# A button with two lines: `lines "ONE" "TWO"`, or its words above and the rest below.
proc real::double {c hand high} {
    if {![dict exists $c words] && ![dict exists $c lines]} { return [inside $c $hand 0 button $high] }
    lassign [twoLines $high] one two; set pad [spec::size small $hand]; set ink [expr {[dict exists $c ink] ? [dict get $c ink] : ""}]
    if {[dict exists $c lines]} { lassign [dict get $c lines] a b; set style body; set soft $ink } else { set a [dict get $c words]; set b [expr {[dict exists $c more] ? [dict get $c more] : " "}]; set style sub; set soft [expr {$ink eq "" ? "soft" : $ink}] }
    set aw [text body $a]; set bw [text $style $b]
    return [list [expr {2 * $pad + max($aw, $bw)}] [list [list text $pad $aw $a body $ink $one] [list text $pad $bw $b $style $soft $two]]]
}
# A number of the boat: its name, the value, and the unit. `room "00.0"` is the longest value,
# so that nothing moves from 9.9 to 10.0. `age "40 s"` says that it is old.
proc real::number {c hand high two} {
    set v [dict get $c value]; set unit [expr {[dict exists $c unit] ? [dict get $c unit] : ""}]; set old [dict exists $c age]
    set ink [expr {$old || [dict exists $c ink] ? "soft" : "ink"}]; set tiny [spec::size tiny $hand]; set gap [spec::size small $hand]
    if {$two} {
        lassign [twoLines $high] one low; set name [dict get $c label][expr {$old ? " [dict get $c age]" : ""}]
        set nw [text label $name]; set vw [text title $v]; set room [expr {max($vw, [text title [dict get $c room]])}]; set uw [expr {$unit eq "" ? 0 : [text sub $unit]}]
        set in [list [list text $gap $nw $name label soft $one] [list text $gap $vw $v title $ink $low]]
        if {$uw} { lappend in [list text [expr {$gap + $vw + $tiny}] $uw $unit sub soft $low] }
        return [list [expr {2 * $gap + max($nw, $room + ($uw ? $tiny + $uw : 0))}] $in]
    }
    set x [spec::size wide $hand]; set w [text sub [dict get $c label]]
    set in [list [list text $x $w [dict get $c label] sub soft]]; incr x [expr {$w + $gap}]
    set w [text number $v]; set room [expr {max($w, [text number [dict get $c room]])}]
    lappend in [list text [expr {$x + $room - $w}] $w $v number $ink]; incr x $room
    if {$unit ne ""} { incr x $tiny; set w [text sub $unit]; lappend in [list text $x $w $unit sub soft]; incr x $w }
    if {$old} { incr x $gap; lappend in [list sign $x 16 clock "" soft]; incr x [expr {16 + $tiny}]; set w [text sub [dict get $c age]]; lappend in [list text $x $w [dict get $c age] sub soft]; incr x $w }
    return [list [expr {$x + [spec::size wide $hand]}] $in]
}
proc real::state {has n c} { expr {[dict exists $has $n] ? [dict get $has $n] : [dict exists $c state] ? [dict get $c state] : "rest"} }

# Builds the real controls, and gives the boxes as they stand, with all texts:
# {BOXES TEXTS}, a text is {BOX X LINE WIDTH WORDS STYLE}.
proc real::build {boxes W H map} {
    variable foot; variable signs
    clear; wm geometry . ${W}x$H
    if {$map ne ""} { place [new label .map s-t -image $map] -x [expr {($W - 1747) / 2}] -y [expr {($H - 980) / 2 > 0 ? 0 : ($H - 980) / 2}] }
    set texts {}; set n 0
    # A page stands below the bars, so that what scrolls goes under them.
    set order {}
    dict for {name b} $boxes { if {[dict get $b kind] in {bar tab window} || [dict exists $boxes [dict get $b in]] && [dict get $boxes [dict get $b in] kind] in {bar tab window}} { lappend after $name $b } else { lappend order $name $b } }
    foreach {name b} [concat $order [expr {[info exists after] ? $after : ""}]] {
        set kind [dict get $b kind]; set w .b$name
        set ctl [expr {$kind eq "action" ? "action" : "button"}]
        if {$kind in {button row action}} { new button $w [list s-b $ctl-[dict get $b state]] } else {
            new frame $w [expr {$kind in {item frame head number hang mark} ? "s-none" : [dict exists $b calm] ? "s-calm" : "s-$kind"}]
            if {$kind eq "bar"} { ztk::class $w add [expr {[dict get $b y] ? "s-foot" : "s-top"}] }
        }
        place $w -x [dict get $b x] -y [dict get $b y] -width [dict get $b w] -height [dict get $b h]
        foreach part [dict get $b inside] {
            lassign $part what x wide value style ink top high
            set l $w.p[incr n]
            if {$what eq "fill"} { place [new frame $l [list c-$value {*}$style {*}$ink f-[dict get $b state]]] -x $x -y $top -width $wide -height $high; continue }
            if {$kind in {button row action}} {
                set st [dict get $::spec::look control $ctl states [dict get $b state]]
                if {$ink eq "" || [dict get $b state] in {chosen main off alarm}} { set ink [dict get $st ink] }
            }
            if {$ink eq ""} { set ink ink }
            if {[dict exists $b calm] && $ink ne "warn"} { set ink calmink }
            if {$what eq "picture"} { place [new label $l s-t -image pic-$value] -x $x -y [expr {([dict get $b h] - 40) / 2}]; continue }
            if {$what eq "sign"} {
                set img sign-$value-$wide
                if {$img ni [image names]} { image create icon $img -data $signs($value) -size $wide -stroke 2 -viewbox {0 0 24 24} }
                place [new label $l [list s-t i-$ink f-[dict get $b state]] -image $img] -x $x -y [expr {$top eq "" ? ([dict get $b h] - $wide) / 2 : $top}]
            } else {
                # One line for the whole row: that of the button, also for a smaller text beside it.
                set y [expr {$top eq "" ? [line [dict get $b h] body] : $top}]
                place [new label $l [list s-t t-$style i-$ink f-[dict get $b state]] -text $value] -x $x -y [expr {$y - $foot($style)}]
                lappend texts [list $name $l $value $style]
            }
        }
    }
    update
    set real {}
    dict for {name b} $boxes {
        set w .b$name
        foreach {k v} [list x [winfo rootx $w] y [winfo rooty $w] w [winfo width $w] h [winfo height $w]] { dict set b $k [expr {$v - ($k eq "x" ? [winfo rootx .] : $k eq "y" ? [winfo rooty .] : 0)}] }
        dict set real $name $b
    }
    set seen {}
    foreach t $texts { lassign $t name l value style; lappend seen [list $name [expr {[winfo rootx $l] - [winfo rootx .]}] [expr {[winfo rooty $l] - [winfo rooty .] + $foot($style)}] [winfo width $l] $value $style] }
    return [list $real $seen]
}
proc real::picture {file} {
    set f [open $file wb]; puts -nonewline $f [binary decode base64 [ztk::snapshot .]]; close $f
}

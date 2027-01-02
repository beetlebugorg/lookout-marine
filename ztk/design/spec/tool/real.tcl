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
    append css "Frame.s-top { border-width: 0 0 $l 0; }\nFrame.s-foot { border-width: $l 0 0 0; }\nFrame.s-window { border-width: 0 $l $l $l; border-radius: 0 0 $r $r; }\nFrame.s-plain { background: var(--c-card); border: 0; }\n"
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
proc real::inside {p hand width {control button}} {
    set c [dict get $::spec::look control $control props]
    set pad [spec::size [dict get $c pad] $hand]; set gap [spec::size [dict get $c gap] $hand]
    set style [expr {[dict exists $p text] ? [dict get $p text] : [dict get $c text]}]
    set ink [expr {[dict exists $p ink] ? [dict get $p ink] : ""}]
    set sign [spec::size sign $hand]; set x $pad; set out {}
    if {[dict exists $p sign] && ![dict exists $p words]} {
        set w [spec::size touch $hand]
        return [list $w [list [list sign [expr {($w - $sign) / 2}] $sign [dict get $p sign] "" $ink]]]
    }
    if {[dict exists $p sign]} { lappend out [list sign $x $sign [dict get $p sign] "" $ink]; incr x [expr {$sign + $gap}] }
    set w [text $style [dict get $p words]]; lappend out [list text $x $w [dict get $p words] $style $ink]; incr x $w
    if {[dict exists $p more]} {
        set w [text sub [dict get $p more]]
        set at [expr {$width ? $width - $pad - $w : $x + $gap}]
        lappend out [list text $at $w [dict get $p more] sub [expr {$ink eq "" ? "soft" : $ink}]]; set x [expr {$at + $w}]
    }
    return [list [expr {$width ? $width : $x + $pad}] $out]
}

# The boxes of one screen: {NAME {kind x y w h in state inside}}, from the files alone.
proc real::layout {screen size moment {tall 0}} {
    set z [dict get $screen sizes $size]; set hand [dict get $z hand]; set W [dict get $z w]; set H [expr {$tall ? $tall : [dict get $z h]}]
    set has [expr {$moment eq "" ? {} : [dict get $screen moments $moment has]}]; set out {}
    set touch [spec::size touch $hand]
    dict for {name p} [dict get $screen parts] {
        set kind [dict get $p kind]
        if {[dict exists $has hide] && $name in [dict get $has hide]} continue
        set kids {}
        dict for {n c} [dict get $p children] {
            if {[dict exists $c only] && $size ni [dict get $c only] || [dict exists $c not] && $size in [dict get $c not]} continue
            if {[dict exists $c when] && $moment ni [dict get $c when] || [dict exists $c unless] && $moment in [dict get $c unless]} continue
            dict set kids $n $c
        }
        if {$kind in {page popup message}} { set out [$kind $out $name $p $kids $size $hand $W $H $has]; continue }
        if {$kind eq "window"} {
            set pad [spec::size small $hand]; set w [dict get $p width]; set b [dict get $out [dict get $p under]]
            set h [expr {2 * $pad + $touch * [dict size $kids]}]
            set x [expr {round([dict get $b x] + [dict get $b w] / 2.0 - $w / 2.0)}]; set x [expr {max(0, min($x, $W - $w))}]
            set bar [dict get $out [dict get $b in]]; set y [expr {[dict get $bar y] + [dict get $bar h]}]
            dict set out $name [dict create kind window x $x y $y w $w h $h in "" state "" inside {}]
            set cy [expr {$y + $pad}]
            dict for {n c} $kids {
                dict set out $n [dict create kind row x [expr {$x + $pad}] y $cy w [expr {$w - 2 * $pad}] h $touch in $name state [state $has $n $c] inside [lindex [inside $c $hand [expr {$w - 2 * $pad}]] 1]]
                incr cy $touch
            }
            continue
        }
        set pad [expr {$kind eq "bar" ? [spec::size hair $hand] : 0}]
        set h [expr {$kind eq "bar" ? [spec::size bar $hand] : $touch}]
        set y [expr {[dict exists $p top] ? [dict get $p top] : [dict exists $p at] && [dict get $p at] eq "foot" ? $H - $h : 0}]
        dict set out $name [dict create kind $kind x 0 y $y w $W h $h in "" state "" inside {}]
        foreach side {left center right} {
            set row {}; set sum 0
            dict for {n c} $kids {
                if {[expr {[dict exists $c side] ? [dict get $c side] : "left"}] ne $side} continue
                lassign [inside $c $hand 0] w in; lappend row $n $c $w $in; incr sum $w
            }
            set x [switch $side { left { expr {$pad} } center { expr {round(($W - $sum) / 2.0)} } right { expr {$W - $pad - $sum} } }]
            foreach {n c w in} $row {
                dict set out $n [dict create kind button x $x y [expr {$y + $pad}] w $w h $touch in $name state [state $has $n $c] inside $in]; incr x $w
            }
        }
    }
    return $out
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
    dict for {name b} $boxes { if {[dict get $b kind] in {bar window} || [dict exists $boxes [dict get $b in]] && [dict get $boxes [dict get $b in] kind] in {bar window}} { lappend after $name $b } else { lappend order $name $b } }
    foreach {name b} [concat $order [expr {[info exists after] ? $after : ""}]] {
        set kind [dict get $b kind]; set w .b$name
        set ctl [expr {$kind eq "action" ? "action" : "button"}]
        if {$kind in {button row action}} { new button $w [list s-b $ctl-[dict get $b state]] } else {
            new frame $w [expr {$kind in {item frame head} ? "s-none" : "s-$kind"}]
            if {$kind eq "bar"} { ztk::class $w add [expr {[dict get $b y] ? "s-foot" : "s-top"}] }
        }
        place $w -x [dict get $b x] -y [dict get $b y] -width [dict get $b w] -height [dict get $b h]
        foreach part [dict get $b inside] {
            lassign $part what x wide value style ink top high
            set l $w.p[incr n]
            if {$what eq "fill"} { place [new frame $l [list c-$value {*}$style f-[dict get $b state]]] -x $x -y $top -width $wide -height $high; continue }
            if {$kind in {button row action}} {
                set st [dict get $::spec::look control $ctl states [dict get $b state]]
                if {$ink eq "" || [dict get $b state] in {chosen main off}} { set ink [dict get $st ink] }
            }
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

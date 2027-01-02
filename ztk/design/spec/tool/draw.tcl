# Draws the measures on the pictures of the real controls, as SVG in a page of letter size.
namespace eval draw { variable size "#b3131b"; variable gap "#0b6e4f"; variable line "#7a1fa2"; variable over; variable safe }
proc draw::esc {t} { string map {& &amp; < &lt; > &gt; \" &quot;} $t }
proc draw::n {v} { expr {$v == int($v) ? int($v) : [format %.1f $v]} }

# A chain of measures along one axis. PARTS is {FROM TO ?KIND? ...} in px of the page,
# with the number to write: {A B NUMBER KIND}. A number with no room goes one step out.
proc draw::chain {axis at out parts} {
    variable size; variable gap
    set s ""; set free -1e9
    foreach p $parts {
        lassign $p a b num kind
        if {$b - $a < 0.01} continue
        set c [expr {$kind eq "gap" ? $gap : $size}]; set mid [expr {($a + $b) / 2.0}]
        set need [expr {$axis eq "x" ? 7 * [string length $num] + 4 : 13}]
        set far [expr {$b - $a < $need || $mid - $need / 2.0 < $free}]
        if {!$far} { set free [expr {$mid + $need / 2.0}] }
        set t [expr {$at + $out * ($far ? 21 : 9)}]
        if {$axis eq "x"} {
            append s "<path stroke='$c' d='M$a ${at}H${b}M$a [expr {$at-4}]v8M$b [expr {$at-4}]v8'/>"
            if {$far} { append s "<path stroke='$c' stroke-width='.6' d='M$mid ${at}V[expr {$at + $out * 14}]'/>" }
            append s "<text x='$mid' y='[expr {$t + 4}]' fill='$c' text-anchor='middle'>$num</text>"
        } else {
            append s "<path stroke='$c' d='M$at ${a}V${b}M[expr {$at-4}] ${a}h8M[expr {$at-4}] ${b}h8'/>"
            if {$far} { append s "<path stroke='$c' stroke-width='.6' d='M$at ${mid}H[expr {$at + $out * 18}]'/>" }
            append s "<text x='[expr {$at + $out * ($far ? 21 : 9)}]' y='[expr {$mid + 4}]' fill='$c' text-anchor='[expr {$out > 0 ? "start" : "end"}]'>$num</text>"
        }
    }
    return $s
}
# What the device shows over the app: the island, the notch, or the hole, the clock, the line or
# the buttons of the system, and the round corners of the glass. KIND is {NAME ?side? ?corner? ?buttons?}.
# The places are about those of such a device. Only the insets count for the layout.
proc draw::device {kind W H inset ink} {
    if {$kind eq ""} { return "" }
    lassign $inset it ir ib il; set what [lindex $kind 0]; set side [expr {"side" in $kind}]; set s ""
    set r [dict get {island 55 notch 47 hole 36 none 0 tablet 18 mac 0} $what]; set cx [expr {$W / 2.0}]; set cy [expr {$H / 2.0}]
    set clock {}
    switch $what {
        island { if {$side} { append s [pill 14 [expr {$cy - 62.5}] 37 125 #000] } else { append s [pill [expr {$cx - 62.5}] 14 125 37 #000]; set clock [list 62 39 [expr {$W - 62}] 17] } }
        notch { if {$side} { append s "<path fill='#000' d='M0 [expr {$cy - 81}]h13a20 20 0 0 1 20 20v122a20 20 0 0 1 -20 20h-13z'/>" } else { append s "<path fill='#000' d='M[expr {$cx - 81}] 0v13a20 20 0 0 0 20 20h122a20 20 0 0 0 20 -20v-13z'/>"; set clock [list 54 31 [expr {$W - 54}] 15] } }
        hole {
            set hx [expr {$side ? $il / 2.0 : "corner" in $kind ? 30 : $cx}]; set hy [expr {$side ? $cy : $it / 2.0}]
            append s [pill [expr {$hx - 11}] [expr {$hy - 11}] 22 22 #000]
            if {$it} { set clock [list [expr {$side ? $il + 26 : "corner" in $kind ? 72 : 44}] [expr {$it / 2.0 + 5}] [expr {$W - 44}] 13] }
        }
        none { if {$it} { set clock [list $cx 15 [expr {$W - 24}] 12] } }
        tablet { set clock [list 40 17 [expr {$W - 36}] 13] }
        mac { append s "<path fill='#000' d='M0 0h${W}v${it}H0z'/><path stroke='#5a6670' fill='#000' d='M[expr {$cx - 92.5}] 0v22a10 10 0 0 0 10 10h165a10 10 0 0 0 10 -10v-22'/>" }
    }
    if {[llength $clock]} {
        lassign $clock x y bx size
        append s "<text x='$x' y='$y' text-anchor='middle' style='font:600 ${size}px I;fill:$ink'>9:41</text><path stroke='$ink' stroke-width='1.5' d='M[expr {$bx - 12}] [expr {$y - 11}]h22a3 3 0 0 1 3 3v5a3 3 0 0 1 -3 3h-22a3 3 0 0 1 -3 -3v-5a3 3 0 0 1 3 -3z'/><path fill='$ink' d='M[expr {$bx - 12}] [expr {$y - 8}]h16v5h-16z'/>"
    }
    if {$ib && "buttons" in $kind} {
        set y [expr {$H - $ib / 2.0}]; append s "<path stroke='$ink' stroke-width='2' d='M[expr {$W * .25 + 7}] [expr {$y - 8}]v16l-13 -8zM[expr {$cx - 8}] ${y}a8 8 0 1 0 16 0a8 8 0 1 0 -16 0M[expr {$W * .75 - 7}] [expr {$y - 7}]h14v14h-14z'/>"
    } elseif {$ib} { append s [pill [expr {$cx - 70}] [expr {$H - ($what eq "hole" ? $ib / 2.0 + 2 : 13)}] 140 [expr {$what eq "hole" ? 4 : 5}] $ink] }
    if {$r} { append s "<path fill='#fff' fill-rule='evenodd' d='M-1 -1h[expr {$W + 2}]v[expr {$H + 2}]h-[expr {$W + 2}]zM$r 0H[expr {$W - $r}]a$r $r 0 0 1 $r ${r}V[expr {$H - $r}]a$r $r 0 0 1 -$r ${r}H${r}a$r $r 0 0 1 -$r -${r}V${r}a$r $r 0 0 1 $r -${r}z'/><path stroke='#b9c3ca' stroke-width='2' d='M$r 1H[expr {$W - $r}]a[expr {$r - 1}] [expr {$r - 1}] 0 0 1 [expr {$r - 1}] [expr {$r - 1}]V[expr {$H - $r}]a[expr {$r - 1}] [expr {$r - 1}] 0 0 1 -[expr {$r - 1}] [expr {$r - 1}]H${r}a[expr {$r - 1}] [expr {$r - 1}] 0 0 1 -[expr {$r - 1}] -[expr {$r - 1}]V${r}a[expr {$r - 1}] [expr {$r - 1}] 0 0 1 [expr {$r - 1}] -[expr {$r - 1}]z'/>" }
    return $s
}
proc draw::pill {x y w h color} { return "<rect x='$x' y='$y' width='$w' height='$h' rx='[expr {min($w, $h) / 2.0}]' style='fill:$color'/>" }
# A figure: the part X Y W H of a picture of the size PW PH, at ZOOM, with room around it.
proc draw::figure {png pw ph x y w h zoom room inner} {
    lassign $room l t r b
    set fw [expr {$w * $zoom}]; set fh [expr {$h * $zoom}]
    set W [expr {$l + $fw + $r}]; set H [expr {$t + $fh + $b}]
    variable over; set glass [expr {[info exists over($png)] ? $over($png) : ""}]
    # A whole device has the edge of its glass, and needs no frame.
    set frame [expr {$glass ne "" && $w == $pw && $h == $ph ? "" : "<rect x='-.5' y='-.5' width='[expr {$fw+1}]' height='[expr {$fh+1}]' stroke='#b9c3ca'/>"}]
    return "<svg class='fig' width='$W' height='$H' viewBox='[expr {-$l}] [expr {-$t}] $W $H'><svg x='0' y='0' width='$fw' height='$fh' viewBox='$x $y $w $h'><image href='$png' width='$pw' height='$ph' preserveAspectRatio='none'/>$glass</svg>$frame$inner</svg>"
}
# From lengths along a box to a chain: LENGTHS is {NUMBER KIND ...}, from START.
proc draw::run {start zoom lengths} {
    set out {}; set a $start
    foreach {num kind} $lengths { set b [expr {$a + $num * $zoom}]; lappend out [list $a $b [n $num] $kind]; set a $b }
    return $out
}
# What is inside a button, from its left edge to its right one.
proc draw::inner {box} {
    set at 0; set out {}; set spans {}
    # Two texts above each other count once, as wide as both.
    foreach p [lsort -integer -index 1 [lsearch -all -inline -not -index 0 [dict get $box inside] fill]] {
        lassign $p what x wide; lassign [lindex $spans end] - from long
        if {[llength $spans] && $x < $from + $long} { lset spans end [list $what $from [expr {max($long, $x + $wide - $from)}]] } else { lappend spans [list $what $x $wide] }
    }
    foreach p $spans { lassign $p what x wide; lappend out [expr {$x - $at}] gap $wide size; set at [expr {$x + $wide}] }
    lappend out [expr {[dict get $box w] - $at}] gap
    return $out
}

# The size and the weight of each text in a button, above or below its chain
proc draw::tags {box start zoom at} {
    variable line; set s ""; set above {}
    foreach p [dict get $box inside] {
        lassign $p what x wide - style - top
        if {$what ne "text"} continue
        set t [dict get $::spec::look text $style]
        # The second line of a button with two lines: its tag stands one line lower.
        lappend above $top; set down [expr {$top ne "" && $top > [lindex $above 0] ? 14 : 0}]
        append s "<text x='[expr {$start + ($x + $wide / 2.0) * $zoom}]' y='[expr {$at + 4 + $down}]' fill='$line' text-anchor='middle'>[dict get $t size]/[dict get $t weight]</text>"
    }
    return $s
}
# The whole window of one size: where each large part stands, and how far it is from each edge.
proc draw::whole {png boxes W H zoom} {
    variable safe; lassign [expr {[info exists safe($png)] ? $safe($png) : {0 0 0 0}}] it ir ib il
    set s ""; set edge [expr {$W * $zoom}]; set foot [expr {$H * $zoom}]
    set kinds [lmap n [dict keys $boxes] { dict get $boxes $n kind }]
    if {"window" ni $kinds && "page" ni $kinds} {
        set v {}; dict for {n b} $boxes { if {[dict get $b kind] in {bar float hang}} {
            # What a bar fills for the device counts as free space, and not as its height.
            if {[dict get $b kind] eq "bar"} { if {![dict get $b y]} { dict set b y $it; dict incr b h -$it } else { dict incr b h -$ib } }
            lappend v $b
        } }
        set v [lsort -command {apply {{a b} { expr {[dict get $a y] - [dict get $b y]} }}} $v]
        append s [chain y [expr {$edge + 14}] 1 [run 0 $zoom [stack $v 0 $H]]][chain x [expr {$foot + 14}] 1 [run 0 $zoom [list $il gap [expr {$W - $il - $ir}] size $ir gap]]]
    }
    dict for {name b} $boxes {
        if {[dict get $b kind] ni {window page}} continue
        dict with b { append s [chain x [expr {$foot + 14}] 1 [run 0 $zoom [list $x gap $w size [expr {$W - $x - $w}] gap]]]
            append s [chain y [expr {$edge + 14}] 1 [run 0 $zoom [list $it gap {*}[expr {$y ? [list [expr {$y - $it}] size $h size] : [list [expr {$h - $it}] size]}] [expr {$H - $y - $h}] gap]]]
            append s "<path stroke='#b3131b' stroke-width='.6' stroke-dasharray='3 3' d='M[expr {$x*$zoom}] [expr {($y+$h)*$zoom}]V[expr {$foot+10}]M[expr {($x+$w)*$zoom}] [expr {($y+$h)*$zoom}]V[expr {$foot+10}]M[expr {($x+$w)*$zoom}] [expr {($y+$h)*$zoom}]H[expr {$edge+10}]M[expr {($x+$w)*$zoom}] [expr {$y*$zoom}]H[expr {$edge+10}]'/>" }
    }
    return [figure $png $W $H 0 0 $W $H $zoom {2 2 62 42} $s]
}

# One bar or window near, with each length on it.
# With ONLY it shows these parts of a bar, as a wide bar is drawn in pieces.
proc draw::near {png boxes texts name W H zoom {only {}}} {
    variable line
    set me [dict get $boxes $name]; set s ""
    set X [dict get $me x]; set Y [dict get $me y]; set w [dict get $me w]; set h [dict get $me h]
    set kids {}; set names {}; dict for {n b} $boxes { if {[dict get $b in] eq $name && (![llength $only] || $n in $only)} { lappend kids $b; lappend names $n } }
    if {[dict get $me kind] ni {window hang}} { set kids [lsort -command {apply {{a b} { expr {[dict get $a x] - [dict get $b x]} }}} $kids] }
    if {[llength $only]} {
        set X [expr {[dict get [lindex $kids 0] x] - [spec::size hair mouse]}]; set w [expr {[dict get [lindex $kids end] x] + [dict get [lindex $kids end] w] + [spec::size hair mouse] - $X}]
    }
    set first [lindex $kids 0]; set R [expr {$w * $zoom}]; set F [expr {$h * $zoom}]
    if {[dict get $me kind] in {window hang}} {
        set pad [expr {[dict get $first x] - $X}]
        append s [chain x -14 -1 [run [expr {$pad * $zoom}] $zoom [inner $first]]][tags $first [expr {$pad * $zoom}] $zoom -42]
        if {$pad} { append s [chain x [expr {$F + 14}] 1 [run 0 $zoom [list $pad gap [dict get $first w] size [expr {$w - $pad - [dict get $first w]}] gap]]] }
        set v {}; set at $Y
        foreach k $kids { lappend v [expr {[dict get $k y] - $at}] gap [dict get $k h] size; set at [expr {[dict get $k y] + [dict get $k h]}] }
        lappend v [expr {$Y + $h - $at}] gap
    } else {
        set a {}; set at $X
        foreach k $kids { lappend a [expr {[dict get $k x] - $at}] gap [dict get $k w] size; set at [expr {[dict get $k x] + [dict get $k w]}] }
        lappend a [expr {$X + $w - $at}] gap
        append s [chain x -14 -1 [run 0 $zoom $a]]
        foreach k $kids { append s [chain x [expr {$F + 14}] 1 [run [expr {([dict get $k x] - $X) * $zoom}] $zoom [inner $k]]][tags $k [expr {([dict get $k x] - $X) * $zoom}] $zoom [expr {$F + 42}]] }
        set v [list [expr {[dict get $first y] - $Y}] gap [dict get $first h] size [expr {$Y + $h - [dict get $first y] - [dict get $first h]}] gap]
    }
    append s [chain x [expr {$F + 62}] 1 [list [list 0 $R [n $w] size]]]
    append s [chain y [expr {$R + 14}] 1 [run 0 $zoom $v]] [expr {[llength $v] > 2 && [dict get $first h] != $h ? [chain y [expr {$R + 56}] 1 [list [list 0 $F [n $h] size]]] : ""}]
    # The line of each text, and how far it is below the top of its row
    set done {}
    foreach t $texts {
        lassign $t box x y wide words style
        if {$box ni $names} continue
        set b [dict get $boxes $box]; set ly [expr {($y - $Y) * $zoom}]
        append s "<path stroke='$line' d='M[expr {($x-$X)*$zoom}] ${ly}h[expr {$wide*$zoom}]'/>"
        if {[list [dict get $b y] $y] in $done} continue
        set out [expr {-14 - 20 * [llength [lsearch -all -index 0 $done [dict get $b y]]]}]
        lappend done [list [dict get $b y] $y]
        append s "<path stroke='$line' stroke-width='.6' stroke-dasharray='3 3' d='M-10 ${ly}H$R'/>"
        append s [string map "#b3131b $line" [chain y $out -1 [list [list [expr {([dict get $b y] - $Y) * $zoom}] $ly [n [expr {$y - [dict get $b y]}]] size]]]]
    }
    return [figure $png $W $H $X $Y $w $h $zoom {54 54 84 84} $s]
}
# The heights of boxes that stand below each other, with the free space between them
proc draw::stack {boxes from to} {
    set v {}; set at $from
    foreach b $boxes { lappend v [expr {[dict get $b y] - $at}] gap [dict get $b h] size; set at [expr {[dict get $b y] + [dict get $b h]}] }
    return [lappend v [expr {$to - $at}] gap]
}
# A whole page: the title, the labels, and the cards at its right, and each row one step out.
proc draw::column {png boxes name W H zoom} {
    set me [dict get $boxes $name]; set X [dict get $me x]; set Y [dict get $me y]; set w [dict get $me w]; set h [dict get $me h]
    set R [expr {$w * $zoom}]; set F [expr {$h * $zoom}]; set parts {}; set s ""
    dict for {n b} $boxes { if {[dict get $b in] eq $name && [dict get $b kind] in {head item card}} { lappend parts $b; if {[dict get $b kind] eq "card"} { set card $b } } }
    append s [chain y [expr {$R + 14}] 1 [run 0 $zoom [stack $parts $Y [expr {$Y + $h}]]]]
    dict for {n b} $boxes {
        if {[dict get $b kind] ne "card"} continue
        set rows {}; dict for {m c} $boxes { if {[dict get $c in] eq $n && [dict get $c kind] eq "item"} { lappend rows $c } }
        set v {}; foreach c $rows { lappend v [list [expr {([dict get $c y] - $Y) * $zoom}] [expr {([dict get $c y] + [dict get $c h] - $Y) * $zoom}] [n [dict get $c h]] size] }
        append s [chain y [expr {$R + 58}] 1 $v]
    }
    set in [expr {[dict get $card x] - $X}]
    append s [chain x [expr {$F + 14}] 1 [run 0 $zoom [list $in gap [dict get $card w] size [expr {$w - $in - [dict get $card w]}] gap]]][chain x [expr {$F + 50}] 1 [list [list 0 $R [n $w] size]]]
    return [figure $png $W $H $X $Y $w $h $zoom {4 4 90 74} $s]
}
# One row near: the lines of its text at the left, its buttons at the right, and every width below.
proc draw::one {png boxes texts name W H zoom} {
    variable line
    set me [dict get $boxes $name]; set X [dict get $me x]; set Y [dict get $me y]; set w [dict get $me w]; set h [dict get $me h]
    set R [expr {$w * $zoom}]; set F [expr {$h * $zoom}]; set s ""; set base 0; set v {}; set wide {}; set tags {}
    foreach t $texts {
        lassign $t box x y tw words style
        if {$box ne $name} continue
        set ly [expr {($y - $Y) * $zoom}]; set x0 [expr {$x - $X}]
        append s "<path stroke='$line' d='M[expr {$x0 * $zoom}] ${ly}h[expr {$tw * $zoom}]'/>"
        if {$y - $Y > $base} { lappend v [list [expr {$base * $zoom}] $ly [n [expr {$y - $Y - $base}]] size]; set base [expr {$y - $Y}] }
        if {![dict exists $wide $x0] || [dict get $wide $x0] < $tw} { dict set wide $x0 $tw }
        set k [dict get $::spec::look text $style]; set tag "[dict get $k size]/[dict get $k weight]"
        dict lappend tags $x0 $tag
    }
    # The text, the bar of progress, and then each thing at the right end, in one chain
    foreach p [dict get $me inside] { if {[lindex $p 0] eq "fill"} { dict set wide [lindex $p 1] [expr {max([lindex $p 2], [dict exists $wide [lindex $p 1]] ? [dict get $wide [lindex $p 1]] : 0)}]; break } }
    set kids {}; dict for {n b} $boxes { if {[dict get $b in] eq $name} { lappend kids $b; dict set wide [expr {[dict get $b x] - $X}] [dict get $b w] } }
    set at 0; set c {}
    foreach x [lsort -integer [dict keys $wide]] { lappend c [expr {$x - $at}] gap [dict get $wide $x] size; set at [expr {$x + [dict get $wide $x]}] }
    lappend c [expr {$w - $at}] gap
    append s [chain x [expr {$F + 14}] 1 [run 0 $zoom $c]]
    dict for {x t} $tags { append s "<text x='[expr {($x + [dict get $wide $x] / 2.0) * $zoom}]' y='[expr {$F + 46}]' fill='$line' text-anchor='middle'>[join [lsort -unique -decreasing $t] { and }]</text>" }
    foreach b $kids { if {[dict get $b kind] eq "action"} { append s [chain x -12 -1 [run [expr {([dict get $b x] - $X) * $zoom}] $zoom [inner $b]]] } }
    append s [string map "#b3131b $line" [chain y -12 -1 $v]]
    if {[llength $kids]} { append s [chain y [expr {$R + 12}] 1 [run 0 $zoom [stack [list [lindex $kids 0]] $Y [expr {$Y + $h}]]]] }
    append s [chain y [expr {$R + ([llength $kids] ? 46 : 12)}] 1 [list [list 0 $F [n $h] size]]]
    return [figure $png $W $H $X $Y $w $h $zoom {34 38 78 54} $s]
}
proc draw::page {title sub body} { return "<section><h1>[esc $title]</h1><p class='sub'>[esc $sub]</p>$body</section>" }
proc draw::html {title pages font foot} {
    set css {
        @page{size:8.5in 11in;margin:0}*{box-sizing:border-box;margin:0;padding:0}
        body{font:14px/20px I;color:#14212b;-webkit-print-color-adjust:exact;font-variant-numeric:tabular-nums}
        section{width:816px;height:1056px;padding:44px 48px;position:relative;break-after:page;overflow:hidden}
        section:after{content:attr(data-foot);position:absolute;left:48px;bottom:24px;font-size:11px;color:#52616c}
        h1{font-size:26px;line-height:32px;font-weight:700}.sub{font-size:15px;line-height:21px;color:#52616c;margin:2px 0 18px;max-width:680px}
        h2{font-size:15px;line-height:20px;font-weight:600;margin:16px 0 8px}h2 span{font-weight:400;color:#52616c}
        svg.fig{display:block;fill:none;stroke-width:1;overflow:visible}svg.fig text{font:600 11px I;stroke:none}svg.fig rect{fill:none}
        table{border-collapse:collapse;width:100%;font-size:13px;line-height:18px}th{text-align:left;color:#52616c;font-weight:600;font-size:12px}
        td,th{padding:5px 8px 5px 0;border-bottom:1px solid #d9e0e5;vertical-align:middle}td.r,th.r{text-align:right;padding-right:16px}
        .key{display:flex;gap:18px;font-size:11.5px;margin:0 0 14px}.key b{font-weight:600}.grid{display:grid;gap:20px 18px}
        .sw{width:104px;height:30px;border-radius:6px;display:flex;align-items:center;padding:0 8px;font-size:12px;font-weight:600;box-shadow:inset 0 0 0 1px #0002}table.say td:first-child{width:170px;font-weight:600}
    }
    return "<!DOCTYPE html><meta charset=utf-8><title>[esc $title]</title><style>@font-face{font-family:I;src:url($font);font-weight:100 900}$css</style>[string map [list <section> "<section data-foot='[esc $foot]'>"] [join $pages ""]]<script>for(const i of document.querySelectorAll('image')){const p=new Image;p.onload=()=>{const c=document.createElement('canvas');const k=Math.min(1,i.getBoundingClientRect().width*2/p.width);c.width=p.width*k;c.height=p.height*k;const g=c.getContext('2d');g.imageSmoothingQuality='high';g.drawImage(p,0,0,c.width,c.height);i.setAttribute('href',c.toDataURL('image/jpeg',.8))};p.src=i.getAttribute('href')}document.fonts.ready.then(()=>{const t=\[...document.querySelectorAll('section')].filter(s=>\[...s.children].some(c=>c.getBoundingClientRect().bottom-s.getBoundingClientRect().top>1020||c.scrollWidth>722)).map(s=>s.querySelector('h1').textContent);if(t.length)document.title='TOO LARGE: '+t.join(', ')})</script>"
}
proc draw::key {} {
    return "<div class='key'><b style='color:#b3131b'>Red: a width or a height</b><b style='color:#0b6e4f'>Green: free space</b><b style='color:#7a1fa2'>Violet: the line of the text, and its size/weight</b></div>"
}

# The parts of a page: cards with rows, labels, notes, and the two small windows that
# float over the chart. Each proc takes the boxes so far and gives them back with its own.

# The lines of a text that has a width, broken between words.
proc real::wrap {style words width} {
    set out {}; set line ""
    foreach w [split $words " "] {
        set try [expr {$line eq "" ? $w : "$line $w"}]
        if {$line ne "" && [text $style $try] > $width} { lappend out $line; set line $w } else { set line $try }
    }
    return [lappend out $line]
}
proc real::box {kind x y w h in state inside} { dict create kind $kind x $x y $y w $w h $h in $in state $state inside $inside }
proc real::high {style} { dict get $::spec::look text $style line }

# What stands at the right end of a row: {NAME KIND WIDTH HEIGHT STATE INSIDE} from left to right.
proc real::ends {n c hand has} {
    set touch [spec::size touch $hand]; set out {}
    set mine [expr {[dict exists $c state] ? [dict get $c state] : "rest"}]
    foreach k {press then} {
        if {![dict exists $c $k]} continue
        lassign [dict get $c $k] name words
        lassign [inside [dict create words $words] $hand 0 action] w in
        lappend out [list $name action $w $touch [expr {[dict exists $has $name] ? [dict get $has $name] : $mine}] $in]
    }
    if {[dict exists $c steps]} {
        set w [dict get $::spec::look control steps props width]; set v [dict get $c steps]; set t [text body $v]
        lappend out [list $n-less button $touch $touch [expr {[dict exists $c least] ? "off" : $mine}] [lindex [inside {sign minus} $hand 0] 1]]
        lappend out [list $n-value frame $w $touch rest [list [list text [expr {($w - $t) / 2}] $t $v body ink [line $touch body]]]]
        lappend out [list $n-plus button $touch $touch $mine [lindex [inside {sign plus} $hand 0] 1]]
    }
    if {[dict exists $c choice]} {
        set hair [spec::size hair $hand]; set at $hair; set words {}
        foreach v [dict get $c choice] {
            set t [text body $v]; set w [expr {max($t + 2 * [spec::size small $hand], [spec::size least $hand])}]
            lappend words [list $v $at $w [expr {($w - $t) / 2}] $t]; incr at $w
        }
        lappend out [list $n-choice choice [expr {$at + $hair}] $touch $mine $words]
    }
    if {[dict exists $c switch]} {
        set p [dict get $::spec::look control switch props]; set w [dict get $p width]; set h [dict get $p height]; set k [dict get $p knob]
        set st [dict get $::spec::look control switch states [dict get $c switch]]; set in [expr {($h - $k) / 2}]
        lappend out [list $n-switch frame $w $h $mine [list \
            [list fill 0 $w [dict get $st fill] [list r-12 {*}[expr {$mine eq "focus" ? "ring" : ""}]] "" 0 $h] \
            [list fill [expr {[dict get $c switch] eq "on" ? $w - $k - $in : $in}] $k [dict get $st ink] r-9 "" $in $k]]]
    }
    if {[dict exists $c field]} {
        set st [dict get $::spec::look control field states $mine]; set w [dict get $::spec::look control field props width]; set pad [spec::size normal $hand]
        set v [dict get $c field]; set t [text body $v]
        set in [list [list fill 0 $w [dict get $st fill] [list e-[dict get $st edge] r-6 {*}[expr {[dict exists $st ring] ? "ring" : ""}]] "" 0 $touch] [list text $pad $t $v body [dict get $st ink] [line $touch body]]]
        if {[dict exists $st ring]} { lappend in [list fill [expr {$pad + $t + 2}] 2 ink "" "" [expr {($touch - 20) / 2}] 20] }
        lappend out [list $n-field frame $w $touch $mine $in]
    }
    if {[dict exists $c end]} {
        set s [spec::size sign $hand]
        lappend out [list $n-end frame $s $s $mine [list [list sign 0 $s [dict get $c end] "" [expr {[dict exists $c endink] ? [dict get $c endink] : "soft"}]]]]
    }
    return $out
}

# One row of a card, as {HEIGHT BOXES}. Its height comes from what is in it.
proc real::item {n c x y w hand has card} {
    set pad [spec::size wide $hand]; set right [spec::size normal $hand]; set gap [spec::size small $hand]; set touch [spec::size touch $hand]
    set ends [ends $n $c $hand $has]; set sum 0; set tallest 0
    foreach e $ends { incr sum [expr {[lindex $e 2] + ($sum ? ([string match *-less [lindex $e 0]] || [string match *-value [lindex $e 0]] || [string match *-plus [lindex $e 0]] ? 0 : $gap) : 0)}]; set tallest [expr {max($tallest, [lindex $e 3])}] }
    set room [expr {$w - $pad - $right - ($sum ? $sum + $right : 0)}]
    set value [expr {[dict exists $c value] ? [dict get $c value] : ""}]
    set vw [expr {$value eq "" ? 0 : [text sub $value]}]
    set lines {}; set T 0
    foreach {key style ink} {words body ink below sub soft} {
        if {![dict exists $c $key]} continue
        foreach l [wrap $style [dict get $c $key] [expr {$room - ($key eq "words" && $vw ? $vw + $right : 0)}]] { lappend lines [list $l $style $ink $T]; incr T [high $style] }
    }
    if {[dict exists $c belowink]} { set lines [lmap l $lines { if {[lindex $l 1] eq "sub"} { lset l 2 [dict get $c belowink] }; set l }] }
    set done [dict exists $c done]; set ph [dict get $::spec::look control progress props height]
    if {$done} { incr T [expr {$gap + $ph}] }
    set h [expr {max($T + 2 * $right, $tallest + ($tallest >= $touch ? 2 * $gap : 0), $touch)}]
    set top [expr {($h - $T) / 2}]; set in {}
    set state [expr {[dict exists $has $n] ? [dict get $has $n] : "rest"}]
    set t [spec::size tiny $hand]
    switch $state {
        pointer { lappend in [list fill $t [expr {$w - 2 * $t}] press r-6 "" $t [expr {$h - 2 * $t}]] }
        pressed { lappend in [list fill $t [expr {$w - 2 * $t}] line r-6 "" $t [expr {$h - 2 * $t}]] }
        focus   { lappend in [list fill $t [expr {$w - 2 * $t}] card {r-6 ring} "" $t [expr {$h - 2 * $t}]] }
    }
    foreach l $lines { lassign $l words style ink at; lappend in [list text $pad [text $style $words] $words $style $ink [expr {$top + $at + [line [high $style] $style]}]] }
    if {$vw} { lappend in [list text [expr {$pad + $room - $vw}] $vw $value sub soft [expr {$top + [line [high body] body]}]] }
    if {$done} {
        set at [expr {$top + $T - $ph}]
        lappend in [list fill $pad $room press r-3 "" $at $ph] [list fill $pad [expr {round($room * [dict get $c done] / 100.0)}] go r-3 "" $at $ph]
    }
    set out [list $n [box item $x $y $w $h $card rest $in]]
    set ex [expr {$x + $w - $right - $sum}]; set first 1
    foreach e $ends {
        lassign $e name kind ew eh st inside
        if {!$first && ![regexp -- {-(value|plus)$} $name]} { incr ex $gap }
        set first 0; set ey [expr {$y + ($h - $eh) / 2}]
        if {$kind eq "choice"} {
            lappend out $name [box frame $ex $ey $ew $eh $n rest [list [list fill 0 $ew press [list r-6 {*}[expr {$st eq "focus" ? "ring" : ""}]] "" 0 $eh]]]
            set hair [spec::size hair $hand]
            foreach v $inside {
                lassign $v words vx ww tx tw
                set on [expr {[dict get $c at] eq $words}]
                lappend out $n-[string tolower $words] [box button [expr {$ex + $vx}] [expr {$ey + $hair}] $ww [expr {$eh - 2 * $hair}] $name [expr {$on ? "chosen" : "rest"}] [list [list text $tx $tw $words body ""]]]
            }
        } else { lappend out $name [box $kind $ex $ey $ew $eh $n $st $inside] }
        incr ex $ew
    }
    return [list $h $out]
}
# Two buttons in a row: as wide as the card (pair), or as wide as their words (answers).
proc real::two {n c x y w hand has card} {
    set pad [spec::size wide $hand]; set right [spec::size normal $hand]; set gap [spec::size small $hand]; set touch [spec::size touch $hand]
    set pair [expr {[dict get $c kind] eq "pair"}]
    set h [expr {$touch + ($pair ? 2 * $right : $right)}]; set by [expr {$y + ($pair ? $right : 0)}]
    set out [list $n [box item $x $y $w $h $card rest {}]]; set bx [expr {$x + $pad}]; set half [expr {($w - $pad - $right - $gap) / 2}]
    foreach k {first second} {
        lassign [dict get $c $k] name words
        set tw [text body $words]; set bw [expr {$pair ? $half : $tw + 2 * $right}]
        set st [expr {[dict exists $has $name] ? [dict get $has $name] : !$pair && $k eq "first" ? "main" : "rest"}]
        lappend out $name [box action $bx $by $bw $touch $n $st [list [list text [expr {($bw - $tw) / 2}] $tw $words body ""]]]
        incr bx [expr {$bw + $gap}]
    }
    return [list $h $out]
}
# The rows of one card, with a line between two of them. Gives {HEIGHT BOXES}.
proc real::rows {kids x y w hand has card} {
    set at $y; set out {}; set last ""; set pad [spec::size wide $hand]; set l [spec::size stroke $hand]
    foreach {n c} $kids {
        set kind [dict get $c kind]
        if {$last ne "" && $kind ne "answers"} {
            lappend out $n-line [box frame [expr {$x + $pad}] $at [expr {$w - $pad - $l}] $l $card rest [list [list fill 0 [expr {$w - $pad - $l}] line "" "" 0 $l]]]; incr at $l
        }
        lassign [[expr {$kind eq "row" ? "item" : "two"}] $n $c $x $at $w $hand $has $card] h more
        lappend out {*}$more; incr at $h; set last $n
    }
    return [list [expr {$at - $y}] $out]
}
# The title of a page or of a pop-up, with its buttons.
proc real::head {out name p x y w hand has small} {
    set touch [spec::size touch $hand]; set gap [spec::size small $hand]; set style [expr {$small ? "body" : "title"}]
    set h [expr {$touch + 2 * ($small ? [spec::size tiny $hand] : $gap)}]; set by [expr {$y + ($h - $touch) / 2}]
    set t [dict get $p title]; set tx [expr {[dict exists $p back] ? $gap + $touch : $small ? [spec::size wide $hand] : 2 * [spec::size normal $hand] + [spec::size tiny $hand]}]
    dict set out $name-head [box head $x $y $w $h $name rest [list [list text $tx [text $style $t] $t $style ink [line $h $style]]]]
    if {[dict exists $p back]} { dict set out back [box button [expr {$x + $gap}] $by $touch $touch $name [state $has back {}] [lindex [inside {sign back} $hand 0] 1]] }
    dict set out close [box button [expr {$x + $w - ($small ? [spec::size tiny $hand] : $gap) - $touch}] $by $touch $touch $name [state $has close {}] [lindex [inside {sign close} $hand 0] 1]]
    return $out
}

# A page from the right side, full height. `between TOP FOOT` names the two bars, and
# `full SIZE` the sizes on which it takes the whole width and covers the bar at the top.
proc real::page {out name p kids size hand W H has} {
    variable safe; lassign $safe it ir ib il
    set full [expr {[dict exists $p full] && [on $size [dict get $p full]]}]; set y 0; set foot $H
    if {[dict exists $p between]} {
        lassign [dict get $p between] top low
        if {$full} { dict for {n b} $out { if {$n eq $top || [dict get $b in] eq $top} { dict unset out $n } }
        } elseif {[dict exists $out $top]} { set y [dict get $out $top h] }
        if {[dict exists $out $low]} { set foot [dict get $out $low y] }
    }
    # The color of the page goes to the edge of the screen, and all that is on it stays inside.
    set w [expr {$full ? $W - $il - $ir : [spec::size [dict get $::spec::look control page props width] $hand]}]; set x [expr {$W - $ir - $w}]
    set side [spec::size normal $hand]; set cw [expr {$w - 2 * $side}]; set cx [expr {$x + $side}]
    set left [expr {$full ? 0 : $x}]; dict set out $name [box page $left $y [expr {$W - $left}] [expr {$foot - $y}] "" "" {}]
    set over $y; if {!$y} { set y $it }; set at $y; if {$foot < $H} { set ib 0 }
    if {[dict exists $p title]} { set out [head $out $name $p $x $y $w $hand $has 0]; incr at [dict get $out $name-head h] } else { incr at $side }
    set list {}; dict for {n c} $kids { lappend list [list $n $c] }
    set last ""
    for {set i 0} {$i < [llength $list]} {} {
        lassign [lindex $list $i] n c; incr i; set kind [dict get $c kind]
        # A label with `high` is as high as a button, and so has its space above and below already.
        set high [dict exists $c high]
        if {$last ne "" && $last ne "high"} { incr at [spec::size [expr {$last eq "label" || $high ? "tiny" : $kind eq "note" ? "small" : "normal"}] $hand] }
        set last [expr {$high ? "high" : $kind}]; set pad [spec::size wide $hand]
        if {$high} {
            set touch [spec::size touch $hand]; set t [dict get $c words]
            dict set out $n [box item $cx $at $cw $touch $name rest [list [list text $pad [text label $t] $t label soft [line $touch label]]]]
            if {[dict exists $c menu]} { set m [dict get $c menu]; dict set out $m [box button [expr {$cx + $cw - $touch}] $at $touch $touch $n [state $has $m {}] [lindex [inside {sign more} $hand 0] 1]] }
            incr at $touch; continue
        }
        if {$kind in {label note}} {
            set style [expr {$kind eq "label" ? "label" : "sub"}]; set in {}; set h 0
            foreach l [wrap $style [dict get $c words] [expr {$cw - 2 * $pad}]] { lappend in [list text $pad [text $style $l] $l $style soft [expr {$h + [line [high $style] $style]}]]; incr h [high $style] }
            dict set out $n [box item $cx $at $cw $h $name rest $in]; incr at $h; continue
        }
        if {$kind ne "card"} { error "$n stands on no card" }
        set rows {}
        while {$i < [llength $list] && [dict get [lindex $list $i 1] kind] in {row pair answers}} { lappend rows {*}[lindex $list $i]; incr i }
        lassign [rows $rows $cx $at $cw $hand $has $n] h more
        dict set out $n [box card $cx $at $cw $h $name rest {}]
        foreach {k b} $more { dict set out $k $b }
        incr at $h
    }
    set need [expr {$at + $side + $ib - $y}]; dict set out $name need [expr {$need + $y - $over}]
    if {$need > $foot - $y} {
        set hh [dict get $out $name-head h]; set see [expr {$foot - $y - $hh}]; set tw [dict get $::spec::look control scroll props width]
        set th [expr {round($see * double($see) / ($need - $hh))}]
        dict set out $name-scroll [box frame [expr {$x + $w - ($side + $tw) / 2}] [expr {$y + $hh}] $tw $th $name rest [list [list fill 0 $tw soft r-3 "" 0 $th]]]
    }
    return $out
}
# The rows that a button on a page opens: `of BUTTON`. It is as wide as its longest row, and stands
# below the button, with its right edge under that of the button.
proc real::menu {out name p kids size hand W H has} {
    set b [dict get $out [dict get $p of]]; set pad [spec::size small $hand]; set touch [spec::size touch $hand]; set w 0
    dict for {n c} $kids { set w [expr {max($w, [lindex [inside $c $hand 0] 0])}] }
    set x [expr {[dict get $b x] + [dict get $b w] - $w - 2 * $pad}]; set y [expr {[dict get $b y] + [dict get $b h]}]
    dict set out $name [box popup $x $y [expr {$w + 2 * $pad}] [expr {2 * $pad + [dict size $kids] * $touch}] "" "" {}]; incr y $pad
    dict for {n c} $kids { dict set out $n [box row [expr {$x + $pad}] $y $w $touch $name [state $has $n $c] [lindex [inside $c $hand $w] 1]]; incr y $touch }
    return $out
}
# A small window that floats over the chart: `at X Y`.
proc real::popup {out name p kids size hand W H has} {
    lassign [dict get $p at] x y; set w [dict get $::spec::look control popup props width]; set list {}
    dict for {n c} $kids { lappend list $n $c }
    set inner [head {} $name $p $x $y $w $hand $has 1]; set hh [dict get $inner $name-head h]
    lassign [rows $list $x [expr {$y + $hh}] $w $hand $has $name] h more
    dict set out $name [box popup $x $y $w [expr {$hh + $h}] "" "" {}]
    return [dict merge $out $inner $more]
}
# One sentence at the foot of the chart, with one button: `at X Y, words "...", press NAME "..."`.
proc real::message {out name p kids size hand W H has} {
    lassign [dict get $p at] x y; set pad [spec::size wide $hand]; set t [spec::size tiny $hand]; set touch [spec::size touch $hand]
    set tw [text body [dict get $p words]]; lassign [dict get $p press] n words
    lassign [inside [dict create words $words] $hand 0] bw in
    set h [expr {$touch + 2 * $t}]; set w [expr {$pad + $tw + $pad + $bw + $t}]
    dict set out $name [box message $x $y $w $h "" rest [list [list text $pad $tw [dict get $p words] body ink [line $h body]]]]
    dict set out $n [box button [expr {$x + $w - $t - $bw}] [expr {$y + $t}] $bw $touch $name [state $has $n {}] $in]
    return $out
}
# Rows that hang from a bar, each as wide as its words, or as wide as the window on the sizes
# after `wide`. `above NAME` puts them over a card that floats, or over the bar at the foot.
# A `tag` is no button: it stands on the bar, and says what the button below it shows.
proc real::hang {out name p kids size hand W H has} {
    if {![dict size $kids]} { return $out }
    set high [spec::size tool $hand]; set gap [spec::size small $hand]; set pad [spec::size normal $hand]; set full [expr {[dict exists $p wide] && [on $size [dict get $p wide]]}]
    variable safe; lassign $safe it ir ib il; set off 0
    # On a phone on its side the words begin below the first button of the bar.
    if {[dict exists $p under] && $il} { set off [expr {[dict get $out [dict get $p under] from] - [spec::size hair $hand]}] }
    set rows {}; set most 0; set sum 0
    dict for {n c} $kids {
        if {[dict get $c kind] eq "tag"} {
            set h [spec::size tag $hand]; set w [text body [dict get $c words]]
            lappend rows $n [expr {$w + 2 * $pad}] $h [list [list text $pad $w [dict get $c words] body goink [line $h body]]] 0; set most [expr {max($most, $w + 2 * $pad)}]; incr sum $h; continue
        }
        lassign [inside $c $hand 0] w in; set h $high; incr w $off; set in [lmap i $in { lset i 1 [expr {[lindex $i 1] + $off}] }]
        set in [lmap i $in { if {[lindex $i 0] eq "text"} { set i [concat [lrange $i 0 5] [line $h body]] }; set i }]
        if {[dict exists $c below]} {
            set h [expr {[high body] + [high sub] + 2 * $gap}]; set at [lindex $in end 1]; set tw [text sub [dict get $c below]]
            set in [lmap i $in { if {[lindex $i 0] eq "text"} { lset i 6 [expr {$gap + [line [high body] body]}] }; set i }]
            lappend in [list text $at $tw [dict get $c below] sub soft [expr {$gap + [high body] + [line [high sub] sub]}]]; set w [expr {max($w, $at + $tw + $pad)}]
        }
        if {[dict exists $c end]} { incr w [expr {$gap + [spec::size sign $hand]}] }
        if {$full} { set w $W }
        if {[dict exists $c end]} { set s [spec::size sign $hand]; lappend in [list sign [expr {$w - $pad - $s - ($full && $ir ? $off : 0)}] $s [dict get $c end] "" [expr {[dict exists $c ink] ? [dict get $c ink] : "soft"}]] }
        lappend rows $n $w $h $in [dict exists $c below]; set most [expr {max($most, $w)}]; incr sum $h
    }
    if {[dict exists $p above]} { set b [dict get $out [dict get $p above]]; set x [expr {min([dict get $b x], $W - $ir - $most - $gap)}]; set y [expr {[dict get $b y] - $gap - $sum}]
        if {[dict get $b kind] eq "bar"} { set x [expr {$full ? 0 : [dict get $b from]}]; set y [expr {[dict get $b y] - $sum}] }
    } else { set b [dict get $out [dict get $p under]]; set x 0; set y [expr {[dict get $b y] + [dict get $b h]}] }
    dict set out $name [box hang $x $y $most $sum "" "" {}]
    foreach {n w h in two} $rows {
        dict set out $n [box [expr {[dict get $kids $n kind] eq "tag" ? "tag" : "strip"}] $x $y $w $h $name [state $has $n [dict get $kids $n]] $in]; if {$two} { dict set out $n lines 2 }
        if {[dict exists $p calm]} { dict set out $n calm 1 }
        incr y $h
    }
    return $out
}
# The line that shows how long a distance is, on the chart itself and with no card. It stands at
# the right end, above the bar at the foot, or the card at rest, and above each row that stands on it.
proc real::ruler {out name p kids size hand W H has} {
    variable safe; lassign $safe it ir ib il; set gap [spec::size small $hand]; set long [dict get $p long]; set words [dict get $p words]
    set tw [text label $words]; set w [expr {$long + $gap + $tw + 6}]; set h 20; set foot [expr {$H - $ib}]; set right [expr {$W - $ir}]
    dict for {n b} $out { if {[dict get $b kind] eq "bar" && [dict get $b y]} { set foot [dict get $b y]; set right [expr {min($right, [dict get $b to])}] } }
    dict for {n b} $out { if {[dict get $b kind] in {hang float} && [dict get $b y] > $H / 2} { set foot [expr {min($foot, [dict get $b y])}] } }
    set in {}; set low 15
    foreach {color more} {card 1 ink 0} {
        foreach {x wide top high} [list 2 $long [expr {$low - 2}] 2 2 2 [expr {$low - 8}] 8 $long 2 [expr {$low - 8}] 8] {
            lappend in [list fill [expr {$x - $more}] [expr {$wide + 2 * $more}] $color "" "" [expr {$top - $more}] [expr {$high + 2 * $more}]]
        }
    }
    # Half of it would say nothing, so it goes while an open list needs its place.
    set x [expr {$right - $gap - $w}]; set y [expr {$foot - $h - $gap}]
    dict for {n b} $out { if {[dict get $b kind] eq "window" && $x < [dict get $b x] + [dict get $b w] + $gap && [dict get $b x] < $x + $w && $y < [dict get $b y] + [dict get $b h] && [dict get $b y] < $y + $h} { return $out } }
    set at [expr {$long + $gap + 3}]; lappend in [list edge $at $tw $words label card $low] [list text $at $tw $words label ink $low]
    dict set out $name [box ruler $x $y $w $h "" rest $in]
    return $out
}
# The cross on the chart: `at middle` of what the bars leave free, or `at X Y` for a pointer.
# It has an open middle, and an edge in the color of a card, so it is seen on each color.
proc real::mark {out name p kids size hand W H has} {
    set long [spec::size [expr {$hand eq "mouse" ? "normal" : "wide"}] $hand]; set hole 5; set all [expr {2 * ($long + $hole) + 2}]
    lassign [dict get $p at] x y
    if {$hand ne "mouse"} {
        set top 0; set foot $H
        dict for {n b} $out { if {[dict get $b kind] eq "bar"} { if {[dict get $b y]} { set foot [dict get $b y] } else { set top [dict get $b h] } } }
        set x [expr {$W / 2}]; set y [expr {($top + $foot) / 2}]
    }
    set in {}; set mid [expr {$all / 2}]
    foreach {color more} {card 2 ink 0} {
        foreach at [list 0 [expr {$all - $long}]] {
            set a [expr {$at ? $at - $more : 0}]; set l [expr {$long + $more}]
            lappend in [list fill $a $l $color "" "" [expr {$mid - 1 - $more}] [expr {2 + 2 * $more}]] [list fill [expr {$mid - 1 - $more}] [expr {2 + 2 * $more}] $color "" "" $a $l]
        }
    }
    dict set out $name [box mark [expr {$x - $mid}] [expr {$y - $mid}] $all $all "" rest $in]
    return $out
}
# A few parts that float over the chart: `at foot right`, or `at X Y`.
proc real::float {out name p kids size hand W H has} {
    set high [spec::size tool $hand]; set pad [spec::size hair $hand]; set off [spec::size small $hand]; set two [expr {[dict exists $p two] && [on $size [dict get $p two]]}]
    variable safe; lassign $safe it ir ib il
    set group [group $kids left $hand $high $two]; set w [expr {[total $group] + 2 * $pad}]; set h [expr {$high + 2 * $pad}]
    lassign [dict get $p at] x y
    if {$x eq "foot"} { set x $W; set y $H }
    set x [expr {max($il + $off, min($x, $W - $ir - $w - $off))}]; set y [expr {max($it + $off, min($y, $H - $ib - $h - $off))}]
    dict set out $name [box float $x $y $w $h "" "" {}]
    if {$two} { dict set out $name lines 2 }
    set out [dict merge $out [seat $group [expr {$x + $pad}] [expr {$y + $pad}] $high $name $has]]
    if {[dict exists $p calm]} { dict for {n b} $out { if {$n eq $name || [dict get $b in] eq $name} { dict set out $n calm 1 } } }
    return $out
}

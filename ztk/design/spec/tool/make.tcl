# Makes the PDF of one screen file, or of the look: see README.md.
#     ztk --headless --scale 2 --allow file,exec,channels,env tool/make.tcl FILE.spec FOLDER CHROMIUM FONT
set here [file dirname [file normalize [info script]]]
lassign $argv file out chrome font
set file [file normalize $file]; set out [file normalize $out]; set dir [file dirname $file]; set base [file rootname [file tail $file]]
file mkdir $out/shots
foreach f {check parts} { source [file join $here $f.tcl] }
proc pdf {title pages} {
    set f [open $::out/$::base.html w]; fconfigure $f -encoding utf-8
    puts $f [draw::html $title $pages file://$::font "Made from $::base.spec. All lengths are points."]; close $f
    catch { exec $::chrome --headless --no-sandbox --disable-gpu --disable-background-networking --disable-component-update --no-pdf-header-footer --allow-file-access-from-files --virtual-time-budget=8000 --print-to-pdf=$::out/$::base.pdf file://$::out/$::base.html 2>@1 }
    say [file exists $::out/$::base.pdf] "$::out/$::base.pdf"
    # A page that is too full writes its name into the title of the PDF.
    if {[catch {exec pdfinfo $::out/$::base.pdf 2>@1} info]} { say 0 "pdfinfo does not run, so nobody knows if a page is cut"; return }
    set large ""; regexp -line {TOO LARGE: (.*)$} $info -> large
    say [expr {$large eq ""}] "nothing on a page is cut[expr {$large eq "" ? "" : ": $large"}]"
}

# --- The look ---
# A pop-up is one card: its rows count as parts of it, for the measures.
proc floatCard {boxes} {
    dict for {n b} $boxes { if {[dict get $b in] eq "pop" && [dict get $b kind] eq "item"} { lappend rows $n } }
    dict set boxes all [real::box card [dict get $boxes pop x] [dict get $boxes [lindex $rows 0] y] [dict get $boxes pop w] [expr {[dict get $boxes pop y] + [dict get $boxes pop h] - [dict get $boxes [lindex $rows 0] y]}] pop rest {}]
    foreach n $rows { dict set boxes $n in all }
    return $boxes
}
proc figurePair {day night W H part zoom} {
    lassign $part x y w h; set t "<div style='display:grid;grid-template-columns:1fr 1fr;gap:18px'>"
    foreach p [list $day $night] { append t "<div>[draw::figure $p $W $H $x $y $w $h $zoom {0 0 0 0} ""]</div>" }
    return "$t</div>"
}
proc lookPages {} {
    set L $::spec::look; set pages {}
    set t "<table><tr><th>Name<th>Day<th>Dusk<th>Night<th>For</tr>"
    dict for {n c} [dict get $L colors] {
        append t "<tr><td><b>$n</b>"
        foreach s {day dusk night} {
            set v [dict get $c $s]; set on [expr {[spec::contrast $v #ffffff] > 4 ? "#fff" : "#000"}]
            append t "<td><div class='sw' style='background:$v;color:$on'>$v</div>"
        }
        append t "<td>[draw::esc [dict get $c for]]</tr>"
    }
    lappend pages [draw::page "Colors" "Each color has one name and one job. At dusk the app takes the colors of the night, as today." "$t</table>"]
    set t "<table><tr><th>Pair<th class=r>Least<th class=r>Day<th class=r>Dusk<th class=r>Night<th>Why</tr>"
    foreach r [dict get $L rules] {
        lassign $r rule why; lassign $rule what a b least
        if {$what ne "contrast"} continue
        append t "<tr><td><b>$a</b> on <b>$b</b><td class=r>$least"
        foreach s {day dusk night} { append t "<td class=r>[format %.1f [spec::contrast [spec::color $a $s] [spec::color $b $s]]]" }
        append t "<td>[draw::esc $why]</tr>"
    }
    lappend pages [draw::page "Contrast" "The program counts it, and the run fails below the least." "$t</table>"]
    set t "<table><tr><th>Name<th class=r>Size<th class=r>Weight<th class=r>Line<th>As it looks<th>For</tr>"
    dict for {n c} [dict get $L text] { append t "<tr style='height:38px'><td style='width:90px'><b>$n</b><td class=r style='width:60px'>[dict get $c size]<td class=r style='width:60px'>[dict get $c weight]<td class=r style='width:60px'>[dict get $c line]<td style='width:200px;font-size:[dict get $c size]px;font-weight:[dict get $c weight]'>Severn River 5.4<td>[draw::esc [dict get $c for]]</tr>" }
    append t "</table><h2>Sizes <span>with a mouse, and with a finger</span></h2><table><tr><th>Name<th class=r>Mouse<th class=r>Finger<th>At this size<th>For</tr>"
    dict for {n c} [dict get $L sizes] {
        set f [dict get $c finger]; set m [dict get $c mouse]
        append t "<tr><td><b>$n</b><td class=r>$m<td class=r>$f<td><div style='display:flex;gap:8px;align-items:flex-end[expr {$m > 52 ? ";display:none" : ""}]'><div style='width:${m}px;height:${m}px;background:#0b5cad'></div>[expr {$f != $m ? "<div style='width:${f}px;height:${f}px;background:#8ab4dc'></div>" : ""}]</div><td>[draw::esc [dict get $c for]]</tr>"
    }
    lappend pages [draw::page "Text and sizes" "Five sizes of text, and few steps of space. A screen takes them by name." "$t</table>"]
    # The button: real controls, each state in a row of its own
    set states [dict get $L control button states]
    set f [open $::out/button.txt w]; fconfigure $f -encoding utf-8; puts $f [buttonText $L]; close $f
    set screen [spec::readScreen $::out/button.txt]; file delete $::out/button.txt
    lassign [take $screen mouse "" day] png boxes texts W H
    set t "[draw::key]<div style='display:grid;grid-template-columns:120px 300px 300px;gap:0'><div></div><h2 style='margin:0 0 6px'>Day</h2><h2 style='margin:0 0 6px'>Night</h2>"
    lassign [take $screen mouse "" night] night
    set i 0
    dict for {s c} $states {
        append t "<div style='height:43px;display:flex;align-items:center'><b>[draw::esc [dict get $c for]]</b></div>"
        foreach p [list $png $night] { append t "<div>[draw::figure $p $W $H 0 [expr {$i * 56}] 340 48 0.85 {0 0 0 0} ""]</div>" }
        incr i
    }
    append t "</div>"
    foreach hand {mouse finger} {
        lassign [take $screen $hand "" day] png boxes texts W H
        set w 0; dict for {n b} $boxes { if {[dict get $b in] eq "pointer"} { set w [expr {$w + [dict get $b w]}] } }
        dict set boxes pointer w $w
        append t "<h2>With a $hand <span>under the pointer, so that its edge shows</span></h2>[draw::near $png $boxes $texts pointer $W $H 1.75]"
    }
    lappend pages [draw::page "The button" [dict get $L control button for] $t]
    # Each other control: one row for each state, by day and at night, and then its measures
    set f [open $::out/parts.txt w]; fconfigure $f -encoding utf-8; puts $f [partsText $L]; close $f
    set screen [spec::readScreen $::out/parts.txt]; file delete $::out/parts.txt
    lassign [take $screen mouse open day 1] png boxes - W H; lassign [take $screen mouse open night 1] night
    set y 56; set b [dict get $boxes page]; set body [figurePair $png $night $W $H [list [dict get $b x] $y [dict get $b w] [expr {[dict get $b need] - $y}]] [expr {min(0.8, 640.0 / ([dict get $b need] - $y))}]]
    set t ""
    foreach k {action switch choice steps field progress} { append t "<tr><td style='width:90px'><b>$k</b><td>[draw::esc [dict get $L control $k for]].</tr>" }
    lappend pages [draw::page "What stands in a row" "Real controls, by day and at night. The words say the state." "$body<table style='margin-top:14px'>$t</table>"]
    foreach {title rows} {"Measures of a row" {switch-on steps choice field-focus}} {
        foreach hand {mouse finger} {
            lassign [take $screen $hand open day 1] png boxes texts W H; set t ""
            foreach r $rows { append t "<div style='margin-bottom:6px'>[draw::one $png $boxes $texts $r $W $H 1.3]</div>" }
            lappend pages [draw::page "$title with a $hand" "16 from the left edge to the words, 12 from the right edge, 12 above and below." "[draw::key]$t"]
        }
    }
    set f [open $::out/float.txt w]; fconfigure $f -encoding utf-8; puts $f [floatText]; close $f
    set screen [spec::readScreen $::out/float.txt]; file delete $::out/float.txt
    set t ""
    foreach s {day night} { lassign [take $screen mouse open $s] png boxes texts W H; append t "<h2>[string totitle $s]</h2>[draw::figure $png $W $H 0 0 $W $H [expr {700.0 / $W}] {0 0 0 0} ""]" }
    append t "<table style='margin-top:14px'>"
    foreach k {window page popup message} { append t "<tr><td style='width:90px'><b>$k</b><td>[draw::esc [dict get $L control $k for]].</tr>" }
    lappend pages [draw::page "What lies over the chart" "A list and a menu are the same window, and touch their button. Only what floats has a shadow: 4 down, 16 soft, 25 of 100." "$t</table>"]
    lassign [take $screen mouse open day] png boxes texts W H
    lappend pages [draw::page "Pop-up and message" "For a mouse." "[draw::key][draw::column $png [floatCard $boxes] pop $W $H 1.5]<div style='height:20px'></div>[draw::near $png $boxes $texts said $W $H 1.5]"]
    set t "<table><tr>[join [lmap h {"" Ember Lookout Why} { string cat <th> $h }] ""]</tr>"
    foreach d [dict get $L differ] { append t "<tr>"; foreach c $d { append t "<td[expr {$c eq [lindex $d 0] ? " style='width:110px;font-weight:600'" : ""}]>[draw::esc $c]" }; append t "</tr>" }
    lappend pages [draw::page "Lookout and Ember" "Ember is the look of ztk for a desk. Lookout is for a deck, and differs in these points only." "$t</table>"]
    return $pages
}

# --- A screen ---
proc screenPages {screen} {
    set name [dict get $screen name]; set pages {}; set figs {}
    foreach s [dict get $screen show] {
        # MOMENT on SIZE ... by SCHEME
        set moment [lindex $s 0]; set by [lsearch $s by]; set scheme [lindex $s [expr {$by + 1}]]
        foreach size [lrange $s 2 [expr {$by - 1}]] {
            lassign [take $screen $size $moment $scheme] png boxes texts W H
            set zoom [expr {$W > $H ? ([llength [lsearch -all -glob [dict get $screen show] "*desktop*"]] > 1 ? 540.0 : 650.0) / $W : min(270.0 / $W, ($H > 2 * $W ? 620.0 : 334.0) / $H)}]
            lappend figs [list [expr {$W > $H}] [expr {$H * $zoom + 88}] "<div><h2>[string totitle $size], $scheme[expr {$moment eq "open" ? "" : ". [draw::esc [dict get $screen moments $moment for]]"}] <span>$W × $H, [dict get $screen sizes $size hand]</span></h2>[draw::whole $png $boxes $W $H $zoom]</div>"]
        }
    }
    set wide {}; set tall {}
    foreach f $figs { if {[lindex $f 0]} { lappend wide [lindex $f 2] } else { lappend tall [lrange $f 1 2] } }
    set shots ""
    foreach c [dict get $screen compare] {
        set on [lsearch $c on]; set size [lindex $c [expr {$on + 1}]]
        if {[string match *: [lindex $c 0]]} {
            # One card of a page, in each of these moments
            set card [string trimright [lindex $c 0] :]; set two {}
            if {$card in {top foot}} { lappend edges [list $card $size [lrange $c 1 [expr {$on - 1}]]]; continue }
            foreach moment [lrange $c 1 [expr {$on - 1}]] {
                lassign [take $screen $size $moment day 1] png boxes texts W H
                set b [dict get $boxes $card]; set g 12
                lappend cards [list [dict get $b h] "<div><h2 style='margin:0 0 6px'>[draw::esc [dict get $screen moments $moment for]]</h2>[draw::figure $png $W $H [expr {[dict get $b x] - $g}] [expr {[dict get $b y] - 3}] [expr {[dict get $b w] + 2 * $g - 1}] [expr {[dict get $b h] + 6}] 0.8 {0 0 0 0} ""]</div>"]
            }
            continue
        }
        foreach moment [lrange $c 0 [expr {$on - 1}]] {
            lassign [take $screen $size $moment day] png boxes texts W H
            if {![info exists crop]} {
                lassign [take $screen $size open day] - all
                dict for {n b} $all { if {[dict get $b kind] eq "window"} { dict with b { set crop [list [expr {$x - 20}] 0 [expr {$w + 40}] [expr {$y + $h + 16}]] } } }
            }
            append shots "<div>[draw::figure $png $W $H {*}$crop [expr {220.0 / [lindex $crop 2]}] {0 0 0 0} ""]<div style='margin-top:4px;font-weight:600;font-size:13px'>[draw::esc [dict get $screen moments $moment for]]</div></div>"
        }
    }
    foreach {a b} $wide { lappend pages [draw::page [expr {$a eq [lindex $wide 0] ? $name : "$name in the window"}] [expr {$a eq [lindex $wide 0] ? [dict get $screen for] : "The same file in other moments."}] "[draw::key]$a$b"] }
    if {[info exists edges]} { foreach e $edges { lappend pages {*}[edgePages $screen {*}$e] } }
    # Two columns of cards on each page, filled from the top as long as there is room
    if {[info exists cards]} {
        set cols {"" ""}; set col 0; set used 0; set n 0
        foreach c [linsert $cards end {}] {
            set h [expr {$c eq "" ? 9999 : ([lindex $c 0] + 6) * 0.8 + 48}]
            if {$used + $h > 880} { incr col; set used 0
                if {$col == 2 || $c eq ""} { lappend pages [draw::page "$name in each state" [expr {[incr n] == 1 ? "Only this card changes. Each picture is the whole card, as it is then." : "The same card, further states."}] "<div class='grid' style='grid-template-columns:1fr 1fr;align-items:start'><div class='grid'>[lindex $cols 0]</div><div class='grid'>[lindex $cols 1]</div></div>"]; set cols {"" ""}; set col 0 }
            }
            if {$c ne ""} { lset cols $col "[lindex $cols $col][lindex $c 1]"; set used [expr {$used + $h}] }
        }
    }
    if {$shots ne ""} { lappend pages [draw::page "$name, step by step" "What a person sees, one after the other." "<div class='grid' style='grid-template-columns:repeat(3,1fr)'>$shots</div>"] }
    lappend pages {*}[flow $tall 2 "$name in the window" "The same file at the other sizes. At night only the colors change."]
    foreach d [dict get $screen devices] { lappend pages {*}[devicePages $screen $d] }
    foreach d [dict get $screen draw] {
        set on [lsearch $d on]; set size [lindex $d [expr {$on + 1}]]; set part [lindex $d 0]; set hand [dict get $screen sizes $size hand]
        set when [expr {[lindex $d $on+2] eq "at" ? [lindex $d $on+3] : "open"}]
        lassign [take $screen $size $when day 1] png boxes texts W H
        if {$on > 1 || ![dict exists $boxes $part] || [dict get $boxes $part kind] eq "item"} {
            set t ""
            foreach part [lrange $d 0 [expr {$on - 1}]] {
                # A row that the first moment has not is taken from the first moment that has it.
                set m open
                dict for {- p} [dict get $screen parts] { if {[dict exists $p children $part when]} { set m [lindex [dict get $p children $part when] 0] } }
                lassign [take $screen $size $m day 1] png boxes texts W H
                append t "<div style='margin-bottom:14px'>[draw::one $png $boxes $texts $part $W $H [expr {590.0 / [dict get $boxes $part w]}]]</div>"
            }
            lappend pages [draw::page "$name: rows on a $size" "For a $hand. A row has 12 above and below its text." "[draw::key]$t"]
            continue
        }
        if {[dict get $boxes $part kind] eq "page"} {
            set b [dict get $boxes $part]; set zoom [expr {min(1.3, 620.0 / [dict get $b w], 790.0 / [dict get $b h])}]
            lappend pages [draw::page "$name: the page on a $size" "All of it, for a $hand. [expr {[dict get $b need] > [dict get $screen sizes $size h] - 100 ? "It is longer than the window, so it scrolls below its title." : ""}]" "[draw::key][draw::column $png $boxes $part $W $H $zoom]"]
            continue
        }
        set b [dict get $boxes $part]; set zoom [expr {min(580.0 / [dict get $b w], 420.0 / [dict get $b h], 2.2)}]
        set pieces {}
        if {[dict get $b kind] eq "bar" && [dict get $b w] > 500} { set pieces [pieces $boxes $part] }
        set t "<h2>The numbers <span>x and y from the top left corner of the window</span></h2><table><tr><th>Part<th class=r>x<th class=r>y<th class=r>Width<th class=r>Height<th>Text<th class=r>Size<th class=r>Weight<th class=r>Line at y</tr>"
        dict for {n c} $boxes {
            if {$n ne $part && [dict get $c in] ne $part} continue
            set mine {}; foreach x $texts { if {[lindex $x 0] eq $n} { lappend mine $x } }
            foreach k {words points weight line} { set $k {} }
            foreach x $mine { lassign $x - - y - w style; lappend words [draw::esc $w]; lappend points [dict get $::spec::look text $style size]; lappend weight [dict get $::spec::look text $style weight]; lappend line $y }
            append t "<tr><td><b>$n</b><td class=r>[dict get $c x]<td class=r>[dict get $c y]<td class=r>[dict get $c w]<td class=r>[dict get $c h]<td>[join $words { · }]<td class=r>[join $points { · }]<td class=r>[join $weight { · }]<td class=r>[join [lsort -unique -integer $line] { · }]</tr>"
        }
        set kind [expr {[dict get $b kind] eq "bar" ? "The [expr {$part eq "top" ? "chart" : $part}] bar" : [dict get $b kind] eq "hang" ? "The rows" : [dict get $b kind] eq "float" ? "What floats" : [dict get $b kind] eq "tab" ? "The scale below the notch" : "The window"}]
        set note [expr {$when eq "open" ? "" : " [dict get $screen moments $when for]."}]
        if {[llength $pieces]} {
            set f ""
            foreach p $pieces { lassign $p long names; append f [draw::near $png $boxes $texts $part $W $H [expr {min(1.8, 570.0 / $long)}] $names] }
            lappend pages [draw::page "$name: [string tolower $kind] on a $size" "For a $hand, in pieces from left to right. The free space between them changes with the window.$note" "[draw::key]$f"]
            lappend pages [draw::page "$name: [string tolower $kind] on a $size, in numbers" "For a $hand." "$t</table>"]
            continue
        }
        lappend pages [draw::page "$name: [string tolower $kind] on a $size" "Drawn [num [format %.1f $zoom]] times as large, for a [dict get $screen sizes $size hand].$note" "[draw::key][draw::near $png $boxes $texts $part $W $H $zoom]$t</table>"]
    }
    # As many tables on a page as have room, counted from the lines of their words
    set t ""; set used 0
    dict for {title rows} [dict get $screen tables] {
        set high 70; foreach r $rows { incr high [expr {28 + 16 * (([string length [lindex $r 1]] - 1) / 80)}] }
        if {$used && $used + $high > 850} { lappend pages [draw::page "$name, in words" "What no picture shows." $t]; set t ""; set used 0 }
        incr used $high
        append t "<h2>[draw::esc $title]</h2><table class='say'><tr>[join [lmap h [lindex $rows 0] { string cat <th> [draw::esc $h] }] ""]</tr>"
        foreach r [lrange $rows 1 end] { append t "<tr>[join [lmap c $r { string cat <td> [draw::esc $c] }] ""]</tr>" }
        append t "</table>"
    }
    if {$t ne ""} { lappend pages [draw::page "$name, in words" "What no picture shows." $t] }
    return $pages
}
# The parts of a wide bar that touch each other, each group at most 420 wide: {WIDTH {NAME ...}}
proc pieces {boxes bar} {
    set kids {}; dict for {n b} $boxes { if {[dict get $b in] eq $bar} { lappend kids [list [dict get $b x] [dict get $b w] $n] } }
    set out {}; set names {}; set from 0; set end 0
    foreach k [lsort -integer -index 0 $kids] {
        lassign $k x w n
        if {[llength $names] && ($x > $end + 4 || $x + $w - $from > 420)} { lappend out [list [expr {$end - $from + 4}] $names]; set names {} }
        if {![llength $names]} { set from $x }
        lappend names $n; set end [expr {$x + $w}]
    }
    return [lappend out [list [expr {$end - $from + 4}] $names]]
}
# Figures {HEIGHT HTML} in COLS columns, on as many pages as they need
proc flow {figs cols title sub} {
    set pages {}; set body ""; set used 0
    for {set i 0} {$i < [llength $figs]} {incr i $cols} {
        set row [lrange $figs $i [expr {$i + $cols - 1}]]; set h [::tcl::mathfunc::max {*}[lmap f $row { lindex $f 0 }]]
        if {$body ne "" && $used + $h > 870} { lappend pages $body; set body ""; set used 0 }
        append body [join [lmap f $row { lindex $f 1 }] ""]; set used [expr {$used + $h + 20}]
    }
    if {$body ne ""} { lappend pages $body }
    return [lmap b $pages { draw::page $title $sub "[draw::key]<div class='grid' style='grid-template-columns:repeat($cols,1fr);align-items:start'>$b</div>" }]
}
# The same moment on each device, and then what each of them takes at its edges
proc devicePages {screen d} {
    set name [dict get $screen name]; set on [lsearch $d on]; set tall {}; set wide {}
    set t "<table><tr>[join [lmap h {Device Width Height Top Right Foot Left {Takes the layout of}} { string cat [expr {$h in {Device {Takes the layout of}} ? "<th>" : "<th class=r>"}] $h }] ""]</tr>"
    foreach size [lrange $d $on+1 end] {
        set z [dict get $screen sizes $size]; lassign [dict get $z inset] it ir ib il
        lassign [take $screen $size [lindex $d 0] day] png boxes - W H; set zoom [expr {$W > $H ? min(600.0 / $W, 330.0 / $H) : min(160.0 / $W, 330.0 / $H)}]
        set f [list [expr {$H * $zoom + ($W > $H ? 80 : 88)}] "<div><h2 style='margin:0 0 8px;font-size:13px;line-height:17px[expr {$W > $H ? "" : ";min-height:34px"}]'>[draw::esc [dict get $z title]] <span>$W × $H</span></h2>[draw::whole $png $boxes $W $H $zoom]</div>"]
        if {$W > $H} { lappend wide $f } else { lappend tall $f }
        append t "<tr><td><b>[draw::esc [dict get $z title]]</b>[join [lmap v [list $W $H $it $ir $ib $il] { string cat "<td class=r>" $v }] ""]<td>[expr {[dict get $z like] eq "" ? "its own" : "the [dict get $z like]"}]</tr>"
    }
    set sub "Green at an edge stays free of buttons. The color of a bar goes to the glass."
    return [concat [flow $tall 3 "$name on each device" $sub] [flow $wide 1 "$name on each device" $sub] [list [draw::page "$name: what each device takes" "The numbers are examples. The app asks the device, also when it is turned, and never keeps a list." "$t</table>"]]]
}
# The top or the foot of the window in each of these moments, one below the other
proc edgePages {screen edge size moments} {
    set figs {}; set pages {}; set W [dict get $screen sizes $size w]; set cols [expr {$W > 500 ? 1 : 2}]; set zoom [expr {$cols == 1 ? 700.0 / $W : 340.0 / $W}]
    foreach m $moments {
        lassign [take $screen $size $m day] png boxes - W H
        set y [expr {$edge eq "top" ? 60 : $H - 64}]; set low [expr {$edge eq "top" ? 0 : $H}]
        # A card that floats needs no picture of all that is below it.
        dict for {- b} $boxes { if {$edge eq "foot" && [dict get $b kind] eq "float"} { set low [expr {min($H, [dict get $b y] + [dict get $b h] + 14)}] } }
        dict for {n b} $boxes { if {$edge eq "top" && [dict get $b y] < $H / 2 && [dict get $b h] < $H / 2} { set y [expr {max($y, [dict get $b y] + [dict get $b h] + 14)}] } elseif {$edge eq "foot" && [dict get $b y] >= $H / 2} { set y [expr {min($y, [dict get $b y] - 14)}] } }
        lassign [expr {$edge eq "top" ? [list 0 $y] : [list [set y [expr {min($y, $low - 64)}]] [expr {$low - $y}]]}] from high
        lappend figs [list [expr {$high * $zoom + 46}] "<div><h2 style='margin:0 0 4px;font-size:13px'>[draw::esc [dict get $screen moments $m for]]</h2>[draw::figure $png $W $H 0 $from $W $high $zoom {0 0 0 0} ""]</div>"]
    }
    set body ""; set used 0; set name [dict get $screen name]
    foreach row [concat [lmap i [lsearch -all [lrepeat [expr {([llength $figs] + $cols - 1) / $cols}] 0] 0] { lrange $figs [expr {$i * $cols}] [expr {$i * $cols + $cols - 1}] }] end] {
        set h [expr {$row eq "end" ? 9999 : [::tcl::mathfunc::max {*}[lmap f $row { lindex $f 0 }]]}]
        if {$used + $h > 890} { lappend pages [draw::page "$name: the $edge of the window on a [string map {-side { on its side} -clock { with its clock}} $size]" "One moment below the other, for a [dict get $screen sizes $size hand]." "<div class='grid' style='grid-template-columns:repeat($cols,1fr);gap:18px 20px;align-items:start'>$body</div>"]; set body ""; set used 0 }
        if {$row ne "end"} { append body [join [lmap f $row { lindex $f 1 }] ""]; set used [expr {$used + $h}] }
    }
    return $pages
}

if {[catch {
set isLook [expr {[lindex [lindex [spec::lines $file] 0] 2] ne "" && [lindex [lindex [lindex [spec::lines $file] 0] 2] 0] eq "look"}]
if {$isLook} { set spec::look [spec::readLook $file] } else {
    set screen [spec::readScreen $file]; set spec::look [spec::readLook [file join $dir [dict get $screen look]]]
}
real::style day; real::lines; lookRules
if {!$isLook} { everywhere $screen }
if {$isLook} { pdf "The look of [dict get $spec::look name]" [lookPages] } else { pdf [dict get $screen name] [screenPages $screen] }
} why]} { puts "FAIL  $why"; exit 1 }
puts [expr {$failed ? "$failed rules failed" : "All rules pass"}]
exit [expr {$failed > 0}]

# Makes the PDF of one screen file, or of the look: see README.md.
#     ztk --headless --scale 2 --allow file,exec,channels,env tool/make.tcl FILE.spec FOLDER CHROMIUM FONT
set here [file dirname [file normalize [info script]]]
foreach f {read real draw} { source [file join $here $f.tcl] }
lassign $argv file out chrome font
set file [file normalize $file]; set out [file normalize $out]; set dir [file dirname $file]; set base [file rootname [file tail $file]]
file mkdir $out/shots
set failed 0
proc say {ok what} { puts "[expr {$ok ? "pass" : "FAIL"}]  $what"; if {!$ok} { incr ::failed } }
proc num {v} { draw::n $v }
image create photo map-day -file $dir/pictures/map-day.webp; image create photo map-night -file $dir/pictures/map-night.webp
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
# One picture of one moment: {FILE BOXES TEXTS W H}, and the rules that it must keep
proc take {screen size moment scheme} {
    if {[info exists ::taken($size,$moment,$scheme)]} { return $::taken($size,$moment,$scheme) }
    real::style $scheme
    set z [dict get $screen sizes $size]; set hand [dict get $z hand]; set W [dict get $z w]; set H [dict get $z h]
    set want [real::layout $screen $size $moment]
    lassign [real::build $want $W $H [expr {$moment eq "" ? "" : $scheme eq "day" ? "map-day" : "map-night"}]] boxes texts
    set png $::out/shots/$::base-$size-$moment-$scheme.png
    real::picture $png
    set at [join [lsearch -all -inline -not -exact [list $size $moment $scheme] ""] ", "]; set bad {}; set least [lindex [lindex [lsearch -inline -index 0 [dict get $::spec::look rules] {touch *}] 0] 1]
    dict for {n b} $boxes {
        foreach k {x y w h} { if {[dict get $b $k] != [dict get $want $n $k]} { lappend bad "$n has $k [dict get $b $k] and not [dict get $want $n $k]" } }
        if {[dict get $b x] < 0 || [dict get $b y] < 0 || [dict get $b x] + [dict get $b w] > $W || [dict get $b y] + [dict get $b h] > $H} { lappend bad "$n leaves the window" }
        if {$hand eq "finger" && [dict get $b kind] in {button row} && min([dict get $b w], [dict get $b h]) < $least} { lappend bad "$n is too small for a finger" }
        dict for {m c} $boxes { if {$m ne $n && [dict get $c in] eq [dict get $b in] && [dict get $c in] ne "" && [dict get $b x] < [dict get $c x] && [dict get $b y] == [dict get $c y] && [dict get $b x] + [dict get $b w] > [dict get $c x]} { lappend bad "$n covers $m" } }
    }
    set lines {}; set last ""; set end 0
    foreach t $texts {
        lassign $t box x y wide words
        set b [dict get $boxes $box]
        if {$box eq $last && $x < $end + [spec::size small $hand]} { lappend bad "\"$words\" has no room beside the words of $box" }
        set last $box; set end [expr {$x + $wide}]
        if {$x + $wide > [dict get $b x] + [dict get $b w]} { lappend bad "\"$words\" is cut" }
        dict lappend lines [dict get $b in],[dict get $b y] $y
    }
    dict for {row y} $lines { if {[llength [lsort -unique $y]] > 1} { lappend bad "the texts of $row stand on the lines $y" } }
    say [expr {![llength $bad]}] "$at: place, size, text on one line, nothing cut[expr {[llength $bad] ? ": [join $bad {; }]" : ""}]"
    return [set ::taken($size,$moment,$scheme) [list shots/[file tail $png] $boxes $texts $W $H]]
}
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
    append t "</table><h2>Contrast <span>counted by the program, and the run fails below the least</span></h2><table><tr><th>Pair<th class=r>Least<th class=r>Day<th class=r>Dusk<th class=r>Night<th>Why</tr>"
    foreach r [dict get $L rules] {
        lassign $r rule why; lassign $rule what a b least
        if {$what ne "contrast"} continue
        append t "<tr><td><b>$a</b> on <b>$b</b><td class=r>$least"
        foreach s {day dusk night} { append t "<td class=r>[format %.1f [spec::contrast [spec::color $a $s] [spec::color $b $s]]]" }
        append t "<td>[draw::esc $why]</tr>"
    }
    lappend pages [draw::page "Colors" "Each color has one name and one job. At dusk the app takes the colors of the night, as today." "$t</table>"]
    set t "<table>"
    dict for {n c} [dict get $L text] { append t "<tr style='height:44px'><td style='width:90px'><b>$n</b><td class=r style='width:60px'>[dict get $c size]<td class=r style='width:60px'>[dict get $c weight]<td style='width:220px;font-size:[dict get $c size]px;font-weight:[dict get $c weight]'>Severn River 5.4<td>[draw::esc [dict get $c for]]</tr>" }
    append t "</table><h2>Sizes <span>with a mouse, and with a finger</span></h2><table><tr><th>Name<th class=r>Mouse<th class=r>Finger<th>At this size<th>For</tr>"
    dict for {n c} [dict get $L sizes] {
        set f [dict get $c finger]; set m [dict get $c mouse]
        append t "<tr><td><b>$n</b><td class=r>$m<td class=r>$f<td><div style='display:flex;gap:8px;align-items:flex-end'><div style='width:${m}px;height:${m}px;background:#0b5cad'></div>[expr {$f != $m ? "<div style='width:${f}px;height:${f}px;background:#8ab4dc'></div>" : ""}]</div><td>[draw::esc [dict get $c for]]</tr>"
    }
    lappend pages [draw::page "Text and sizes" "Five sizes of text, and few steps of space. A screen takes them by name." "$t</table>"]
    # The button: real controls, each state in a row of its own
    set states [dict get $L control button states]; set y 0; set text "screen Button\nsize mouse 420 [expr {56 * [dict size $states]}] mouse\nsize finger 420 [expr {56 * [dict size $states]}] finger\n"
    dict for {s -} $states {
        append text "plain $s: top [expr {$y + 4}]\n  button a$s: sign settings, state $s\n  button b$s: sign settings, words \"Settings\", state $s\n  button c$s: words \"Harbor\", more \"1:25,000\", state $s\n"; incr y 56
    }
    set f [open $::out/button.txt w]; puts $f $text; close $f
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
            set zoom [expr {$W > $H ? 650.0 / $W : min(270.0 / $W, 318.0 / $H)}]
            lappend figs [list [expr {$W > $H}] "<div><h2>[string totitle $size], $scheme <span>$W × $H, [dict get $screen sizes $size hand]</span></h2>[draw::whole $png $boxes $W $H $zoom]</div>"]
        }
    }
    set wide ""; set tall ""
    foreach f $figs { if {[lindex $f 0]} { append wide [lindex $f 1] } else { lappend tall [lindex $f 1] } }
    set shots ""
    foreach c [dict get $screen compare] {
        set on [lsearch $c on]; set size [lindex $c [expr {$on + 1}]]
        foreach moment [lrange $c 0 [expr {$on - 1}]] {
            lassign [take $screen $size $moment day] png boxes texts W H
            if {![info exists crop]} {
                lassign [take $screen $size open day] - all
                dict for {n b} $all { if {[dict get $b kind] eq "window"} { dict with b { set crop [list [expr {$x - 20}] 0 [expr {$w + 40}] [expr {$y + $h + 16}]] } } }
            }
            append shots "<div>[draw::figure $png $W $H {*}$crop [expr {220.0 / [lindex $crop 2]}] {0 0 0 0} ""]<div style='margin-top:4px;font-weight:600;font-size:13px'>[draw::esc [dict get $screen moments $moment for]]</div></div>"
        }
    }
    lappend pages [draw::page $name [dict get $screen for] "[draw::key]$wide"]
    if {$shots ne ""} { lappend pages [draw::page "$name, step by step" "What a person sees, one after the other." "<div class='grid' style='grid-template-columns:repeat(3,1fr)'>$shots</div>"] }
    for {set i 0} {$i < [llength $tall]} {incr i 4} { lappend pages [draw::page "$name, where it stands" "The same file at the other sizes. At night only the colors change." "[draw::key]<div class='grid' style='grid-template-columns:1fr 1fr'>[join [lrange $tall $i $i+3] ""]</div>"] }
    foreach d [dict get $screen draw] {
        lassign $d part - size
        lassign [take $screen $size open day] png boxes texts W H
        set b [dict get $boxes $part]; set zoom [expr {min(590.0 / [dict get $b w], 420.0 / [dict get $b h], 2.2)}]
        set t "<h2>The numbers <span>x and y from the top left corner of the window</span></h2><table><tr><th>Part<th class=r>x<th class=r>y<th class=r>Width<th class=r>Height<th>Text<th class=r>Size<th class=r>Weight<th class=r>Line at y</tr>"
        dict for {n c} $boxes {
            if {$n ne $part && [dict get $c in] ne $part} continue
            set mine {}; foreach x $texts { if {[lindex $x 0] eq $n} { lappend mine $x } }
            foreach k {words points weight line} { set $k {} }
            foreach x $mine { lassign $x - - y - w style; lappend words [draw::esc $w]; lappend points [dict get $::spec::look text $style size]; lappend weight [dict get $::spec::look text $style weight]; lappend line $y }
            append t "<tr><td><b>$n</b><td class=r>[dict get $c x]<td class=r>[dict get $c y]<td class=r>[dict get $c w]<td class=r>[dict get $c h]<td>[join $words { · }]<td class=r>[join $points { · }]<td class=r>[join $weight { · }]<td class=r>[lindex $line 0]</tr>"
        }
        set kind [expr {[dict get $b kind] eq "bar" ? "The bar, $part" : "The window"}]
        lappend pages [draw::page "$name: [string tolower $kind] on a $size" "Drawn [num [format %.1f $zoom]] times as large, for a [dict get $screen sizes $size hand]." "[draw::key][draw::near $png $boxes $texts $part $W $H $zoom]$t</table>"]
    }
    return $pages
}

if {[catch {
set isLook [expr {[lindex [lindex [spec::lines $file] 0] 2] ne "" && [lindex [lindex [lindex [spec::lines $file] 0] 2] 0] eq "look"}]
if {$isLook} { set spec::look [spec::readLook $file] } else {
    set screen [spec::readScreen $file]; set spec::look [spec::readLook [file join $dir [dict get $screen look]]]
}
real::style day; real::lines; lookRules
if {$isLook} { pdf "The look of [dict get $spec::look name]" [lookPages] } else { pdf [dict get $screen name] [screenPages $screen] }
} why]} { puts "FAIL  $why"; exit 1 }
puts [expr {$failed ? "$failed rules failed" : "All rules pass"}]
exit [expr {$failed > 0}]

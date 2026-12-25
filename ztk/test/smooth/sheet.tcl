# Writes FOLDER/sheet.html from FOLDER/found.tsv and the pictures of walk.tcl: one
# row for each interaction, with six pictures of it, what is not even, and the way of
# each part that moves, as a line over the time.
#
#     lookout test/smooth/sheet.tcl FOLDER
lassign $argv out
proc h {text} { string map {& &amp; < &lt; > &gt; \" &quot;} $text }
set acts {}
set f [open [file join $out found.tsv]]
while {[gets $f line] >= 0} {
    set rest [lassign [split $line \t] name words kind]
    if {![dict exists $acts $name]} { dict set acts $name [dict create words $words found {} ways {} pictures "" not ""] }
    switch -- $kind {
        pictures { dict set acts $name pictures $rest }
        way { dict set acts $name ways [concat [dict get $acts $name ways] [list $rest]] }
        "not tried" { dict set acts $name not [lindex $rest 0] }
        default { dict set acts $name found [concat [dict get $acts $name found] [list [list $kind {*}$rest]]] }
    }
}
close $f

# The ways of one interaction as lines: the time goes to the right, and each line is
# the place or the size of one part, from its first value to its last one.
proc graph {ways found} {
    if {![llength $ways]} { return "" }
    set bad {}
    foreach x $found { dict set bad [list [lindex $x 2] [lindex $x 3]] 1 }
    set end 1
    foreach way $ways { set end [expr {max($end, [lindex [split [lindex $way end end] ,] 0])}] }
    set svg "<svg viewBox=\"0 0 600 120\" role=\"img\" aria-label=\"The way of each part over [expr {$end}] ms\">"
    append svg "<line x1=\"0\" y1=\"110\" x2=\"600\" y2=\"110\" class=\"axis\"/>"
    foreach way $ways {
        lassign $way w side steps
        set points [lmap s $steps { split $s , }]
        set from [expr {[lindex $points 0 2] - [lindex $points 0 1]}]
        set to [lindex $points end 2]
        if {abs($to - $from) < 3} continue
        set path "M [format %.1f [expr {[lindex $points 0 0] * 600.0 / $end - 2}]] 104"
        foreach p $points {
            lassign $p t step value
            append path " L [format %.1f [expr {$t * 600.0 / $end}]] [format %.1f [expr {104 - 96.0 * ($value - $from) / ($to - $from)}]]"
        }
        append svg "<path d=\"$path\" class=\"[expr {[dict exists $bad [list $w $side]] ? {bad} : {good}}]\"><title>[h "$w $side"]</title></path>"
    }
    append svg "<text x=\"0\" y=\"119\">0</text><text x=\"600\" y=\"119\" text-anchor=\"end\">$end ms</text></svg>"
}

set even 0
set body ""
dict for {name a} $acts {
    dict with a {}
    append body "<section id=\"[h $name]\"><h2>[h $words]</h2>"
    if {$not ne ""} { append body "<p class=\"verdict bad\">Not tried: [h $not]</p></section>"; continue }
    # A child that jumps with its parent is one fault for the eye: the parent says it.
    set tops [lmap x $found { if {[lsearch -exact -index 2 $found [join [lrange [split [lindex $x 2] .] 0 end-1] .]] >= 0} continue; set x }]
    if {[llength $found]} { append body "<p class=\"verdict bad\">Not even: [llength $tops] parts</p>" } else { incr even; append body "<p class=\"verdict\">Even</p>" }
    append body "<div class=\"strip\">"
    foreach n {0 1 2 3 4 5} at {before {30 ms} {80 ms} {160 ms} {300 ms} {800 ms}} {
        if {[file exists [file join $out $name-$n.png]]} { append body "<figure><img src=\"$name-$n.png\" alt=\"[h $words], $at\" loading=\"lazy\"><figcaption>$at</figcaption></figure>" }
    }
    append body "</div>[graph $ways $found]"
    if {[llength $tops]} {
        append body "<table><tr><th>ms</th><th>What</th><th>Part</th><th>Side</th><th>Numbers</th></tr>"
        foreach x $tops { lassign $x t kind w side text; append body "<tr><td>$t</td><td>[dict get {jump {Jump} back {Step back} short {Too much at once}} $kind]</td><td><code>[h $w]</code></td><td>$side</td><td>[h $text]</td></tr>" }
        append body "</table>"
    }
    if {$pictures ne ""} { append body "<p class=\"small\">[lindex $pictures 0] pictures drawn, the longest took [format %.1f [lindex $pictures 1]] ms.</p>" }
    append body "</section>"
}
set f [open [file join $out sheet.html] w]
puts $f "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Every motion of Lookout Marine</title>
<style>
body { margin: 0 auto; max-width: 1100px; padding: 24px 16px 80px; font: 16px/1.5 system-ui, sans-serif; color: #1c1b18; background: #fff; }
h1 { font-size: 28px; margin: 0 0 4px; } h2 { font-size: 19px; margin: 0 0 6px; }
section { padding: 22px 0; border-top: 2px solid #1c1b18; }
.verdict { display: inline-block; margin: 0 0 12px; padding: 2px 10px; border: 2px solid #1c1b18; font-weight: 700; }
.verdict.bad { background: #1c1b18; color: #fff; }
.strip { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 8px; } figure { margin: 0; } img { display: block; width: 100%; border: 1px solid #777; } figcaption, .small { font-size: 13px; color: #555; }
svg { display: block; width: 100%; max-width: 600px; margin: 12px 0; font-size: 10px; } .axis { stroke: #999; } path { fill: none; stroke-width: 1.5; } .good { stroke: #777; } .bad { stroke: #000; stroke-width: 2.5; stroke-dasharray: 6 3; }
table { border-collapse: collapse; width: 100%; font-size: 14px; } th, td { text-align: left; padding: 4px 10px 4px 0; border-bottom: 1px solid #ccc; vertical-align: top; } code { font-size: 13px; }
@media (max-width: 700px) { .strip { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
</style>
<h1>Every motion of Lookout Marine</h1>
<p>[dict size $acts] interactions, $even of them even. A thick broken line is a part that jumps, steps back, or does too much in its first picture. The recorder sees the boxes of the widgets: not the chart, and not what the style sheet fades or moves.</p>
$body</html>"
close $f
puts "[dict size $acts] interactions, $even even"
exit 0

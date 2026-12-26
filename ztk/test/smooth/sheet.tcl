# Writes the report of the motions from FOLDER/found.tsv and the pictures of
# walk.tcl: FOLDER/index.html with one line for each interaction, and a page for
# each one with its pictures, a graph of each part that moves, and what is not even.
#
#     lookout test/smooth/sheet.tcl FOLDER ?GOLDEN? ?write|settle|firm?
#
# GOLDEN is the file of what each motion should be: the parts that move, how far,
# how long, and the form of the way. The report names each difference, and the
# program ends with 1 when there is one. With `write` it writes GOLDEN anew from
# this run: do that only after a person looked at each page. `settle`
# then marks in GOLDEN what is other in this run. With `firm` only a part
# that moves or jumps and did not, one that does not move any more, and an interaction
# that is not there make it end with 1. The time, the form, and the end of a way hang
# on the machine and are other in some runs: they are in the report and no failure.
lassign $argv out golden write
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

# A way in numbers: how far, how long, and which part of it is done after 20, 40,
# 60, and 80 of 100 parts of its time. STEPS is a list of "MS,STEP,VALUE".
proc measure {steps} {
    set points [lmap s $steps { split $s , }]
    set from [expr {[lindex $points 0 2] - [lindex $points 0 1]}]
    set far [expr {[lindex $points end 2] - $from}]
    set t0 [lindex $points 0 0]
    set long [expr {[lindex $points end 0] - $t0}]
    set form {}
    foreach part {.2 .4 .6 .8} {
        set done 0.0
        foreach p $points { if {$long && ([lindex $p 0] - $t0) / double($long) <= $part} { set done [expr {$far ? ([lindex $p 2] - $from) / double($far) : 1.0}] } }
        lappend form [format %.2f $done]
    }
    list $far $long $form [lindex $points end 2]
}
# The ways of an interaction that count: 3 points or more, and one that goes there and
# back too. A dict from "PART SIDE"
# to the list of its ways, each as `measure` gives it.
proc counted {ways} {
    set all {}
    foreach way $ways {
        lassign $way w side steps
        set m [measure $steps]
        set off [lmap s $steps { lassign [split $s ,] t step value; expr {abs($value - [lindex $m 3] + [lindex $m 0])} }]
        if {[tcl::mathfunc::max {*}$off] < 3} continue
        dict lappend all [list $w $side] $m
    }
    return $all
}

# A part that moves or jumps in one run and not in another gets a line "NAME sometimes
# PART SIDE", and nothing compares it: a number of the boat that changes at that moment,
# or a step that a busy machine left out. A part that moves in each run, even in one and
# not even in another, gets "NAME either PART SIDE": its way is compared as each other
# one, and only the kind of the fault is not.
if {$write eq "settle"} {
    set f [open $golden]
    set old [split [string trimright [read $f] \n] \n]
    close $f
    set was {}
    foreach line $old {
        lassign [split $line \t] name kind a b c
        switch $kind { way { dict set was $name [list $a $b] way } known { if {$a in {jump back}} { dict set was $name [list $b $c] known } } }
    }
    set some {}
    set either {}
    dict for {name a} $acts {
        set is {}
        foreach key [dict keys [counted [dict get $a ways]]] { dict set is $key way }
        foreach x [dict get $a found] { if {[lindex $x 1] in {jump back}} { dict set is [lrange $x 2 3] known } }
        set had [dict getdef $was $name {}]
        foreach key [lsort -unique [concat [dict keys $is] [dict keys $had]]] {
            set one [dict getdef $is $key ""]
            set two [dict getdef $had $key ""]
            if {$one ne $two} { dict set [expr {$one eq "" || $two eq "" ? "some" : "either"}] $name $key 1 }
        }
    }
    set f [open $golden w]
    foreach line $old {
        lassign [split $line \t] name kind a b c
        set key [expr {$kind eq "known" ? [list $b $c] : [list $a $b]}]
        if {[dict exists $some $name $key]} continue
        if {[dict exists $either $name $key] && $kind in {known either}} continue
        puts $f $line
    }
    set n 0
    dict for {name keys} $some { foreach key [dict keys $keys] { puts $f "$name\tsometimes\t[join $key \t]"; incr n } }
    dict for {name keys} $either { foreach key [dict keys $keys] { if {![dict exists $some $name $key]} { puts $f "$name\teither\t[join $key \t]" } } }
    close $f
    puts "$n parts move only in some runs"
    exit 0
}

# The golden: lines "NAME way PART SIDE FAR MS F20 F40 F60 F80 END" "NAME known KIND PART SIDE",
# "NAME sometimes PART SIDE" and "NAME either PART SIDE" (see above),
# "NAME none" for an interaction that this size does not have, and "NAME seen" for each other one.
set gold {}
set known {}
set absent {}
set sometimes {}
set eithers {}
# Each interaction that the golden names
set named {}
if {$golden ne "" && $write ne "write" && [file exists $golden]} {
    set f [open $golden]
    while {[gets $f line] >= 0} {
        if {$line eq "" || [string index $line 0] eq "#"} continue
        set rest [lassign [split $line \t] name kind]
        dict set named $name 1
        if {$kind eq "none"} { dict set absent $name 1 } elseif {$kind eq "way"} { lassign $rest w side far ms a b c d end; dict lappend gold $name [list $w $side $far $ms [list $a $b $c $d] $end] } elseif {$kind eq "sometimes"} { dict set sometimes $name $rest 1 } elseif {$kind eq "either"} { dict set eithers $name $rest 1 } elseif {$kind eq "known"} { dict lappend known $name $rest }
    }
    close $f
}

# What is other than in the golden, as lines for a person
proc differs {name ways found} {
    global gold known golden named sometimes eithers
    if {$golden eq "" || ![dict size $named]} { return {} }
    if {![dict exists $named $name]} { return [list "the golden does not have this interaction"] }
    set out {}
    set want {}
    foreach g [dict getdef $gold $name {}] { lassign $g w side far ms form end; dict lappend want [list $w $side] [list $far $ms $form $end] }
    set got [counted $ways]
    set some [dict getdef $sometimes $name {}]
    set either [dict getdef $eithers $name {}]
    # The whole way in one picture is a jump, for a part that is even in some runs too.
    dict for {key -} $either {
        foreach a [dict getdef $want $key {}] b [dict getdef $got $key {}] {
            if {$a ne "" && $b ne "" && [lindex $a 1] > 40 && [lindex $b 1] <= 0} { lappend out "new and not even: Jump, [join $key { }]"; break }
        }
    }
    dict for {key all} $want {
        if {[dict exists $some $key]} continue
        if {![dict exists $got $key]} { lappend out "[join $key { }] moved in the golden and does not move now"; continue }
        foreach a $all b [dict get $got $key] {
            if {$a eq "" || $b eq ""} { lappend out "[join $key { }] has [llength [dict get $got $key]] ways, and the golden has [llength $all]"; break }
            lassign $a far ms form end
            lassign $b far2 ms2 form2 end2
            # The end of a way is the same in each run. Its first step is sometimes over before
            # the first look, so the length may be a quarter off.
            if {abs($end - $end2) > 2} { lappend out "[join $key { }] ends at $end2, and the golden says $end" }
            if {abs($far - $far2) > max(4, abs($far) / 4)} { lappend out "[join $key { }] goes [format %+d $far2], and the golden says [format %+d $far]" }
            # The time of a way is other on each machine: half and double are a fault.
            if {$ms > 40 && ($ms2 > $ms * 2 || $ms2 * 2 < $ms)} { lappend out "[join $key { }] takes $ms2 ms, and the golden says $ms ms" }
            # A short way has few steps, and its form is other in each run.
            if {$ms >= 150} { foreach x $form y $form2 at {20 40 60 80} { if {abs($x - $y) > 0.3} { lappend out "[join $key { }] has done [expr {round($y * 100)}] of 100 at $at of its time, and the golden says [expr {round($x * 100)}]"; break } } }
        }
    }
    dict for {key all} $got { if {![dict exists $want $key] && ![dict exists $some $key]} { lappend out "[join $key { }] moves [format %+d [lindex $all 0 0]], and in the golden it does not move" } }
    set old [dict getdef $known $name {}]
    # "Too much at once" hangs on the time of one picture, which is other in each run:
    # the page of the interaction names it, and the golden does not count it.
    foreach x $found {
        lassign $x t kind w side
        if {[dict exists $some [list $w $side]] || [dict exists $either [list $w $side]]} continue
        # A jump there and a glide back are one way or two, by how long one picture took.
        if {$::write eq "firm" && $kind in {jump back} && ([list jump $w $side] in $old || [list back $w $side] in $old)} continue
        if {$kind ne "short" && [list $kind $w $side] ni $old} { lappend out "new and not even: [dict get $::KINDS $kind], $w $side" }
    }
    foreach x $old { lassign $x kind w side; if {$kind ne "short" && ![llength [lsearch -all -inline -index 1 [lsearch -all -inline -index 2 $found $w] $kind]]} { lappend out "not seen in this run, and in the golden as a fault: [dict get $::KINDS $kind], $w $side" } }
    return $out
}
proc Same {line} { regsub {(Jump|Step back),} [regsub -all { [+-]?\d+,} $line ,] Jump, }
# What is the same in each run of one app, in the words of `differs`
set FIRM {does not move now$|it does not move$|does not have this interaction$|^new and not even: (Jump|Step back),}
set KINDS {jump {Jump} back {Step back} short {Too much at once} lurch {Jump in the middle} beat {Not with the screen}}

# One part on its way: the time goes to the right, and the line goes from the start
# of the way at the bottom to its end at the top. The gray line is the golden.
proc graph {w side steps bad form} {
    set points [lmap s $steps { split $s , }]
    set from [expr {[lindex $points 0 2] - [lindex $points 0 1]}]
    set far [expr {[lindex $points end 2] - $from}]
    set t0 [lindex $points 0 0]
    set long [expr {max(1, [lindex $points end 0] - $t0)}]
    set svg "<figure class=\"way\"><svg viewBox=\"0 0 320 150\" role=\"img\" aria-label=\"[h "$w $side"] over $long ms\">"
    append svg "<rect x=\"30\" y=\"10\" width=\"280\" height=\"110\" class=\"box\"/>"
    if {[llength $form]} {
        set g "M 30 120"
        foreach x {.2 .4 .6 .8} y $form { append g " L [format %.1f [expr {30 + 280 * $x}]] [format %.1f [expr {120 - 110 * $y}]]" }
        append svg "<path d=\"$g L 310 10\" class=\"gold\"/>"
    }
    set path "M 30 120"
    foreach p $points { lassign $p t step value; append path " L [format %.1f [expr {30 + 280.0 * ($t - $t0) / $long}]] [format %.1f [expr {120 - 110.0 * ($value - $from) / $far}]]" }
    append svg "<path d=\"$path\" class=\"[expr {$bad ? {bad} : {good}}]\"/>"
    foreach p $points { lassign $p t step value; append svg "<circle cx=\"[format %.1f [expr {30 + 280.0 * ($t - $t0) / $long}]]\" cy=\"[format %.1f [expr {120 - 110.0 * ($value - $from) / $far}]]\" r=\"1.6\"/>" }
    append svg "<text x=\"30\" y=\"134\">0</text><text x=\"310\" y=\"134\" text-anchor=\"end\">$long ms</text><text x=\"26\" y=\"123\" text-anchor=\"end\">$from</text><text x=\"26\" y=\"14\" text-anchor=\"end\">[expr {$from + $far}]</text></svg>"
    append svg "<figcaption><code>[h $w]</code> $side, [format %+d $far] points in [llength $points] steps</figcaption></figure>"
}

set style {
body { margin: 0 auto; max-width: 1100px; padding: 24px 16px 80px; font: 16px/1.5 system-ui, sans-serif; color: #1c1b18; background: #fff; }
h1 { font-size: 28px; margin: 0 0 4px; } h2 { font-size: 19px; margin: 28px 0 8px; } a { color: inherit; }
.verdict { display: inline-block; margin: 0 8px 12px 0; padding: 2px 10px; border: 2px solid #1c1b18; font-weight: 700; } .verdict.bad { background: #1c1b18; color: #fff; }
.strip { display: grid; grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 8px; } figure { margin: 0; } img { display: block; width: 100%; border: 1px solid #777; } figcaption, .small { font-size: 13px; color: #555; }
.ways { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 16px; } svg { display: block; width: 100%; font-size: 10px; } .box { fill: none; stroke: #bbb; } path { fill: none; } .gold { stroke: #aaa; stroke-width: 6; stroke-linecap: round; } .good { stroke: #1c1b18; stroke-width: 1.5; } .bad { stroke: #000; stroke-width: 2.5; stroke-dasharray: 6 3; }
table { border-collapse: collapse; width: 100%; font-size: 14px; } th, td { text-align: left; padding: 5px 12px 5px 0; border-bottom: 1px solid #ccc; vertical-align: top; } code { font-size: 13px; } li { margin: 2px 0; }
@media (max-width: 700px) { .strip { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
}
proc page {file title body} {
    set f [open $file w]
    puts $f "<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>[h $title]</title><style>$::style</style>$body</html>"
    close $f
}

# What an earlier try of this test found, without its numbers. The next try has only
# these interactions, and only what comes in each try counts.
set again {}
set firm [file join $out firm.tsv]
if {$write eq "firm" && [file exists $firm]} {
    set f [open $firm]
    while {[gets $f line] >= 0} { dict set again {*}[lrange [split $line \t] 0 1] 1 }
    close $f
}
set left {}

set even 0
set other 0
set rows ""
set lines {}
dict for {name a} $acts {
    dict with a {}
    if {$not ne ""} {
        append rows "<tr><td>[h $words]</td><td><span class=\"verdict bad\">Not tried</span></td><td>[h $not]</td></tr>"
        # A size has not each control: the golden says which interaction it does not have.
        if {![dict exists $absent $name]} { incr other; puts "$name: not tried: $not"; lappend left "$name\tnot tried" }
        lappend lines "$name\tnone"
        continue
    }
    # A child that jumps with its parent is one fault for the eye: the parent says it.
    set tops [lmap x $found { if {[lsearch -exact -index 2 $found [join [lrange [split [lindex $x 2] .] 0 end-1] .]] >= 0} continue; set x }]
    set diff [differs $name $ways $found]
    # A fault of the golden that this run does not have is good news, and no failure:
    # some faults come only in some runs.
    set bad [lsearch -all -inline -not $diff "not seen in this run*"]
    if {$write eq "firm"} { set bad [lsearch -all -inline -regexp $bad $FIRM] }
    if {[dict size $again]} { set bad [lmap b $bad { if {![dict exists $again $name [Same $b]]} continue; set b }] }
    foreach b $bad { lappend left "$name\t[Same $b]" }
    if {[llength $bad]} { incr other }
    foreach b $bad { if {$write ne "write"} { puts "$name: $b" } }
    if {![llength $found]} { incr even }
    set bad {}
    foreach x $found { dict set bad [list [lindex $x 2] [lindex $x 3]] 1 }
    set want {}
    foreach g [dict getdef $gold $name {}] { lassign $g w side far ms form end; if {![dict exists $want [list $w $side]]} { dict set want [list $w $side] $form } }

    set body "<p><a href=\"index.html\">All interactions</a></p><h1>[h $words]</h1><p>"
    append body [expr {[llength $found] ? "<span class=\"verdict bad\">Not even: [llength $tops] parts</span>" : "<span class=\"verdict\">Even</span>"}]
    if {$golden ne "" && [dict size $named]} { append body [expr {[llength $diff] ? "<span class=\"verdict bad\">Other than the golden: [llength $diff]</span>" : "<span class=\"verdict\">As the golden</span>"}] }
    append body "</p><div class=\"strip\">"
    foreach n {0 1 2 3 4 5} at {before {30 ms} {80 ms} {160 ms} {300 ms} {800 ms}} {
        foreach kind {webp png} { if {[file exists [file join $out $name-$n.$kind]]} { append body "<figure><img src=\"$name-$n.$kind\" alt=\"[h $words], $at\"><figcaption>$at</figcaption></figure>"; break } }
    }
    append body "</div>"
    if {[llength $diff]} { append body "<h2>Other than the golden</h2><ul>[join [lmap d $diff { string cat <li> [h $d] </li> }] {}]</ul>" }
    if {[llength $tops]} {
        append body "<h2>Not even</h2><table><tr><th>ms</th><th>What</th><th>Part</th><th>Side</th><th>Numbers</th></tr>"
        foreach x $tops { lassign $x t kind w side text; append body "<tr><td>$t</td><td>[dict get $KINDS $kind]</td><td><code>[h $w]</code></td><td>$side</td><td>[h $text]</td></tr>" }
        append body "</table>"
    }
    set graphs ""
    set n 0
    foreach way $ways {
        lassign $way w side steps
        if {abs([lindex [measure $steps] 0]) < 3 || [llength [split $steps]] < 2} continue
        append graphs [graph $w $side $steps [dict exists $bad [list $w $side]] [dict getdef $want [list $w $side] {}]]
        incr n
    }
    if {$n} { append body "<h2>Each part on its way</h2><p class=\"small\">The time goes to the right. The thin line with the dots is this run, one dot for each step. The broad gray line is the golden. A broken line is a part that is not even.</p><div class=\"ways\">$graphs</div>" }
    if {$pictures ne ""} { append body "<p class=\"small\">[lindex $pictures 0] pictures drawn, the longest took [format %.1f [lindex $pictures 1]] ms.</p>" }
    page [file join $out $name.html] $words $body

    append rows "<tr><td><a href=\"$name.html\">[h $words]</a></td><td>[expr {[llength $found] ? "<span class=\"verdict bad\">Not even: [llength $tops]</span>" : "<span class=\"verdict\">Even</span>"}]</td><td>[expr {[llength $diff] ? "[llength $diff] other than the golden" : ""}]</td></tr>"
    # One line for each interaction, also for one in which nothing moves.
    lappend lines "$name\tseen"
    dict for {key all} [counted $ways] { foreach m $all { lassign $m far ms form end; lappend lines "$name\tway\t[join $key \t]\t$far\t$ms\t[join $form \t]\t$end" } }
    foreach x $found { lassign $x t kind w side; if {$kind ne "short"} { lappend lines "$name\tknown\t$kind\t$w\t$side" } }
}
# An interaction of the golden that this run does not have is a failure: the walk
# stopped early, or somebody took it out of the list.
dict for {name -} $named {
    if {[dict exists $acts $name] || ([dict size $again] && ![dict exists $again $name])} continue
    incr other
    lappend left "$name\tnot in this run"
    append rows "<tr><td>[h $name]</td><td><span class=\"verdict bad\">Not in this run</span></td><td>The golden has it.</td></tr>"
    puts "$name: in the golden and not in this run"
}
set intro "[dict size $acts] interactions, $even of them even."
if {$golden ne "" && [dict size $named]} { append intro " $other are other than the golden." }
page [file join $out index.html] "Every motion of Lookout Marine" "<h1>Every motion of Lookout Marine</h1><p>$intro Each line leads to the page of one interaction, with its pictures and a graph of each part that moves. The recorder sees the boxes of the widgets: not the chart, and not what the style sheet fades or moves.</p><table><tr><th>Interaction</th><th>Result</th><th>Golden</th></tr>$rows</table>"
puts $intro
if {$write eq "write"} {
    set f [open $golden w]
    puts $f "# What each motion should be. test/smooth/sheet.tcl wrote it, and a person looked at\n# each page first. A line `known` is a fault that waits for its repair."
    puts $f [join $lines \n]
    close $f
    puts "wrote $golden"
    exit 0
}
# A golden that is named and says nothing is a failure too: a file that somebody
# moved or cut off must not look like "all as it should be".
if {$golden ne "" && ![dict size $named]} {
    puts "the golden $golden is not there or has no line: nothing was compared"
    exit 1
}
if {$write eq "firm"} {
    set f [open $firm w]
    foreach line [lsort -unique $left] { puts $f $line }
    close $f
}
exit [expr {$other > 0}]

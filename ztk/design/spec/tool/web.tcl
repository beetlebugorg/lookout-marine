# Gives web.py what it needs for the pages, as JSON.
#     web.tcl FILE.spec FOLDER        writes FOLDER/NAME.json: what the file says
#     web.tcl FILE.spec FOLDER SIZE   writes FOLDER/NAME-SIZE.json, and a clear picture of each moment by day and at night
# For look.spec it also writes the made-up screens with each control: buttons.spec, rows.spec, and over.spec.
set here [file dirname [file normalize [info script]]]
lassign $argv file out only
set file [file normalize $file]; set out [file normalize $out]; set dir [file dirname $here]; set base [file rootname [file tail $file]]
file mkdir $out/shots
foreach f {check parts} { source [file join $here $f.tcl] }
set chart 0

namespace eval json {}
proc json::text {v} {
    set v [string map [list \\ \\\\ \" \\\" \n \\n \t \\t] $v]
    return "\"$v\""
}
proc json::items {items} { return "\[[join $items ,]\]" }
proc json::texts {items} { items [lmap i $items { text $i }] }
proc json::object {args} { return "{[join [lmap {k v} $args { string cat [text $k] : $v }] ,]}" }
proc json::write {name data} { set f [open $::out/$name.json w]; fconfigure $f -encoding utf-8; puts $f $data; close $f }

# What the look says
proc lookData {} {
    set L $::spec::look; set T json::text
    set colors {}; dict for {n c} [dict get $L colors] { lappend colors [json::texts [list $n [dict get $c day] [dict get $c dusk] [dict get $c night] [dict get $c for]]] }
    set text {}; dict for {n c} [dict get $L text] { lappend text [json::texts [list $n [dict get $c size] [dict get $c weight] [dict get $c line] [dict get $c for]]] }
    set sizes {}; dict for {n c} [dict get $L sizes] { lappend sizes [json::texts [list $n [dict get $c mouse] [dict get $c finger] [dict get $c for]]] }
    set controls {}; dict for {n c} [dict get $L control] { lappend controls [json::texts [list $n [dict get $c for]]] }
    set contrast {}; set rules {}
    foreach r [dict get $L rules] {
        lassign $r rule why; lassign $rule what a b least
        if {$what ne "contrast"} { lappend rules [json::texts [list $rule $why]]; continue }
        lappend contrast [json::texts [list $a $b $least {*}[lmap s {day dusk night} { format %.1f [spec::contrast [spec::color $a $s] [spec::color $b $s]] }] $why]]
    }
    return [json::object name [$T [dict get $L name]] colors [json::items $colors] text [json::items $text] sizes [json::items $sizes] controls [json::items $controls] contrast [json::items $contrast] rules [json::items $rules] differ [json::items [lmap d [dict get $L differ] { json::texts $d }]]]
}
# What a screen says, without its pictures
proc screenData {screen} {
    set T json::text; set sizes {}; set moments {}; set tables {}
    dict for {n z} [dict get $screen sizes] {
        lappend sizes [json::object name [$T $n] title [$T [dict get $z title]] w [dict get $z w] h [dict get $z h] hand [$T [dict get $z hand]] like [$T [dict get $z like]] inset [json::items [dict get $z inset]] clock [dict get $z clock] device [$T [dict get $z device]]]
    }
    dict for {n m} [dict get $screen moments] { lappend moments [json::object name [$T $n] for [$T [dict get $m for]]] }
    dict for {title rows} [dict get $screen tables] { lappend tables [json::object title [$T $title] rows [json::items [lmap r $rows { json::texts $r }]]] }
    return [json::object name [$T [dict get $screen name]] for [$T [dict get $screen for]] state [$T [expr {[dict exists $screen state] ? [dict get $screen state] : ""}]] sizes [json::items $sizes] moments [json::items $moments] tables [json::items $tables]]
}
# One moment as it stands on real controls
proc momentData {size moment scheme tall taken} {
    lassign $taken png boxes texts W H; set T json::text; set need 0
    set b [lmap {n b} $boxes { if {[dict exists $b need]} { set need [dict get $b need] }; json::items [list [$T $n] [$T [dict get $b kind]] [dict get $b x] [dict get $b y] [dict get $b w] [dict get $b h] [$T [dict get $b in]] [$T [dict get $b state]]] }]
    set t [lmap x $texts { lassign $x box x y wide words style; json::items [list [$T $box] $x $y $wide [$T $words] [$T $style]] }]
    return [json::object size [$T $size] moment [$T $moment] scheme [$T $scheme] tall $tall file [$T $png] w $W h $H over [$T [expr {[info exists draw::over($png)] ? $draw::over($png) : ""}]] boxes [json::items $b] texts [json::items $t]]
}

if {[catch {
set isLook [expr {[lindex [lindex [lindex [spec::lines $file] 0] 2] 0] eq "look"}]
if {$isLook} { set spec::look [spec::readLook $file] } else {
    set screen [spec::readScreen $file]; set spec::look [spec::readLook [file join $dir [dict get $screen look]]]
}
if {$isLook} {
    lookRules; json::write $base [lookData]
    foreach {n t} [list buttons [buttonText $spec::look] rows [partsText $spec::look] over [floatText]] { set f [open $out/$n.spec w]; fconfigure $f -encoding utf-8; puts $f $t; close $f }
} elseif {$only eq ""} {
    real::style day; everywhere $screen; json::write $base [screenData $screen]
} else {
    set moments [dict keys [dict get $screen moments]]; if {![llength $moments]} { set moments {{}} }; set all {}
    real::style day; real::lines; . configure -background {}
    foreach scheme {day night} { foreach moment $moments {
        set one [take $screen $only $moment $scheme]; lappend all [momentData $only $moment $scheme 0 $one]
        # A page that is longer than its window also has a picture of all of it.
        dict for {- b} [lindex $one 1] { if {[dict exists $b need] && [dict get $b need] > [dict get $b h]} { lappend all [momentData $only $moment $scheme 1 [take $screen $only $moment $scheme 1]] } }
    } }
    json::write $base-$only [json::items $all]
}
} why]} { puts "FAIL  $why"; puts $errorInfo; exit 1 }
exit [expr {$failed > 0}]

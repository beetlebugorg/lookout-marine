# Writes the reference of the plugin interface from ../app/guests/lookout.wit:
#     ztk --headless --allow file,channels reference.tcl
# The page is docs/docs/developer-guide/plugins/reference.md. test/app/guide.test checks
# that it is the one of the WIT file.
proc reference {wit} {
    set out {---
title: Plugin reference
---

# Plugin reference

Each function that a plugin can call, from `ztk/app/guests/lookout.wit`. This page is made from that file, so change the file and not the page. The panel of a plugin also has the 91 functions of ztk, in `tk.wit`.

The modules write a name in the way of their language. `layer-line` is `lookout.boat.layerLine` in Zig.

- **Units:** meters, meters per second, degrees from true north, kelvin, and seconds.
- **A failure** gives 0, false, NaN, an empty text, or the first case of an enum. `last-error` then says why in one sentence.
- **A callback** is the function that Lookout calls when something happens. Read [Events and values](events.md).
}
    set inside 0
    set words {}
    set block {}
    foreach line [split $wit \n] {
        set line [string trim $line]
        if {[string match "interface *" $line]} { set inside 1; continue }
        if {!$inside} continue
        if {[regexp {^// ---- (.+?) -+$} $line - title]} {
            Flush
            regexp {^([^.]+)\.?\s*(.*)$} $title - name right
            append out "\n## [Heading $name]\n"
            if {$right ne ""} { append out "\n[Right $right]\n" }
        } elseif {[string match "//*" $line]} {
            if {$block ne ""} Flush
            lappend words [string trim [string range $line 2 end]]
        } elseif {$line eq "" || $line eq "\}"} {
            Flush
        } else {
            lappend block [string trimright $line ";"]
        }
    }
    Flush
    return $out
}
proc Flush {} {
    upvar out out words words block block
    if {$block ne ""} { append out "\n```wit\n[join $block \n]\n```\n" }
    set text [string trim [regsub -all {\n\n+} [join [lmap w $words { expr {$w eq "" ? "\n\n" : "$w "} }] ""] "\n\n"]]
    # A name of the interface is code.
    if {$text ne ""} { append out "\n[join [lmap p [split [string map {\n\n \u0001} $text] \u0001] { string trim $p }] \n\n]\n" }
    set words {}
    set block {}
}
proc Heading {name} { return [string trim $name] }
proc Right {text} {
    if {$text eq "No right"} { return "These need no right." }
    regexp {^Rights?: (.*)$} $text - text
    set names [lmap w [split [string map {{, each with its hosts} ""} $text] ,] { string cat ` [string trim $w] ` }]
    return "**[expr {[llength $names] == 1 ? "Right" : "Rights"}]:** [join $names {, }][expr {[string match "*each with its hosts*" $text] ? ". Each one needs its hosts in the manifest" : ""}]."
}
if {[info exists argv0] && [file tail $argv0] eq "reference.tcl"} {
    set here [file dirname [file normalize [info script]]]
    set f [open [file join $here ../app/guests/lookout.wit]]; fconfigure $f -encoding utf-8; set wit [read $f]; close $f
    set f [open [file join $here ../../docs/docs/developer-guide/plugins/reference.md] w]
    fconfigure $f -encoding utf-8 -translation lf
    puts -nonewline $f [reference $wit]
    close $f
    exit
}

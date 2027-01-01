# The licenses of the parts of this app, with their full texts, offline.
#
#   licenses::parts ?SYSTEM?    the parts of this build, each a dict of
#                               vendor/licenses/licenses.json
#   licenses::part ID           one of them, or nothing
#   licenses::version PART      its version, or the first digits of its commit
#
# The build puts licenses.json beside main.tcl.

package require ztcl::json

namespace eval licenses {
    variable home [file dirname [file normalize [info script]]]
    variable all {}
    # What a person searches for, and the part whose address is copied
    variable find ""
    variable copied ""
}

proc licenses::All {} {
    variable home
    variable all
    if {$all ne ""} { return $all }
    foreach path [list $home/licenses.json $home/../../vendor/licenses/licenses.json] {
        if {[file exists $path]} break
    }
    set f [open $path]
    fconfigure $f -encoding utf-8
    set all [ztcl::json parse [read $f]]
    close $f
    return $all
}

proc licenses::parts {{system ""}} {
    if {$system eq ""} { set system [tk windowingsystem] }
    set names {aqua ztk-macos uikit ztk-ios win32 ztk-windows android ztk-android}
    set list [expr {[dict exists $names $system] ? [dict get $names $system] : "ztk-linux"}]
    lmap p [dict get [All] components] { if {$list ni [dict get $p shells]} continue; set p }
}
proc licenses::part {id} {
    foreach p [dict get [All] components] { if {[dict get $p id] eq $id} { return $p } }
}
proc licenses::version {part} {
    if {[dict get $part version] ne ""} { return [dict get $part version] }
    string range [dict get $part commit] 0 6
}

# ---- The page with all parts

page::define Licenses licenses::List
page::define License licenses::One licenses::Name

proc licenses::List {} {
    variable find
    page::say "Lookout is made with the work of many people. These are the parts and their licenses."
    Field
    set app [dict get [All] app]
    if {[Fits $app]} { page::to [dict get $app name] "This app" [dict get $app license] {page::go License app} }
    set group ""
    foreach p [parts] {
        if {![Fits $p]} continue
        if {[dict get $p group] ne $group} { page::head [set group [dict get $p group]] }
        page::to [dict get $p name] [dict get $p summary] [expr {[dict get $p license] eq "" ? "Not stated" : [dict get $p license_short]}] [list page::go License [dict get $p id]]
    }
    if {$group eq "" && ![Fits $app]} { page::say "No part has \"$find\" in its name or its license." }
}

proc licenses::Fits {part} {
    variable find
    set word [string tolower [string trim $find]]
    if {$word eq ""} { return 1 }
    foreach key {name summary license} {
        if {[string first $word [string tolower [dict get $part $key]]] >= 0} { return 1 }
    }
    return 0
}

proc licenses::Field {} {
    lassign [page::own find] w new
    if {!$new} return
    entry $w.e -textvariable ::licenses::find -placeholder "Find a part"
    ztk::class $w.e add field
    ztk::accessible $w.e -name "Find a part"
    grid $w.e -sticky ew -padx $::screen::inside -pady {4 8}
    grid columnconfigure $w 0 -weight 1
    bind $w.e <KeyRelease> {page::refresh Licenses}
}

# ---- The page of one part

proc licenses::Name {id} { dict get [Of $id] name }
proc licenses::Of {id} { if {$id eq "app"} { return [dict get [All] app] }; part $id }

proc licenses::One {id} {
    variable copied
    set p [Of $id]
    if {[dict get $p summary] ne ""} { page::say [dict get $p summary] }
    set about [list "License: [expr {[dict get $p license] eq "" ? "not stated" : [dict get $p license]}]"]
    if {$id ne "app" && [version $p] ne ""} { lappend about "Version: [version $p]" }
    page::say [join [list {*}$about [dict get $p copyright]] \n]
    page::say [dict get $p url]
    page::buttons [list [list [expr {$copied eq $id ? "Copied" : "Copy the address"}] [list licenses::Copy $id]]]
    foreach key {license_note text notice} {
        if {[dict exists $p $key] && [dict get $p $key] ne ""} { foreach part [Cut [Flow [dict get $p $key]]] { page::say $part } }
    }
}

# A license breaks its lines for a page of about 75 letters. A long line goes on
# with the next one, so the text fits each window. A short line, a line with a
# space at its start, and a line of a list stay as they are.
proc licenses::Flow {text} {
    set out ""
    set last ""
    foreach line [split [string trimright $text] \n] {
        set line [string trimright $line]
        set on [expr {[string length $last] >= 55 && $line ne "" && ![regexp {^([\s*#=-]|\(?\w{1,2}[.)]\s)} $line]}]
        append out [expr {$on ? " " : "\n"}] $line
        set last $line
    }
    string range $out 1 end
}

# The text in pieces of some paragraphs: a window draws only the pieces that a
# person sees, so a long license scrolls well.
proc licenses::Cut {text} {
    set out {}
    set piece ""
    foreach line [split $text \n] {
        if {$line eq "" && [string length $piece] > 1500} { lappend out [string trim $piece \n]; set piece ""; continue }
        append piece $line \n
    }
    lappend out [string trim $piece \n]
}

proc licenses::Copy {id} {
    variable copied $id
    clipboard clear
    clipboard append [dict get [Of $id] url]
    page::refresh License
}

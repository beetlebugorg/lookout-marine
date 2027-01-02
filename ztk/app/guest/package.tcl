# A plugin from a file: what it is, its place on the disk, and its end.
#
#   package::start FOLDER    starts the plugins that the person installed. They are in
#                            FOLDER/extensions, each one as the file that it came in. The
#                            yes of the person is for these files: one that changed does
#                            not run, and it is in `changed` until the person says yes
#                            One whose file is gone, damaged, or not for this app is in `lost`
#   package::read PATH       {PLUGIN MODULE} of a package or of a manifest.json, or an
#                            error with one sentence for the person
#   package::offer PATH      what the page with the question shows (`plugin::Question`)
#   package::install PATH    the person said yes. It takes only the bytes of the question
#   package::remove ID       takes it away, with its settings and all that it kept
#   package::drop PATH       takes the file of a changed plugin away
#   package::leave ID        takes one of `lost` away, with its settings and all that it kept
#
# A package is a zip file with the name NAME.lkplug, and two files are in it:
#
#   manifest.json   who it is, its rights, and its settings
#   plugin.wasm     the module, or
#   main.tcl        the plugin in Tcl. Lookout runs it in guests/tcl.wasm (plugins/tcl)
#
# With the path of a manifest.json, and plugin.wasm beside it, the plugin runs from that
# folder until the app closes, and it starts again when one of the two changes. That is for
# who writes a plugin.
#
# A stranger made the file, so nothing in it is taken as it is: `Check` looks at each part.

namespace eval package {
    variable folder ""
    variable most_module 8000000
    variable most_manifest 100000
    variable most_script 1000000
    # The version of guests/lookout.wit
    variable api 1.0.0
    # ID -> {PATH TIMES} of a plugin that runs from the folder of its author
    variable watched {}
    variable mounts 0
    # PATH -> the hash of what the page with the question shows
    variable offered {}
    # PATH -> the name of an installed plugin whose file is not the one of the yes
    variable changed {}
    # ID -> {NAME WHY} of an installed plugin that did not start
    variable lost {}
}

proc package::start {where} {
    variable folder [file join $where extensions]
    variable changed {}
    variable lost {}
    set faults {}
    foreach path [lsort [glob -nocomplain -directory $folder *.lkplug]] {
        if {[catch {
            lassign [Load $path] plugin module hash
            if {[dict getdef $::guest::agreed [dict get $plugin id] ""] ne $hash} {
                dict set changed $path [dict get $plugin name]
            } else { Run [dict replace $plugin origin installed] $module }
        } why options]} {
            puts stderr "plugin [file tail $path]: $why"
            # An error of the disk is no sentence for a person.
            dict set faults [file normalize $path] [expr {[lindex [dict get $options -errorcode] 0] in {NONE ""} ? $why : "Lookout can't read its file."}]
        }
    }
    # The person said yes to each one in `agreed`, and trusts that it runs.
    foreach id [dict keys $::guest::agreed] {
        set path [file join $folder $id.lkplug]
        if {[dict exists $::guest::all $id] || [dict exists $changed $path]} continue
        set why [expr {[file exists $path] ? [dict getdef $faults [file normalize $path] "Lookout can't read its file."] : "Its file is gone."}]
        dict set lost $id [list [dict getdef $::guest::named $id $id] $why]
        record::did $id stops "" [expr {[file exists $path] ? "Lookout could not use its file" : "its file is gone"}]
    }
}

# ---- Reading a file

proc package::Bytes {path} {
    variable most_module
    set f [::open $path rb]
    try { set bytes [::read $f [expr {$most_module + 1}]] } finally { close $f }
    if {[string length $bytes] > $most_module} { return -code error "The file is larger than [expr {$most_module / 1000000}] MB." }
    return $bytes
}

# Runs BODY with `root`, the folder with the files of the zip in BYTES.
proc package::Zip {bytes body} {
    variable mounts
    set root /lookout-package-[incr mounts]
    if {[catch { zipfs mountdata $bytes $root }]} { return -code error "The file is damaged, or it is no plugin." }
    set root [zipfs root][string trimleft $root /]
    try $body finally { zipfs unmount $root }
}

proc package::read {path} { lrange [Load $path] 0 1 }
# {PLUGIN MODULE HASH BYTES}: the hash of all that was read, and the bytes of a package.
# Another program can change the file at any time, so each step uses what this one read.
proc package::Load {path} {
    if {[file tail $path] eq "manifest.json"} { return [list {*}[Files [file dirname $path]] ""] }
    set bytes [Bytes $path]
    return [list {*}[Zip $bytes { Files $root }] $bytes]
}
proc package::Files {folder} {
    variable most_module
    variable most_manifest
    variable most_script
    # A plugin with a module and a script is its module.
    set code [expr {![file exists [file join $folder plugin.wasm]] && [file exists [file join $folder main.tcl]] ? "main.tcl" : "plugin.wasm"}]
    foreach {name most} [list manifest.json $most_manifest $code [expr {$code eq "main.tcl" ? $most_script : $most_module}]] {
        set path [file join $folder $name]
        if {![file isfile $path]} { return -code error "It has no $name." }
        if {[file size $path] > $most} { return -code error "Its $name is larger than $most bytes." }
        set f [::open $path rb]
        set bytes($name) [::read $f [expr {$most + 1}]]
        close $f
    }
    if {$code eq "plugin.wasm" && [string range $bytes(plugin.wasm) 0 7] ne "\0asm\1\0\0\0"} { return -code error "Its plugin.wasm is no WebAssembly module." }
    if {[catch { ztcl::json parse [encoding convertfrom -profile strict utf-8 $bytes(manifest.json)] } plugin]} { return -code error "Its manifest.json is no JSON." }
    set plugin [Check $plugin]
    # The hash of all the files of the plugin: the app reads no other one. The name keeps a
    # script apart from a module.
    set hash [binary encode hex [ztcl::crypto hash sha256 "[string length $bytes(manifest.json)] $code $bytes(manifest.json)$bytes($code)"]]
    set plugin [dict replace $plugin hash $hash]
    if {$code eq "plugin.wasm"} { return [list $plugin $bytes(plugin.wasm) $hash] }
    if {[catch { encoding convertfrom -profile strict utf-8 $bytes(main.tcl) } script]} { return -code error "Its main.tcl is no UTF-8 text." }
    return [list [dict replace $plugin script $script] [Bytes [file join $::guest::home guests tcl.wasm]] $hash]
}

# ---- What a manifest may say

proc package::Wrong {text} { return -code error -level 2 "The manifest is wrong: $text." }
# TEXT for a person: one line, and not too long
proc package::Line {what text most} {
    if {[string length $text] > $most || [regexp {[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\ufeff]} $text]} { return -code error -level 2 "The manifest is wrong: $what is one line with $most letters at most." }
}

# Why a person could read another name than the one that is there, or "". Letters that look
# like Latin ones hide a name in another.
proc package::Hides {name} {
    if {[regexp {[\u0000-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\u2800\u3164\ufe00-\ufe0f\ufeff\uffa0\Ue0000-\Ue0fff]} $name]} { return "has a sign that nobody can see" }
    if {[regexp {[\u02b0-\u02ff\u1d00-\u1dbf\u2460-\u24ff\ua720-\ua7ff\uff01-\uff5e\U1d400-\U1d7ff\U1f100-\U1f1ff]} $name]} { return "has letters of a formula" }
    if {[regexp {[a-zA-Z]} $name] && [regexp {[\u0370-\u03ff\u0400-\u052f\u13a0-\u13ff\uff00-\uffef]} $name]} { return "mixes letters of two alphabets" }
}

# The name stands above the panel, in each alarm, and on the page with the rights. So it
# cannot be the name of the app, of a part of it, or of a plugin that comes with it.
proc package::Name {name} {
    Line "the name" $name 40
    set why [Hides $name]
    if {$why ne ""} { Wrong "the name $why" }
    set bare [string tolower [regsub -all {[^[:alnum:]]} $name ""]]
    if {$bare eq ""} { Wrong "it needs \"name\"" }
    set ours {system settings plugins alarm alarms warning}
    dict for {id p} $::guest::all { if {[dict get $p origin] eq "bundled"} { lappend ours [string tolower [regsub -all {[^[:alnum:]]} [dict get $p name] ""]] } }
    if {[string first lookout $bare] >= 0 || $bare in $ours} { Wrong "the name \"$name\" belongs to the app" }
}

proc package::Check {plugin} {
    variable api
    if {![string is dict $plugin] || $plugin eq ""} { Wrong "it is no object" }
    foreach key [dict keys $plugin] { if {$key ni {id name version api rights hosts panel work settings}} { Wrong "it has no key \"[string range $key 0 40]\"" } }
    foreach key {id name version api} { if {![dict exists $plugin $key] || [dict get $plugin $key] eq ""} { Wrong "it needs \"$key\"" } }
    set id [dict get $plugin id]
    if {![regexp {^[a-z0-9_-]+(\.[a-z0-9_-]+){2,}$} $id] || [string length $id] > 100} { Wrong "the id is a name such as org.example.tides" }
    if {[string match org.beetlebug.* $id]} { Wrong "an id with org.beetlebug belongs to the app" }
    Name [dict get $plugin name]
    foreach key {version api} { if {![regexp {^\d{1,6}\.\d{1,6}\.\d{1,6}$} [dict get $plugin $key]]} { Wrong "\"$key\" has three numbers, such as 1.0.0" } }
    set wants [dict get $plugin api]
    if {[lindex [split $wants .] 0] != [lindex [split $api .] 0] || [::package vcompare $wants $api] > 0} {
        return -code error "It needs version $wants of the plugin interface. This Lookout has $api."
    }
    set rights [dict getdef $plugin rights {}]
    if {![string is list $rights]} { Wrong "\"rights\" is a list" }
    set known [concat [dict keys $::guest::words] [dict keys $::guest::reach]]
    foreach right $rights { if {$right ni $known} { Wrong "there is no right \"[string range $right 0 40]\"" } }
    set plugin [dict replace $plugin rights [lsort -unique $rights]]
    set hosts [dict getdef $plugin hosts {}]
    if {![string is dict $hosts]} { Wrong "\"hosts\" is an object" }
    dict for {right list} $hosts {
        if {![dict exists $::guest::reach $right]} { Wrong "\"hosts\" is for [join [dict keys $::guest::reach] {, }]" }
        if {![string is list $list] || [llength $list] > 20} { Wrong "\"hosts\" has a list for $right, with 20 at most" }
        foreach host $list { if {![regexp [expr {$right eq "udp" ? {^[1-9][0-9]{0,4}$} : {^[A-Za-z0-9.:_-]{1,253}$}}] $host]} { Wrong "\"[string range $host 0 40]\" is no host for $right" } }
    }
    foreach right $rights { if {[dict exists $::guest::reach $right] && [dict getdef $hosts $right ""] eq ""} { Wrong "the right $right needs its hosts" } }
    if {[dict exists $plugin panel]} {
        if {![string is dict [dict get $plugin panel]]} { Wrong "\"panel\" is an object" }
        set height [dict getdef [dict get $plugin panel] height ""]
        if {![string is integer -strict $height] || $height < 40 || $height > 2000} { Wrong "the panel needs a height from 40 to 2000" }
    }
    set work [dict getdef $plugin work 0]
    if {![string is boolean -strict $work]} { Wrong "\"work\" is true or false" }
    set plugin [dict replace $plugin work [expr {!!$work}]]
    if {!$work && ![dict exists $plugin panel]} { Wrong "it has no panel, and it does no work" }
    set settings [dict getdef $plugin settings {}]
    if {![string is list $settings] || [llength $settings] > 60} { Wrong "\"settings\" is a list with 60 at most" }
    foreach s $settings { Setting $s {number switch text list} }
    return $plugin
}

proc package::Setting {s kinds} {
    if {![string is dict $s] || ![regexp {^[a-z][a-z0-9_]{0,40}$} [set key [dict getdef $s key ""]]]} { Wrong "a setting has a \"key\" with small letters" }
    foreach name [dict keys $s] {
        if {$name ni {key label help kind unit min max default page group optional placeholder add empty footer switch services fields}} { Wrong "the setting $key has no \"[string range $name 0 40]\"" }
        if {$name ni {services fields}} { Line "\"$name\" of the setting $key" [dict get $s $name] 300 }
    }
    set kind [dict getdef $s kind ""]
    if {$kind ni $kinds} { Wrong "the kind of the setting $key is one of [join $kinds {, }]" }
    if {[dict getdef $s label ""] eq ""} { Wrong "the setting $key needs a \"label\"" }
    if {$kind eq "number"} {
        foreach name {min max default} { if {![string is double -strict [dict getdef $s $name ""]]} { Wrong "the number $key needs \"min\", \"max\", and \"default\"" } }
        if {[dict get $s min] > [dict get $s default] || [dict get $s default] > [dict get $s max]} { Wrong "the default of $key is not between \"min\" and \"max\"" }
    }
    if {$kind eq "switch" && ![string is boolean -strict [dict getdef $s default 0]]} { Wrong "the default of $key is true or false" }
    if {$kind ne "list"} return
    if {![string is list [dict getdef $s fields ""]] || [dict getdef $s fields ""] eq "" || [llength [dict get $s fields]] > 20} { Wrong "the list $key needs its \"fields\"" }
    foreach f [dict get $s fields] { Setting $f {number switch text} }
    foreach service [dict getdef $s services {}] {
        if {![string is dict $service] || ![regexp {^_[a-z0-9-]{1,15}\._(tcp|udp)$} [dict getdef $service type ""]]} { Wrong "a service of $key has a type such as _http._tcp" }
    }
}

# ---- The question, and the yes

proc package::offer {path} {
    variable offered
    lassign [Load $path] plugin - hash
    set offered [dict create $path $hash]
    set id [dict get $plugin id]
    set about [lmap right [dict get $plugin rights] { Words $plugin $right }]
    set offer [dict create id $id name [dict get $plugin name] version [dict get $plugin version] rights $about]
    if {[dict exists $::guest::all $id]} {
        set old [dict get $::guest::all $id]
        set before [lmap right [dict get $old rights] { Words $old $right }]
        set off [lmap right [dict get $old rights] { if {[guest::Allowed $id $right] || $right ni [dict get $plugin rights]} continue; Words $plugin $right }]
        dict set offer installed [dict create version [dict get $old version] origin [dict get $old origin] \
            adds [New $plugin $old] drops [lmap text $before { if {$text in $about} continue; set text }] \
            off $off older [expr {[::package vcompare [dict get $plugin version] [dict get $old version]] < 0}]]
    }
    return $offer
}
# What PLUGIN wants and OLD did not: a right, or one with other hosts.
proc package::New {plugin old} {
    set before [lmap right [dict get $old rights] { Words $old $right }]
    lmap right [dict get $plugin rights] { set text [Words $plugin $right]; if {$text in $before} continue; set text }
}
proc package::Words {plugin right} { return [guest::Words $right "" $plugin] }

# Runs it, and allows what the page showed. What the person switched off stays off.
proc package::install {path} {
    variable folder
    variable watched
    variable offered
    lassign [Load $path] plugin module hash bytes
    if {[dict getdef $offered $path ""] ne $hash} { return -code error "The file is not the one that you looked at. Open it again." }
    set offered {}
    set id [dict get $plugin id]
    set own [expr {[file tail $path] eq "manifest.json"}]
    if {!$own} {
        if {$folder eq ""} { return -code error "Lookout has no folder for plugins on this device." }
        file mkdir $folder
        set f [::open [file join $folder $id.new] wb]
        try { puts -nonewline $f $bytes } finally { close $f }
        file rename -force [file join $folder $id.new] [file join $folder $id.lkplug]
        dict unset watched $id
        dict set ::guest::agreed $id $hash
        dict set ::guest::named $id [dict get $plugin name]
        variable lost
        dict unset lost $id
        variable changed
        dict unset changed [file join $folder $id.lkplug]
        # A changed file with another name has its plugin under the right name now.
        if {[dict exists $changed $path]} { drop $path }
    }
    foreach right [dict get $plugin rights] { if {![dict exists $::guest::allowed $id $right]} { guest::allow $id $right } }
    Run [dict replace $plugin origin [expr {$own ? "developer" : "installed"}]] $module
    foreach right [dict get $plugin rights] { if {[guest::Allowed $id $right]} { record::did $id allowed $right "" } }
    guest::Keep
    if {$own} { dict set watched $id [list $path [Times $path]]; Look }
    return $id
}

proc package::Run {plugin module} {
    set id [dict get $plugin id]
    if {[dict exists $::guest::all $id]} { End $id }
    guest::offer $plugin $module
    record::forget $id
    guest::Inherit $id
    guest::Work $id
}
# Both of its parts, and its fault
proc package::End {id} {
    if {[page::at] in {Panel Allow}} page::close
    guest::Stop $id
    guest::Rest $id
    dict unset ::guest::stopped $id
    dict unset ::guest::tries $id
}

proc package::remove {id} {
    variable folder
    variable watched
    if {[dict get $::guest::all $id origin] eq "bundled"} { return -code error "it is a part of the app" }
    record::sums $id
    record::did $id stops "" "You uninstalled it"
    End $id
    Forget $id
    dict unset watched $id
    if {$folder ne ""} { file delete [file join $folder $id.lkplug] }
}

proc package::drop {path} {
    variable changed
    if {![dict exists $changed $path]} return
    file delete $path
    dict unset changed $path
    # The app gave the file the ID for a name. What the changed file says counts for nothing.
    set id [file rootname [file tail $path]]
    if {$id eq "" || [dict exists $::guest::all $id]} return
    Forget $id
}
proc package::leave {id} {
    variable folder
    variable lost
    if {![dict exists $lost $id]} return
    file delete [file join $folder $id.lkplug]
    dict unset lost $id
    record::did $id stops "" "You uninstalled it"
    Forget $id
}
proc package::Forget {id} {
    # Its own data are in the core, one key at a time.
    foreach key [dict keys [dict getdef $::guest::stores $id {}]] { ::lookout::guest call $id save 0 $key "" }
    foreach v {all allowed chosen agreed named} { dict unset ::guest::$v $id }
    guest::Keep
}

# ---- The folder of who writes a plugin

proc package::Times {path} {
    set code [file join [file dirname $path] plugin.wasm]
    if {![file exists $code]} { set code [file join [file dirname $path] main.tcl] }
    lmap f [list $path $code] { expr {[file exists $f] ? "[file mtime $f] [file size $f]" : ""} }
}
proc package::Look {} {
    variable watched
    after cancel package::Look
    if {$watched eq ""} return
    after 1000 package::Look
    dict for {id known} $watched {
        lassign $known path times
        set now [Times $path]
        # A build that is not over: the module is not there, or it is not whole yet.
        if {$now eq $times || "" in $now} continue
        dict set watched $id [list $path $now]
        if {[catch { read $path } got]} { screen::note "[guest::Name $id]: $got" 1; continue }
        lassign $got plugin module
        if {[dict get $plugin id] ne $id || [New $plugin [dict get $::guest::all $id]] ne ""} { plugin::Offer $path; continue }
        set open [expr {[page::at] eq "Panel" && [dict exists $::guest::running $id]}]
        Run [dict replace $plugin origin developer] $module
        if {$open} { guest::open $id }
        screen::note "[guest::Name $id] started again"
    }
}

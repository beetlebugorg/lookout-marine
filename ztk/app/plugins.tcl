# The settings of the plugins, and the page "Plugins".
#
# A plugin says for each of its settings which page it belongs to, how it is
# called, and which values it can have. So these pages know no plugin by name:
# "Boat data", "Ships", and "Alarms" show what the plugins have for them.
#
#   plugin::Section NAME     writes the rows for vessels, alarms, connections, ...
#   plugin::Set ID KEY VALUE
#   plugin::Offer PATH       shows a .lkplug file, and asks before it installs
#   plugin::Hear             shows what a plugin says for the mariner, and goes on
#
# A change works at once. Only a connection has a button, because an address
# that is half written is a wrong one.

namespace eval plugin {
    # What `lookout::plugin list` said last
    variable all {}
    # 1 after the first answer
    variable known 0
    # The number of the question whose answer counts, and the timer of the next
    variable turn 0
    variable next ""
    # The connection that a person changes: its fields, what is wrong with each
    # one, and 1 when "Remove" was pressed one time
    variable draft {}
    variable wrong {}
    variable sure 0
    # What the file of a new plugin says, as `lookout::plugin inspect` gives it
    variable offer {}
    # What a person can add with one press when a list is empty: ID KEY TEXT ITEM
    variable first {
        org.beetlebug.signalk servers "Signal K on this device" {name "" host localhost port 3000 websocket 1 enabled 1}
    }
    # The pages that show the state of a plugin, and ask for it while they are open
    variable live {Settings "Boat data" Ships Alarms Plugins Plugin Display}
}

page::define "Boat data" plugin::Boat {expr {[setup::on] ? "Connect" : "Boat data"}}
page::define Ships plugin::Ships
page::define Alarms {plugin::Section alarms}
page::define Connection plugin::Connection plugin::Title
page::define Plugins plugin::List
page::define Plugin plugin::One plugin::Name
page::define Install plugin::Question plugin::Asks
page::section "Boat data" plugin::Linked signal
page::section Ships "" ships
# Its page is in app/settings/bar.tcl.
page::section "Boat bar" bar::Now list
page::section Alarms plugin::Alarm alarm
page::section Plugins plugin::Count plug

# ---- What a plugin says for the mariner
#
# A plugin in the state `notice` has words that belong on the chart, such as
# "No ships heard for 3 min". The line at the top shows them, and a press
# opens the plugins. Those of the app come before "Old charts can miss a danger",
# which stands there all the time, and those of another plugin come last. The core
# has no event for it, so the app asks each 5 seconds. The line has one row, so
# the words end at 60 letters. Before the words of a plugin that does not come with the
# app stands its name: "Plugin Tides: High water at 14:20".

proc plugin::Hear {} {
    after cancel plugin::Hear
    after 5000 plugin::Hear
    variable turn
    ::lookout::plugin list -command [list plugin::Heard $turn]
}

proc plugin::Heard {mine status value args} {
    if {$status ne "ok"} return
    # The next page opens with this answer. One that is open waits for its own, and
    # an answer from before a change does not count.
    variable all
    variable known
    variable live
    variable turn
    if {[page::at] ni $live && $mine == $turn} { set known 1; set all [concat $value [guest::Listed]] }
    set own {}
    set others {}
    foreach p [concat $value [guest::Listed]] { if {[dict get $p origin] eq "bundled"} { lappend own $p } else { lappend others $p } }
    # A mariner who trusts an alarm must read first that it cannot come. Another plugin
    # covers no words of the app.
    set text [guest::Silence]
    hud::status silent [expr {$text ne "" ? $text : [Notice $own]}] {page::open Plugins}
    hud::status notice [Notice $others] {page::open Plugins}
}

# The words of the first plugin that has some, or ""
proc plugin::Notice {all} {
    foreach p $all {
        if {![dict get $p live] || [dict get $p state] ne "notice"} continue
        set text [string trim [regsub -all {\s+} [dict get $p detail] " "]]
        if {$text ne "" && [dict get $p origin] ne "bundled"} { set text "Plugin [string range [dict get $p name] 0 23]: $text" }
        if {$text ne ""} { return [string range $text 0 59] }
    }
}

# ---- What the core says

# A plugin does not say when its state changes, so an open page asks each second.
proc plugin::Watch {} { variable next; if {$next eq ""} { set next [after idle plugin::Ask] } }

proc plugin::Ask {} {
    variable live
    variable turn
    variable next
    after cancel $next
    set next ""
    if {[page::at] ni $live} return
    set next [after 1000 plugin::Ask]
    ::lookout::plugin list -command [list plugin::Got [incr turn]]
}

proc plugin::Got {mine status value args} {
    variable all
    variable known
    variable turn
    if {$mine != $turn} return
    # The core is not ready yet. The next question comes in a second.
    if {$status ne "ok"} return
    set value [concat $value [guest::Listed]]
    if {$known && $value eq $all} return
    set known 1
    set all $value
    # A page whose fields a person fills in is not in `live`.
    if {[page::at] in $::plugin::live} page::refresh
}

# 1 for a plugin that the app runs itself (app/guest.tcl)
proc plugin::Ours {id} { dict exists [Find $id] guest }
# The app knows its own ones before the core says anything.
proc plugin::Find {id} { variable all; foreach p [concat $all [guest::Listed]] { if {[dict get $p id] eq $id} { return $p } } }
proc plugin::Setting {id key} {
    set p [Find $id]
    if {$p ne ""} { foreach s [dict get $p settings] { if {[dict get $s key] eq $key} { return $s } } }
}

# Sets one value. The page shows it at once, and an older answer does not count.
proc plugin::Set {id key value} {
    variable all
    variable turn
    incr turn
    set all [lmap p $all {
        if {[dict get $p id] eq $id} {
            dict set p settings [lmap s [dict get $p settings] {
                if {[dict get $s key] eq $key} { dict set s value $value }
                set s
            }]
        }
        set p
    }]
    if {[Ours $id]} { guest::Choose $id $key $value; Ask } else { ::lookout::plugin config $id [dict create $key $value] -command plugin::Did }
    page::refresh
}
proc plugin::Did {status value args} {
    if {$status ne "ok"} { screen::note "This was not saved: $value" 1 }
    Ask
}

# ---- The rows of a page

proc plugin::Boat {} {
    if {![setup::on]} guest::Numbers
    Section connections
}

proc plugin::Ships {} {
    page::to "Ships around you" "The closest pass first" "" {page::go Table}
    Section vessels
}

proc plugin::Section {section} {
    variable all
    variable known
    Watch
    if {$section eq "connections" && [setup::on]} { connect::Page; return }
    set ::nearby::told 0
    set any 0
    foreach p $all {
        set id [dict get $p id]
        set group ""
        set changed {}
        foreach s [dict get $p settings] {
            if {[dict get $s section] ne $section} continue
            set any 1
            if {[dict get $s group] ne $group} {
                Reset $id $changed
                set changed {}
                set group [dict get $s group]
                # A switch with the name of its group needs no heading above it. A list
                # shows no name of its own.
                if {[dict get $s kind] eq "list" || $group ne [dict get $s label]} { page::head $group }
            }
            Row $p $s
            if {[dict get $s kind] in {number toggle} && [dict get $s value] != [dict get $s default]} { lappend changed [dict get $s key] }
        }
        Reset $id $changed
    }
    if {!$any && $known && $section ne "display"} { page::say "Nothing to set here." }
}

proc plugin::Row {p s} {
    set id [dict get $p id]
    dict with s {}
    set set [list plugin::Set $id $key]
    switch $kind {
        toggle { page::on $label $about $value $set }
        number { page::step $label $about [Text $s $value] [list plugin::Step $id $key] }
        list { Items $p $s }
    }
}

proc plugin::Reset {id keys} {
    if {$keys ne ""} { page::buttons [list [list "Reset to defaults" [list plugin::Defaults $id $keys]]] }
}
proc plugin::Defaults {id keys} { foreach key $keys { Set $id $key [dict get [Setting $id $key] default] } }

# ---- Numbers

# A number of meters that reaches a mile is a distance on the water.
proc plugin::Far {s} { expr {[dict get $s unit] eq "m" && [dict get $s max] >= 1852} }

proc plugin::Text {s value} {
    set unit [dict get $s unit]
    if {[Far $s]} { return [string map {.00 "" .10 .1 .20 .2 .30 .3 .40 .4 .50 .5 .60 .6 .70 .7 .80 .8 .90 .9} [hud::Miles $value]] }
    if {$unit eq "deg"} { return [Short $value]° }
    string trim "[Short $value] $unit"
}
proc plugin::Short {value} { expr {$value == round($value) ? round($value) : round($value * 100) / 100.0} }

# One step up or down. Far away a step is larger.
proc plugin::Step {id key by} {
    set s [Setting $id $key]
    if {$s eq ""} return
    dict with s {}
    if {[Far $s]} { set one 1852.0; set stops {.05 .1 .2 .3 .4 .5 .6 .7 .8 .9 1 1.5 2 2.5 3 4 5 6 8 10 15 20 30 50} } else {
        set one 1
        set by [expr {$by * ($max - $min <= 10 && $unit ne "min" ? 0.5 : 1)}]
        set stops [list [expr {$value + $by}]]
    }
    set new $value
    foreach stop [expr {$by > 0 ? $stops : [lreverse $stops]}] {
        set at [expr {$stop * $one}]
        if {$by > 0 ? $at > $value + .01 * $one : $at < $value - .01 * $one} { set new $at; break }
    }
    set new [expr {min($max, max($min, $new))}]
    if {$new != $value} { Set $id $key [Short $new] }
}

# ---- Connections: a setting that has more than one item

proc plugin::Items {p s} {
    variable first
    set id [dict get $p id]
    dict with s {}
    if {$value eq ""} { page::say $empty }
    foreach item $value {
        set edit [list plugin::Edit $id $key [dict get $item id]]
        set on [expr {![dict exists $item $switch] || [dict get $item $switch]}]
        page::on [Called $item] [State $p $item $on] $on [list plugin::Switch $id $key [dict get $item id]] $edit
    }
    nearby::Rows $id $s
    if {$value eq ""} {
        foreach {owner list text item} $first {
            if {$owner eq $id && $list eq $key} { page::buttons [list [list $text [list plugin::Save $id $key "" $item]]] }
        }
    }
    if {!$max || [llength $value] < $max} { page::buttons [list [list [string toupper [string tolower $add] 0 0] [list plugin::Edit $id $key ""]]] }
    page::say $footer
}

# The words of a plugin as a sentence
proc plugin::Line {text} { expr {$text eq "" ? "" : "[string toupper $text 0 0][expr {[string index $text end] in {. ! ?} ? "" : "."}]"} }

# The name that a person gave, or the address
proc plugin::Called {item} {
    if {[dict get $item name] eq "" && [dict get $item host] in {localhost 127.0.0.1}} { return "This device" }
    foreach key {name host} { if {[dict exists $item $key] && [string trim [dict get $item $key]] ne ""} { return [dict get $item $key] } }
    return "No address"
}

proc plugin::State {p item on} {
    if {!$on} { return Off }
    foreach i [dict get $p items] {
        if {[dict get $i id] ne [dict get $item id]} continue
        set detail [dict get $i detail]
        switch [dict get $i state] {
            connected {
                # The rate changes each second, and a person needs to know only if nothing comes.
                if {[string match "0 */s" $detail]} { return "Connected. No data yet." }
                return [expr {$detail eq "" || [string match "* */s" $detail] ? "Connected" : "Connected. [Line $detail]"}]
            }
            reconnecting { return "Not connected. Trying again…" }
            unreachable { return "No answer. Check the address, and that it is turned on." }
            no_address { return "Enter an address to connect." }
            default { return [string trim "[Line [string map {_ { }} [dict get $i state]]] [Line $detail]"] }
        }
    }
    return "Connecting…"
}

# For the list of the settings
proc plugin::Linked {} {
    variable all
    variable known
    Watch
    if {!$known} return
    foreach p $all { foreach i [dict get $p items] { if {[dict get $i state] eq "connected"} { return Connected } } }
    return "No data"
}

proc plugin::Count {} { variable all; variable known; Watch; expr {$known ? [llength $all] : ""} }
# "On" when an alarm of a plugin is on
proc plugin::Alarm {} {
    variable all
    Watch
    set word ""
    foreach p $all { foreach s [dict get $p settings] {
        if {[dict get $s section] ne "alarms" || [dict get $s kind] ne "toggle"} continue
        if {[dict get $s value]} { return On }
        set word Off
    } }
    return $word
}

proc plugin::Switch {id key item on} {
    set s [Setting $id $key]
    if {$s eq ""} { page::refresh; return }
    Set $id $key [lmap i [dict get $s value] { if {[dict get $i id] eq $item} { dict set i [dict get $s switch] $on }; set i }]
}

# ---- One connection

proc plugin::Edit {id key item} {
    variable draft {}
    variable wrong {}
    variable sure 0
    set s [Setting $id $key]
    if {$s eq ""} { page::refresh; return }
    foreach f [dict get $s fields] { dict set draft [dict get $f key] [dict get $f default] }
    foreach i [dict get $s value] { if {[dict get $i id] eq $item} { set draft [dict merge $draft $i] } }
    page::go Connection $id $key $item
}

proc plugin::Title {id key item} { expr {$item eq "" ? "New connection" : "Connection"} }

proc plugin::Connection {id key item} {
    variable draft
    variable wrong
    variable sure
    set s [Setting $id $key]
    # The plugin can go away while a person writes.
    if {$s eq ""} { page::say "The plugin of this connection is not on any more."; return }
    foreach f [dict get $s fields] {
        set name [dict get $f key]
        if {$name eq [dict get $s switch]} continue
        set sub [expr {[dict exists $wrong $name] ? [dict get $wrong $name] : [dict get $f about]}]
        if {[dict get $f kind] eq "toggle"} { page::on [dict get $f label] $sub [dict get $draft $name] [list plugin::Draft $name]; continue }
        page::field [dict get $f label] $sub [dict get $draft $name] [list plugin::Draft $name] [list plugin::Save $id $key $item] [dict exists $wrong $name]
    }
    set save [list [expr {$item eq "" ? "Connect" : "Save"}] [list plugin::Save $id $key $item] main]
    if {$item eq ""} { page::buttons [list $save]; return }
    page::buttons [list [list [expr {$sure ? "Yes, remove it" : "Remove"}] [list plugin::Remove $id $key $item]] $save]
}

proc plugin::Draft {name value} { variable draft; dict set draft $name $value }

# The plugin of a connection can go away while its page is open. Then a press shows
# the page as it is now, which has the words for that.

# Saves the draft, or ITEM, which is the whole item. An empty ID is a new one.
proc plugin::Save {id key old {item ""}} {
    variable draft
    variable wrong {}
    set s [Setting $id $key]
    if {$s eq ""} { page::refresh; return }
    set new [expr {$item eq "" ? $draft : $item}]
    foreach f [dict get $s fields] {
        set name [dict get $f key]
        set value [string trim [dict get $new $name]]
        switch [dict get $f kind] {
            text { if {$value eq "" && ![dict get $f optional]} { dict set wrong $name "Write the [string tolower [dict get $f label]] first." } }
            number {
                lassign [list [dict get $f min] [dict get $f max]] min max
                if {![string is double -strict $value] || $value < $min || $value > $max} {
                    dict set wrong $name "This is a number from $min to $max."
                } else { set value [Short $value] }
            }
        }
        dict set new $name $value
    }
    if {$wrong ne ""} { page::refresh; return }
    set all [dict get $s value]
    if {$old eq ""} {
        # A name that no other item has or had
        dict set new id c[clock milliseconds]
        # It is of no use when it is off.
        if {[dict get $s switch] ne ""} { dict set new [dict get $s switch] 1 }
        lappend all $new
    } else { set all [lmap i $all { expr {[dict get $i id] eq $old ? $new : $i} }] }
    Set $id $key $all
    if {[page::at] eq "Connection"} page::back
}

# The first press asks, and the second one removes.
proc plugin::Remove {id key item} {
    variable sure
    if {!$sure} { set sure 1; page::refresh; return }
    set s [Setting $id $key]
    if {$s eq ""} { page::refresh; return }
    Set $id $key [lmap i [dict get $s value] { if {[dict get $i id] eq $item} continue; set i }]
    page::back
}

# ---- The page "Plugins"

proc plugin::List {} {
    variable all
    variable known
    Watch
    page::say "Plugins add things to the chart or read your instruments."
    if {$known && $all eq ""} { page::say "This app has no plugins." }
    foreach p $all {
        lassign [Works $p] word sign why
        page::to [dict get $p name] [string trim "[From $p] $why"] $word [list plugin::Opens [dict get $p id]]
    }
    if {$known} { page::buttons [list [list "Install a plugin…" plugin::Choose]] }
}

proc plugin::From {p} {
    # The plugins of the app have no version of their own.
    set version [expr {[dict get $p version] eq "" ? "" : "Version [dict get $p version]. "}]
    return "$version[dict get {bundled "Part of Lookout." installed "You installed it." developer "A copy of a developer."} [dict get $p origin]]"
}

proc plugin::Opens {id} { if {[Ours $id]} { page::go [guest::Where $id] $id } else { Look $id } }
proc plugin::Look {id} { variable sure 0; page::go Plugin $id }
proc plugin::Name {id args} { set p [Find $id]; expr {$p eq "" ? "Plugin" : [dict get $p name]} }

# One plugin, with a switch for each thing that it may do
proc plugin::One {id} {
    variable sure
    Watch
    set p [Find $id]
    if {$p eq ""} { page::say "This plugin is not there any more."; return }
    lassign [Works $p] word sign why
    page::state State [string trim "[From $p] $why"] $word $sign
    if {[Ours $id] && ![dict get $p live]} { page::buttons [list [list "Start it again" [list guest::Again $id] main]] }
    # Each one is on its page too, beside those of the other plugins.
    set group ""
    foreach s [dict get $p settings] {
        set head [expr {[dict get $s group] eq "" ? "Settings" : [dict get $s group]}]
        if {$head ne $group} { page::head $head; set group $head }
        Row $p $s
    }
    set rights [dict get $p rights]
    page::head "Permissions"
    if {$rights eq ""} { page::say "None needed." }
    foreach r $rights {
        page::on [Line [dict get $r about]] "" [dict get $r on] [list plugin::Grant $id [dict get $r id]]
    }
    if {$rights ne "" && [dict get $p origin] eq "bundled"} { page::say "Your boat, the ships, and the alarms need these. Turn one off only if you know why." }
    if {[Ours $id]} { page::to "What it did" "" "" [list record::look $id] }
    if {[dict get $p origin] eq "installed" || ([Ours $id] && [dict get $p origin] eq "developer")} {
        page::buttons [list [list [expr {$sure ? "Yes, uninstall it" : "Uninstall"}] [list plugin::Uninstall $id]]]
        page::say "Its drawings and settings go too."
    }
}

proc plugin::Grant {id right on} {
    variable all
    variable turn
    incr turn
    set all [lmap p $all {
        if {[dict get $p id] eq $id} {
            dict set p rights [lmap r [dict get $p rights] { if {[dict get $r id] eq $right} { dict set r on $on }; set r }]
        }
        set p
    }]
    if {[Ours $id]} { guest::Switch $id $right $on; Ask } else { ::lookout::plugin grant $id $right $on -command plugin::Did }
    page::refresh
}

# The first press asks, and the second one uninstalls.
proc plugin::Uninstall {id} {
    variable sure
    if {!$sure} { set sure 1; page::refresh; return }
    set sure 0
    if {[Ours $id]} {
        set name [Name $id]
        if {[catch { package::remove $id } why]} { Gone $name error $why } else { Gone $name ok "" }
        return
    }
    ::lookout::plugin uninstall $id -command [list plugin::Gone [Name $id]]
}
proc plugin::Gone {name status value args} {
    if {$status ne "ok"} { screen::note "$name is still there: $value" 1; return }
    if {[page::at] eq "Plugin"} page::back
    Ask
}

# ---- A plugin from a file: first what it is, and then the question

proc plugin::Choose {} {
    set path [tk_getOpenFile -title "Install a plugin" -filetypes {{"Plugins" .lkplug} {"All files" *}}]
    if {$path ne ""} { Offer $path }
}
proc plugin::Is {path} { expr {[string tolower [file extension $path]] eq ".lkplug" || [file tail $path] eq "manifest.json"} }

# Shows what is in the file. Nothing is installed before the person says so.
proc plugin::Offer {path} {
    if {![package::Ours $path]} { ::lookout::plugin inspect $path -command [list plugin::Offered $path]; return }
    if {[catch { package::offer $path } value]} { Offered $path error $value } else { Offered $path ok $value }
}
proc plugin::Offered {path status value args} {
    variable offer
    if {$status ne "ok"} { screen::note $value 1; return }
    set offer $value
    page::close
    page::open Plugins
    page::go Install $path
}

proc plugin::Question {path} {
    variable offer
    dict with offer {}
    set update [dict exists $offer installed]
    set old [expr {$update ? [dict get $offer installed] : ""}]
    # A package can have no version.
    set text [expr {$version eq "" ? "" : $update && [dict get $old version] ne "" ? "Version $version, in place of version [dict get $old version]." : "Version $version."}]
    # A plugin chooses its own name, so its id stands there too.
    page::state $name [string trim "Plugin [dict getdef $offer id ""]"][expr {$text eq "" ? "" : ". $text"}] "" none
    if {$update && [dict get $old older]} { page::say "You have a newer version." }
    if {$update} {
        set adds [dict get $old adds]
        if {$adds ne ""} { page::head "New: it wants to" } else { page::say "It asks for nothing new." }
        foreach line $adds { page::state [Line $line] "" "" none }
        set off [dict get $old off]
        if {$off ne ""} { page::head "Stays off" }
        foreach line $off { page::state [Line $line] "" Off off }
        set rights [lmap line $rights { if {$line in $adds || $line in $off} continue; set line }]
        if {$rights ne ""} { page::head "It has already" }
    } else { page::head "It wants to" }
    if {$rights eq "" && !$update} { page::say "None needed." }
    foreach line $rights { page::state [Line $line] "" "" none }
    page::say "Install only what you trust. You can turn these off later."
    page::buttons [list {Cancel page::back} [list [expr {$update ? "Update" : "Install"}] [list plugin::Install $path $name] main]]
}
proc plugin::Asks {path} { variable offer; expr {[dict exists $offer installed] ? "Update" : "Install"} }

proc plugin::Install {path name} {
    if {[package::Ours $path]} {
        if {[catch { package::install $path } value]} { Installed $name error $value } else { Installed $name ok $value }
        return
    }
    ::lookout::plugin install $path -command [list plugin::Installed $name]
}
proc plugin::Installed {name status value args} {
    if {$status ne "ok"} { screen::note "$name was not installed. [Line $value]" 1; return }
    if {[page::at] eq "Install"} page::back
    Ask
}

# {WORD SIGN WHY} for the state of a plugin
proc plugin::Works {p} {
    dict with p {}
    set why [Line $detail]
    if {!$live} { return [list Stopped bad $why] }
    # A plugin of version 1 has numbers in its detail that change each second.
    if {$state eq "running" && [dict exists $p guest]} { return [list On good $why] }
    switch $state {
        running - "" { list On good "" }
        notice { list On good $why }
        degraded - starting { list Waiting none $why }
        disabled - stopped { list Off off $why }
        default { list [string totitle $state] none $why }
    }
}

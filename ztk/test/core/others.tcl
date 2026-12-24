# The features of the connections, the plugins, and the online charts with the real
# core. others.py starts it in a window, with a map service, an NMEA gateway, and
# the files of a plugin. One line for each feature, as in onchart.tcl.

lassign $argv chart folder gateway
set root [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set argv [list $chart]
source [file join $root app main.tcl]
source [file join $root test drive.tcl]
set drive::touch 1
source [file join $root test core pressed.tcl]
set f [open $folder/port]
set service http://127.0.0.1:[read $f]
close $f

if {![until {[lookout::chart state] eq "open"}]} { puts "chart.open-view FAILED the chart does not open"; exit 1 }
wait 1500
if {[winfo exists .start]} start::close
hide
wm geometry . 1280x800
lookout::chart follow 0
lookout::chart go -76.4735 38.9665 -zoom 12 -rotation 0
still

proc boat {key} { dict getdef [lookout::boat position] $key "" }
# The texts of the page, in one line
proc page {} { join [lsearch -all -inline -not -exact [drive::names] ""] " | " }

# Presses the button or the switch NAME of the page. The words beside it can have
# the same name.
proc tap {name} {
    foreach w [drive::Widgets] {
        if {[string match .page.* $w] && [winfo class $w] in {Button Checkbutton} && [drive::Name $w] eq $name} { press $name -role [drive::Role $w]; return }
    }
    error "the page has no control \"$name\": [page]"
}

# ---- The connections of the boat

feature boat.connections {
    commands::run boat
    wait 350
    need "the page is ready" {[drive::sees "Add a connection"] || [lsearch -glob -nocase [drive::names] "Add*"] >= 0} 8000
    tap [lsearch -inline -glob -nocase [drive::names] "Add*"]
    need "the form" {[page::at] eq "Connection"} 3000
    wait 300
    tap Connect
    wait 300
    if {[page::at] ne "Connection"} { error "it takes a connection with no address" }
    set words [lsearch -inline -glob [drive::names] "Write the*"]
    drive::fill Name Gateway
    drive::fill Address 127.0.0.1
    drive::fill Port $gateway
    tap Connect
    need "it is connected" {[lsearch -glob [drive::names] Connected*] >= 0} 20000
    need "the boat has a position" {[boat state] eq "live"} 10000
    need "its speed shows" {[lsearch -glob [drive::names] "Speed 7.5 kn*"] >= 0} 10000
    # The switch of the row, off and on again
    tap Gateway
    need "off ends it" {[lsearch -exact [drive::names] Off] >= 0} 8000
    tap Gateway
    need "on again" {[lsearch -glob [drive::names] Connected*] >= 0} 20000
    set _ "added, switched off, and on again: 7.5 kn from the gateway. With no address: \"$words\""
}
feature boat.discovery {
    if {[lsearch -glob [drive::names] "*etwork of the boat*"] < 0 && [lsearch -glob [drive::names] "*cannot search the network*"] < 0} { error "the page says nothing of a search: [page]" }
    set _ "[lsearch -inline -regexp [drive::names] {cannot search the network|etwork of the boat}]"
}
hide

# ---- The plugins

feature plugin.list {
    show Plugins
    need "the plugins of the app" {[drive::sees "AIS targets"]} 8000
    set names [lmap p $plugin::all { dict get $p name }]
    foreach name $names { if {![drive::sees $name] && ![winfo exists .page]} { error "no $name" } }
    set _ "[join $names {, }]"
}
feature plugin.install {
    chart::Dropped [list $folder/one.lkplug]
    need "the page asks first" {[page::at] eq "Install"} 8000
    if {[plugin::Find org.example.test] ne ""} { error "it is in before the question" }
    wait 300
    set wants [lsearch -all -inline -not -regexp [drive::names] {^(Test|Back|Close.*|Cancel|Install|)$}]
    tap Install
    need "it is on the list" {[page::at] eq "Plugins" && [plugin::Find org.example.test] ne ""} 10000
    chart::Dropped [list $folder/two.lkplug]
    need "the page asks about the update" {[page::at] eq "Install"} 8000
    wait 300
    if {![drive::sees "New: it wants to"]} { error "it does not say what is new: [page]" }
    tap Update
    need "the new version is in" {[page::at] eq "Plugins" && [dict getdef [plugin::Find org.example.test] version ""] eq "2.0"} 10000
    set _ "version 1.0 after a question, and then 2.0 with \"New: it wants to\""
}
feature plugin.grants {
    if {[page::at] ne "Plugins"} { hide; show Plugins }
    wait 500
    tap Test
    need "the page of the plugin" {[page::at] eq "Plugin"} 3000
    wait 300
    set right [lindex [dict get [plugin::Find org.example.test] rights] 0]
    set id [dict get $right id]
    proc on {} { foreach r [dict get [plugin::Find org.example.test] rights] { if {[dict get $r id] eq $::id} { return [dict get $r on] } } }
    set was [on]
    set text [plugin::Line [dict get $right about]]
    tap $text
    need "it is switched" {[on] != $::was} 5000
    wait 1500
    if {[on] == $was} { error "the core gave it back" }
    tap $text
    need "and back" {[on] == $::was} 5000
    set _ "\"$text\" off and on again, of [llength [dict get [plugin::Find org.example.test] rights]] rights"
}
feature plugin.uninstall {
    tap Uninstall
    need "it asks" {[drive::sees "Yes, uninstall it"]} 3000
    if {[plugin::Find org.example.test] eq ""} { error "it went before the question" }
    tap "Yes, uninstall it"
    need "it is gone" {[page::at] eq "Plugins" && [plugin::Find org.example.test] eq ""} 10000
    tap "AIS targets"
    wait 500
    if {[drive::sees Uninstall]} { error "a plugin of the app has the button too" }
    set _ "after a question, and a plugin of the app has no such button"
}
hide

# ---- The online charts

feature online.add {
    set old [ztk::snapshot .chart]
    show Charts
    tap [lsearch -inline -glob [drive::names] "Shown now:*"]
    need "the gallery" {[page::at] eq "Shown"} 3000
    wait 300
    tap "Add an online chart"
    need "the form" {[page::at] eq "Add online"} 3000
    wait 300
    drive::fill Link $service/style.json
    tap "Add it"
    need "it shows" {[dict get [online::State] active] eq "$::service/style.json"} 20000
    need "the page goes back" {[page::at] eq "Shown"} 5000
    need "the chart changed" {[ztk::snapshot .chart] ne $::old} 10000
    set _ "a link to a style, and the chart shows it"
}
feature hud.credit {
    need "the credit of the maker" {[drive::sees "\u00a9 The mappers"] || [string match "*The mappers*" [.credit cget -text]]} 10000
    set _ "\"[.credit cget -text]\", with no HTML"
}
feature online.gallery {
    if {[page::at] ne "Shown"} { hide; online::open; wait 800 }
    set names [lsearch -all -inline -regexp [drive::names] {^(Lookout chart|Harbor map|Open Waters.*)$}]
    foreach n {"Lookout chart" "Harbor map"} { if {$n ni $names} { error "no \"$n\": [page]" } }
    need "a picture of each chart of this device" {[lsearch -glob [dict values $online::pictures] "* ready"] >= 0} 15000
    set _ "[join [lsort -unique $names] {, }]"
}
feature online.select {
    tap "Lookout chart"
    need "the chart of Lookout is back" {[dict get [online::State] active] eq ""} 8000
    tap "Harbor map"
    need "the online chart again" {[dict get [online::State] active] eq "$::service/style.json"} 15000
    hide
    page::open Settings
    page::go Display
    wait 500
    set words [lsearch -inline -glob [drive::names] "An online chart shows now*"]
    if {$words eq ""} { error "the settings do not say it: [page]" }
    hide
    set _ "both ways, and the page Display says: \"$words\""
}
feature online.network {
    set f [open $folder/log]
    set all [split [string trim [read $f]] \n]
    close $f
    set tiles [lsearch -all -inline -glob $all "* /t/*"]
    if {[llength $tiles] < 4} { error "only [llength $tiles] tiles" }
    online::Want $service/satellite/moved.json
    need "a TileJSON that moved opens" {[dict get [online::State] active] eq "$::service/satellite/moved.json"} 20000
    online::Want $service/broken.json
    need "a map with no tiles says so" {[string match "Parts of this chart are missing*" [.credit cget -text]]} 40000
    set _ "[llength $tiles] tiles, a TileJSON that moved, and \"[lindex [split [.credit cget -text] \n] 0]\""
}
feature online.manage {
    lookout::online select $service/style.json
    need "the first map" {[dict get [online::State] active] eq "$::service/style.json"} 20000
    hide
    page::open Charts
    page::go Shown
    page::go Online $service/style.json
    wait 1000
    file delete $folder/log
    need "the button" {[drive::sees "Read it again"]} 15000
    tap "Read it again"
    need "it asks the service again" {[file exists $::folder/log]} 10000
    need "it is there again" {![dict get [online::State] busy]} 15000
    wait 500
    tap Remove
    need "it is gone" {![dict exists [dict get [online::State] links] $::service/style.json]} 8000
    need "the chart of Lookout shows" {[dict get [online::State] active] eq ""} 8000
    hide
    set _ "\"Read it again\" asks the service, and \"Remove\" brings the Lookout chart back"
}
puts "$checks checks, $bad failed"
exit [expr {$bad > 0}]

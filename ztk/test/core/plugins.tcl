# The commands for a plugin of somebody else. test/core/plugins.sh starts it.
lassign $argv step home
set id org.example.test
set got {}

proc answer {args} { set ::got $args }
proc ask {args} { set ::got {}; lookout::plugin {*}$args -command answer; while {$::got eq ""} { vwait ::got }; return $::got }
proc is {what have want} {
    if {$have ne $want} { puts "FAILED $what: $have"; exit 1 }
    puts "ok $what"
}
proc refused {what args} {
    lassign [ask {*}$args] how why
    if {$how ne "error" || $why eq ""} { puts "FAILED $what: $::got"; exit 1 }
    puts "ok $what: $why"
}
proc plugin {} { foreach p [lindex [ask list] 1] { if {[dict get $p id] eq $::id} { return $p } } }
proc rights {} { lmap r [dict get [plugin] rights] { list [dict get $r id] [dict get $r on] [dict get $r only] } }
proc length {} { dict get [lindex [ask config $::id] 1] length }

lookout::chart open {}
while {[lookout::chart state] ne "open"} { set tick 0; after 20 {set tick 1}; vwait tick }
if {$step eq "first"} {
    set new [lindex [ask inspect $home/one.lkplug] 1]
    is "the file says what it is" [list [dict get $new id] [dict get $new version] [llength [dict get $new rights]] [dict exists $new installed]] "$id 1.0 2 0"
    is "a look installs nothing" [plugin] ""
    refused "a file that is no plugin" install $home/text.lkplug
    refused "a file that is not there" inspect $home/none.lkplug
    refused "the name of a plugin of the app" install $home/theirs.lkplug
    is "it goes in" [ask install $home/one.lkplug] "ok $id"
    is "it runs" [list [dict get [plugin] live] [dict get [plugin] origin]] "1 installed"
    ask config $id {length 9}
    set new [lindex [ask inspect $home/two.lkplug] 1]
    is "an update says what is new" [list [llength [dict get $new installed adds]] [dict get $new installed older]] "1 0"
    is "the update goes in" [ask install $home/two.lkplug] "ok $id"
    is "it has its settings of before" [length] 9
    is "its rights" [rights] "{vessel.read 1 {}} {overlay.draw 1 {}} {net.http 1 example.com}"
    is "a right goes off" [ask grant $id net.http 0] "ok {}"
    refused "a right that it did not ask for" grant $id ais.read 1
    refused "a plugin of the app stays" uninstall org.beetlebug.ais
} else {
    is "the next start has it" [list [dict get [plugin] version] [dict get [plugin] live] [length]] "2.0 1 9"
    is "the right is still off" [lindex [rights] end] "net.http 0 example.com"
    is "it goes away" [ask uninstall $id] "ok {}"
    is "it is gone" [plugin] ""
}
exit

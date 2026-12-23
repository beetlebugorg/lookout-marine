# A script of the app reads the files beside it.
source [file join [file dirname [info script]] files part.tcl]
if {$part ne "part.tcl" || [file tail [info script]] ne "source.tcl"} { puts "FAILED $part [info script]"; exit 1 }
puts "ok source, argv: $argv"
exit

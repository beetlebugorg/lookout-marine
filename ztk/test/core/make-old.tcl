# Writes into the settings that the last look at the list of NOAA was two days ago, and
# what the person chose for the next ones. noaa.sh runs it between two starts.
#     lookout make-old.tcl SETTINGS.json CHOICE
lassign $argv path choice
set f [open $path]
set text [read $f]
close $f
set times [regsub -all {("noaa-update-checked" *: *)\d+} $text "\\1[expr {[clock seconds] - 2 * 86400}]" text]
set choices [regsub -all {("noaa-update-check" *: *)"[^"]*"} $text "\\1\"$choice\"" text]
if {"$times $choices" ne "1 1"} { puts "FAILED the settings have $times times of a look and $choices choices: $text"; exit 1 }
set f [open $path w]
puts -nonewline $f $text
close $f
exit

# For serve-boat.tcl and serve-signalk.tcl, which get a folder as their first argument:
#   beat PORT SCRIPT     writes PORT into the file `port` of the folder, and runs SCRIPT
#                        for each line that comes through its pipe `beat`
# The program ends when the pipe ends.
wm withdraw .
proc beat {port script} {
    set folder [lindex $::argv 0]
    set f [open $folder/new w]
    puts -nonewline $f $port
    close $f
    file rename $folder/new $folder/port
    set pipe [open $folder/beat r]
    while {[gets $pipe line] >= 0} { update; uplevel #0 $script }
    exit
}

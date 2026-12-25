# A small HTTP server for the tests: serve-noaa.tcl and serve-online.tcl use it, and
# server.sh starts them with a folder. Each request adds a line to the file `log` there.
#   serve            opens the server, and runs until the pipe of beat.tcl ends. For
#                    each request it calls `answer TO PATH`, which the script has
#   reply TO STATUS ?BODY? ?NAME VALUE ...?    the answer. A LENGTH other than that of
#                    BODY says more than comes
#   later MS SCRIPT  runs SCRIPT when MS are over
#   is_on NAME       if the folder has the file NAME
source [file join [file dirname [info script]] beat.tcl]
set folder [lindex $argv 0]
set waiting {}
proc is_on {name} { file exists $::folder/$name }
proc later {ms script} { lappend ::waiting [expr {[clock milliseconds] + $ms}] $script }
proc due {} {
    set all $::waiting
    set ::waiting {}
    foreach {end script} $all {
        if {[clock milliseconds] >= $end} { uplevel #0 $script } else { lappend ::waiting $end $script }
    }
}
proc reply {to status {body ""} args} {
    if {![dict exists $args Content-Length]} { dict set args Content-Length [string length $body] }
    set out "HTTP/1.1 $status x\r\n"
    dict for {name value} $args { append out "$name: $value\r\n" }
    catch { puts -nonewline $to "$out\r\n$body"; flush $to }
}
# The other side can go at any time.
proc end {to} { catch {close $to}; unset -nocomplain ::said($to) }

proc take {to host port} {
    fconfigure $to -blocking 0 -translation binary
    set ::said($to) ""
    set ::others($to) $port
    fileevent $to readable [list hear $to]
}
proc hear {to} {
    if {[catch { append ::said($to) [read $to] }] || [eof $to]} { return [end $to] }
    while {[info exists ::said($to)] && [set at [string first \r\n\r\n $::said($to)]] >= 0} {
        set path [lindex [split $::said($to) " "] 1]
        set ::said($to) [string range $::said($to) [expr {$at + 4}] end]
        set f [open $::folder/log a]
        puts $f [line $to $path]
        close $f
        answer $to $path
    }
}
proc line {to path} { return $path }

proc serve {} {
    set server [socket -server take -myaddr 127.0.0.1 0]
    beat [set ::port [lindex [fconfigure $server -sockname] 2]] due
}

# One window of the app: a second start gives its files to the one that is
# open, and ends. Two at once would write over the settings of each other.
#
#   single::first FOLDER WORD FILES    1 when this start is to go on
#
# The program asks before the core opens the settings. The open app listens on
# this device only, and FOLDER/window has its port and WORD. Only the user can
# read that file, so a web page or another user cannot give it files. A crash
# leaves the file behind, and another program can have the port by then. So
# the open app shows first that it knows WORD, and only then the files go out.
# With LOOKOUT_MULTI=1 the program does not ask, and opens one more window.

package require ztcl::crypto
namespace eval single {}

proc single::first {folder word files} {
    set path [file join $folder window]
    # The question goes to a program that can be a false one, and WORD is the
    # secret of this app from now on. So the question only comes from it.
    set mine [string range [Proof $word question] 0 31]
    if {[Give $path $mine [lmap f $files { file normalize $f }]]} { return 0 }
    if {[catch { Listen $path $word } fault]} { puts stderr "lookout: a second start opens a window of its own: $fault" }
    return 1
}

# Gives FILES to the app that is open. 1 when it answers. MINE is new at each
# start.
proc single::Give {path mine files} {
    if {[catch {
        set f [open $path]
        try { lassign [gets $f] port word } finally { close $f }
        set c [socket 127.0.0.1 $port]
    }]} { return 0 }
    set got ""
    catch {
        fconfigure $c -blocking 0 -buffering line
        puts $c $mine
        if {[Answer $c] eq [Proof $word $mine]} {
            puts $c [list $word [binary encode base64 [encoding convertto utf-8 $files]]]
            set got [Answer $c]
        }
    }
    catch { close $c }
    expr {$got eq "yes"}
}

# The next line of C. An app that draws its first chart answers late.
proc single::Answer {c} {
    set line ""
    set end [expr {[clock milliseconds] + 5000}]
    while {[gets $c line] < 0 && ![eof $c] && [clock milliseconds] < $end} { after 20 }
    return $line
}

# What only a program that knows WORD can say to ASKED.
proc single::Proof {word asked} { binary encode hex [ztcl::crypto hmac sha256 $word $asked] }

proc single::Listen {path word} {
    set s [socket -server [list single::Came $word] -myaddr 127.0.0.1 0]
    file mkdir [file dirname $path]
    set new $path.new
    file delete $new
    set f [open $new {WRONLY CREAT EXCL} 0o600]
    puts $f [list [lindex [fconfigure $s -sockname] 2] $word]
    close $f
    file rename -force $new $path
}

proc single::Came {word c host port} {
    fconfigure $c -blocking 0 -buffering line
    fileevent $c readable [list single::Read $word $c]
    after 5000 [list catch [list close $c]]
}

proc single::Read {word c} {
    set line ""
    if {[gets $c line] < 0 && ![eof $c] && [chan pending input $c] < 1000000} return
    if {[string length $line] == 32 && [string is xdigit $line]} {
        catch { puts $c [Proof $word $line] }
        return
    }
    set ok [expr {[string is list $line] && [llength $line] == 2 && [lindex $line 0] eq $word}]
    if {$ok} { catch { puts $c yes } }
    catch { close $c }
    if {!$ok} return
    window::front
    if {[catch { encoding convertfrom utf-8 [binary decode base64 [lindex $line 1]] } files] || ![string is list $files]} return
    # A chart outside of the sandbox of a Flatpak asks for its folder.
    chart::Given [lmap f $files { if {![file exists $f] && ![chart::Alone $f]} continue; set f }]
}

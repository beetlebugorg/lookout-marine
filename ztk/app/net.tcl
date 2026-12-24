# Loads files from the network.
#
#   net::get ID URL COMMAND    loads URL. COMMAND gets BYTES STATUS DONE, one time
#                              for each piece. DONE is 1 with the last one. STATUS
#                              is the one of HTTP, or 0 when no whole file came
#   net::cancel ID             nobody needs it any more, and COMMAND gets nothing
#
# A search for an address and the start of a secure connection block. So each
# file has a thread, and the window never waits. The program says which hosts a
# script can reach (src/main.zig).

namespace eval net {
    # ID to {THREAD COMMAND TIMER}
    variable loads {}
    # A connection that says nothing for this time has ended
    variable quiet 30000
    # {PREFIX OTHER}: a test loads from another place
    variable instead {}

    # What the thread runs. `take` waits until the window has the piece, so a
    # large file is never whole in the memory.
    variable worker {
        package require http
        http::config -useragent "LookoutMarine/1.0 (+https://beetlebug.org/)" -accept */*
        proc take {bytes status done} { catch { thread::send $::window [list net::Took $::id $bytes $status $done] } }
        proc load {url hops} {
            if {[catch { http::geturl $url -binary 1 -blocksize 262144 -headers {Referer https://beetlebug.org/} -handler piece -command [list loaded $url $hops] }]} { take {} 0 1 }
        }
        proc piece {sock token} {
            set bytes [read $sock 262144]
            set status [http::ncode $token]
            if {$bytes ne "" && $status >= 200 && $status < 300} { take $bytes $status 0 }
            return [string length $bytes]
        }
        proc loaded {url hops token} {
            upvar #0 $token state
            set status [http::ncode $token]
            set size [http::metaValue $token content-length]
            set to [http::metaValue $token location]
            set whole [expr {[http::status $token] eq "ok" && ($size eq "" || $size == $state(currentsize))}]
            http::cleanup $token
            if {$status in {301 302 303 307 308}} {
                if {[string match /* $to]} { regexp {^[a-z]+://[^/]+} $url host; set to $host$to }
                # Never from https to http
                if {$hops && [string match [lindex [split $url /] 0]//* $to]} { after idle [list load $to [expr {$hops - 1}]]; return }
                set whole 0
            }
            if {![string is integer -strict $status] || ($status < 300 && !$whole) || !$whole && $status < 400} { set status 0 }
            take {} $status 1
        }
    }
}

proc net::get {id url command} {
    variable loads
    variable worker
    variable instead
    foreach {from to} $instead { if {[string match $from* $url]} { set url $to[string range $url [string length $from] end] } }
    if {[catch { thread::create "[list set id $id]; [list set window [thread::id]]; $worker; [list after idle [list load $url 5]]; thread::wait" } thread]} {
        after idle [list {*}$command {} 0 1]
        return
    }
    dict set loads $id [list $thread $command [Timer $id]]
}

proc net::Timer {id} { variable quiet; after $quiet [list net::Took $id {} 0 1] }

proc net::cancel {id} {
    variable loads
    if {![dict exists $loads $id]} return
    lassign [dict get $loads $id] thread command timer
    dict unset loads $id
    after cancel $timer
    # It ends when it does not wait for the network.
    catch { thread::release $thread }
}

proc net::Took {id bytes status done} {
    variable loads
    if {![dict exists $loads $id]} return
    lassign [dict get $loads $id] thread command timer
    after cancel $timer
    if {$done} { cancel $id } else { dict set loads $id [list $thread $command [Timer $id]] }
    {*}$command $bytes $status $done
}

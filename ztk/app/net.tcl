# Loads files from the network.
#
#   net::get ID URL COMMAND    loads URL. COMMAND gets BYTES STATUS DONE, one time
#                              for each piece. DONE is 1 with the last one. STATUS
#                              is the one of HTTP, or 0 when no whole file came.
#                              With the last one comes a MARK as well when the
#                              server gave the file one (ETag). A URL with #MARK
#                              gets the file only when it changed, and STATUS is
#                              304 when it did not
#   net::cancel ID             nobody needs it any more, and COMMAND gets nothing
#
#   net::small ID URL COMMAND  the same for many small files, such as the tiles of
#                              a chart. COMMAND gets BYTES STATUS, one time. With a
#                              list of headers to send (it can be empty) it also gets
#                              a dict of what the server says about the file
#   net::drop ?ID?             nobody needs it any more. With no ID: none of them
#
# A search for an address and the start of a secure connection block. So a large
# file has a thread of its own, and the small ones share a few threads that keep
# their connections. The window never waits.

namespace eval net {
    # ID to {THREAD COMMAND TIMER}
    variable loads {}
    # A connection that says nothing for this time has ended
    variable quiet 30000
    # {PREFIX OTHER}: a test loads from another place
    variable instead {}
    # The small files: ID to {URL COMMAND THREAD TIMER ASK}, and the ones that wait
    variable wants {}
    variable queue {}
    # THREAD to the ID that it loads, or to nothing
    variable crew {}
    # Files at one time from one service, so that a dead one does not stop the
    # others, and threads in all
    variable most 6
    variable room 18
    variable next ""

    # What each thread runs
    variable common {
        package require http
        http::config -useragent "LookoutMarine/1.0 (+https://beetlebug.org/)" -accept */*
        # The address that a file moved to, or nothing. Never from https to http.
        proc moved {url token} {
            set to [http::metaValue $token location]
            if {[http::ncode $token] ni {301 302 303 307 308}} return
            # HTTP:// is right too
            set url [string tolower $url 0 [string first : $url]]
            regexp {^([a-z]+:)//[^/]+} $url host way
            if {[string match //* $to]} { set to $way$to } elseif {[string match /* $to]} { set to $host$to }
            if {[string match https://* $to] || ($way eq "http:" && [string match http://* $to])} { return $to }
        }
    }
    # A thread for one large file. `take` waits until the window has the piece, so a
    # large file is never whole in the memory.
    variable worker {
        proc take {bytes status done {mark ""}} { catch { thread::send $::window [list net::Took $::id $bytes $status $done $mark] } }
        proc load {url hops} {
            set headers {Referer https://beetlebug.org/}
            if {$::have ne ""} { lappend headers If-None-Match [binary decode hex $::have] }
            if {[catch { http::geturl $url -binary 1 -blocksize 262144 -headers $headers -handler piece -command [list loaded $url $hops] }]} { take {} 0 1 }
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
            set to [moved $url $token]
            set mark [binary encode hex [http::metaValue $token etag]]
            set whole [expr {[http::status $token] eq "ok" && ($size eq "" || $size == $state(currentsize))}]
            http::cleanup $token
            if {$to ne "" && $hops} { after idle [list load $to [expr {$hops - 1}]]; return }
            if {$status in {301 302 303 307 308}} { set whole 0 }
            # Its length is the one of the file that did not come.
            if {$status == 304} { set whole [expr {$::have ne ""}] }
            if {![string is integer -strict $status] || ($status < 300 && !$whole) || !$whole && $status < 400} { set status 0 }
            take {} $status 1 [expr {$status == 200 ? $mark : ""}]
        }
    }
    # A thread for the small files, one after the other
    variable helper {
        proc small {id url hops keep headers} {
            if {[catch { http::geturl $url -binary 1 -keepalive $keep -timeout 30000 -headers [list Referer https://beetlebug.org/ {*}$headers] -command [list have $id $url $hops $keep $headers] }]} {
                if {$keep} { after idle [list small $id $url $hops 0 $headers] } else { give $id {} 0 }
            }
        }
        proc have {id url hops keep headers token} {
            set ok [expr {[http::status $token] eq "ok"}]
            set status [http::ncode $token]
            set to [moved $url $token]
            set bytes [http::data $token]
            set about {}
            foreach name {cache-control expires date age etag last-modified retry-after} {
                set value [http::metaValue $token $name]
                if {$value ne ""} { dict set about $name $value }
            }
            set late [expr {[http::status $token] eq "timeout"}]
            http::cleanup $token
            # The server can close a connection that waited too long.
            if {!$ok && $keep && !$late} { after idle [list small $id $url $hops 0 $headers]; return }
            if {$to ne "" && $hops} { after idle [list small $id $to [expr {$hops - 1}] $keep $headers]; return }
            if {!$ok || ![string is integer -strict $status] || $status in {301 302 303 307 308}} { set status 0 }
            give $id [expr {$status >= 200 && $status < 300 ? $bytes : ""}] $status $about
        }
        proc give {id bytes status {about ""}} { catch { thread::send -async $::window [list net::Have [thread::id] $id $bytes $status $about] } }
    }
}

proc net::Place {url} {
    variable instead
    foreach {from to} $instead { if {[string match $from* $url]} { return $to[string range $url [string length $from] end] } }
    return $url
}

proc net::get {id url command} {
    variable loads
    variable common
    variable worker
    lassign [split [Place $url] #] url mark
    if {[catch { thread::create "[list set id $id]; [list set have $mark]; [list set window [thread::id]]; $common; $worker; [list after idle [list load $url 5]]; thread::wait" } thread]} {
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

proc net::Took {id bytes status done {mark ""}} {
    variable loads
    if {![dict exists $loads $id]} return
    lassign [dict get $loads $id] thread command timer
    after cancel $timer
    if {$done} { cancel $id } else { dict set loads $id [list $thread $command [Timer $id]] }
    {*}$command $bytes $status $done {*}[expr {$mark eq "" ? {} : [list $mark]}]
}

proc net::small {id url command args} {
    variable wants
    variable queue
    dict set wants $id [list [Place $url] $command "" "" $args]
    lappend queue $id
    Next
}

proc net::drop {args} {
    variable wants
    variable next
    foreach id [expr {[llength $args] ? $args : [dict keys $wants]}] {
        if {![dict exists $wants $id]} continue
        lassign [dict get $wants $id] - - thread timer
        after cancel $timer
        dict unset wants $id
        # Its service can be dead, so the next file does not wait for this thread.
        if {$thread ne ""} { Release $thread }
    }
    # The core drops many, one after the other. The rest starts after all of them.
    after cancel $next
    set next [after idle net::Next]
}

# Is this small file in the queue, with no request for it yet?
proc net::waits {id} {
    variable wants
    expr {[dict exists $wants $id] && [lindex [dict get $wants $id] 2] eq ""}
}

# It ends when it does not wait for the network.
proc net::Release {thread} {
    variable crew
    dict unset crew $thread
    catch { thread::release $thread }
}

proc net::Host {url} { regexp {^[a-zA-Z]+://[^/?#]*} $url host; return $host }

# Gives the files that wait to the threads that are free.
proc net::Next {} {
    variable wants
    variable queue
    variable crew
    variable most
    variable room
    variable quiet
    variable common
    variable helper
    set busy {}
    foreach id [dict values $crew] {
        if {[dict exists $wants $id]} { dict incr busy [Host [lindex [dict get $wants $id] 0]] }
    }
    set wait {}
    foreach id $queue {
        if {![dict exists $wants $id]} continue
        lassign [dict get $wants $id] url command thread - headers
        if {$thread ne ""} continue
        set host [Host $url]
        set thread [lindex [dict keys [dict filter $crew value ""]] 0]
        if {[dict exists $busy $host] && [dict get $busy $host] >= $most || $thread eq "" && [dict size $crew] >= $room} { lappend wait $id; continue }
        # A bad service can send a small file that grows without end, so a thread
        # has a limit.
        if {$thread eq "" && [catch { thread::create -memory 64000000 "[list set window [thread::id]]; $common; $helper; thread::wait" } thread]} { after idle [list net::Late $id]; continue }
        dict incr busy $host
        dict set crew $thread $id
        # A thread that blocks says nothing, so this side looks at the time too.
        dict set wants $id [list $url $command $thread [after [expr {$quiet + 5000}] [list net::Late $id]] $headers]
        thread::send -async $thread [list small $id $url 5 1 [lindex $headers 0]]
    }
    set queue $wait
}

proc net::Have {thread id bytes status about} {
    variable wants
    variable crew
    # A thread that was given up
    if {![dict exists $crew $thread]} return
    dict set crew $thread ""
    if {[dict exists $wants $id] && [lindex [dict get $wants $id] 2] eq $thread} {
        lassign [dict get $wants $id] url command - timer headers
        after cancel $timer
        dict unset wants $id
        {*}$command $bytes $status {*}[expr {$headers eq "" ? {} : [list $about]}]
    }
    Next
}

# No answer in time: another thread takes the place of this one.
proc net::Late {id} {
    variable wants
    variable crew
    if {![dict exists $wants $id]} return
    lassign [dict get $wants $id] url command thread
    dict unset wants $id
    if {$thread ne ""} { Release $thread }
    {*}$command {} 0
    Next
}

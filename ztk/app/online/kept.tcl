# The files of the online charts that stay on this device: styles, signs, and tiles.
#
#   kept::get ID URL COMMAND   loads URL, or takes the kept file. COMMAND gets BYTES
#                              STATUS, one time, as from net::small
#   kept::drop ?ID?            nobody needs it any more. With no ID: none of them
#   kept::again                asks the services about each file once more
#   kept::Page                 the page with the room that they take
#
# A file stays fresh for as long as its service allows (Cache-Control, RFC 9111), and
# is here at once. After that the service answers whether it changed. With no answer the
# kept one shows. A service that forbids to keep a file (no-store) has none here.
#
# A service that has too much to do (429, or 503 with Retry-After) is not asked for as long
# as it says, an hour at most. Until then the kept files show, and a file that nobody kept
# does not come. After that one file asks first, and the others wait for its answer.
#
# A thread has the folder, so a slow card never stops the window. Each file is on the
# disk under the SHA-256 of its URL. Its first line is a list: the status, until when it
# is fresh, when the service was asked, its mark and its date, and the count of bytes.

namespace eval kept {
    # The most bytes, and how long a service has before the kept file shows
    variable most 500000000
    variable patience 4000
    # A service with no answer is not asked for this time while there is a kept file.
    variable pause 60000
    variable thread ""
    # ID to {URL COMMAND BYTES STATUS TIMER ASKED}. With STATUS there is a kept file.
    variable wants {}
    # A service to the time until which it is not asked
    variable down {}
    # A service to {ANSWERED WHEN}, from its last answer or from a question with none
    variable answers {}
    # A service with too much to do, to the time until which it gets no request at all, and
    # how long that is when it does not say so, and at most
    variable resting {}
    variable rest 60
    variable longest 3600
    # After its rest: a service to the ID that asks first, and the calls that wait for it
    variable first {}
    variable held {}
    # Files from before this time are not fresh.
    variable since 0
    # The bytes on the disk, or nothing before they are counted
    variable room ""

    variable keeper {
        package require ztcl::crypto
        set total ""
        set turn ""
        proc Path {url} {
            set name [binary encode hex [ztcl::crypto hash sha256 [encoding convertto utf-8 $url]]]
            file join $::folder [string range $name 0 1] $name
        }
        # {STATUS UNTIL ASKED ETAG DATE BYTES}, or nothing when the file is not whole
        proc Read {path} {
            if {[catch { open $path rb } f]} return
            set head [gets $f]
            set bytes [read $f]
            close $f
            if {[catch { llength $head } n] || $n != 6 || [lindex $head 5] ne [string length $bytes]} { catch { file delete $path }; return }
            lreplace $head 5 5 $bytes
        }
        proc Write {path head bytes} {
            set old [expr {[file exists $path] ? [file size $path] : 0}]
            set new $path.[clock microseconds]
            if {[catch {
                file mkdir [file dirname $path]
                set f [open $new wb]
                puts $f [list {*}$head [string length $bytes]]
                puts -nonewline $f $bytes
                close $f
                file rename -force $new $path
            }]} { catch { close $f }; catch { file delete $new }; return }
            Add [expr {[file size $path] - $old}]
        }
        proc Remove {path} {
            if {![file exists $path]} return
            set size [file size $path]
            if {![catch { file delete $path }]} { Add -$size }
        }
        proc Add {n} {
            if {$::total eq ""} return
            incr ::total $n
            if {$::total > $::most} { count } else { Say }
        }
        proc Say {} {
            after cancel $::turn
            set ::turn [after 500 { catch { thread::send -async $::window [list kept::Room $::total] } }]
        }

        proc look {id url since} {
            set path [Path $url]
            lassign [Read $path] status until asked etag date bytes
            if {$status eq ""} { thread::send -async $::window [list kept::Looked $id none]; return }
            set now [clock seconds]
            # The oldest ones go first, by the day of their last use.
            if {$now - [file mtime $path] > 86400} { catch { file mtime $path $now } }
            set fresh [expr {$now < $until && $asked >= $since && $asked <= $now}]
            thread::send -async $::window [list kept::Looked $id [expr {$fresh ? "fresh" : "old"}] $bytes $status $etag $date]
        }
        # How many seconds the service allows, or -1 when it forbids to keep the file
        proc Allowed {status meta} {
            set rules {}
            foreach rule [split [string tolower [dict getdef $meta cache-control ""]] ,] {
                lassign [split [string trim $rule] =] name value
                dict set rules $name [string trim $value "\" "]
            }
            if {[dict exists $rules no-store]} { return -1 }
            if {[dict exists $rules no-cache]} { return 0 }
            set now [clock seconds]
            set date [Time [dict getdef $meta date ""] $now]
            set age [dict getdef $meta age 0]
            if {![string is digit -strict $age]} { set age 0 }
            set life [dict getdef $rules max-age ""]
            if {[string is digit -strict $life]} { return [expr {max(0, $life - $age)}] }
            if {[dict exists $meta expires]} { return [expr {max(0, [Time [dict get $meta expires] 0] - $date)}] }
            # With no word of it, a tenth of its age, and a day at most
            if {[dict exists $meta last-modified]} { return [expr {min(86400, max(0, ($date - [Time [dict get $meta last-modified] $date]) / 10))}] }
            return 0
        }
        proc Time {text default} {
            if {[catch { clock scan $text -format "%a, %d %b %Y %H:%M:%S GMT" -gmt 1 } at]} { return $default }
            return $at
        }
        # The whole answer of a service
        proc save {url status meta bytes} {
            set path [Path $url]
            set life [Allowed $status $meta]
            # A place with nothing (204) is a part of the chart, as a file is. One that is not
            # there (404, 410) can be a fault, so it stays only when the service allows it.
            if {$life < 0 || $status ni {200 204} && $life == 0} { Remove $path; return }
            set now [clock seconds]
            Write $path [list $status [expr {$now + $life}] $now [dict getdef $meta etag ""] [dict getdef $meta last-modified ""]] $bytes
        }
        # The kept file did not change.
        proc renew {url meta} {
            set path [Path $url]
            lassign [Read $path] status - - etag date bytes
            if {$status eq ""} return
            save $url $status [dict merge [dict create etag $etag last-modified $date] $meta] $bytes
        }

        # Counts the files, one folder in each turn, so that a chart does not wait. Past
        # the limit the oldest ones go, until there is room again.
        proc count {} {
            if {[info exists ::dirs]} return
            set ::dirs [glob -nocomplain -type d -directory $::folder ??]
            set ::files {}
            after 0 Count
        }
        proc Count {} {
            if {$::dirs ne ""} {
                set ::dirs [lassign $::dirs dir]
                foreach f [glob -nocomplain -type f -directory $dir *] {
                    if {![catch { list [file mtime $f] [file size $f] $f } one]} { lappend ::files $one }
                }
                after 0 Count
                return
            }
            set ::total 0
            foreach one $::files { incr ::total [lindex $one 1] }
            if {$::total > $::most} {
                foreach one [lsort -integer -index 0 $::files] {
                    if {$::total <= $::most * 9 / 10} break
                    if {![catch { file delete [lindex $one 2] }]} { incr ::total -[lindex $one 1] }
                }
            }
            unset ::dirs
            set ::files {}
            Say
        }
        proc empty {} {
            foreach dir [glob -nocomplain -type d -directory $::folder ??] { catch { file delete -force $dir } }
            set ::total 0
            Say
        }
    }
}

page::define Kept kept::Page {string cat "Kept online charts"}

# The thread, or nothing when this device has no folder for it
proc kept::Thread {} {
    variable thread
    variable keeper
    variable most
    if {$thread ne ""} { return $thread }
    set folder [::lookout::online folder]
    if {$folder eq ""} return
    if {[catch { thread::create "[list set window [thread::id]]; [list set folder $folder]; [list set most $most]; $keeper; after 0 count; thread::wait" } new]} return
    set thread $new
}

proc kept::Tell {args} { if {[set to [Thread]] ne ""} { thread::send -async $to $args } }

# 1 when no service that got a question since the chart came gives an answer. A file that
# nobody needs any more, or that came from this device, says nothing.
proc kept::silent {} {
    variable answers
    if {$answers eq ""} { return 0 }
    dict for {host is} $answers { if {[lindex $is 0]} { return 0 } }
    return 1
}
# ASKED is the time of the question. One from before the last answer is no news: a service
# can lose one file and give all others.
proc kept::Heard {url yes asked} {
    variable answers
    set host [net::Host $url]
    lassign [dict getdef $answers $host {0 0}] - last
    if {$yes} { dict set answers $host [list 1 [clock milliseconds]] } elseif {$asked ne "" && $asked >= $last} { dict set answers $host [list 0 $last] }
}

proc kept::get {id url command} {
    variable wants
    variable since
    dict set wants $id [list $url $command "" "" ""]
    if {[Thread] eq ""} { Looked $id none; return }
    Tell look $id $url $since
}

proc kept::drop {args} {
    variable wants
    foreach id [expr {[llength $args] ? $args : [dict keys $wants]}] {
        if {![dict exists $wants $id]} continue
        after cancel [lindex [dict get $wants $id] 4]
        dict unset wants $id
    }
    net::drop {*}$args
    # When the first one goes, the next one asks.
    variable first
    dict for {host id} $first { if {![dict exists $wants $id]} { dict unset first $host; Held $host } }
}

proc kept::again {} { variable since [clock seconds]; variable down {} }

proc kept::Looked {id state {bytes ""} {status ""} {etag ""} {date ""}} {
    variable wants
    variable down
    variable patience
    if {![dict exists $wants $id]} return
    lassign [dict get $wants $id] url command
    if {$state eq "fresh" || $state eq "old" && [clock milliseconds] < [dict getdef $down [net::Host $url] 0]} { Give $id $bytes $status; return }
    if {[Rests $url]} { Give $id $bytes [expr {$state eq "old" ? $status : 429}]; return }
    variable resting
    variable first
    variable held
    set host [net::Host $url]
    if {[dict exists $resting $host]} {
        if {[dict exists $first $host]} { dict lappend held $host [list $id $state $bytes $status $etag $date]; return }
        dict set first $host $id
    }
    set ask {}
    if {$state eq "old"} {
        if {$etag ne ""} { lappend ask If-None-Match $etag }
        if {$date ne ""} { lappend ask If-Modified-Since $date }
        dict set wants $id [list $url $command $bytes $status [after $patience [list kept::Late $id]]]
    }
    dict set wants $id [list {*}[lrange [dict get $wants $id] 0 4] [clock milliseconds]]
    net::small $id $url [list kept::Loaded $id] $ask
}

proc kept::Give {id bytes status} {
    variable wants
    lassign [dict get $wants $id] - command - - timer
    after cancel $timer
    dict unset wants $id
    {*}$command $bytes $status
}

proc kept::Loaded {id bytes status {meta ""}} {
    variable wants
    variable down
    if {![dict exists $wants $id]} return
    lassign [dict get $wants $id] url - old was - asked
    Heard $url [expr {$status != 0}] $asked
    variable first
    set host [net::Host $url]
    set was_first [expr {[dict getdef $first $host ""] eq $id}]
    if {$was_first} { dict unset first $host }
    if {$status == 429 || $status == 503 && [dict exists $meta retry-after] || $status == 0 && $was_first} {
        Rest $url [dict getdef $meta retry-after ""]
    } elseif {$was_first && ![Rests $url]} {
        # An answer to another file can have asked for a new rest since. That one stays.
        variable resting
        dict unset resting $host
    }
    if {$was_first} { after idle [list kept::Held $host] }
    if {$status == 304 && $was ne ""} {
        dict unset down [net::Host $url]
        Tell renew $url $meta
        Give $id $old $was
    } elseif {$status in {200 204 404 410}} {
        dict unset down [net::Host $url]
        Tell save $url $status $meta $bytes
        Give $id $bytes $status
    } elseif {$was ne "" && ($status == 0 || $status == 429 || $status >= 500)} {
        if {$status == 0} { Down $url }
        Give $id $old $was
    } else { Give $id $bytes $status }
}

proc kept::Rests {url} {
    variable resting
    expr {[clock milliseconds] < [dict getdef $resting [net::Host $url] 0]}
}

# The service asks for less. FOR is its Retry-After: a count of seconds, or a date.
proc kept::Rest {url for} {
    variable resting
    variable rest
    variable longest
    variable wants
    variable first
    if {![string is digit -strict $for]} {
        if {[catch { clock scan $for -format "%a, %d %b %Y %H:%M:%S GMT" -gmt 1 } at] || $for eq ""} { set for $rest } else { set for [expr {$at - [clock seconds]}] }
    }
    # A count can be longer than any number of a clock.
    set for [expr {[string length $for] > 9 ? $longest : max(1, min($longest, [scan $for %d]))}]
    set host [net::Host $url]
    dict set resting $host [expr {max([dict getdef $resting $host 0], [clock milliseconds] + 1000 * $for)}]
    after cancel [list kept::Back $host]
    after [expr {1000 * $for + 100}] [list kept::Back $host]
    # The files that still wait for a free place are not asked for either.
    foreach id [dict keys $wants] {
        if {![dict exists $wants $id] || ![net::waits $id]} continue
        lassign [dict get $wants $id] other - bytes status
        if {[net::Host $other] ne $host} continue
        net::drop $id
        # The one that asks first is gone too. The files that wait for it would wait for good.
        if {[dict getdef $first $host ""] eq $id} { dict unset first $host; after idle [list kept::Held $host] }
        Give $id $bytes [expr {$status eq "" ? 429 : $status}]
    }
}

# The files that waited for the first one
proc kept::Held {host} {
    variable held
    set calls [dict getdef $held $host {}]
    dict unset held $host
    foreach call $calls { Looked {*}$call }
}

# The rest is over. A chart with holes on the screen reads its files again.
proc kept::Back {host} {
    variable resting
    set left [expr {[dict getdef $resting $host 0] - [clock milliseconds]}]
    if {$left > 0} { after $left [list kept::Back $host]; return }
    if {![dict exists $resting $host]} return
    # Another chart can show now, from a service that had no rest.
    set s [online::State]
    if {$host in [split [dict get $s lacks]] && [dict get $s active] ne ""} { ::lookout::online refresh [dict get $s active] }
}

# Does the chart of now lack a part because its service wants no request?
proc kept::pause {} {
    foreach host [split [dict get [online::State] lacks]] { if {[Rests $host]} { return 1 } }
    return 0
}

# The service has no answer yet, and there is a file to show.
proc kept::Late {id} {
    variable wants
    variable first
    lassign [dict get $wants $id] url - bytes status - asked
    Heard $url 0 $asked
    set host [net::Host $url]
    # Rest answers each file that still waits in the queue, and this one gets its answer below.
    net::drop $id
    if {[dict getdef $first $host ""] eq $id} { dict unset first $host; Rest $url ""; after idle [list kept::Held $host] }
    Down $url
    Give $id $bytes $status
}
proc kept::Down {url} {
    variable down
    variable pause
    dict set down [net::Host $url] [expr {[clock milliseconds] + $pause}]
}

# ---- The room on the disk

proc kept::Room {bytes} {
    variable room
    set old [Shown]
    set room $bytes
    if {[Shown] ne $old && [page::at] in {Charts Kept}} { page::refresh }
}

proc kept::Shown {} {
    variable room
    expr {$room in {"" 0} ? "Nothing" : [charts::Size $room]}
}

proc kept::Row {} {
    variable room
    if {$room eq ""} { Thread }
    if {$room ni {"" 0}} { page::to "Online charts" "[Shown] kept on this device" "" {page::go Kept} }
}

proc kept::Page {} {
    variable room
    variable most
    page::say "The parts of online charts that you have seen stay on this device. They load faster, and they show without a network."
    page::state "On this device" "At most [charts::Size $most]. The oldest parts go first." [Shown] none
    if {$room ni {"" 0}} { page::buttons {{"Remove them" {kept::Tell empty}}} }
}

# What the plugins did: a record that nobody can change without a trace.
#
#   record::start FOLDER            the record goes into FOLDER/plugin-record.jsonl
#   record::did ID WHAT RIGHT ABOUT     a plugin did something. WHAT is one of
#       starts stops        its start and its end. ABOUT is the version, or the fault
#       allowed forbidden   the person switched a right
#       did refused         it used a right, or wanted one that it does not have
#       tried               it wants a connection. `did` comes when there is one
#   record::more ID WHAT RIGHT ABOUT BYTES   and so many more bytes came
#   record::sums ?ID?               writes how many times it did each thing until now
#   record::Page ID                 the page "What it did"
#
# A plugin does nothing past `guest::Call`, so all that it does goes through here. The
# plugin itself has no way to this file.
#
# A line is one JSON object, as a record of `ztcl::meter`: `prev` has the SHA-256 of the
# line before it, and `sig` the Ed25519 signature of the line with no `sig`. So a line that
# somebody changed, added, or took out of the middle shows. The key is in
# FOLDER/plugin-record.key, which only the user can read. Who owns the computer can still
# throw the whole record away, or cut its end off.
#
# The first time that a plugin does a thing gives a line at once. Each next time only
# counts, and one line has the sum each hour. So weeks at sea stay a small file. A value
# is never in here, only its name: no position, and nothing that a person typed.

package require ztcl::crypto
namespace eval record {
    # The file, the key pair, the number and the hash of the last line, and its size then
    variable file ""
    variable seed ""
    variable key ""
    variable n 0
    variable prev [string repeat 0 64]
    variable size 0
    # Why it cannot write, or ""
    variable fault ""
    # ID -> {WHAT RIGHT ABOUT} -> {TIMES BYTES}, what no line has yet
    variable counts {}
    variable summed 0
    # A file has a megabyte at most, and four older ones stay.
    variable most 1000000
    variable old 4
    # So many different things of one plugin get a line of their own.
    variable things 300
    # What the check of the lines found: {STATE LINES SINCE WHERE}, and the lines
    variable found {}
    variable lines {}
    variable turn 0
}

proc record::start {folder} {
    variable file
    variable seed
    variable key
    variable fault ""
    if {[catch {
        file mkdir $folder
        set at [file join $folder plugin-record.key]
        if {![file exists $at]} {
            set f [open $at {WRONLY CREAT EXCL} 0o600]
            puts $f [binary encode hex [Random 32]]
            close $f
        }
        set seed [binary decode hex [string trim [guest::Read $at]]]
        if {[string length $seed] != 32} { error "the key in $at is not whole" }
        set key [binary encode hex [ztcl::crypto pubkey ed25519 $seed]]
        set file [file join $folder plugin-record.jsonl]
        Last
    } why]} { set file ""; Fails $why }
    Hour
}
proc record::Random {count} { ztcl::crypto random $count }
proc record::Hash {line} { binary encode hex [ztcl::crypto hash sha256 [encoding convertto utf-8 $line]] }

# A disk that is full does not stop a plugin: the boat needs its position. The page says it.
proc record::Fails {why} { variable fault; if {$fault eq ""} { puts stderr "the record of the plugins: $why" }; set fault $why }

# The end of the file: the next line is tied to it. The power can go in the middle of a
# line, and such a piece goes away.
proc record::Last {} {
    variable file
    variable n
    variable prev
    variable size
    if {![file exists $file]} return
    set text [guest::Read $file]
    if {[string index $text end] ni {"" \n}} {
        set text [string range $text 0 [string last \n $text]]
        set f [open $file.new {WRONLY CREAT TRUNC} 0o600]
        fconfigure $f -encoding utf-8 -translation lf
        puts -nonewline $f $text
        close $f
        file rename -force $file.new $file
    }
    set line [lindex [split [string trimright $text \n] \n] end]
    if {$line ne ""} {
        set prev [Hash $line]
        if {![catch { dict get [ztcl::json parse $line] n } last]} { set n $last }
    }
    set size [file size $file]
}

proc record::did {id what right about} {
    variable counts
    variable things
    set thing [list $what $right [string range $about 0 200]]
    if {[dict exists $counts $id $thing]} {
        lassign [dict get $counts $id $thing] times all
        dict set counts $id $thing [list [incr times] $all]
        return
    }
    if {[dict exists $counts $id] && [dict size [dict get $counts $id]] >= $things && $what in {did refused tried}} {
        set thing [list $what $right ""]
        if {[dict exists $counts $id $thing]} { did $id $what $right ""; return }
    }
    Write $id {*}$thing 1 0
    # A start and an answer of the person have a line each time.
    if {$what in {did refused tried}} { dict set counts $id $thing {0 0} }
}
proc record::more {id what right about bytes} {
    variable counts
    set thing [list $what $right [string range $about 0 200]]
    if {![dict exists $counts $id $thing]} { set thing [list $what $right ""] }
    lassign [dict getdef [dict getdef $counts $id {}] $thing {0 0}] times all
    dict set counts $id $thing [list $times [incr all $bytes]]
}

# The sums. A thing that did not happen since the last sum gets a new line at its next time.
proc record::sums {{only ""}} {
    variable counts
    foreach id [expr {$only eq "" ? [dict keys $counts] : [list $only]}] {
        dict for {thing sum} [dict getdef $counts $id {}] {
            if {$sum ne {0 0}} { Write $id {*}$thing {*}$sum; dict set counts $id $thing {0 0} } else { dict unset counts $id $thing }
        }
    }
}
proc record::Hour {} {
    variable summed
    after cancel record::Hour
    set now [clock seconds]
    if {$now - $summed >= 3600} { set summed $now; sums }
    after 60000 record::Hour
}

proc record::Write {id what right about times bytes} {
    variable file
    variable key
    variable seed
    variable n
    variable prev
    variable size
    variable most
    variable fault
    if {$file eq ""} return
    if {[catch {
        # Another window of the app wrote here (LOOKOUT_MULTI=1).
        if {[file exists $file] && [file size $file] != $size} Last
        if {$size > $most} Turn
        set line "\{\"n\":[expr {$n + 1}],\"at\":[clock milliseconds],\"plugin\":[guest::Quote $id],\"module\":\"[Module $id]\""
        append line ",\"what\":\"$what\",\"right\":[guest::Quote $right],\"about\":[guest::Quote $about]"
        append line ",\"times\":$times,\"bytes\":$bytes,\"prev\":\"$prev\",\"key\":\"$key\"\}"
        set line "[string range $line 0 end-1],\"sig\":\"[binary encode hex [ztcl::crypto sign ed25519 $seed [encoding convertto utf-8 $line]]]\"\}"
        set f [open $file {WRONLY CREAT APPEND} 0o600]
        fconfigure $f -encoding utf-8 -translation lf
        try { puts $f $line } finally { close $f }
        incr n
        set prev [Hash $line]
        set size [file size $file]
        set fault ""
    } why]} { Fails $why }
}

# The hash of the module: the code that did it
proc record::Module {id} {
    variable modules
    if {![info exists modules($id)]} {
        set modules($id) [binary encode hex [ztcl::crypto hash sha256 [dict getdef [dict getdef $::guest::all $id {}] module ""]]]
    }
    return $modules($id)
}

# Another version of the plugin has another module.
proc record::forget {id} { variable modules; unset -nocomplain modules($id) }

proc record::Name {k} { variable file; expr {$k ? "[file rootname $file]-$k.jsonl" : $file} }
proc record::Turn {} {
    variable old
    variable size 0
    for {set k $old} {$k > 0} {incr k -1} { if {[file exists [Name [expr {$k - 1}]]]} { file rename -force [Name [expr {$k - 1}]] [Name $k] } }
}

# ---- The check

# Reads the record and checks each line, a few at a time, so the window stays quick. Then it
# runs THEN.
proc record::check {then} {
    variable old
    variable file
    variable turn
    variable lines {}
    variable found {}
    sums
    set all {}
    if {$file ne "" && [catch {
        for {set k $old} {$k >= 0} {incr k -1} { if {[file exists [Name $k]]} { lappend all {*}[split [string trimright [guest::Read [Name $k]] \n] \n] } }
    } why]} { Fails $why }
    Some [incr turn] $all 0 "" "" $then
}
proc record::Some {mine all at was number then} {
    variable turn
    variable key
    variable lines
    variable found
    if {$mine != $turn} return
    set end [expr {[clock milliseconds] + 8}]
    foreach line [lrange $all $at end] {
        set why [Wrong $line $was $number]
        if {$why ne ""} { set found [list wrong [llength $all] [expr {$at + 1}] $why]; break }
        set record [ztcl::json parse $line]
        lappend lines $record
        set number [dict get $record n]
        set was [Hash $line]
        incr at
        if {[clock milliseconds] > $end} break
    }
    if {$found eq "" && $at < [llength $all]} { after 1 [list record::Some $mine $all $at $was $number $then]; return }
    if {$found eq ""} { set found [list whole [llength $all] "" ""] }
    {*}$then
}
# Why LINE is not right, or "". WAS is the hash of the line before it, and NUMBER its number.
proc record::Wrong {line was number} {
    variable key
    if {[catch {
        set record [ztcl::json parse $line]
        set end [string last ",\"sig\":" $line]
        set good [ztcl::crypto verify ed25519 [binary decode hex [dict get $record key]] [encoding convertto utf-8 "[string range $line 0 $end-1]\}"] [binary decode hex [dict get $record sig]]]
    }]} { return "it is no line of a record" }
    if {!$good} { return "its text is not the one that was signed" }
    if {[dict get $record key] ne $key} { return "another device signed it" }
    if {$was ne "" && ([dict get $record prev] ne $was || [dict get $record n] != $number + 1)} { return "a line before it is gone" }
    return ""
}

# ---- The page

page::define Record record::Page {record::Title}
proc record::Title {id} { return "What it did" }

# Opens the page, and checks the record first
proc record::look {id} { page::go Record $id; check [list page::refresh Record] }

proc record::Page {id} {
    variable found
    variable lines
    variable fault
    lassign $found state count where why
    switch $state {
        whole {
            set since [expr {$count ? " since [clock format [expr {[dict get [lindex $lines 0] at] / 1000}] -format {%e %B}]" : ""}]
            page::state "The record is whole" "This device signed each of the [Times $count line]$since, and each one is tied to the one before." OK good
        }
        wrong { page::state "Somebody changed the record" "Line $where of $count is wrong: $why. What stands below comes before it." Wrong bad }
        default { page::state "The app checks the record" "" "" none }
    }
    if {$fault ne ""} { page::state "The app cannot write the record" $fault Stopped bad }
    # {WHAT RIGHT ABOUT} -> {TIMES BYTES LAST}, the newest one at the end
    set all {}
    foreach record $lines {
        if {[dict get $record plugin] ne $id} continue
        dict with record {}
        if {$what eq "refused"} { set about "" }
        lassign [dict getdef $all [list $what $right $about] {0 0}] was size
        dict unset all [list $what $right $about]
        dict set all [list $what $right $about] [list [expr {$was + $times}] [expr {$size + $bytes}] $at]
    }
    if {$state ne "" && $all eq ""} { page::say "It did nothing yet that needs your yes." }
    foreach {title kinds} {"It wanted this, and the app said no" refused "What it did" {did tried} "Starts, stops, and your answers" {starts stops allowed forbidden}} {
        set some [lreverse [lmap {thing sum} $all { if {[lindex $thing 0] ni $kinds} continue; list $thing $sum }]]
        if {$some eq ""} continue
        page::head $title
        foreach one [lrange $some 0 59] {
            lassign $one thing sum
            lassign $sum times bytes at
            set sub "[expr {$bytes ? "[Size $bytes], " : ""}][Times $times time], last [When $at]"
            page::state [Words {*}$thing] $sub "" none
        }
        if {[llength $some] > 60} { page::say "And [expr {[llength $some] - 60}] more. The whole record is in [file nativename $::record::file]." }
    }
}
proc record::Times {n word} { return "$n $word[expr {$n == 1 ? "" : "s"}]" }
proc record::When {at} {
    set at [expr {$at / 1000}]
    return [clock format $at -format [expr {[clock format $at -format %F] eq [clock format [clock seconds] -format %F] ? "%H:%M" : "%e %B, %H:%M"}]]
}
proc record::Size {bytes} { expr {$bytes < 1000 ? "$bytes bytes" : $bytes < 1000000 ? [format "%.0f KB" [expr {$bytes / 1e3}]] : [format "%.1f MB" [expr {$bytes / 1e6}]]} }
# environment.depth.belowTransducer -> depth, below transducer
proc record::Path {path} {
    set parts [split $path .]
    if {[llength $parts] > 1 && [lindex $parts 0] in {navigation environment}} { set parts [lrange $parts 1 end] }
    return [string tolower [regsub -all {([a-z0-9])([A-Z])} [join $parts ", "] {\1 \2}]]
}
# What it wanted. The rights of a connection have a place in the words of the page, which
# has no meaning here.
proc record::Wanted {right} {
    return [dict getdef {tcp "Connect to instruments" udp "Hear what comes on the network" http "Get data from a server" web-socket "Get a stream from a server"} $right [guest::Words $right]]
}
proc record::Words {what right about} {
    switch $what {
        starts { return "Started[expr {$about eq "" ? "" : ", version $about"}]" }
        stops { return [expr {$about eq "" ? "Ended" : "Stopped: $about"}] }
        allowed { return "You allowed: [string tolower [guest::Words $right] 0 0]" }
        refused { return [Wanted $right] }
        forbidden { return "You switched off: [string tolower [guest::Words $right] 0 0]" }
    }
    set words [dict getdef {
        read-boat "Read:" write-boat "Gave the boat:" read-ships "Read the ships around you" write-ships "Added ships"
        draw "Drew on the chart" panel "Showed in the bar" alarm "Alarm:" store "Kept its own data:"
        tcp "Connected to" udp "Listened on port" http "Got data from" web-socket "Got a stream from"
    } $right $right]
    if {$what eq "tried"} { return "Asked for a connection to $about" }
    if {$right in {read-boat write-boat}} { set about [Path $about] }
    return [string trimright "$words $about" " :"]
}

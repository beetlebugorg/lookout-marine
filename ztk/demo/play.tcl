# Plays a demo of Lookout by itself.
#
#   lookout demo/play.tcl demo/annapolis.demo ?-again? ?CHART ...?
#
# The app starts as always, and this script then uses it as a person does: each
# finger goes through ztk::inject, so the hit test and the gestures are the real
# ones. A soft circle shows the finger. With -again the demo begins again at its
# end. A real touch, a click, or a key stops the demo, and the app goes on.
#
# It is no part of the app: the folder app/ has none of it. So a person who opens
# Lookout never meets the boat of a demo, which is not real.
#
# A demo is a text with one step in each line. It is no program: another word than
# these is an error. Places are degrees, north and east. SECONDS can be 1.5.
#
#   start LAT LON ZOOM            the chart is there at once, with no finger
#   boat TIMES KNOTS LAT LON ...  a boat sails this way, TIMES faster than real
#   move LAT LON SECONDS          drags until this place is in the middle
#   zoom LEVELS SECONDS           two fingers: 1 is twice as large, -1 half
#   tap NAME                      a press on the control with this name
#   tap LAT LON                   a press on this place of the chart
#   try NAME                      as tap, and nothing when no such control shows
#   wait SECONDS

namespace eval demo {
    # The time of the demo in milliseconds. All of the player reads it here, so a
    # film can later give each frame its own time.
    proc Now {} { clock milliseconds }

    variable again 0
    variable steps {}
    variable playing 0
    variable line 0
    # 1 while an event comes from the demo
    variable own 0
    # The fingers on the glass: ID to {X Y}
    variable down {}
    variable next ""
    variable clients {}
    variable server ""
    variable sail ""
    variable way {}
    variable words {start 3 boat {} move 3 zoom 2 tap {1 2} try 1 wait 1}
}

proc demo::Read {file} {
    variable words
    set f [open $file]
    fconfigure $f -encoding utf-8
    set text [read $f]
    close $f
    set n 0
    set out {}
    foreach line [split $text \n] {
        incr n
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        if {![string is list $line]} { error "$file, line $n: the quotes do not match" }
        set args [lassign $line word]
        if {![dict exists $words $word]} { error "$file, line $n: no step \"$word\": must be [join [dict keys $words] {, }]" }
        set counts [dict get $words $word]
        set count [llength $args]
        if {$counts ne "" ? $count ni $counts : $count < 6 || $count % 2} { error "$file, line $n: wrong count of words for \"$word\"" }
        if {$word ni {tap try} || $count == 2} {
            foreach x $args { if {![string is double -strict $x]} { error "$file, line $n: \"$x\" is no number" } }
        }
        lappend out [list $n $word {*}$args]
    }
    return $out
}

# ---- The fingers

proc demo::Touch {what id x y} {
    variable own 1
    variable down
    # The circle would be the thing under the finger, so it is away for the press
    # and for the lift.
    if {$what ne "move"} {
        foreach i [dict keys $down] { place forget .demofinger$i }
        update idletasks
    }
    if {$what eq "up"} { dict unset down $id } else { dict set down $id [list $x $y] }
    try { ztk::inject . touch $what $id [expr {round($x)}] [expr {round($y)}] } finally { set own 0 }
    dict for {i at} $down { Circle $i {*}$at }
}

proc demo::Circle {id x y} {
    set w .demofinger$id
    if {![winfo exists $w]} {
        frame $w
        ztk::class $w add demofinger
    }
    place $w -x [expr {round($x)}] -y [expr {round($y)}] -width 52 -height 52 -anchor center
    raise $w
}

proc demo::Wait {ms} {
    set end [expr {[Now] + $ms}]
    while {[set left [expr {$end - [Now]}]] > 0} { Later [expr {round(min($left, 100))}] }
}

proc demo::Later {ms} {
    variable next [after $ms [info coroutine]]
    yield
}

# Runs SCRIPT for each frame of MS milliseconds, with T from 0 to 1. The way of LONG
# points starts and ends softly, so the chart does not glide on. The first 14 points
# are done in 0.25 seconds, because a finger that rests longer is a long press.
proc demo::Glide {ms long script} {
    upvar 1 t t
    set from [Now]
    while 1 {
        set at [expr {min(1.0, ([Now] - $from) / double($ms))}]
        set t [expr {min(1.0, max($at * $at * (3 - 2 * $at), 14 / max($long, 14.0) * min(1, $at * $ms / 250)))}]
        uplevel 1 $script
        if {$at >= 1} return
        Later 15
    }
}

# ---- The chart

# A place as points of the whole world at ZOOM, with 256 points at zoom 0.
proc demo::World {lon lat zoom} {
    set size [expr {256 * 2 ** $zoom}]
    set s [expr {sin($lat * acos(-1) / 180)}]
    list [expr {($lon + 180) / 360 * $size}] [expr {(0.5 - log((1 + $s) / (1 - $s)) / (4 * acos(-1))) * $size}]
}

# How far LAT LON is from the middle of the chart, in points
proc demo::Away {lat lon} {
    lassign [::lookout::chart view] lon0 lat0 zoom
    lassign [World $lon0 $lat0 $zoom] x0 y0
    lassign [World $lon $lat $zoom] x y
    list [expr {$x - $x0}] [expr {$y - $y0}]
}

# The middle of the chart where the hand of the demo works
proc demo::Hand {} {
    list [expr {[winfo rootx .chart] - [winfo rootx .] + [winfo width .chart] / 2.0}] \
        [expr {[winfo rooty .chart] - [winfo rooty .] + [winfo height .chart] / 2.0}]
}

# ---- The steps

proc demo::do-start {lat lon zoom} {
    ::lookout::chart follow 0
    ::lookout::chart go $lon $lat -zoom $zoom -rotation 0
    set end [expr {[Now] + 5000}]
    while {[Now] < $end} {
        lassign [Away $lat $lon] x y
        if {hypot($x, $y) < 2 && abs([lindex [::lookout::chart view] 2] - $zoom) < .01} return
        Later 50
    }
}

proc demo::do-move {lat lon seconds} {
    lassign [Away $lat $lon] dx dy
    set n [expr {max(1, int(ceil(max(abs($dx) / (.6 * [winfo width .chart]), abs($dy) / (.5 * [winfo height .chart])))))}]
    set pause 250
    set ms [expr {max(200, ($seconds * 1000 - ($n - 1) * $pause) / $n)}]
    for {set i $n} {$i > 0} {incr i -1} {
        lassign [Away $lat $lon] dx dy
        lassign [Hand] x y
        set x0 [expr {$x + $dx / $i / 2}]
        set y0 [expr {$y + $dy / $i / 2}]
        Touch down 90 $x0 $y0
        Glide $ms [expr {hypot($dx, $dy) / $i}] { Touch move 90 [expr {$x0 - $dx / $i * $t}] [expr {$y0 - $dy / $i * $t}] }
        Wait 120
        Touch up 90 [expr {$x0 - $dx / $i}] [expr {$y0 - $dy / $i}]
        if {$i > 1} { Wait $pause }
    }
}

proc demo::do-zoom {levels seconds} {
    set n [expr {max(1, int(ceil(abs($levels) / 1.5)))}]
    set ms [expr {max(200, ($seconds * 1000 - ($n - 1) * 250) / $n)}]
    set wide [expr {min(420, .75 * min([winfo width .chart], [winfo height .chart]))}]
    set near [expr {$wide / 2.0 ** (abs($levels) / $n)}]
    lassign [expr {$levels > 0 ? [list $near $wide] : [list $wide $near]}] a b
    for {set i 0} {$i < $n} {incr i} {
        lassign [Hand] x y
        # The two fingers stand as those of a right hand do.
        set at { [expr {$x + $side * $r * .5 * .8}] [expr {$y - $side * $r * .5 * .6}] }
        foreach {id side} {90 -1 91 1} { set r $a; Touch down $id {*}[subst $at] }
        Glide $ms [expr {abs($b - $a) / 2}] {
            set r [expr {$a * ($b / $a) ** $t}]
            foreach {id side} {90 -1 91 1} { Touch move $id {*}[subst $at] }
        }
        Wait 80
        foreach {id side} {90 -1 91 1} { Touch up $id {*}[subst $at] }
        if {$i < $n - 1} { Wait 250 }
    }
}

# The control with the name NAME that a person can press now, or ""
proc demo::Control {name} {
    foreach row [ztk::tree .] {
        set w [lindex $row 0]
        if {[winfo toplevel $w] ne "." || $w eq "." || ![winfo viewable $w]} continue
        set is [dict get [ztk::accessible $w] -name]
        if {$is eq "" && [catch { $w cget -text } is]} continue
        if {$is ne $name} continue
        lassign [Middle $w] x y
        set at [winfo containing [expr {[winfo rootx .] + round($x)}] [expr {[winfo rooty .] + round($y)}]]
        if {$at eq $w || [string match $w.* $at]} { return $w }
    }
}

proc demo::Middle {w} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}] [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}]
}

proc demo::Press {x y} {
    Touch down 90 $x $y
    Wait 180
    Touch up 90 $x $y
    Wait 400
}

proc demo::do-tap {args} {
    if {[llength $args] == 2} {
        lassign $args lat lon
        lassign [Away $lat $lon] dx dy
        lassign [Hand] x y
        set x [expr {$x + $dx}]
        set y [expr {$y + $dy}]
        if {$x < 0 || $y < 0 || $x > [winfo width .] || $y > [winfo height .]} { error "the place $lat $lon is not on the screen" }
        Press $x $y
        return
    }
    # A new page can need a moment.
    set end [expr {[Now] + 3000}]
    while {[set w [Control [lindex $args 0]]] eq ""} {
        if {[Now] > $end} { error "a person sees no \"[lindex $args 0]\" now" }
        Later 50
    }
    Press {*}[Middle $w]
}

proc demo::do-try {name} {
    set w [Control $name]
    if {$w ne ""} { Press {*}[Middle $w] }
}

proc demo::do-wait {seconds} { Wait [expr {$seconds * 1000}] }

# ---- The boat, as NMEA 0183 on this device, where the app looks by itself

proc demo::do-boat {times knots args} {
    variable server
    variable way
    variable sail
    after cancel $sail
    # The meters of each part of the way
    set parts {}
    foreach {lat lon} [lrange $args 0 end-2] {lat1 lon1} [lrange $args 2 end] {
        set north [expr {($lat1 - $lat) * 111120}]
        set east [expr {($lon1 - $lon) * 111320 * cos($lat * acos(-1) / 180)}]
        lappend parts $lat $lon $lat1 $lon1 [expr {hypot($north, $east)}] [expr {fmod(atan2($east, $north) * 180 / acos(-1) + 360, 360)}]
    }
    set way [list [Now] $times $knots $parts]
    # Another program that sails a boat on this port keeps it.
    if {$server eq "" && [catch { socket -server demo::Came -myaddr 127.0.0.1 10110 } server]} {
        puts stderr "demo: no boat of its own: $server"
        set server ""
    }
    if {$server ne ""} Sail
}

proc demo::Came {c host port} {
    variable clients
    fconfigure $c -blocking 0 -buffering none -translation lf
    fileevent $c readable [list demo::Gone $c]
    lappend clients $c
}

proc demo::Gone {c {all 0}} {
    variable clients
    if {!$all && ![catch { read $c }] && ![eof $c]} return
    catch { close $c }
    set clients [lsearch -all -inline -exact -not $clients $c]
}

proc demo::Sail {} {
    variable clients
    variable sail [after 200 demo::Sail]
    set text [Sentences {*}[Place]]
    foreach c $clients { if {[catch { puts -nonewline $c $text }]} { Gone $c 1 } }
}

# Where the boat is now: LAT LON COURSE KNOTS DEPTH. At the end of its way it
# stands still.
proc demo::Place {} {
    variable way
    lassign $way from times knots parts
    set t [expr {([Now] - $from) / 1000.0}]
    set left [expr {$t * $times * $knots * 1852 / 3600}]
    foreach {lat lon lat1 lon1 long course} $parts {
        if {$left <= $long} {
            set k [expr {$long > 0 ? $left / $long : 0}]
            return [list [expr {$lat + ($lat1 - $lat) * $k}] [expr {$lon + ($lon1 - $lon) * $k}] $course \
                [expr {$knots + .3 * sin($t / 2)}] [expr {6.4 + 1.2 * sin($t / 3)}]]
        }
        set left [expr {$left - $long}]
    }
    list $lat1 $lon1 $course 0.0 5.2
}

proc demo::Sentences {lat lon course knots depth} {
    set now [clock seconds]
    set out ""
    foreach body [list \
        "GPRMC,[clock format $now -format %H%M%S.00 -gmt 1],A,[Degrees $lat 2 N S],[Degrees $lon 3 E W],[format %.1f,%.1f $knots $course],[clock format $now -format %d%m%y -gmt 1],,,A" \
        [format HCHDT,%.1f,T $course] [format SDDPT,%.1f,0.0 $depth]] {
        set sum 0
        foreach c [split $body ""] { set sum [expr {$sum ^ [scan $c %c]}] }
        append out [format "$%s*%02X\r\n" $body $sum]
    }
    return $out
}

proc demo::Degrees {v wide plus minus} {
    # In whole parts of a minute first, so 59.99999 does not become 60.0000.
    set n [expr {round(abs($v) * 600000)}]
    format "%0*d%07.4f,%s" $wide [expr {$n / 600000}] [expr {($n % 600000) / 10000.0}] [expr {$v < 0 ? $minus : $plus}]
}

# ---- The whole

proc demo::play {} {
    variable playing 1
    variable steps
    variable again
    # The first view of a chart moves for some seconds.
    set was ""
    set same 0
    while {$same < 20} {
        Later 100
        set is [::lookout::chart view]
        set same [expr {[::lookout::chart state] eq "open" && $is eq $was ? $same + 1 : 0}]
        set was $is
    }
    label .demomark -text "Demo"
    ztk::class .demomark add demomark
    place .demomark -relx .5 -y 10 -anchor n
    while 1 {
        foreach step $steps {
            variable line
            set args [lassign $step line word]
            if {[catch { do-$word {*}$args } fault]} {
                puts stderr "demo, line $line: $fault"
                Later 0
                after 0 demo::Stop
                yield
            }
        }
        if {!$again} break
    }
    after 0 demo::Stop
}

proc demo::Stop {} {
    variable playing
    variable own
    variable down
    variable next
    variable clients
    variable server
    variable sail
    if {!$playing} return
    set playing 0
    after cancel $next
    after cancel $sail
    catch { rename demo::Player "" }
    # The fingers of the demo go, and the real one stays.
    set own 1
    dict for {id at} $down {
        destroy .demofinger$id
        catch { ztk::inject . touch cancel $id {*}[lmap v $at { expr {round($v)} }] }
    }
    set own 0
    set down {}
    destroy .demofinger90 .demofinger91 .demomark
    foreach c $clients { Gone $c 1 }
    if {$server ne ""} { close $server; set server "" }
    puts "demo: the end"
}

# A press with button 3 while a finger is down is the long press that ztk makes of
# the finger of the demo.
proc demo::Real {{button ""}} {
    variable own
    variable down
    if {!$own && ($button ne "3" || ![dict size $down])} Stop
}

set app [file join [file dirname [info nameofexecutable]] app main.tcl]
if {![file exists $app]} { set app [file join [file dirname [file dirname [file normalize [info script]]]] app main.tcl] }
set ::demo::again [expr {"-again" in $argv}]
set argv [lassign [lsearch -all -inline -exact -not $argv -again] file]
if {$file eq ""} { puts stderr "lookout play.tcl DEMO ?-again? ?CHART ...?"; exit 2 }
if {[catch { demo::Read $file } ::demo::steps]} { puts stderr $::demo::steps; exit 2 }
uplevel #0 [list source $app]
ztk::style add {
    Frame.demofinger { background: rgba(40, 50, 60, 0.30); border: 2px solid rgba(255, 255, 255, 0.85); border-radius: 26px; }
    Label.demomark { background: rgba(40, 50, 60, 0.70); color: white; font-size: 13px; font-weight: 600; border-radius: 9px; padding: 2px 10px; }
}
foreach e {<<TouchBegan>> <Key> <MouseWheel>} { bind all $e +demo::Real }
bind all <Button> {+demo::Real %b}
after 0 { coroutine demo::Player demo::play }

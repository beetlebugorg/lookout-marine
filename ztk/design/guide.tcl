# The pictures of the guide, made by the real app: guide.sh starts this for each
# scene. A picture is always the whole window, in one of two sizes: `desktop`, or
# `phone` for a page about small screens. So no page mixes the two. The picture
# `share` of a shared link has a size of its own, 2 to 1, and so has `tall`, for the
# top of the first page. The page cuts off as much of its upper end as the words
# beside it need. `tablet` is for the page of the app on the website of beetlebug.
#
#     lookout design/guide.tcl FOLDER SCENE ?CELLS?
lassign $argv folder scene cells
# These two start with a folder of cells that are not ready yet.
set argv [expr {$scene in {loading prepare} ? [list $cells] : {}}]
source [file join [file dirname [file normalize [info script]]] ../app/main.tcl]
# A computer with no sound says so in each alarm. The one of a reader has sound. An
# alarm can come at once, so this stands before the first wait.
proc siren::works {} { return 1 }
set sizes {desktop {1000 700} phone {390 844} share {1000 500} tall {1000 1440} tablet {820 1180}}

proc wait {condition {ms 30000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $condition]]} {
        if {[clock milliseconds] > $end} { return 0 }
        set ::tick 0
        after 5 {set ::tick 1}
        vwait ::tick
    }
    return 1
}
proc need {condition what} { if {![wait $condition]} { puts stderr "guide.tcl: $what"; exit 1 } }
proc size {name} { wm geometry . [join [dict get $::sizes $name] x]; update; wait 0 400 }
proc go {lat lon scale} {
    ::lookout::chart follow off
    ::lookout::chart glide 0
    # A window with no screen has a clock that runs ahead. So the warning about the
    # scale would judge a chart that is still coarse. It looks when the chart is whole.
    set was $::hud::patience
    set ::hud::patience 600000
    ::lookout::chart go $lon $lat -scale $scale -rotation 0
    update
    wait 0 700
    need {![lookout::chart building]} "the chart did not end"
    set ::hud::patience $was
    after cancel $::hud::soon
    set ::hud::soon ""
    hud::Scale
    wait 0 1200
}
proc take {name} {
    wait 0 900
    need {![lookout::chart building]} "the chart did not end"
    wait 0 300
    set f [open [file join $::folder $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    puts "ok      $name"
}
proc quiet {} { foreach a [::lookout::alert list] { ::lookout::alert ack [dict get $a id] } }
# The report of a place in the middle, turned to the card with these words
proc report {lat lon scale words name} {
    go $lat $lon $scale
    pick::ask [expr {[winfo width .chart] / 2}] [expr {[winfo height .chart] / 2}]
    need {[pick::shown]} "no report came"
    wait 0 600
    for {set i 0} {$i < 12 && $words ne "" && ![string match -nocase "*$words*" [says $pick::card]]} {incr i} { pick::Next; wait 0 300 }
    if {$i == 12} { puts stderr "guide.tcl: no card has \"$words\""; exit 1 }
    take $name
    pick::close
    aim::look {}
    wait 0 400
}
proc says {w} {
    set out ""
    catch { append out [$w cget -text] " " }
    catch { if {[winfo class $w] eq "Text"} { append out [$w get 1.0 end] " " } }
    foreach c [winfo children $w] { append out [says $c] }
    return $out
}
proc anchor {} { ::lookout::marker add -76.46790 38.97565 -command list; wait 0 500; ::lookout::marker rename 1 Anchor -command list; wait 0 500 }
# The page over the chart, and then the chart again
proc page {name page args} { page::open $page {*}$args; take $name; page::close; wait 0 500 }

wm minsize . 1 1
# With no window on a Mac, the menu bar of the system stands in the picture.
. configure -menu ""
splash::done
size desktop
# Makes the charts of the cells, for the other scenes. It takes no picture.
if {$scene eq "prepare"} {
    catch {start::over}
    need {[lookout::library charts] ne ""} "no chart came"
    if {![wait {[dict get [lookout::library progress] state] ni {reading working} && [lookout::chart state] eq "open" && ![lookout::chart building]} 1800000]} { puts stderr "guide.tcl: the charts are not ready after 30 minutes"; exit 1 }
    wait 0 3000
    puts "ok      [llength [lookout::library charts]] charts are ready"
    exit
}
if {$scene eq "loading"} { catch {start::over} }
if {$scene ni {first loading}} {
    catch {start::over}
    need {[lookout::library charts] ne ""} "HOME has no charts. The scene prepare makes them"
    need {[lookout::chart state] eq "open"} "the chart did not open"
    need {[dict get [lookout::boat position] state] eq "live"} "the boat has no position"
    if {$scene ni {alarm bay-alarm ring}} quiet
}
source [file join [file dirname [file normalize [info script]]] guide-$scene.tcl]
exit

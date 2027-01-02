# The panel with pages: the settings, the charts, and what else a person opens.
#
#   page::define NAME BODY ?TITLE?   a page. BODY is a command that writes its rows
#   page::section NAME ?VALUE? ?SIGN?      puts the page into the list of "Settings".
#                                    VALUE is a command that gives a short text, and
#                                    SIGN is the name of an icon
#   page::open NAME ?ARGUMENT ...?   opens the panel at a page
#   page::go NAME ?ARGUMENT ...?     a page behind the one that is open
#   page::back    page::close
#   page::refresh ?NAME?             writes the rows again, if NAME is open
#   page::at                         the page that is open, or nothing
#   page::shown                      1 while the panel is open
#
# BODY gets the arguments of the page, and calls these. A command of a row gets
# the new value as its last word:
#
#   page::head TEXT
#   page::say TEXT
#   page::on NAME SUB VALUE COMMAND ?MORE?       a switch. A press on the words
#                                                runs MORE, or else the switch
#   page::step NAME SUB TEXT COMMAND             minus and plus: -1 or 1
#   page::pick NAME SUB {KEY TEXT ...} KEY COMMAND      one of two to four. With
#                                                no NAME it takes the whole line
#   page::choice NAME SUB BOOL COMMAND IMAGE ?MORE? ?STAR?   one of the rows that a
#                                                person chooses from, with a
#                                                picture. The arrow runs MORE.
#                                                STAR is {BOOL COMMAND}: a favorite
#   page::field NAME SUB TEXT COMMAND ENTER ?WRONG?      a line to type in. COMMAND
#                                                gets each new text, and ENTER runs
#                                                at the key Return. With WRONG, SUB
#                                                says what is wrong
#   page::to NAME SUB VALUE COMMAND ?BAD?        goes to another page
#   page::state NAME SUB TEXT good|bad|off|none ?COMMAND?
#   page::parts {TEXT NUMBER ...}                under the row before: a bar with a
#                                                part for each number, light to dark
#   page::bar DONE TOTAL TEXT                    how far a work is
#   page::buttons {TEXT COMMAND ?main? ...}      one line: {{TEXT COMMAND main} ...}
#   page::foot                                   the rows after it stay at the foot
#                                                of the panel, and do not scroll
#   page::beside KEY                             {PATH NEW}: the same, at the left of
#                                                the rows, while `page::Split`
#   page::own KEY                                {PATH NEW}: a frame for a widget
#                                                of the page itself
#
# BODY says how the page is now, and not what changed. A refresh finds the same
# rows by their names and changes only what is different, so the focus, the
# scroll, and a finger on a button stay.

namespace eval page {
    # NAME to {BODY TITLE}
    variable pages {}
    # NAME {VALUE SIGN} ... of the list "Settings"
    variable sections {}
    # The pages from the first one to the open one, each {NAME ARGUMENT ...}
    variable trail {}
    variable wide 0
    # The pages that have a part beside their rows on a small window, and how the open
    # page stands now
    variable parts {}
    variable stands {}
    # The height that all rows need
    variable need 0
    # The rows: KEY to the path, the keys in their order, and the next number
    variable rows {}
    variable order {}
    variable next 0
    # The first row of the foot, in `order`, or nothing
    variable foot ""
    # 1 when the rows at the foot leave their room to the field and the keyboard
    variable typing 0
    # The steps of the first start, while the page is one of them (app/setup/flow.tcl):
    # `back` runs for Back on the first page, `left` when the panel goes, `foot PAGE`
    # adds rows, and `close PAGE` gives the word in the place of the cross
    variable guide {}
    # The width that the page goes to
    variable across 0
    # The height of a short page since it opened
    variable tallest 0
    # Where a finger touched the title
    variable press 0
    # The value of each switch, by its path
    variable value
    array set value {}
}

# One set of steps for all spacing of the page: 4 a name and its line, 8 parts side by side,
# 12 above and below the words of a row, 16 the edges, 24 between two groups.
namespace eval page {
    variable inside 16
    # The rows that begin a group with no heading above it
    variable begins {}
    # The list of the settings, in its groups
    variable groups {{Charts Display Depths} {"Ships and alarms" "Boat data" "Boat bar"} {Plugins About}}
}
# The next row begins a new group.
proc page::group {} { variable begins; variable order; lappend begins [llength $order] }
proc page::Sort {} {
    variable sections
    variable groups
    set all {}
    foreach name [concat {*}$groups] { if {[dict exists $sections $name]} { dict set all $name [dict get $sections $name] } }
    set sections $all
}

proc page::define {name body {title ""}} { variable pages; dict set pages $name [list $body $title] }
proc page::section {name {value ""} {sign settings}} { variable sections; dict set sections $name [list $value $sign] }

proc page::shown {} { motion::here .page }
# The part of the bar that opened the page, or "" for the button of the settings
namespace eval page { variable over ""; variable next_ ""; variable looks "" }

# 1 when the lower edge of the page lies on the bar or below it
proc page::covers {} { expr {[motion::Bottom [motion::at .page]] > [winfo y .bar]} }
proc page::at {} { if {[shown]} { lindex [Shown] end 0 } }

# The next page stands over the part W of the bar that opens it.
proc page::above {w} { variable next_ $w }
proc page::open {name args} {
    variable trail
    variable next_
    variable over $next_
    Sort
    set next_ ""
    pick::close
    screen::Alone .page
    if {[change::on]} change::done
    # A second press on the button of the bar closes it.
    if {[shown] && [lindex $trail 0] eq [list $name {*}$args]} { close; return }
    if {[shown]} Leave
    set trail [list [list $name {*}$args]]
    variable tallest 0
    Make
    screen::layout
}

# A press on the title goes back, as the arrow beside it does: on the Pi a person pressed
# there ten times (2026-12-28). A pull is no press.
proc page::Title {y} {
    variable press
    if {[shown] && [winfo manager .page.top.back] ne "" && abs($y - $press) < 12} back
}

proc page::go {name args} {
    variable trail
    set trail [list {*}[Shown] [list $name {*}$args]]
    Turn
}

proc page::back {} {
    variable trail
    variable guide
    if {[llength $trail] < 2} {
        set back [dict getdef $guide back ""]
        if {$back ne ""} { set guide {} }
        close
        {*}$back
        return
    }
    set trail [lrange $trail 0 end-1]
    Turn
}

# 1 when the open page has the whole window: a small one has no room for a list beside
# the chart.
proc page::Large {} {
    variable trail
    expr {$trail ne "" && [screen::small]}
}
# 1 when such a page has a part at the left of its rows: the window is low and wide.
proc page::Split {} { variable parts; variable trail; expr {[Large] && [lindex $trail end 0] in $parts && $::screen::wide && [winfo width .] >= 720 && ![letters::huge]} }
# 1 for the list that opens out of the ships in the bar: a card as high as its rows
proc page::Short {} { variable trail; expr {[lindex $trail 0 0] eq "Table" && [winfo manager .bar.ships] ne ""} }
proc page::beside {key} {
    set w .page.beside
    if {[winfo exists $w]} { return [list $w 0] }
    frame $w
    ztk::class $w add clear
    return [list $w 1]
}

proc page::close {} {
    if {![shown]} return
    motion::out .page { array unset ::page::value }
    variable trail {}
    variable rows {}
    screen::layout
    Leave
}

proc page::Leave {} {
    variable guide
    set left [dict getdef $guide left ""]
    set guide {}
    {*}$left
}

proc page::refresh {{name ""}} {
    variable trail
    if {[at] eq "" || ($name ne "" && $name ne [at])} return
    Fill
}

# ---- The panel

proc page::Make {} {
    motion::end .page
    destroy .page
    frame .page
    foreach class {card docked ground} { ztk::class .page add $class }
    frame .page.top
    ztk::class .page.top add clear
    # A finger lands lower than a person means near the top edge (13 points on the screen
    # of 7 inches), so the two buttons reach further down than their signs need.
    button .page.top.back -image icon-back -width 44 -height 56 -command page::back
    ztk::accessible .page.top.back -name Back
    label .page.top.title -anchor w
    ztk::class .page.top.title add title
    button .page.top.close -image icon-close -width 44 -height 56 -command page::close
    ztk::accessible .page.top.close -name Close
    frame .page.side
    label .page.side.title -text Settings -anchor w
    ztk::class .page.side.title add title
    frame .page.side.rows
    pack .page.side.title -fill x -padx {16 4} -pady {5 0} -ipady 16
    pack .page.side.rows -fill both -expand 1
    frame .page.line -width 1
    # In a low window the list is longer than the panel, so it scrolls too.
    ztk::class .page.side add side
    ztk::class .page.side.rows add view
    ztk::class .page.line add rule
    # The part that scrolls
    frame .page.view
    ztk::class .page.view add view
    grid .page.top -row 0 -column 0 -columnspan 3 -sticky ew -padx 1 -pady {2 0}
    grid .page.view -row 1 -column 2 -sticky nsew
    frame .page.foot
    ztk::class .page.foot add foot
    frame .page.foot.line -height 1
    ztk::class .page.foot.line add rule
    frame .page.foot.rows
    ztk::class .page.foot.rows add clear
    grid columnconfigure .page.foot.rows 0 -weight 1
    pack .page.foot.line .page.foot.rows -fill x
    # The lower edge of a sheet with more rows than room: it ends on the bar with this, and no
    # row looks cut off behind the bar.
    frame .page.more
    foreach class {foot ground} { ztk::class .page.more add $class }
    frame .page.more.line -height 1
    ztk::class .page.more.line add rule
    button .page.more.go -text More -image icon-down -compound left -command page::Down
    foreach class {thin more} { ztk::class .page.more.go add $class }
    pack .page.more.line .page.more.go -fill x
    grid columnconfigure .page 2 -weight 1
    grid rowconfigure .page 1 -weight 1
    pack .page.top.close -side right
    pack .page.top.title -side left -padx {16 4} -fill y
    bind .page.view <Configure> {+page::Wrap; screen::Field}
    motion::pull {.page.top .page.top.title} .page page::close
    bind .page.top.title <Button-1> {+set ::page::press %Y}
    bind .page.top.title <ButtonRelease-1> {+page::Title %Y}
    Turn
}

# Another page: new rows from the top.
proc page::Turn {} {
    if {$::app::finger && $::app::mouse} { app::Mouse 0 }
    variable rows {}
    variable order {}
    variable value
    destroy .page.beside .page.view.rows {*}[winfo children .page.foot.rows]
    array unset value
    frame .page.view.rows
    ztk::class .page.view.rows add rows
    grid columnconfigure .page.view.rows 0 -weight 1
    Fill
}

# The trail as the panel shows it: with the list beside it, "Settings" alone
# has its first page open.
proc page::Shown {} {
    variable trail
    variable sections
    if {[Beside] && [llength $trail] == 1} { return [list {*}$trail [list [lindex [dict keys $sections] 0]]] }
    return $trail
}

# On a wide window, "Settings" has its list beside the page.
proc page::Beside {} { variable trail; variable wide; expr {$wide && [lindex $trail 0 0] eq "Settings"} }

proc page::Fill {} {
    variable pages
    variable rows
    variable order
    variable value
    set trail [Shown]
    set args [lassign [lindex $trail end] name]
    variable foot ""
    set old $order
    set order {}
    variable begins {}
    # What stands beside the rows goes when the window turned.
    if {![Split]} { destroy .page.beside }
    lassign [dict get $pages $name] body title
    {*}$body {*}$args
    variable guide
    if {$guide ne ""} { {*}[dict get $guide foot] $name }
    foreach key $old {
        if {$key in $order} continue
        set w [dict get $rows $key]
        destroy $w
        array unset value $w
        array unset value $w,*
        dict unset rows $key
    }
    if {$old ne $order} {
        set n 0
        foreach key $order {
            set w [dict get $rows $key]
            grid $w -row $n -column 0 -sticky ew
            Group $n
            incr n
        }
    }
    variable typing
    if {$foot ne "" && !$typing} {
        # In two parts the foot is below the left one, so the rows have the whole height.
        if {[Split]} { grid .page.foot -row 2 -column 0 -columnspan 1 -sticky ew } else { grid .page.foot -row 2 -column 0 -columnspan 3 -sticky ew }
        pack [expr {[Split] ? "forget" : "configure"}] .page.foot.line {*}[expr {[Split] ? "" : "-fill x -before .page.foot.rows"}]
    } else { grid remove .page.foot }
    Side
    set deep [expr {[llength $trail] > ([Beside] ? 2 : 1)}]
    if {$title ne ""} { set name [{*}$title {*}$args] }
    # The first page of the setup has a page before it too.
    if {$guide ne ""} { set deep 1 }
    set word [expr {$guide eq "" ? "" : [{*}[dict get $guide close] [lindex $trail end 0]]}]
    if {[.page.top.close cget -text] ne $word} {
        # With a text, the two sizes are characters and lines, and the class has them.
        set size [expr {$word eq "" ? 44 : 0}]
        .page.top.close configure -text $word -image [expr {$size ? "icon-close" : ""}] -width $size -height [expr {$size ? 56 : 0}]
        ztk::class .page.top.close [expr {$word eq "" ? "remove" : "add"}] word
        ztk::accessible .page.top.close -name [expr {$word eq "" ? "Close" : $word}]
        # A button with an edge ends where the rows end.
        pack configure .page.top.close -padx [expr {$word eq "" ? 0 : {0 18}}]
    }
    if {[.page.top.title cget -text] ne $name} { .page.top.title configure -text $name }
    pack forget .page.top.back
    if {$deep} { pack .page.top.back -side left -before .page.top.title }
    pack configure .page.top.title -padx [list [expr {$deep ? 4 : 16}] 4]
    Wrap
}

proc page::Side {} {
    variable sections
    set trail [Shown]
    if {[winfo exists .page.beside]} { grid .page.beside -row 1 -column 0 -sticky nsew }
    grid .page.view -rowspan [expr {[winfo exists .page.beside] ? 2 : 1}]
    # With the list beside it, a page has its own name above its rows.
    set is [Beside]
    grid configure .page.top -column [expr {$is ? 2 : 0}] -columnspan [expr {$is ? 1 : 3}] -padx [expr {$is ? {0 1} : 1}]
    if {$is} { ztk::class .page.view.rows add beside } else { ztk::class .page.view.rows remove beside }
    if {!$is} { grid remove .page.side .page.line; return }
    grid .page.side -row 0 -rowspan 4 -column 0 -sticky ns -padx {1 0} -pady 1
    grid .page.line -row 0 -rowspan 4 -column 1 -sticky ns
    set n 0
    dict for {name about} $sections {
        lassign $about value sign
        set b .page.side.rows.s$n
        if {![winfo exists $b]} {
            button $b -text $name -image icon-$sign -compound left -anchor w -command [list page::Choose $name]
            # An item of the view, so in a low window the list scrolls.
            ztk::class $b add section
            if {$name in [lmap g $::page::groups { lindex $g 0 }] && $n} { ztk::class $b add begins }
            flex $b
            # The value of now, at the right end of the button
            label $b.now
            ztk::class $b.now add worth
            place $b.now -relx 1 -x -12 -rely 0.5 -anchor e
            bind $b.now <ButtonRelease-1> [list page::Press $b %W %x %y]
        }
        set now [expr {$value eq "" ? "" : [{*}$value]}]
        Set $b.now $now
        ztk::accessible $b -name $name -description $now
        set is [expr {[lindex $trail 1 0] eq $name ? "add" : "remove"}]
        ztk::class $b $is picked
        ztk::class $b.now $is picked
        incr n
    }
}

proc page::Choose {name} { variable trail; set trail [list Settings [list $name]]; Turn }

# "Settings" on a narrow window: a row for each section.
proc page::List {} {
    variable sections
    variable groups
    dict for {name about} $sections {
        lassign $about value sign
        if {$name in [lmap g $groups { lindex $g 0 }]} group
        to $name "" [expr {$value eq "" ? "" : [{*}$value]}] [list page::go $name]
        Sign $sign
    }
}

# The row before gets a sign at its left.
proc page::Sign {sign} {
    variable rows
    variable order
    variable value
    set w [dict get $rows [lindex $order end]]
    if {[winfo exists $w.sign]} return
    label $w.sign -image icon-$sign
    ztk::class $w.sign add sign
    place $w.sign -x $::page::inside -rely 0.5 -anchor w
    bind $w.sign <ButtonRelease-1> [list page::Press $w.c %W %x %y]
    set value($w,left) [expr {$::page::inside + 40}]
    Form $w
}
page::define Settings page::List

# Places the panel for screen::Layout: a sheet at the foot of a narrow window,
# else at the left, above the numbers of the boat.
# The panel is as high as its rows need, and HEIGHT at most.
# IS says that "Settings" has its list beside it. A window that is not so wide has the list
# as a page.
proc page::Place {x y width height is} {
    variable wide
    variable need
    variable sections
    set sheet [expr {!$is}]
    # With no height for the list beside it, the page is narrow, and keeps its left edge.
    # Larger text needs the width for the words of the page. In a low window the list has
    # lower rows, and it scrolls.
    ztk::class .page.side [expr {[dict size $sections] * 48 + 60 > $height ? "add" : "remove"}] tight
    if {[letters::huge] || $width < 640 || $height < 200} { set is 0; if {!$sheet && $width > 480 && ![Large]} { set width 480 } }
    variable across $width
    variable stands
    if {$is != $wide || $stands ne [list [Large] [Split]]} {
        set wide $is
        set stands [list [Large] [Split]]
        # The list beside the page is a page of its own on a narrow window.
        Fill
    }
    grid configure .page.view -padx 0
    # A new page is measured below the window, where nobody sees it. With its place
    # of the start, a picture could show it at the top in full before it came in (#138).
    if {[winfo manager .page] eq ""} { place .page -x $x -y [expr {[winfo height .] + 100}] -width $width } else { place .page -x $x -width $width }
    update idletasks
    Wrap
    set need [Need]
    # One height for as long as it is open: the whole room at the side, and 720
    # points at most above the bar, so that a part of the chart stays in sight. A
    # short page has free room at its end.
    set high [expr {$sheet && ![letters::huge] && ![Large] ? min($height, 720) : $height}]
    # Rows that go leave their room, so that nothing jumps under a finger.
    variable tallest
    if {[Short] || ($::page::over ne "" && !$sheet && ![Large])} { set sheet 1; set high [set tallest [expr {min($height, max($tallest, $need))}]] }
    Strip [expr {[Full] > $high}]
    # All four sides again: a layout can run inside `update` above, and then the page stands
    # at the start of its way already.
    place .page -x $x -y [expr {$sheet ? $y + $height - $high : $y}] -width $width -height $high
    motion::rise .page
}

# The strip at the foot of the page is there while the rows need more than their room. An
# open keyboard needs that room more.
proc page::Strip {on} {
    if {$on && $::page::foot eq "" && !$::page::typing && ![dict get [screen::insets] keyboard] && ![Split]} { grid .page.more -row 3 -column 2 -sticky ew -padx 1 } else { grid remove .page.more }
    More
}
# At the end of the rows its word goes, and the strip stays, so nothing jumps under a finger.
proc page::More {} {
    if {![shown] || [winfo manager .page.more] eq ""} return
    set left [expr {[winfo reqheight .page.view.rows] - [winfo height .page.view]}]
    set end [expr {$left > 0 && [lindex [flex scroll .page.view] 1] >= $left - 4}]
    # The view has no event for a scroll. So this looks, as long as the strip is there.
    variable looks
    after cancel $looks
    set looks [after 250 page::More]
    if {$end == ([.page.more.go cget -state] eq "disabled")} return
    .page.more.go configure -state [expr {$end ? "disabled" : "normal"}] -text [expr {$end ? "" : "More"}] -image [expr {$end ? "" : "icon-down"}]
}
proc page::Down {} {
    lassign [flex scroll .page.view] x y
    flex scroll .page.view $x [expr {$y + [winfo height .page.view] - 60}]
}

# The height that the page and the list beside it need, and that of the page alone
proc page::Need {} { expr {max([Full], [Beside] ? [Full [expr {[winfo reqheight .page.side.rows] + 16}]] : 0)} }
proc page::Full {{rows ""}} {
    if {$rows eq ""} { set rows [winfo reqheight .page.view.rows] }
    set pad [dict get [grid info .page.view] -pady]
    set low [expr {$::page::foot ne "" && !$::page::typing ? [winfo reqheight .page.foot] + [lindex [dict get [grid info .page.foot] -pady] end] : 0}]
    expr {[winfo reqheight .page.top] + 8 + $rows + $low + [lindex $pad end] + 4}
}

# ---- The rows

proc page::Grow {} {
    variable need
    if {[shown] && [Need] != $need} { screen::layout }
}

# Rows that belong together lie in one white group. A heading stands above its group, and the
# words of `say` below it, both on the ground of the page. Gives "" for these two.
proc page::Lies {n} {
    variable order
    variable begins
    variable foot
    if {$n < 0 || $n >= [llength $order] || ($foot ne "" && $n >= $foot)} { return "" }
    expr {[lindex $order $n 0] in {head say} ? "" : "in"}
}
# Above and below the buttons of a row: the ground has its own gaps.
proc page::Air {w} { expr {"alone" in [ztk::class $w] ? 0 : 12} }
proc page::Group {n} {
    variable order
    variable begins
    variable rows
    variable foot
    set w [dict get $rows [lindex $order $n]]
    if {$foot ne "" && $n >= $foot} return
    set kind [lindex $order $n 0]
    set top 0
    if {$kind eq "head"} { set top [expr {$n ? 24 : 8}] }
    if {$kind eq "say"} { set top [expr {$n && [lindex $order $n-1 0] ne "head" ? 8 : 4}] }
    if {$kind in {head say}} { grid configure $w -padx 16 -pady [list $top 0]; return }
    # The group from its first row to its last one
    for {set a $n} {[Lies [expr {$a - 1}]] ne "" && $a ni $begins} {incr a -1} {}
    for {set b $n} {[Lies [expr {$b + 1}]] ne "" && $b + 1 ni $begins} {incr b} {}
    # Buttons alone stand on the ground.
    set alone [expr {[lsearch -not [lmap key [lrange $order $a $b] { lindex $key 0 }] buttons] < 0}]
    foreach {class is} [list group [expr {!$alone}] first [expr {$n == $a && !$alone}] last [expr {$n == $b && !$alone}] alone $alone] { ztk::class $w [expr {$is ? "add" : "remove"}] $class }
    if {[winfo exists $w.b0]} { foreach b [lsearch -all -inline [winfo children $w] $w.b*] { grid configure $b -pady [Air $w] } }
    if {$n == $a} { set top [expr {!$n ? 8 : [lindex $order $n-1 0] eq "head" ? 8 : [lindex $order $n-1 0] eq "say" && ($n == 1 || $alone) ? 16 : 24}] } elseif {$alone} { set top 8 }
    grid configure $w -padx [expr {$alone ? 0 : 16}] -pady [list $top 0]
    if {[winfo exists $w.rule]} { if {$n < $b && [lindex $order $n+1 0] ni {buttons bar}} { grid $w.rule } else { grid remove $w.rule } }
}

# The frame of a row, and 1 when it is new.
proc page::Row {kind name} {
    variable rows
    variable order
    variable next
    variable foot
    set key [list $kind $name]
    while {$key in $order} { lappend key again }
    # A row does not move between the two parts.
    if {$foot ne ""} { lappend key foot }
    lappend order $key
    if {[dict exists $rows $key]} { return [list [dict get $rows $key] 0] }
    set w [expr {$foot ne "" ? ".page.foot.rows" : ".page.view.rows"}].r[incr next]
    frame $w
    ztk::class $w add clear
    dict set rows $key $w
    return [list $w 1]
}

proc page::Set {w text} { if {[$w cget -text] ne $text} { $w configure -text $text } }

proc page::head {text} {
    lassign [Row head $text] w new
    if {!$new} return
    label $w.text -text $text -anchor w -justify left
    ztk::class $w.text add group
    grid $w.text -sticky w -padx $::page::inside
}

proc page::say {text} {
    lassign [Row say ""] w new
    if {$new} {
        label $w.text -justify left -anchor w
        ztk::class $w.text add sub
        grid $w.text -sticky w -padx $::page::inside
    }
    Set $w.text $text
}

# A row with a name, a line below it, and a control at the right.
proc page::Named {kind name sub} {
    variable value
    lassign [Row $kind $name] w new
    if {$new} {
        label $w.name -text $name -anchor w -justify left
        label $w.sub -anchor w -justify left
        ztk::class $w.name add row
        ztk::class $w.sub add sub
        frame $w.rule -height 1
        ztk::class $w.rule add rule
        # The least height of a row, with one line of text or with two
        Least $w
        grid columnconfigure $w 0 -weight 1
        set value($w,below) 0
        grid $w.rule -row 4 -column 0 -columnspan 2 -sticky ew -padx [list $::page::inside 0]
    }
    if {$new || [$w.sub cget -text] ne $sub} {
        $w.sub configure -text $sub
        Form $w
    }
    list $w $new
}

# A finger needs 62 for a row with two lines, and a mouse 48.
proc page::Least {w} {
    grid rowconfigure $w {0 3} -weight 1 -minsize [expr {$::app::mouse ? 8 : 12}]
    grid rowconfigure $w {1 2} -minsize 12
}

# Where the parts of a row stand. The line under the name is beside the control,
# or, when it is too long for that, below the two in the full width.
proc page::Form {w} {
    variable value
    set below $value($w,below)
    set left [expr {[info exists value($w,left)] ? $value($w,left) : $::page::inside}]
    # The thin line below the row lies in this column too.
    set control [lindex [lsearch -all -inline -not -exact [grid slaves $w -column 1] $w.rule] 0]
    # In a line of its own below the words, a control keeps its place.
    if {[info exists value($w,under)]} { set control "" }
    # An arrow over a long line is as low as the name: the whole row takes the press.
    # With larger text (2) it is higher than its room there, and stays above the line.
    set arrow [expr {$below < 2 && $control ne "" && "to" in [ztk::class $control]}]
    if {[$w.sub cget -text] eq ""} {
        # Above a box of its own, the name stands close to it and away from the row before.
        set close [expr {[info exists value($w,under)] && [winfo exists $w.c] && "box" in [ztk::class $w.c]}]
        grid $w.name -row 0 -column 0 -rowspan [expr {[info exists value($w,under)] ? 3 : 4}] -sticky [expr {$close ? "sw" : "w"}] -padx [list $left 8]
        grid remove $w.sub
    } elseif {$below} {
        grid $w.name -row 0 -column 0 -rowspan 2 -sticky [expr {$arrow ? "sw" : "w"}] -padx [list $::page::inside 8]
        grid $w.sub -row 2 -column 0 -columnspan 2 -sticky nw -padx $::page::inside
    } else {
        grid $w.name -row 1 -column 0 -rowspan 1 -sticky sw -padx [list $::page::inside 8]
        grid $w.sub -row 2 -column 0 -columnspan 1 -sticky nw -padx [list $::page::inside 8]
    }
    if {$control ne ""} { ztk::class $control [expr {$below && $arrow ? "add" : "remove"}] low }
    # Its picture is higher than the name, and its foot lies over the end of the line.
    if {$control ne ""} { grid configure $control -rowspan [expr {!$below ? 4 : $arrow ? 3 : 2}] -sticky [expr {$below && $arrow ? "ne" : "e"}] -pady [Pad $control $below] }
}

# A box with a border stays away from the lines above and below it.
proc page::Pad {control below} {
    set class [ztk::class $control]
    if {"box" in $class} { return [expr {$below ? {8 4} : 8}] }
    if {!$below} { return [expr {$::app::mouse ? 4 : 2}] }
    expr {"low" in $class ? {5 0} : {4 0}}
}

proc page::Control {w control} { grid $control -row 0 -column 1 -columnspan 1 -rowspan 4 -sticky e -padx [list 0 $::page::inside] -pady [Pad $control 0] }

# A press on the words does what the control of the row does.
proc page::Words {w control} {
    foreach l [list $w $w.name $w.sub] {
        bind $l <Button-1> {page::Light %W}
        bind $l <ButtonRelease-1> [list page::Press $control %W %x %y]
    }
}
# The row of W lights up for a moment. A finger that taps on a page that scrolls gives
# its press after the lift, so the light has its own time.
proc page::Light {w} {
    if {![regexp {^\.page\.(?:view|foot)\.rows\.r\d+} $w row]} return
    ztk::class $row add lit
    after 160 [list page::Dark $row]
}
proc page::Dark {row} { if {[winfo exists $row]} { ztk::class $row remove lit } }
proc page::Inside {w x y} { expr {$x >= 0 && $y >= 0 && $x < [winfo width $w] && $y < [winfo height $w]} }
proc page::Press {control w x y} {
    if {[Inside $w $x $y]} { $control invoke }
}

# In a wide window the list of the settings stands beside a page. When a row has the same
# name as one of its pages, a screen reader says SAYS for the control of the row.
proc page::apart {kind name says} {
    variable sections
    variable rows
    if {[dict exists $sections $name]} { ztk::accessible [dict get $rows [list $kind $name]].c -name $says }
}

proc page::on {name sub is command {more ""}} {
    variable value
    lassign [Named on $name $sub] w new
    set value($w) [expr {bool($is)}]
    if {$new} {
        checkbutton $w.c -variable ::page::value($w)
        ztk::class $w.c add switch
        ztk::accessible $w.c -name $name
        if {$more eq ""} { Control $w $w.c; Words $w $w.c } else {
            # The arrow says that there is a page behind the words.
            frame $w.both
            ztk::class $w.both add clear
            button $w.both.more -image icon-next -width 48 -height 48
            ztk::class $w.both.more add to
            ztk::accessible $w.both.more -name "$name: more"
            pack $w.both.more -side left
            pack $w.c -in $w.both -side left
            raise $w.c
            Control $w $w.both
            Words $w $w.both.more
        }
    }
    $w.c configure -command [list page::Switched $w $command]
    if {$more ne ""} { $w.both.more configure -command $more }
}
proc page::choice {name sub is command image {more ""} {star ""}} {
    lassign [Named choice $name $sub] w new
    if {$new} {
        label $w.picture
        ztk::class $w.picture add thumb
        grid rowconfigure $w {0 3} -minsize 16
        frame $w.both
        ztk::class $w.both add clear
        # The check says it with more than a color.
        button $w.c -image icon-none -width 38 -height 48
        ztk::class $w.c add to
        ztk::accessible $w.c -name $name
        pack $w.c -in $w.both -side left
        raise $w.c
        if {$more ne ""} {
            button $w.both.more -image icon-next -width 40 -height 48
            ztk::class $w.both.more add to
            ztk::accessible $w.both.more -name "$name: more"
            pack $w.both.more -side left
        }
        if {$star ne ""} {
            button $w.both.star -image icon-star -width 44 -height 48
            ztk::class $w.both.star add to
            pack $w.both.star -side left
        }
        Control $w $w.both
        grid configure $w.both -padx {0 8}
        Words $w $w.c
        bind $w.picture <ButtonRelease-1> [list page::Press $w.c %W %x %y]
    }
    variable across
    Thumb $w $across
    if {[$w.picture cget -image] ne $image} { $w.picture configure -image $image }
    set image [expr {$is ? "icon-chosen" : "icon-none"}]
    if {[$w.c cget -image] ne $image} { $w.c configure -image $image }
    ztk::accessible $w.c -description [expr {$is ? "Chosen" : ""}]
    ztk::class $w.c [expr {$is ? "add" : "remove"}] chosen
    $w.c configure -command $command
    if {$more ne ""} { $w.both.more configure -command $more }
    if {$star ne ""} {
        lassign $star on command
        $w.both.star configure -image [expr {$on ? "icon-starred" : "icon-star"}] -command [list {*}$command [expr {!$on}]]
        ztk::accessible $w.both.star -name "$name: favorite" -description [expr {$on ? "On" : "Off"}]
        ztk::class $w.both.star [expr {$on ? "add" : "remove"}] chosen
    }
}

# The picture of a choice, in a page of ALL points. Very large words need its room, and so do
# those beside a star on the smallest phones.
proc page::Thumb {w all} {
    set thumb [expr {![letters::huge] && !([winfo exists $w.both.star] && $all < 340)}]
    if {$thumb} { place $w.picture -x $::page::inside -rely 0.5 -y -1 -width 72 -height 54 -anchor w } else { place forget $w.picture }
    foreach l [list $w.name $w.sub] { if {[winfo manager $l] ne ""} { grid configure $l -padx [list [expr {$thumb ? 104 : $::page::inside}] 8] } }
}

proc page::Switched {w command} { variable value; {*}$command $value($w) }

proc page::step {name sub text command} {
    lassign [Named step $name $sub] w new
    if {$new} {
        frame $w.c
        ztk::class $w.c add box
        button $w.c.less -image icon-minus
        button $w.c.more -image icon-plus
        label $w.c.now -anchor center
        ztk::class $w.c.now add now
        foreach {b say} {less Less more More} {
            $w.c.$b configure -width [expr {$::app::mouse ? 32 : 42}] -height [expr {$::app::mouse ? 30 : 42}] -repeatdelay 500 -repeatinterval 120
            ztk::accessible $w.c.$b -name "$name: [string tolower $say]"
        }
        grid $w.c.less $w.c.now $w.c.more -sticky nsew
        grid columnconfigure $w.c 1 -minsize 72
        Control $w $w.c
    }
    Set $w.c.now $text
    $w.c.less configure -command [list {*}$command -1]
    $w.c.more configure -command [list {*}$command 1]
}

proc page::pick {name sub choices chosen command} {
    if {$name eq ""} { lassign [Row pick [dict keys $choices]] w new } else { lassign [Named pick $name $sub] w new }
    if {$new} {
        frame $w.c
        ztk::class $w.c add box
        set n 0
        foreach {key text} $choices {
            button $w.c.b$n -text $text
            grid $w.c.b$n -row 0 -column $n -sticky nsew
            grid columnconfigure $w.c $n -weight 1 -uniform one
            incr n
        }
        if {$name eq ""} { grid $w.c -sticky ew -padx $::page::inside -pady 12; grid columnconfigure $w 0 -weight 1 } else { Control $w $w.c }
    }
    set n 0
    foreach {key text} $choices {
        ztk::class $w.c.b$n add choice
        ztk::class $w.c.b$n [expr {$key eq $chosen ? "add" : "remove"}] main
        ztk::accessible $w.c.b$n -description [expr {$key eq $chosen ? "Chosen" : ""}]
        $w.c.b$n configure -text $text -command [list {*}$command $key]
        incr n
    }
}

# `kind` is what the person writes, for the keys of a keyboard on the screen:
# text, number, email, url, or position.
proc page::field {name sub text command enter {wrong 0} {kind text}} {
    variable value
    lassign [Row field $name] w new
    if {$new} {
        label $w.name -text $name -anchor w -justify left
        ztk::class $w.name add row
        entry $w.c -textvariable ::page::value($w)
        ztk::class $w.c add field
        ztk::accessible $w.c -name $name
        ztk::keyboard field $w.c -inputtype $kind
        label $w.text -anchor w -justify left
        ztk::class $w.text add sub
        grid $w.name -sticky w -padx $::page::inside -pady {12 4}
        grid $w.c -sticky ew -padx $::page::inside
        grid $w.text -sticky w -padx $::page::inside -pady {4 12}
        grid columnconfigure $w 0 -weight 1
        set value($w) $text
        set value($w,typed) $command
        trace add variable ::page::value($w) write [list page::Typed $w]
    }
    # A person who writes here has the newest text.
    if {!$new && [focus] ne "$w.c" && $value($w) ne $text} { set value($w) $text }
    Set $w.text $sub
    ztk::class $w.text [expr {$wrong ? "add" : "remove"}] warn
    ztk::accessible $w.c -description $sub
    foreach key {Return KP_Enter} { bind $w.c <$key> $enter }
}
proc page::Typed {w args} { variable value; {*}$value($w,typed) $value($w) }

# The arrow says that another page comes. ICON "" is for a press that does it here.
proc page::to {name sub text command {bad 0} {icon icon-next}} {
    lassign [Named to $name $sub] w new
    if {$new} {
        # The arrow of a row with no value stands below those of the others.
        button $w.c -compound right -anchor e
        ztk::class $w.c add to
        Control $w $w.c
        Words $w $w.c
    }
    Set $w.c $text
    # A row with no arrow has the work of its press in its name.
    ztk::accessible $w.c -name [expr {$icon eq "" ? "$name: [string tolower $text 0 0]" : $name}]
    $w.c configure -image $icon
    ztk::class $w.c [expr {$icon eq "" ? "add" : "remove"}] do
    # An arrow has free room of its own at its right.
    grid configure $w.c -padx [list 0 [expr {$icon eq "" ? $::page::inside : 8}]]
    ztk::accessible $w.c -description $text
    ztk::class $w.c [expr {$bad ni {0 early} ? "add" : "remove"}] badtext
    ztk::class $w.name [expr {$bad eq "early" ? "add" : "remove"}] early
    $w.c configure -command $command
}

# The word says the state, and the sign has another shape for each one.
proc page::state {name sub text sign {command ""}} {
    lassign [Named state $name $sub] w new
    if {$new} {
        label $w.word -compound left
        ztk::class $w.word add word
        Control $w $w.word
    }
    Set $w.word $text
    $w.word configure -image [dict get {good icon-dot bad icon-alarm off icon-ring none "" early ""} $sign]
    ztk::class $w.name [expr {$sign eq "early" ? "add" : "remove"}] early
    ztk::class $w.word [expr {$sign eq "bad" ? "add" : "remove"}] badtext
    if {$command ne ""} { foreach l [list $w $w.name $w.sub $w.word] { bind $l <Button-1> {page::Light %W}; bind $l <ButtonRelease-1> "if {\[page::Inside %W %x %y]} { $command }" } }
}

proc page::parts {counts} {
    variable rows
    variable order
    set w [dict get $rows [lindex $order end]].parts
    if {![winfo exists $w]} {
        frame $w -height 10
        ztk::class $w add parts
        grid $w -row 3 -column 0 -sticky ew -padx [list $::page::inside 8] -pady {8 12}
        for {set n 0} {$n < [llength $counts] / 2} {incr n} { frame $w.p$n; ztk::class $w.p$n add part$n }
    }
    set all 0
    set text {}
    foreach {name n} $counts { incr all $n; if {$n} { lappend text "$name $n" } }
    # One color alone would look like work that goes on.
    if {[llength $text] < 2} { grid remove $w; return }
    grid $w
    set text [join $text ", "]
    if {[dict get [ztk::accessible $w] -name] ne $text} { ztk::accessible $w -role image -name $text }
    # A few charts beside thousands still have a part that a person can see.
    set shares [lmap {- count} $counts { expr {$count ? max(0.02, double($count) / $all) : 0.0} }]
    set sum [tcl::mathop::+ {*}$shares]
    set n 0
    set x 0.0
    foreach {- count} $counts share $shares {
        set part [expr {$share / $sum}]
        if {$count} { place $w.p$n -relx $x -y 0 -relheight 1 -relwidth $part } else { place forget $w.p$n }
        set x [expr {$x + $part}]
        incr n
    }
}

proc page::bar {done total text} {
    lassign [Row bar ""] w new
    if {$new} {
        frame $w.track -height 8
        frame $w.track.done
        label $w.text -anchor w -justify left
        ztk::class $w.track add track
        ztk::class $w.track.done add done
        ztk::class $w.text add sub
        ztk::accessible $w.track -role progressbar -name "Progress"
        grid $w.track -sticky ew -padx $::page::inside -pady {12 0}
        grid $w.text -sticky w -padx $::page::inside -pady {8 4}
        grid columnconfigure $w 0 -weight 1
    }
    place $w.track.done -x 0 -y 0 -relheight 1 -relwidth [expr {$total > 0 ? min(1.0, double($done) / $total) : 0}]
    Set $w.text $text
}

proc page::buttons {list} {
    lassign [Row buttons [lmap b $list { lindex $b 0 }]] w new
    set n 0
    foreach b $list {
        lassign $b text command main name
        if {$new} {
            button $w.b$n -text $text
            ztk::class $w.b$n add [expr {$main eq "main" ? "main" : "press"}]
            grid $w.b$n -row 0 -column $n -sticky ew -padx [list [expr {$n ? 4 : $::page::inside}] [expr {$n == [llength $list] - 1 ? $::page::inside : 4}]] -pady [Air $w]
            grid columnconfigure $w $n -weight 1 -uniform one
        }
        if {$name ne ""} { ztk::accessible $w.b$n -name $name }
        $w.b$n configure -command $command -state [expr {$command eq "" ? "disabled" : "normal"}]
        incr n
    }
}

proc page::own {key} { Row own $key }

proc page::foot {} { variable foot; variable order; set foot [llength $order] }

# The choices of a row stand beside its words. With larger text they stand below
# them, and in more than one line when one line has no room for each word.
proc page::Choices {w all} {
    variable value
    set all [expr {$all - 42}]
    set list [lsearch -all -inline [winfo children $w.c] $w.c.b*]
    set one [tcl::mathfunc::max {*}[lmap b $list { winfo reqwidth $b }]]
    # Each one has room for the arrow of the order, so no press changes the lines.
    foreach b $list {
        if {![regexp { [↑↓]$} [$b cget -text] arrow]} continue
        set wide [font measure [$b cget -font] $arrow]
        set one [tcl::mathfunc::max {*}[lmap x $list { expr {[winfo reqwidth $x] + ($x eq $b ? 0 : $wide)} }]]
    }
    set n [llength $list]
    set line [expr {max(1, min($n, $all / $one))}]
    # Four stand better as two and two, and three below each other: none is alone.
    if {$line > 1 && $line < $n && $n % $line} { set line [expr {$n % 2 ? 1 : 2}] }
    set named [winfo exists $w.rule]
    set under [expr {$named && $all - 6 - $n * $one < 90}]
    if {[dict getdef [array get value $w,form] $w,form ""] eq [list $line $under]} return
    set value($w,form) [list $line $under]
    set i 0
    foreach b $list { grid $b -row [expr {$i / $line}] -column [expr {$i % $line}] -sticky nsew; incr i }
    grid columnconfigure $w.c [lsearch -all $list *] -weight 0 -uniform ""
    for {set i 0} {$i < $line} {incr i} { grid columnconfigure $w.c $i -weight 1 -uniform one }
    Under $w $under
}

proc page::Narrow {all} { expr {$all < 430} }

# The control of a row in a line of its own, below the words
proc page::Under {w under} {
    variable value
    if {$under == [info exists value($w,under)]} return
    foreach c [list $w.both $w.c $w.word] { if {[winfo exists $c]} break }
    if {$under} {
        set value($w,under) [dict get [grid info $c] -padx]
        # A box has the whole width, and a switch or an arrow stays at the right.
        set box [expr {"box" in [ztk::class $c]}]
        grid $c -row 3 -column 0 -columnspan 2 -rowspan 1 -sticky [expr {$box ? "ew" : "e"}] -padx [expr {$box ? $::page::inside : $value($w,under)}] -pady [expr {$box ? {8 12} : {6 10}}]
        Form $w
    } else {
        set pad $value($w,under)
        unset value($w,under)
        Control $w $c
        grid configure $c -padx $pad
        Form $w
    }
}

# With very large text: 1 when the longest word of the name has no room beside the
# control.
proc page::Tight {w c all} {
    set wide [tcl::mathfunc::max 0 {*}[lmap word [split [$w.name cget -text]] { font measure [letters 17 bold] $word }]]
    expr {$wide > $all - 48 - [winfo reqwidth $c]}
}

# Buttons side by side, or below each other when a word has no room.
proc page::Buttons {w all} {
    variable value
    set list [lsearch -all -inline [winfo children $w] $w.b*]
    foreach b $list { if {[$b cget -wraplength] != $all - 60} { $b configure -wraplength [expr {$all - 60}] } }
    set n [llength $list]
    set one [tcl::mathfunc::max {*}[lmap b $list { winfo reqwidth $b }]]
    set line [expr {$n * ($one + 8) + 32 <= $all ? $n : 1}]
    if {[dict getdef [array get value $w,form] $w,form $n] == $line} return
    set value($w,form) $line
    grid columnconfigure $w [lsearch -all $list *] -weight 0 -uniform ""
    set i 0
    foreach b $list {
        set c [expr {$i % $line}]
        grid $b -row [expr {$i / $line}] -column $c -sticky ew -padx [list [expr {$c ? 4 : $::page::inside}] [expr {$c == $line - 1 ? $::page::inside : 4}]] -pady [Air $w]
        grid columnconfigure $w $c -weight 1 -uniform one
        incr i
    }
}

# The words get the width that the control leaves. The rows are the item of a
# view that scrolls, so nothing else limits them.
proc page::Wrap {} {
    variable rows
    variable value
    if {![shown] || ![winfo exists .page.view.rows]} return
    set all [winfo width .page.view]
    if {$all < 100} return
    # Beside a map the foot stands below the map, and has at most the half of the page. With
    # the width of the rows, the two sides took width from each other for ever.
    # A long line is hard to read, so the rows stop at this width (theme.css too).
    set rest [expr {([Beside] ? min($all, 640) : $all) - 34}]
    # The width at the end of its way: a page grows out of a small button.
    variable across
    set low [expr {[Split] && [winfo exists .page.beside] ? $across * 49 / 100 : $all}]
    set room [expr {max(40, $across - ([Beside] ? [winfo reqwidth .page.side] + 3 : 0) - [winfo reqwidth .page.top.close] - ($::page::guide eq "" ? 0 : 19) - ([winfo manager .page.top.back] eq "" ? 25 : 66))}]
    if {[.page.top.title cget -wraplength] != $room} { .page.top.title configure -wraplength $room -justify left }
    letters::whole .page.top.title $room 20
    foreach w [dict values $rows] {
        set all [expr {[string match .page.foot.* $w] ? $low : $rest}]
        if {[winfo exists $w.c.b0]} { Choices $w $all } elseif {[winfo exists $w.b0]} { Buttons $w $all } elseif {[winfo exists $w.c.now]} {
            # In a narrow page the number has a line of its own, with large buttons.
            set low1 0
            Under $w [expr {[letters::huge] || $all - 40 - [winfo reqwidth $w.c] < 96}]
            grid columnconfigure $w.c 1 -weight 1
            letters::whole $w.c.now [expr {$all - 40 - ($low1 ? 128 : 92)}] 17 bold \n
        }
        if {[letters::huge] && [winfo exists $w.rule] && ![winfo exists $w.picture] && ![winfo exists $w.c.b0]} {
            foreach c [list $w.both $w.c $w.word] { if {[winfo exists $c]} { Under $w [Tight $w $c $all]; break } }
            # A long value in a line of its own
            if {[info exists value($w,under)] && $c in [list $w.c $w.word] && [winfo class $c] in {Button Label}} { $c configure -wraplength [expr {$all - 40 - ($c eq "$w.c" ? 30 : 0)}] -justify right }
            set value($w,large) $c
        } elseif {[info exists value($w,large)]} {
            # The person made the text smaller again.
            Under $w 0
            if {[winfo exists $value($w,large)] && [winfo class $value($w,large)] in {Button Label}} { $value($w,large) configure -wraplength 0 }
            unset value($w,large)
        }
        if {[winfo exists $w.bnight]} {
            # The three schemes have letters of one size: those of the longest name.
            letters::whole $w.bnight [expr {($all - 64) / 3 - 10}] 17
            foreach b [list $w.bday $w.bdusk] { $b configure -font [$w.bnight cget -font] }
        }
        set room [expr {$all - $::page::inside - ([info exists value($w,left)] ? $value($w,left) : 16)}]
        foreach c [list $w.both $w.c $w.word] { if {[winfo exists $w.rule] && [winfo exists $c] && ![info exists value($w,under)]} {
            # A long value has two lines, and leaves the name its room.
            set most [expr {$all * 3 / 5}]
            if {$c eq "$w.c" && [winfo class $c] eq "Button" && [$c cget -text] ne ""} { if {[$c cget -wraplength] != $most} { $c configure -wraplength $most -justify right } } else { set most $all }
            set room [expr {max(40, $room - 8 - min([winfo reqwidth $c], $most + 40))}]
            break
        } }
        if {[winfo exists $w.picture] && [winfo exists $w.name]} {
            Thumb $w $all
            # On the smallest phones there is no picture beside a star.
            if {[winfo manager $w.picture] ne ""} { set room [expr {max(40, $room - 84)}] }
        }
        set wrap [list $w.name $room $w.sub $room $w.text $room]
        if {[winfo exists $w.rule] && ![winfo exists $w.picture]} {
            # Two lines stand beside the control. A longer text has the full width.
            set below [expr {[winfo exists $w.parts] ? 0 : [font measure [letters 14] [$w.sub cget -text]] > ([letters::larger] ? 1 : 1.8) * $room}]
            if {$below} { dict set wrap $w.sub [expr {$all - 32}]; if {[letters::larger]} { set below 2 } }
            if {$below != $value($w,below)} { set value($w,below) $below; Form $w }
        }
        dict for {l room} $wrap {
            if {![winfo exists $l]} continue
            if {[$l cget -wraplength] != $room} { $l configure -wraplength $room }
            if {$l eq "$w.name"} { letters::whole $l $room 17 } else { letters::whole $l $room 14 [expr {"group" in [ztk::class $l] ? "bold" : "normal"}] }
        }
    }
    # Other rows can need another height.
    after cancel page::Grow
    after idle page::Grow
}

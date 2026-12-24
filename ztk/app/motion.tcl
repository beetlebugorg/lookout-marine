# A try: the pages, the report, and the buttons move in and out. It wraps the
# procs of the app, so that nothing else changes. A second press during a move
# finds the end state at once.
ztk::style add {
    @keyframes sheetin { from { translate: 0px 420px; } to { translate: 0px 0px; } }
    @keyframes barin { from { translate: 0px 72px; } to { translate: 0px 0px; } }
    @keyframes sidein { from { translate: 84px 0px; } to { translate: 0px 0px; } }
    #page, #report { animation: sheetin 260ms cubic-bezier(0.2, 0.9, 0.3, 1) 1; }
    #page.leaving, #report.leaving { animation: none; translate: 0px 640px; transition: translate 200ms cubic-bezier(0.5, 0, 0.9, 0.5); }
    .barin { animation: barin 220ms cubic-bezier(0.2, 0.9, 0.3, 1) 1; }
    .sidein { animation: sidein 220ms cubic-bezier(0.2, 0.9, 0.3, 1) 1; }
}
namespace eval motion { variable going {} }

# Moves W out, then runs SCRIPT, when W is still the same widget.
proc motion::Out {w script} {
    variable going
    if {![winfo exists $w] || [dict exists $going $w]} return
    dict set going $w [winfo id $w]
    ztk::class $w add leaving
    after 200 [list motion::Gone $w [winfo id $w] $script]
}
proc motion::Gone {w id script} {
    variable going
    if {![dict exists $going $w] || [dict get $going $w] ne $id} return
    dict unset going $w
    if {[winfo exists $w] && [winfo id $w] eq $id} $script
}
proc motion::Forget {w} { variable going; dict unset going $w }

rename page::close page::Closed
proc page::close {} { if {[winfo exists .page]} { motion::Out .page page::Closed } }
rename page::Make page::Made
proc page::Make {args} { motion::Forget .page; uplevel 1 [list page::Made {*}$args] }

rename pick::close pick::Closed
proc pick::close {} {
    # An answer that is still on its way must not open a report again.
    incr ::pick::turn
    motion::Out $::pick::card pick::Closed
}

rename screen::turn screen::Turned
proc screen::turn {args} {
    set was $::screen::opened
    screen::Turned {*}$args
    if {$::screen::opened == $was || !$::screen::opened} return
    foreach {w c} {.bar barin .zoom sidein .compass sidein} {
        if {![winfo exists $w] || [winfo manager $w] eq ""} continue
        ztk::class $w add $c
        after 260 [list motion::Still $w $c]
    }
}
proc motion::Still {w c} { if {[winfo exists $w]} { ztk::class $w remove $c } }

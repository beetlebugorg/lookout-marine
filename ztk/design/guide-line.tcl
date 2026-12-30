proc hud::Tired {} {}
proc shown {} { set ::hud::hand 1; hud::Show; wait 0 900; hud::Ask; wait {[hud::called] ne ""} 3000; wait 0 900 }
foreach s {desktop phone} {
    size $s
    go 38.9711 -76.46205 12000
    shown; take $s-cross
    shown; turn::open; wait 0 500; take $s-turn; turn::close; wait 0 300
    shown; aim::open; wait 0 1500; take $s-open
    pick::close; wait 0 900
    shown; hud::named "" "" 0; hud::Quiet; wait 0 300; take $s-hint
    ::lookout::chart follow 1; wait 0 2500; take $s-sail
}

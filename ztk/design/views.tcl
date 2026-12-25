# The place of the boat on the screen of each device, to the middle of the chart picture
foreach {name w h z x y} {phone 390 844 15.35 235 470 moved 390 844 15.0 290 560 tablet 1180 820 15.7 740 520 computer 1440 868 15.95 900 560} {
    set d [expr {360 / (256 * 2 ** $z)}]
    set lon [expr {-76.45957 - ($x - $w / 2.0) * $d}]
    set lat [expr {38.96706 + ($y - $h / 2.0) * $d * .7775}]
    puts "$name [format %.5f,%.5f $lon $lat],$z [expr {2 * $w}]x[expr {2 * $h}]"
}

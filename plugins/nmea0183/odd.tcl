# What an NMEA 0183 source can send that is odd, and what the bar must show after 6
# seconds. ztk/test/core/odd.sh sends each case after a good one.
#     case NAME {SENTENCE ...} {PART TEXT ...}
# @T is the time now and @D the day. Each sentence gets its checksum, but one that
# begins with "!" goes as it is. PART is place, speed, course, depth, or alarm. A part with no
# word here stays as in the good one.
set depth "SDDPT,4.2,0.0"
proc rmc {{status A} {lat 3858.5780,N} {lon 07628.6020,W} {speed 4.9} {course 57.0} {time @T} {mode A}} {
    return "GPRMC,$time,$status,$lat,$lon,$speed,$course,@D,,,$mode"
}
proc fix {args} { list [rmc {*}$args] $::depth }
set lat 3858.5780,N
set lon 07628.6020,W
set gone {place none speed "4.9 old" course "057° old"}
good [fix] {place {38°58.578'N 076°28.602'W} speed 4.9 course 057° depth 4.2}

case "no fix" [fix V] $gone
case "no fix, and all fields empty" [fix V , , "" "" @T N] $gone
case "a mode that is not valid" [fix A $lat $lon 4.9 57.0 @T N] $gone
case "place 0, 0" [fix A 0000.0000,N 00000.0000,E] {place none}
case "latitude 95" [fix A 9558.5,N] {place none}
case "75 minutes" [fix A 3875.5,N] {place none}
case "no north or south" [fix A 3858.5780,] {place none}
case "no speed" [fix A $lat $lon ""] {speed "4.9 old"}
case "speed below zero" [fix A $lat $lon -5] {speed "– –"}
case "speed 999.9" [fix A $lat $lon 999.9] {speed "– –"}
case "speed as a word" [fix A $lat $lon abc] {speed "4.9 old"}
case "no course" [fix A $lat $lon 4.9 ""] {course "057° old"}
case "course 511" [fix A $lat $lon 4.9 511] {course "– –"}
case "no depth" [list [rmc] "SDDPT,,0.0"] {depth "4.2 old"}
case "depth zero" [list [rmc] "SDDPT,0.0,0.0"] {depth 0.0}
case "depth below zero" [list [rmc] "SDDPT,-1.0,0.0"] {depth "– –"}
case "depth of 100 km" [list [rmc] "SDDPT,99999.0,0.0"] {depth "– –"}
case "depth with empty fields" [list [rmc] "SDDBT,,f,,M,,F"] {depth "4.2 old"}
case "depth of dashes" [list [rmc] "SDDBT,---,f,---,M,---,F"] {depth "4.2 old"}
case "depth in feet only" [list [rmc] "SDDBT,13.8,f,,M,,F"] {depth 4.2}
case "a wrong checksum" [list {!$GPRMC,@T,A,3900.0000,N,07700.0000,W,9.9,99.0,@D,,,A*00} $depth] $gone
case "no checksum" [list {!$GPRMC,@T,A,3900.0000,N,07700.0000,W,9.9,99.0,@D,,,A} $depth] $gone
case "a sentence that is cut" [list {!$GPRMC,@T,A,3858.57} $depth] $gone
case "GGA with no fix" [list "GPGGA,@T,$lat,$lon,0,00,,,M,,M,," $depth] $gone
case "GGA alone" [list "GPGGA,@T,$lat,$lon,1,08,1.0,0,M,,M,," $depth] {speed "4.9 old" course "057° old"}
case "GLL with no fix" [list "GPGLL,$lat,$lon,@T,V,N" $depth] $gone
case "a GPS that hangs: the same place with the same time" [fix A $lat $lon 4.9 57.0 120000.00] $gone
case "silence" {} {place none speed "4.9 old" course "057° old" depth "4.2 old"}
# The boat stays on the chart, as nobody knows that the distance is right. The words say it.
case "a GPS on the datum of Tokyo" [list "GPDTM,TOY,,0.19,S,0.25,E,0.0,W84" [rmc] $depth] {
    alarm {{The GPS is not set to WGS 84. The boat is about 500 m from its true place on the chart. Set the datum of the GPS to WGS 84.}}
}
# The last one, as the alarm stays until somebody answers it. The boat is the small one
# that the app starts with. The GPS is on WGS 84 again, which ends the warning before.
case "shallow water" [list "GPDTM,W84,,0.0,N,0.0,E,0.0,W84" [rmc] "SDDPT,1.5,0.0"] {depth 1.5 alarm {{Shallow water. 1.5 m below the sounder. Lookout counts with a draft of 1.7 m. Set the draft of your boat in Settings.}}}

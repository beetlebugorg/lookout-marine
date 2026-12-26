# What a Signal K server can send that is odd, and what the bar must show after 6
# seconds. ztk/test/core/odd.sh sends each case after a good one.
#     case NAME {PATH VALUE ...} {PART TEXT ...}
# The values are JSON, and stand in the place of those of the good message. PART is
# place, speed, course, or depth. A part with no word here stays as in the good one.
good {navigation.position {{"longitude":-76.4767,"latitude":38.9763}} navigation.speedOverGround 2.5 navigation.courseOverGroundTrue 1.0 environment.depth.belowTransducer 4.2} \
    {place {38°58.578'N 076°28.602'W} speed 4.9 course 057° depth 4.2}

case "no speed now" {navigation.speedOverGround null} {speed "– –"}
case "speed below zero" {navigation.speedOverGround -1} {speed "– –"}
case "speed of a billion" {navigation.speedOverGround 1000000000} {speed "– –"}
case "speed too large for a number" {navigation.speedOverGround 1e400} {speed "4.9 old"}
case "speed as a word" {navigation.speedOverGround {"abc"}} {speed "4.9 old"}
case "speed as a number in quotes" {navigation.speedOverGround {"6.0"}} {speed "4.9 old"}
case "speed is true" {navigation.speedOverGround true} {speed "4.9 old"}
case "speed is an object" {navigation.speedOverGround {{}}} {speed "4.9 old"}
case "no course now" {navigation.courseOverGroundTrue null} {course "– –"}
case "course below zero" {navigation.courseOverGroundTrue -1} {course 303°}
case "course of 40 radians" {navigation.courseOverGroundTrue 40} {course "– –"}
case "no depth now" {environment.depth.belowTransducer null} {depth "– –"}
case "depth below zero" {environment.depth.belowTransducer -3} {depth "– –"}
case "depth zero" {environment.depth.belowTransducer 0} {depth 0.0}
case "depth of 100 km" {environment.depth.belowTransducer 99999} {depth "– –"}
case "no place now" {navigation.position null} {place none}
case "place 0, 0" {navigation.position {{"longitude":0,"latitude":0}}} {place none}
case "latitude 200" {navigation.position {{"longitude":-76.4,"latitude":200}}} {place none}
case "longitude 500" {navigation.position {{"longitude":500,"latitude":38.9}}} {place none}
case "half a place" {navigation.position {{"latitude":38.9}}} {place none}
case "a place of nulls" {navigation.position {{"longitude":null,"latitude":null}}} {place none}
case "a GPS that hangs: the same place with the same time" {time 2026-01-01T00:00:00.000Z} {place none}
case "a time that is none" {time never} {}
case "silence" {-} {place none speed "4.9 old" course "057° old" depth "4.2 old"}
# The last one, as the alarm stays until somebody answers it. The boat is the small one
# that the app starts with.
case "shallow water" {environment.depth.belowTransducer 1.5} {depth 1.5 alarm {{Shallow water. 1.5 m below the sounder. Lookout counts with a draft of 1.7 m. Set the draft of your boat in Settings.}}}

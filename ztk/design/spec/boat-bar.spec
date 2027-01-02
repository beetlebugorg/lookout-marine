# The two bars for idea B: the chart bar at the top, and the boat bar at the bottom.
# The words are those of Marlowe in the posts 25586 and 25858. All numbers are examples.

screen Two bars
  state "Planned. Not in Lookout yet."
  look  look.spec
  for   "The bar at the top is for the chart, and the bar at the bottom is for the boat. Each thing has one fixed place, and no button moves when a number or a name gets longer."

# An inset is what the device takes at the edge of its screen: top, right, foot, left. A notch is
# the island, the notch, or the hole itself: x, y, width, height. Round is the corner of the glass.
# With "clock" the system shows its clock at the top. The numbers are examples of such devices.
size desktop         1280 800   mouse   "A window on a computer"
size tablet          820 1180   finger  "iPad": inset 24 0 20 0, round 18, clock, device tablet
size phone           402 874    finger  "iPhone with an island": inset 62 0 34 0, notch 138 14 126 37, round 55, clock, device island
size phone-notch     390 844    finger  "iPhone with a notch": like phone, inset 47 0 34 0, notch 114 0 162 33, round 47, clock, device notch
size phone-wide      390 844    finger  "Older iPhone with a wide notch": like phone, inset 47 0 34 0, notch 90 0 210 32, round 47, clock, device notch
size phone-plain     375 667    finger  "iPhone with a home button": like phone, inset 20 0 0 0, clock, device none
size android         412 915    finger  "Android with a hole, and gestures": like phone, inset 48 0 24 0, notch 195 13 22 22, round 36, clock, device hole
size android-corner  360 780    finger  "Android with a hole in the corner, and three buttons": like phone, inset 36 0 48 0, notch 19 7 22 22, round 36, clock, device hole buttons
size phone-side      874 402    finger  "iPhone with an island, on its side": like tablet, inset 0 62 21 62, notch 14 138 37 126, round 55, device island side
size android-side    915 412    finger  "Android with a hole, on its side": like tablet, inset 0 0 24 48, notch 13 195 22 22, round 36, device hole side
size plain-side      667 375    finger  "iPhone with a home button, on its side": like phone
size mac             1512 982   mouse   "MacBook with a notch, full screen": like desktop, inset 32 0 0 0, notch 663 0 186 32, round 10, device mac

bar top: at top, two phone, unless rest
  button search: sign search, words "Go to a place", ink soft, text sub, not phone
  button search-sign: sign search, only phone, unless one
  button search-phone: sign search, lines "Go to" "a place", ink soft, fill 180, only phone, when one
  button chart-phone: sign chart, lines "Charts on" "this device", fill 180, only phone, unless tiles load missing offline one over hidden
  button chart-phone-over: sign chart, lines "Satellite" "picture", fill 180, only phone, state chosen, when over hidden
  button chart-phone-tiles: sign chart, words "Open Waters Seamap", more "12 tiles", fill 180, only phone, done 60, when tiles
  button chart-phone-load: sign chart, words "Charts on this device", more "40 %", fill 180, only phone, done 40, when load
  button chart-phone-missing: sign chart, lines "Open Waters" "Seamap", fill 180, only phone, when missing offline
  button less: sign minus, side center, not phone
  button scale: words "Harbor", more "1:25,000", side center, width 184, not phone
  button closer: sign plus, side center, not phone
  button scale-phone: words "Harbor", more "1:25,000", side right, width 88, only phone
  button chart: sign chart, words "Charts on this device", side right, only desktop, unless tiles load one missing offline over hidden
  button chart-over: sign chart, words "Satellite picture", side right, only desktop, state chosen, when over hidden
  button chart-tiles: sign chart, words "Open Waters Seamap", lead "12 tiles", done 60, side right, only desktop, when tiles
  button chart-load: sign chart, words "Charts on this device", lead "40 %", done 40, side right, only desktop, when load
  button chart-missing: sign chart, words "Open Waters Seamap", side right, only desktop, when missing offline
  button chart-sign: sign chart, side right, only tablet, unless tiles load one
  button chart-sign-tiles: sign chart, side right, only tablet, done 60, when tiles
  button chart-sign-load: sign chart, side right, only tablet, done 40, when load
  button north: sign north, side right, unless turned
  button north-turned: sign turned, side right, when turned
  button colors: sign day, words "Day", side right, not phone
  button settings: sign settings, words "Settings", side right, only desktop
  button settings-sign: sign settings, side right, not desktop

bar boat: at foot, two phone, unless rest
  button position: sign boat, words "38° 58.212' N  76° 27.978' W", room "38° 58.212' N  176° 27.978' W", not phone, unless lost personlost gone yet ais none cross blind
  button position-cross: sign cross, words "38° 58.640' N  76° 27.310' W", room "38° 58.212' N  176° 27.978' W", not phone, state chosen, when ais none cross blind
  button position-lost: sign warning, words "No position for 40 s", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when lost personlost
  button position-gone: sign warning, words "No position for 3 min", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when gone
  button position-yet: sign boat, words "No position yet", room "38° 58.212' N  176° 27.978' W", ink soft, not phone, when yet
  button position-phone: lines "38° 58.212' N" "76° 27.978' W", room "176° 27.978' W", only phone, unless lost personlost gone yet ais none cross blind
  button cross-phone: lines "38° 58.640' N" "76° 27.310' W", room "176° 27.978' W", only phone, state chosen, when ais none cross blind
  button lost-phone: lines "No position" "for 40 s", room "176° 27.978' W", ink warn, only phone, when lost personlost
  button gone-phone: lines "No position" "for 3 min", room "176° 27.978' W", ink warn, only phone, when gone
  button yet-phone: lines "No position" "yet", room "176° 27.978' W", ink soft, only phone, when yet

  number depth: label "Depth", value "5.4", room "00.0", unit "m", side center, unless ais none
  number speed: label "Speed", value "5.2", room "00.0", unit "kn", side center, unless lost personlost gone yet ais none blind
  number speed-old: label "Speed", value "5.2", room "00.0", unit "kn", age "40 s", side center, when lost personlost blind
  number speed-none: label "Speed", value "– –", room "00.0", unit "kn", ink soft, side center, when gone yet
  number course: label "Course", value "327°", room "000°", side center, unless lost personlost gone yet ais none blind
  number course-old: label "Course", value "327°", room "000°", age "40 s", side center, when lost personlost blind
  number course-none: label "Course", value "– –", room "000°", ink soft, side center, when gone yet

  number heading: label "Heading", value "322°", room "000°", side center, when sends numbers
  number wind: label "Wind", value "12", room "00", unit "kn", side center, when sends numbers
  number water: label "Water speed", value "5.0", room "00.0", unit "kn", side center, when sends numbers
  number warmth: label "Water temp.", value "18.5", room "00.0", unit "°C", side center, when sends numbers
  number battery: label "Battery", value "12.6", room "00.0", unit "V", side center, when sends numbers

  button connect: sign boat, words "Connect a GPS", side right, not phone, when ais none
  button connect-phone: lines "Connect" "a GPS", side right, only phone, when ais none
  button ships: sign ships, words "Closest 1.2 nm", more "14 ships", side right, only desktop, unless lost personlost gone yet ais pass alarm both empty nodata silent none blind
  button ships-tablet: sign ships, words "1.2 nm", side right, only tablet, unless lost personlost gone yet ais pass alarm both empty nodata silent none blind
  button ships-sign: sign ships, side right, only phone, unless pass alarm both empty nodata silent ais none
  button ships-pass: sign ships, words "Pass 0.3 nm", more "in 12 min", side right, when pass
  button ships-alarm: sign warning, words "Pass 0.1 nm", more "in 4 min", side right, state alarm, when alarm both
  button ships-far: sign ships, words "14 ships", more "distance unknown", side right, not phone, when lost personlost gone yet blind
  button ships-only: sign ships, words "14 ships", more "distance unknown", side right, when ais
  button ships-empty: sign ships, words "No ships", more "heard by AIS", side right, not phone, when empty
  number ais-empty: label "AIS", value "0", room "0", width 44, side right, only phone, when empty
  button ships-nodata: sign noships, words "No AIS data", ink soft, side right, not phone, when nodata none
  number ais-nodata: label "AIS", value "– –", room "– –", width 44, ink soft, side right, only phone, when nodata
  number ais-none: label "AIS", value "– –", room "– –", width 44, ink soft, side right, only phone, when none
  button ships-silent: sign ships, words "AIS lost", more "4 min", ink warn, side right, not phone, when silent
  button ships-silent-phone: lines "AIS" "lost", ink warn, width 46, side right, only phone, when silent

  button follow: sign boat, words "Follow", side right, state chosen, only desktop, unless ais none
  button follow-sign: sign boat, side right, state chosen, not desktop, unless ais none

hang over: under top, wide phone, unless rest
  strip old: sign warning, words "Old charts may be missing a danger", ink warn, end next, when warning two
  strip past: sign warning, words "Zoomed in ×2.0 past the survey", ink warn, when two
  strip finer: sign warning, words "Zoom in for a more detailed chart", ink warn, when finer
  strip cross: sign cross, words "Severn River", below "0.7 nm, 051° from the boat", when cross
  strip cross-blind: sign cross, words "Severn River", when blind
  strip lacks: sign warning, words "Parts of this chart are missing", ink warn, end next, when missing
  strip lacks-net: sign warning, words "No network", below "Parts of this chart are missing", ink warn, end next, when offline
  strip loads: sign chart, words "Downloading charts, 40 %", end next, when one

# Somebody in need comes before all else, and takes the room of nothing else.
hang says: above boat, wide phone, unless rest
  strip person: sign warning, words "Person in the water", below "0.40 nm, heard 4 min ago", end next, state alarm, when person both
  strip person-lost: sign warning, words "Person in the water", below "Distance unknown, heard 4 min ago", end next, state alarm, when personlost
  strip still-lost: sign warning, words "No position for 40 s", ink warn, when blind
  tag crosshairs: words "Crosshairs", when cross blind ais none

mark aim: at 560 440, when cross blind ais none

window charts: under chart chart-sign chart-phone chart-over chart-phone-over, width 320, when choose over hidden
  row c-noaa: picture noaa, words "Charts on this device"
  row c-satellite: picture satellite, words "Satellite picture"
  row c-own: picture own, words "Chesapeake", when choose
  row c-over: picture own, words "Chesapeake", below "On top of this chart", switch on, when over
  row c-hidden: picture own, words "Chesapeake", below "Hidden", switch off, when hidden
  row c-number: words "US5MD1MC", more "Facts of this chart"
  row c-all: words "All charts"

window all: above depth, width 320, when numbers
  row a-depth: words "Depth", value "5.4 m", text sub, ink soft, spare depth
  row a-speed: words "Speed", value "5.2 kn", text sub, ink soft, spare speed
  row a-course: words "Course", value "327°", text sub, ink soft, spare course
  row a-heading: words "Heading", value "322°", text sub, ink soft, spare heading
  row a-wind: words "Wind", value "12 kn", text sub, ink soft, spare wind
  row a-water: words "Water speed", value "5.0 kn", text sub, ink soft, spare water
  row a-warmth: words "Water temp.", value "18.5 °C", text sub, ink soft, spare warmth
  row a-battery: words "Battery", value "12.6 V", text sub, ink soft, spare battery
  row a-edit: words "Edit this bar"

float calm: at 430 700, two phone, calm, when rest
  button calm-position: sign boat, words "38° 58.212' N  76° 27.978' W", not phone
  button calm-phone: lines "38° 58.212' N" "76° 27.978' W", only phone
  number calm-depth: label "Depth", value "5.4", room "00.0", unit "m"
  number calm-speed: label "Speed", value "0.0", room "00.0", unit "kn"
hang calm-over: above calm, calm, when rest
  strip calm-old: sign warning, words "Old charts may be missing a danger", ink warn

ruler line: words "200 m", long 30

moment open     "Under way, with a GPS and an AIS"
moment pass     "A ship will pass close"
moment alarm    "A ship comes too close"
moment person   "A person in the water"
moment both     "A person in the water, and a ship comes too close"
moment personlost "A person in the water, and no position of the boat"  follow off, follow-sign off
moment empty    "The AIS hears no ships"
moment nodata   "No AIS data"
moment silent   "No reports from any ship for 4 minutes"
moment lost     "The position is lost for 40 seconds"   follow off, follow-sign off
moment gone     "The position is lost for 3 minutes"    follow off, follow-sign off
moment yet      "A GPS is set up, and has not found its position yet"  follow off, follow-sign off
moment ais      "Ships, but no GPS"
moment none     "Nothing is connected"
moment warning  "A warning"
moment two      "Two warnings"
moment finer    "There is a more detailed chart"
moment cross    "The crosshairs, while you hold C or after you move the chart"  follow-sign rest
moment blind    "The crosshairs, while the position is lost"  follow off, follow-sign off
moment tiles    "An online chart loads"
moment load     "Charts download"
moment missing  "Parts of an online chart are missing"
moment offline  "Parts of an online chart are missing, and there is no network"
moment one      "Only one chart, and charts download"
moment turned   "The chart is turned"
moment choose   "The list of charts is open"   chart chosen, chart-sign chosen, chart-phone chosen, c-noaa chosen
moment over     "Your own chart on top of an online chart"   chart-sign chosen, c-satellite chosen
moment hidden   "Your own chart is hidden"   chart-sign chosen, c-satellite chosen
moment sends    "The boat sends more numbers"
moment numbers  "The list of all numbers is open"
moment rest     "The screen rests"

show open on desktop tablet phone by day
show person on phone by day
show person on phone by night
show both on phone by day
show both on phone by night
show person on desktop by day
show empty on phone by day
show nodata on phone by night
show finer on phone by day
show finer on phone by night
show numbers on phone by day
show over on phone by day
devices person on phone phone-wide phone-notch phone-plain android android-corner tablet phone-side android-side plain-side mac
show lost on desktop by day
show two on phone by day
show cross on desktop by day
show cross on tablet phone by day
show none on phone by day
show cross on phone by night
show none on desktop by night
show open on phone by night
show choose on phone by day
show rest on tablet phone by night
show rest on desktop by day
devices open on phone phone-wide phone-notch phone-plain android android-corner tablet phone-side android-side plain-side mac
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on desktop
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on tablet
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on phone
compare top: open turned warning two cross choose on desktop
compare top: open tiles load missing one on desktop
compare top: open tiles load missing one on tablet
compare top: open turned warning two cross choose on phone
compare top: open tiles load missing one on phone
compare foot: person both personlost empty nodata sends numbers on desktop
compare foot: person both personlost empty nodata sends numbers on tablet
compare foot: person both personlost empty nodata sends numbers on phone
compare foot: person both personlost empty nodata numbers on phone-plain
compare foot: person both empty nodata numbers on phone-side
compare top: finer offline over hidden on desktop
compare top: finer offline over hidden on phone
compare top: two cross choose on phone-side
compare foot: cross alarm lost blind ais none rest on phone-side
draw top on desktop
draw boat on desktop
draw boat on desktop at lost
draw boat on tablet
draw top on phone
draw top on phone at load
draw boat on phone
draw over on desktop at two
draw charts on desktop at choose
draw charts on phone at over
draw boat on phone at silent
draw boat on desktop at cross
draw boat on phone at cross
draw says on phone at person
draw boat on phone at empty
draw boat on phone at nodata
draw over on phone at finer
draw all on phone at numbers

table "The crosshairs" "What" "What the app does"
  "How they look" "The position is blue, or orange at night. It has the symbol of a cross, and the word Crosshairs above it. The same cross is on the chart. Without these, it is the position of the boat"
  "With no GPS" "The boat bar always shows the position of the crosshairs, with Connect a GPS at its right end"
  "With a GPS, on a computer" "The crosshairs show while you hold C and move the mouse. When you let go, the boat bar shows the boat again. C does nothing while you type in a field. Changing to another window ends the crosshairs too"
  "With a GPS, by finger" "When you move the chart, the cross appears in the middle, and the boat bar shows its position. 10 seconds after the last touch, or when you press Follow, it shows the boat again"
  "The mouse leaves the chart" "The cross stays where the mouse left the chart. Before the mouse first moves, the cross is in the middle"
  "The row below the chart bar" "It names what is under the cross, and says how far that is from the boat and in which direction. With a mouse, it shows while you hold C"
  "All other numbers" "Speed, depth, course, ships, and alarms are always those of the boat"
  "Nothing under the cross" "The row says Nothing here, and below that, how far the place is from the boat"
  "The position is lost" "The warning replaces the crosshairs at once. Hold C or move the chart to bring them back. The warning then stays above them"
  "A press on the position" "It works as it does today, for the position that the bar shows"

table "Somebody in distress, and the ships" "What" "What the app does"
  "A person in the water" "A red row above the boat bar, before everything else. It always shows, also when you took the ships out of the bar. It covers no number, no name, and no other alarm. If the screen rests, both bars come back"
  "Its second line" "How far away the person is, and how long ago Lookout last heard the signal. Without a position of the boat, it says Distance unknown. The row stays when the signal goes silent"
  "A press on it" "The chart shows the place and the boat together, as when you press the banner today"
  "Other signals" "A rescue transmitter and an emergency beacon have the same row, with their own names. If there is more than one signal, the row shows the nearest, and the list has all of them"
  "A ship comes too close at the same time" "The ship is red in its own place in the boat bar. You see both at once"
  "A ship in the alarm goes silent" "It stays red in the boat bar, with its last distance, and with heard 4 min ago"
  "No ships" "The AIS works, and it hears no ship. It says heard by AIS, because there can be ships without AIS. On a phone, it is a number, AIS 0. Press it to read the rest"
  "No AIS data" "Lookout has heard nothing since it started. The words are gray, and the symbol has a line through it. On a phone, two dashes are below AIS. Press it to open Settings, Boat data. If you have no AIS, take it out with Edit this bar"
  "AIS lost" "There were reports, and then none for 3 minutes. It has the color of a warning. There may still be ships. A phone has no room for how long ago that was. Press it to read it"
  "AIS off" "The plugin for AIS is not running. It looks like AIS lost. Press it to open Settings, Plugins"

table "When something is lost" "What" "What the app does"
  "The position" "A warning replaces the position and says for how long it has been lost. The bar never shows an old position. If you took the position out of the bar, the warning appears there anyway"
  "Speed and course" "They come from the GPS too. They turn gray, with a clock and their age. After 2 minutes, two dashes replace them"
  "Depth" "It stays, as it does not need the GPS"
  "Follow" "It turns off, and turns on again when the position is back"
  "The ships" "The bar still says how many there are. It shows no distance, as Lookout cannot know it without a position"

table "The edge of the screen" "Where" "What the app does"
  "Everywhere" "The chart and the bars reach the edge of the screen. Buttons and words keep clear of the notch, the line at the bottom, and the round corners"
  "An upright phone" "The clock and the battery of the phone stay at the top. The chart bar is below them, from edge to edge. Only a row with a message, such as a warning, can appear below it"
  "A row below the bar" "It covers part of the chart. No button moves"
  "On its side" "An iPhone shows no clock there, and neither does Lookout. Both bars reach the edge, and their buttons keep clear of the round corners. Both ends have the same space, so nothing moves when you turn the phone the other way"
  "One line or two" "With 710 points or more between the corners, the boat bar has one line, as on a tablet. With less, it has two, as on a phone"
  "A very narrow phone" "Only the name of the chart gets less room. If it does not fit, it ends with three dots"
  "An iPhone with a home button" "The same. The clock of the phone takes only 20 points"
  "A tablet" "The clock stays, and takes only 24 points"
  "A MacBook with a notch" "In full screen, the chart bar uses the space beside the notch, and the scale is to the left of it. macOS has no such full screen, so Lookout would need its own. In a window, nothing changes"
  "At rest" "The chart fills the screen. The card moves slowly, and keeps clear of the notch and the corners"

table "Warnings" "What" "What the app does"
  "Where" "Each warning has its own row below the chart bar, so none hides another"
  "Zoom in for a more detailed chart" "It shows when a more detailed chart covers this water. Until you zoom in, the chart that you see may be missing a danger. It replaces the warning Zoomed in past the survey"
  "How long" "You can't close it. It disappears when its reason is gone"
  "A press" "The warning about old charts opens the page Charts"
  "An alarm of a ship" "Its banner stays as it is today, and is not on this page"

table "The boat bar" "What" "What the app does"
  "How many numbers" "As many as fit: depth, speed, course, and then heading, wind, water speed, water temperature, and the numbers of plugins. If there is too little room, an old number disappears first. Each number has room for its longest value"
  "The depth" "It is the first number and the last to go. On a phone, the words about a ship that passes close take the room of the speed, and never that of the depth. On a phone and a tablet held upright, the depth is at the same place in each moment"
  "A press" "Ships opens the list of ships. A number opens a list with all numbers that do not fit in the bar, and with Edit this bar"
  "Edit this bar" "Only the boat bar can be changed. You can also hold a finger on the bar, or right-click it, as today"
  "No room for Follow" "On a tablet and a phone, it is a symbol without a word"
  "Connect a GPS" "With no GPS, it is at the right end of the boat bar, also when nothing is connected, or when you took the position out of the bar. It opens Settings, Boat data"
  "At rest" "The chart bar disappears. The boat bar becomes a card that moves slowly"

table "The chart bar" "What" "What the app does"
  "The chart" "Its button is there only when there are two or more charts to choose from"
  "The list of the charts" "Each row with a picture shows one chart. While you see an online chart, your own chart has a switch, and the words below its name say On top of this chart, or Hidden. Below the charts is the number of the chart in the middle of the window. Press it to see the facts of that chart"
  "The scale" "Its button is always 184 points wide, so minus and plus never move. On a phone, it is 88 points wide, with the name above the number"
  "The line with a distance" "It stays on the chart, as today, and shows how long a round distance is, such as 50 m. It is above the boat bar at the right, because the word Crosshairs is at the left. A row above the bar moves it up. It disappears only while an open list needs its place. In these pictures it is 30 points long, which is 200 m at 1:25,000"
  "The name of the chart" "On a phone, it can have two lines, and is up to 180 points wide. So you see which chart it is without a press"
  "A phone" "You zoom with two fingers, so there is no minus and no plus. Day, Dusk, and Night are in Settings. With only one chart, Go to a place replaces its name"

table "What loads" "What" "What the app does"
  "When" "After half a second, so you don't see it for a short wait. It disappears when the chart is complete"
  "An online chart" "The chart button shows how many tiles are still to come, such as 12 tiles. The number counts down, and the line at the bottom of the button grows"
  "Charts are downloading, or Lookout prepares them" "The chart button shows how much is done, such as 40 %, and the line grows. The page Charts says which charts they are"
  "Lookout can't tell how much is done" "There is no line. While Lookout only draws the chart, the button shows nothing"
  "No button moves" "The words use the free space at the left, so the symbol, the name, and all other buttons stay where they are"
  "A phone" "The name is in the first line, with 12 tiles or 40 % below it, and the line at the bottom. The button keeps its width"
  "A tablet" "Only the line shows, as the button has no words there"
  "Parts are missing" "A warning below the chart bar stays until they are there. With no network, its first line says No network"
  "Only one chart" "There is no chart button, so a row below the chart bar shows it. It opens the page Charts"

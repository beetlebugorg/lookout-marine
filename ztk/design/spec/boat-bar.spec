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
size mac             1512 982   mouse   "MacBook with a notch, in a full screen of our own": like desktop, inset 32 0 0 0, notch 663 0 186 32, round 10, device mac

bar top: at top, two phone, unless rest
  button search: sign search, words "Go to a place", ink soft, text sub, not phone
  button search-sign: sign search, only phone, unless one
  button search-phone: sign search, lines "Go to" "a place", ink soft, fill 180, only phone, when one
  button chart-phone: sign chart, lines "Charts on" "this device", fill 180, only phone, unless tiles load missing offline one over
  button chart-phone-over: sign chart, lines "Satellite" "picture", fill 180, only phone, state chosen, when over
  button chart-phone-tiles: sign chart, words "Open Waters Seamap", more "12 tiles", fill 180, only phone, done 60, when tiles
  button chart-phone-load: sign chart, words "Charts on this device", more "40 %", fill 180, only phone, done 40, when load
  button chart-phone-missing: sign chart, lines "Open Waters" "Seamap", fill 180, only phone, when missing offline
  button less: sign minus, side center, not phone
  button scale: words "Harbor", more "1:25,000", side center, width 184, not phone
  button closer: sign plus, side center, not phone
  button scale-phone: words "Harbor", more "1:25,000", side right, width 88, only phone
  button chart: sign chart, words "Charts on this device", side right, only desktop, unless tiles load one missing offline over
  button chart-over: sign chart, words "Satellite picture", side right, only desktop, state chosen, when over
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

  number speed: label "Speed", value "5.2", room "00.0", unit "kn", side center, unless lost personlost gone yet ais none blind
  number speed-old: label "Speed", value "5.2", room "00.0", unit "kn", age "40 s", side center, when lost personlost blind
  number speed-none: label "Speed", value "– –", room "00.0", unit "kn", ink soft, side center, when gone yet
  number depth: label "Depth", value "5.4", room "00.0", unit "m", side center, unless ais none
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
  button ships-empty-phone: lines "No" "ships", width 52, side right, only phone, when empty
  button ships-nodata: sign noships, words "No AIS data", ink soft, side right, not phone, when nodata none
  button ships-nodata-phone: lines "No" "AIS", ink soft, width 44, side right, only phone, when nodata
  button ships-none-phone: lines "No AIS" "data", ink soft, side right, only phone, when none
  button ships-silent: sign ships, words "AIS lost", more "4 min", ink warn, side right, when silent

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

window charts: under chart chart-sign chart-phone chart-over chart-phone-over, width 320, when choose over
  row c-noaa: picture noaa, words "Charts on this device"
  row c-own: picture own, words "Chesapeake", unless over
  row c-over: picture own, words "Chesapeake", switch on, when over
  row c-satellite: picture satellite, words "Satellite picture"
  row c-number: words "US5MD1MC", more "Facts of this chart"
  row c-all: words "All charts"

window all: above speed, width 320, when numbers
  row a-speed: words "Speed", value "5.2 kn", text sub, ink soft, spare speed
  row a-depth: words "Depth", value "5.4 m", text sub, ink soft, spare depth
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
  number calm-speed: label "Speed", value "0.0", room "00.0", unit "kn"
  number calm-depth: label "Depth", value "5.4", room "00.0", unit "m"
hang calm-over: above calm, calm, when rest
  strip calm-old: sign warning, words "Old charts may be missing a danger", ink warn

ruler line: words "200 m", long 30

moment open     "Under way, with a GPS and an AIS"
moment pass     "A ship will pass close"
moment alarm    "A ship comes too close"
moment person   "A person in the water"
moment both     "A person in the water, and a ship comes too close"
moment personlost "A person in the water, and no position of the boat"  follow off, follow-sign off
moment empty    "An AIS, and it hears no ship"
moment nodata   "A GPS, and no AIS data"
moment silent   "No word from any ship for 4 minutes"
moment lost     "The position is lost for 40 seconds"   follow off, follow-sign off
moment gone     "The position is lost for 3 minutes"    follow off, follow-sign off
moment yet      "A GPS is set up, and has not found its position yet"  follow off, follow-sign off
moment ais      "Ships, but no GPS"
moment none     "Nothing is connected"
moment warning  "A warning"
moment two      "Two warnings"
moment finer    "A more detailed chart is here"
moment cross    "The crosshairs: C is held, or a finger moved the chart"  follow-sign rest
moment blind    "The crosshairs, while the position is lost"  follow off, follow-sign off
moment tiles    "An online chart loads"
moment load     "Charts download"
moment missing  "Parts of an online chart are missing"
moment offline  "Parts of an online chart are missing, and there is no network"
moment one      "Only one chart, so no chart button. Charts download"
moment turned   "The chart is turned"
moment choose   "A press on the chart"   chart chosen, chart-sign chosen, chart-phone chosen, c-noaa chosen
moment over     "An online chart, with a chart of your own on it"   chart-sign chosen, c-satellite chosen
moment sends    "The boat sends more numbers"
moment numbers  "A press on a number"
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
compare top: finer offline over on desktop
compare top: finer offline over on phone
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
draw boat on desktop at cross
draw boat on phone at cross
draw says on phone at person
draw boat on phone at empty
draw boat on phone at nodata
draw over on phone at finer
draw all on phone at numbers

table "The crosshairs" "What" "What the app does"
  "How they look" "The position turns to the color of what is on, with the sign of a cross, and the word Crosshairs stands on it. The same cross stands on the chart. Without all of these it is the boat"
  "With no GPS" "The boat bar has the position of the crosshairs all the time, and Connect a GPS at its right end"
  "With a GPS, on a computer" "Hold C and move the mouse. Let go, and it is the boat. C does nothing while a person writes in a field, and a window that loses the keys lets go too"
  "With a GPS, by finger" "Move the chart. The cross comes in the middle, and the bar has its position. 10 seconds after the last touch, or with a press on Follow, it is the boat"
  "The mouse leaves the chart" "The cross and its position stay where the mouse left the chart. Before the first move they are in the middle"
  "The row at the top" "It names what lies under the cross, and how far it is from the boat. The position stands only in the boat bar. With a mouse the row comes with C"
  "All other numbers" "Speed, depth, course, ships, and alarms stay those of the boat"
  "Nothing under the cross" "The row says Nothing here, and below it how far that place is from the boat"
  "The position is lost" "The warning takes the place of the crosshairs at once. C or a finger brings them back, and the warning stands above them"
  "A press on the position" "It does what it does today, for the position that the bar shows"

table "Somebody in need, and the ships" "What" "What the app does"
  "A person in the water" "A red row stands on the boat bar, before all others: in each moment, and also when a person took the ships out of the bar. It takes the room of no number, no name, and no other alarm. At rest it brings both bars back"
  "Its second line" "How far away, and how long ago it was heard. With no position of the boat, Distance unknown. It stays when the signal goes silent"
  "A press on it" "The chart shows the place and the boat together, as a press on its banner does today"
  "Other signals" "Rescue transmitter and Emergency beacon have the same row, with their own words. With more than one, the nearest stands there, and the list has all"
  "A ship comes too close at the same time" "It stays red in the place of the ships. Both are seen at once, and neither waits for the other"
  "A ship in the alarm goes silent" "It stays red in the place of the ships, with its last distance, and heard 4 min ago"
  "No ships" "The AIS works, and it hears no ship. It says heard by AIS, so nobody reads it as a free sea. A phone has room for No ships alone, so the depth stays, but for the narrowest, and a press says the rest"
  "No AIS data" "Nothing was heard since the start. It is soft, and its sign has a line through it. On a phone it is No AIS, so the depth stays. A press opens Settings, Boat data. Who has no AIS takes it out with Edit this bar"
  "AIS lost" "Reports came, and then none for 3 minutes. It has the color of a warning. Ships can be there"
  "AIS off" "The plugin for the AIS does not run. It looks like AIS lost, and a press opens Settings, Plugins"

table "When something is lost" "What" "What the app does"
  "The position" "The boat bar stays. A warning with the time stands in the place of the position, and never an old position. A position that a person took out of the bar comes back for that time"
  "Speed and course" "They come from the GPS too. They turn soft, with a clock and their age. After 2 minutes two dashes stand in their place"
  "Depth" "It goes on, as it does not need the GPS"
  "Follow" "It is off, and follows again by itself when the position is back"
  "The ships" "Their number stays. No distance is shown, as nobody knows it"

table "The edge of the screen" "Where" "What the app does"
  "Everywhere" "The chart and the color of a bar go to the edge of the glass. Buttons and words keep clear of the notch, the line at the bottom, and the round corners. No corner cuts a button"
  "A phone upright" "The phone keeps its own clock and battery at the top, and nothing of ours stands there. The chart bar stands below them, from edge to edge. Nothing hangs below it but a warning"
  "A row below the bar" "It hangs from the bar and covers the chart. No button moves"
  "On its side" "An iPhone shows no clock there, and Lookout shows none either. Both bars go above and below the notch to the edge, and only the round corners keep the buttons away. Both ends are the same, so nothing moves when the phone is turned the other way"
  "One line or two" "From 710 points between the corners on, the boat bar has one line, as on a tablet. With less it has two, as on a phone"
  "A very narrow phone" "Only the name of the chart gets less room. It is then cut, and ends with three dots. All else stays as it is"
  "An iPhone with a home button" "The same, and the clock of the phone takes only 20"
  "A tablet" "The clock stays. Nothing is in the way there, and it takes only 24"
  "A MacBook with a notch" "In full screen the chart bar stands beside the notch, and the scale left of it. macOS has no such full screen of its own, so Lookout would need one. In a window nothing changes"
  "At rest" "The chart fills the glass. The card goes to and fro only inside what the device leaves free"

table "Warnings" "What" "What the app does"
  "Where" "Each hangs from the chart bar in a row of its own, so none hides another"
  "Zoom in for a more detailed chart" "It takes the place of Zoomed in past the survey while a better chart covers this water. Until then the chart can lack a danger"
  "How long" "It can't be closed. It goes when its reason goes"
  "A press" "The one about old charts opens the page Charts"
  "An alarm of a ship" "Its banner stays as it is today, and is not in this file"

table "The boat bar" "What" "What the app does"
  "How many numbers" "As many as have room: speed, depth, course, and then heading, wind, water speed, water temperature, and the numbers of plugins. An old one leaves first. Each keeps the room of its longest value"
  "A press" "Ships opens the list of the ships. A number opens all numbers that have no room in the bar, and Edit this bar"
  "Edit this bar" "It is for the boat bar only. A finger that rests on the bar, or the right button of the mouse, opens it too, as today"
  "No room for Follow" "On a tablet and a phone it is a sign without its word"
  "Connect a GPS" "With no GPS it stands at the right end of the boat bar, also when nothing at all is connected. It opens Settings, Boat data"
  "At rest" "The chart bar goes. The boat bar becomes a card that goes slowly to and fro"

table "The chart bar" "What" "What the app does"
  "The chart" "Its button is there only with two or more charts to choose from"
  "The list of the charts" "A chart of your own that lies on an online chart has a switch. The number of the chart in the middle of the window stands below, and a press opens its facts"
  "The scale" "Its button is 184 wide for every scale, so minus and plus never move. On a phone it is 88 wide, with the name above the number"
  "The line with a distance" "It stays on the chart, as today, and shows how long a round distance is, such as 50 m. It stands at the right end above the boat bar, as the word Crosshairs comes at the left one. A row on the bar pushes it up. Only while an open list needs its place, it goes. Here it is 30 long, as 200 m are at 1:25,000"
  "The name of the chart" "On a phone it stands in two lines and has all the room that the other buttons leave, at most 180. So a person sees which chart it is without a press. A name that fits in one line stands in the middle"
  "A phone" "Two fingers zoom, so it has no minus and no plus. Day, Dusk, and Night are in Settings. With only one chart, Go to a place stands in the room of its name"

table "What loads" "What" "What the app does"
  "When" "After half a second, so a short wait shows nothing. At the end it goes without a word"
  "An online chart" "The tiles that are still to come, such as 12 tiles, stand before the sign in the chart button, and count down. The line at its bottom grows"
  "Charts download or get ready" "The share, such as 40 %, stands there, and the line grows. The page Charts says which chart it is"
  "Nobody knows the share" "No line. While the chart is only drawn, nothing shows"
  "Nothing moves" "The words come in the free place at the left, so the sign, the name, and each other button stay"
  "A phone" "The name goes to the first line, and 12 tiles or 40 % stands below it, with the line at the bottom. The button keeps its width"
  "A tablet" "Only the line, as the button has no words there"
  "Parts are missing" "A warning hangs from the chart bar, and stays until they are there. With no network its first line says No network"
  "Only one chart" "There is no chart button, so a row says it. A press opens the page Charts"

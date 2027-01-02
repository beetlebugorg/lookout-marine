# The two bars for idea B: the chart bar at the top, and the boat bar at the foot.
# The words are those of Marlowe in post 25586. All numbers are examples.

screen Two bars
  look  look.spec
  for   "The bar at the top is for the chart. The bar at the foot is for the boat. With no GPS it has the position of the crosshairs."

# An inset is what the device takes at the edge of its screen: top, right, foot, left. A notch is
# the island, the notch, or the hole itself: x, y, width, height. Round is the corner of the glass.
# With "clock" the system shows its clock at the top. The numbers are examples of such devices.
size desktop         1280 800   mouse   "A window on a computer"
size tablet          820 1180   finger  "iPad": inset 24 0 20 0, round 18, clock, device tablet
size phone           402 874    finger  "iPhone with an island": inset 62 0 34 0, notch 138 14 126 37, round 55, device island
size phone-clock     402 874    finger  "iPhone with an island, the clock stays": like phone, inset 62 0 34 0, notch 138 14 126 37, round 55, clock, device island
size phone-notch     390 844    finger  "iPhone with a notch": like phone, inset 47 0 34 0, notch 114 0 162 33, round 47, device notch
size phone-wide      390 844    finger  "Older iPhone with a wide notch": like phone, inset 47 0 34 0, notch 90 0 210 32, round 47, clock, device notch
size phone-plain     375 667    finger  "iPhone with a home button": like phone, inset 20 0 0 0, clock, device none
size android         412 915    finger  "Android with a hole, and gestures": like phone, inset 48 0 24 0, notch 195 13 22 22, round 36, device hole
size android-corner  360 780    finger  "Android with a hole in the corner, and three buttons": like phone, inset 36 0 48 0, notch 19 7 22 22, round 36, device hole buttons
size phone-side      874 402    finger  "iPhone with an island, on its side": like tablet, inset 0 62 21 62, notch 14 138 37 126, round 55, device island side
size android-side    915 412    finger  "Android with a hole, on its side": like tablet, inset 0 0 24 48, notch 13 195 22 22, round 36, device hole side
size plain-side      667 375    finger  "iPhone with a home button, on its side": like phone
size mac             1512 982   mouse   "MacBook with a notch, in a full screen of our own": like desktop, inset 32 0 0 0, notch 663 0 186 32, round 10, device mac

bar top: at top, unless rest
  button search: sign search, words "Go to a place", ink soft, text sub, not phone
  button search-sign: sign search, only phone
  button chart-phone: sign chart, only phone, unless tiles load one
  button chart-phone-tiles: sign chart, only phone, done 60, when tiles
  button chart-phone-load: sign chart, only phone, done 40, when load
  time clock: words "10:42", side center, width 64, only phone phone-side android-side, not phone-clock phone-wide phone-plain
  button less: sign minus, side center, not phone
  button scale: words "Harbor", more "1:25,000", side center, width 184
  button closer: sign plus, side center, not phone
  battery power: value 84, side center, only phone phone-side android-side, not phone-clock phone-wide phone-plain, unless low charging
  battery power-low: value 15, ink warn, side center, only phone phone-side android-side, not phone-clock phone-wide phone-plain, when low
  battery power-charging: value 84, sign bolt, side center, only phone phone-side android-side, not phone-clock phone-wide phone-plain, when charging
  button chart: sign chart, words "Charts on this device", side right, only desktop, unless tiles load one missing
  button chart-tiles: sign chart, words "Open Waters Seamap", lead "12 tiles", done 60, side right, only desktop, when tiles
  button chart-load: sign chart, words "Charts on this device", lead "40 %", done 40, side right, only desktop, when load
  button chart-missing: sign chart, words "Open Waters Seamap", side right, only desktop, when missing
  button chart-sign: sign chart, side right, only tablet, unless tiles load one
  button chart-sign-tiles: sign chart, side right, only tablet, done 60, when tiles
  button chart-sign-load: sign chart, side right, only tablet, done 40, when load
  button north: sign north, side right, unless turned
  button north-turned: sign turned, side right, when turned
  button colors: sign day, words "Day", side right, not phone phone-side android-side
  button colors-sign: sign day, side right, only phone-side android-side
  button settings: sign settings, words "Settings", side right, only desktop
  button settings-sign: sign settings, side right, not desktop

bar boat: at foot, two phone, unless rest
  button position: sign boat, words "38° 58.212' N  76° 27.978' W", room "38° 58.212' N  176° 27.978' W", not phone, unless lost gone yet ais none cross blind
  button position-cross: sign cross, words "38° 58.640' N  76° 27.310' W", room "38° 58.212' N  176° 27.978' W", not phone, state chosen, when ais none cross blind
  button position-lost: sign warning, words "No position for 40 s", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when lost
  button position-gone: sign warning, words "No position for 3 min", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when gone
  button position-yet: sign boat, words "No position yet", room "38° 58.212' N  176° 27.978' W", ink soft, not phone, when yet
  button position-phone: lines "38° 58.212' N" "76° 27.978' W", room "176° 27.978' W", only phone, unless lost gone yet ais none cross blind
  button cross-phone: lines "38° 58.640' N" "76° 27.310' W", room "176° 27.978' W", only phone, state chosen, when ais none cross blind
  button lost-phone: lines "No position" "for 40 s", room "176° 27.978' W", ink warn, only phone, when lost
  button gone-phone: lines "No position" "for 3 min", room "176° 27.978' W", ink warn, only phone, when gone
  button yet-phone: lines "No position" "yet", room "176° 27.978' W", ink soft, only phone, when yet

  number speed: label "Speed", value "5.2", room "00.0", unit "kn", side center, unless lost gone yet ais none blind
  number speed-old: label "Speed", value "5.2", room "00.0", unit "kn", age "40 s", side center, when lost blind
  number speed-none: label "Speed", value "– –", room "00.0", unit "kn", ink soft, side center, when gone yet
  number depth: label "Depth", value "5.4", room "00.0", unit "m", side center, unless ais none
  number course: label "Course", value "327°", room "000°", side center, unless lost gone yet ais none blind
  number course-old: label "Course", value "327°", room "000°", age "40 s", side center, when lost blind
  number course-none: label "Course", value "– –", room "000°", ink soft, side center, when gone yet

  button connect: sign boat, words "Connect a GPS", side right, not phone, when ais none
  button connect-phone: lines "Connect" "a GPS", side right, only phone, when ais none
  button ships: sign ships, words "Closest 1.2 nm", more "14 ships", side right, only desktop, unless lost gone yet ais pass alarm silent none blind
  button ships-tablet: sign ships, words "1.2 nm", side right, only tablet, unless lost gone yet ais pass alarm silent none blind
  button ships-sign: sign ships, side right, only phone, unless pass alarm silent ais none
  button ships-pass: sign ships, words "Pass 0.3 nm", more "in 12 min", side right, when pass
  button ships-alarm: sign warning, words "Pass 0.1 nm", more "in 4 min", side right, state alarm, when alarm
  button ships-far: sign ships, words "14 ships", more "distance unknown", side right, not phone, when lost gone yet blind
  button ships-only: sign ships, words "14 ships", more "distance unknown", side right, when ais
  button ships-silent: sign ships, words "AIS lost", more "4 min", ink warn, side right, when silent

  button follow: sign boat, words "Follow", side right, state chosen, only desktop, unless ais none
  button follow-sign: sign boat, side right, state chosen, not desktop, unless ais none

hang over: under top, wide phone, unless rest
  strip old: sign warning, words "Old charts may be missing a danger", ink warn, end next, when warning two
  strip past: sign warning, words "Zoomed in ×2.0 past the survey", ink warn, when two
  strip cross: sign cross, words "Severn River", below "0.7 nm, 051° from the boat", when cross
  strip cross-blind: sign cross, words "Severn River", when blind
  strip lacks: sign warning, words "Parts of this chart are missing", ink warn, end next, when missing
  strip loads: sign chart, words "Downloading charts, 40 %", end next, when one

hang says: above boat, unless rest
  strip still-lost: sign warning, words "No position for 40 s", ink warn, when blind
  tag crosshairs: words "Crosshairs", when cross blind ais none

mark aim: at 560 440, when cross blind ais none

window charts: under chart chart-sign chart-phone, width 320, when choose
  row c-noaa: picture noaa, words "Charts on this device"
  row c-own: picture own, words "Chesapeake"
  row c-satellite: picture satellite, words "Satellite picture"
  row c-all: words "All charts"

float calm: at 430 700, two phone, calm, when rest
  button calm-position: sign boat, words "38° 58.212' N  76° 27.978' W", not phone
  button calm-phone: lines "38° 58.212' N" "76° 27.978' W", only phone
  number calm-time: label "Time", value "10:42", room "00:00", only phone phone-side android-side, not phone-clock phone-wide phone-plain
  number calm-speed: label "Speed", value "0.0", room "00.0", unit "kn"
  number calm-depth: label "Depth", value "5.4", room "00.0", unit "m"
hang calm-over: above calm, calm, when rest
  strip calm-old: sign warning, words "Old charts may be missing a danger", ink warn

moment open     "Under way, with a GPS and an AIS"
moment pass     "A ship will pass close"
moment alarm    "A ship comes too close"
moment silent   "No word from any ship for 4 minutes"
moment lost     "The position is lost for 40 seconds"   follow off, follow-sign off
moment gone     "The position is lost for 3 minutes"    follow off, follow-sign off
moment yet      "A GPS is set up, and has not found its position yet"  follow off, follow-sign off
moment ais      "An AIS, and no GPS"
moment none     "Nothing is connected"
moment warning  "A warning"
moment two      "Two warnings"
moment cross    "The crosshairs: C is held, or a finger moved the chart"  follow-sign rest
moment blind    "The crosshairs, while the position is lost"  follow off, follow-sign off
moment tiles    "An online chart loads"
moment load     "Charts download"
moment missing  "Parts of an online chart did not come"
moment one      "Only one chart, so no chart button. Charts download"
moment turned   "The chart is turned"
moment choose   "A press on the chart"   chart chosen, chart-sign chosen, chart-phone chosen, c-noaa chosen
moment low      "The battery is low"
moment charging "The battery charges"
moment rest     "Lookout rests"

show open on desktop tablet phone by day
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
show low on phone by night
show rest on desktop by day
devices open on phone phone-clock phone-wide phone-notch phone-plain android android-corner tablet phone-side android-side plain-side mac
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on desktop
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on tablet
compare foot: open cross pass alarm silent lost blind gone yet ais none rest on phone
compare top: open turned warning two cross choose on desktop
compare top: open tiles load missing one on desktop
compare top: open tiles load missing one on tablet
compare top: open turned warning two cross choose on phone
compare top: open low charging on phone
compare top: open low charging on phone-side
compare top: open tiles load missing one on phone
compare top: open two choose cross on phone-clock
compare top: two cross choose on phone-side
compare foot: cross alarm lost blind ais none rest on phone-side
draw top on desktop
draw boat on desktop
draw boat on desktop at lost
draw boat on tablet
draw top on phone
draw top-tab on phone
draw boat on phone
draw over on desktop at two
draw charts on desktop at choose
draw boat on desktop at cross
draw boat on phone at cross

table "The crosshairs" "What" "What the app does"
  "How they look" "The position turns to the color of what is on, with the sign of a cross, and the word Crosshairs stands on it. The same cross stands on the chart. Without all of these it is the boat"
  "With no GPS" "The boat bar has the position of the crosshairs all the time, and Connect a GPS at its right end"
  "With a GPS, on a computer" "Hold C and move the mouse. Let go, and it is the boat. C does nothing while a person writes in a field, and a window that loses the keys lets go too"
  "With a GPS, by finger" "Move the chart. The cross comes in the middle, and the bar has its position. 10 seconds after the last touch, or with a press on Follow, it is the boat"
  "The mouse leaves the chart" "The cross and its position stay where the mouse left the chart. Before the first move they are in the middle"
  "The row at the top" "It names what lies under the cross, and how far it is from the boat. The position stands only in the boat bar. With a mouse the row comes with C"
  "All other numbers" "Speed, depth, course, ships, and alarms stay those of the boat"
  "The position is lost" "The warning takes the place of the crosshairs at once. C or a finger brings them back, and the warning stands above them"
  "A press on the position" "It does what it does today, for the position that the bar shows"

table "When something is lost" "What" "What the app does"
  "The position" "The boat bar stays. A warning with the time stands in the place of the position, and never an old position. A position that a person took out of the bar comes back for that time"
  "Speed and course" "They come from the GPS too. They turn soft, with a clock and their age. After 2 minutes two dashes stand in their place"
  "Depth" "It goes on, as it does not need the GPS"
  "Follow" "It is off, and follows again by itself when the position is back"
  "The ships" "Their number stays. No distance is shown, as nobody knows it"

table "The edge of the screen" "Where" "What the app does"
  "Everywhere" "The chart and the color of a bar go to the edge of the glass. Buttons and words keep clear of the notch, the line at the foot, and the round corners. No corner cuts a button"
  "A phone upright" "While the chart is seen, the clock and the battery of the phone are hidden. Search and chart stand left of the notch, north and settings right of it, and the scale hangs below it, with our own clock left of it and our own battery right of it. On a page, such as Settings, the phone shows its own"
  "A hole near the corner" "The buttons begin right of it, and all else is the same"
  "A row below the bar" "The bar fills both sides of the scale, and the row comes below. No button moves. A list covers the scale while it is open"
  "No room beside the notch" "Each side needs 112. With less, as on an older iPhone, the clock stays, and the bar with the scale stands below it"
  "On its side" "Both bars go above and below the notch to the edge, and only the round corners keep the buttons away. Both ends are the same, so nothing moves when the phone is turned the other way"
  "One line or two" "From 710 points between the corners on, the boat bar has one line, as on a tablet. With less it has two, as on a phone"
  "A very narrow phone" "With no notch the button of the scale gives up to 12 of its width, and nothing else changes. All fits from 352 points on"
  "An iPhone with a home button" "The clock of the phone stays, and takes 20. The bar has no room for another one"
  "A tablet" "The clock stays. Nothing is in the way there, and it takes only 24"
  "A MacBook with a notch" "In full screen the chart bar stands beside the notch, and the scale left of it. macOS has no such full screen of its own, so Lookout would need one. In a window nothing changes"
  "At rest" "The chart fills the glass. The card goes to and fro only inside what the device leaves free"

table "Our own clock and battery" "What" "What the app does"
  "Where" "Only where Lookout hides those of the phone. They stand beside the scale, which stays in the middle"
  "The clock" "The time of the phone, with 12 or 24 hours as the phone has it, and without AM or PM. It is never the time of the GPS, and not UTC"
  "The battery" "The number is the percent that is left, and the part that is full is darker. It is always there"
  "It is low" "At 20 and less it has the color of a warning. Nothing else warns, as the phone does that itself"
  "It charges" "A bolt stands before the number. With 20 and less both are in the color of a warning"
  "The phone does not say it" "No battery, and its place stays free, so nothing moves"
  "The network" "No sign for it, as an app on an iPhone can't read the signal"
  "A press" "It does nothing"
  "At rest" "The time stands in the card of the boat. The battery is not there"

table "Warnings" "What" "What the app does"
  "Where" "Each hangs from the chart bar in a row of its own, so none hides another"
  "How long" "It can't be closed. It goes when its reason goes"
  "A press" "The one about old charts opens the page Charts"
  "An alarm of a ship" "Its banner stays as it is today, and is not in this file"

table "The boat bar" "What" "What the app does"
  "How many numbers" "As many as have room: speed, then depth, then course. An old one leaves first. Each keeps the room of its longest value"
  "A press" "Ships opens the list of the ships. The numbers are no buttons"
  "No room for Follow" "On a tablet and a phone it is a sign without its word"
  "Connect a GPS" "With no GPS it stands at the right end of the boat bar, also when nothing at all is connected. It opens Settings, Boat data"
  "At rest" "The chart bar goes. The boat bar becomes a card that goes slowly to and fro"

table "The chart bar" "What" "What the app does"
  "The chart" "Its button is there only with two or more charts to choose from"
  "The scale" "Its button is 184 wide for every scale, so minus and plus never move"
  "A phone" "Two fingers zoom, so it has no minus and no plus. Day, Dusk, and Night are in Settings"

table "What loads" "What" "What the app does"
  "When" "After half a second, so a short wait shows nothing. At the end it goes without a word"
  "An online chart" "The tiles that are still to come, such as 12 tiles, stand before the sign in the chart button, and count down. The line at its foot grows"
  "Charts download or get ready" "The share, such as 40 %, stands there, and the line grows. The page Charts says which chart it is"
  "Nobody knows the share" "No line. While the chart is only drawn, nothing shows"
  "Nothing moves" "The words come in the free place at the left, so the sign, the name, and each other button stay"
  "A tablet and a phone" "Only the line, as the button has no words there"
  "Parts are missing" "A warning hangs from the chart bar, and stays until they are there. With no network it says No network first"
  "Only one chart" "There is no chart button, so a row says it. A press opens the page Charts"

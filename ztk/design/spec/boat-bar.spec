# The two bars for idea B: the chart bar at the top, and the boat bar at the foot.
# The words are those of Marlowe in post 25586. All numbers are examples.

screen Two bars
  look  look.spec
  for   "The bar at the top is for the chart. The bar at the foot is for the boat, and is there as soon as a GPS or an AIS is set up."

# An inset is what the device takes at the edge of its screen: top, right, foot, left.
# The numbers are examples: the app asks the device for them.
size desktop         1280 800   mouse   "A window on a computer"
size tablet          820 1180   finger  "iPad": inset 24 0 20 0, device tablet
size phone           402 874    finger  "iPhone with an island": inset 62 0 34 0, device island
size phone-notch     390 844    finger  "iPhone with a notch": like phone, inset 47 0 34 0, device notch
size phone-plain     375 667    finger  "iPhone with a home button": like phone, inset 20 0 0 0, device none
size android         412 915    finger  "Android with a hole, and gestures": like phone, inset 48 0 24 0, device hole
size android-corner  360 780    finger  "Android with a hole in the corner, and three buttons": like phone, inset 36 0 48 0, device hole corner buttons
size phone-side      874 402    finger  "iPhone with an island, on its side": like tablet, inset 0 62 21 62, device island side
size android-side    915 412    finger  "Android with a hole, on its side": like tablet, inset 24 0 24 48, device hole side
size plain-side      667 375    finger  "iPhone with a home button, on its side": like phone
size mac             1512 982   mouse   "MacBook with a notch, full screen": like desktop, inset 32 0 0 0, device mac

bar top: at top, unless rest
  button search: sign search, words "Go to a place", ink soft, text sub, not phone
  button search-sign: sign search, only phone
  button chart-phone: sign chart, only phone
  button less: sign minus, side center, not phone
  button scale: words "Harbor", more "1:25,000", side center, width 184
  button closer: sign plus, side center, not phone
  button chart: sign chart, words "Charts on this device", side right, only desktop
  button chart-sign: sign chart, side right, only tablet
  button north: sign north, side right, unless turned
  button north-turned: sign turned, side right, when turned
  button colors: sign day, words "Day", side right, not phone
  button settings: sign settings, words "Settings", side right, only desktop
  button settings-sign: sign settings, side right, not desktop

bar boat: at foot, two phone, unless none rest
  button position: sign boat, words "38° 58.212' N  76° 27.978' W", room "38° 58.212' N  176° 27.978' W", not phone, unless lost gone yet ais
  button position-lost: sign warning, words "No position for 40 s", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when lost
  button position-gone: sign warning, words "No position for 3 min", room "38° 58.212' N  176° 27.978' W", ink warn, not phone, when gone
  button position-yet: sign boat, words "No position yet", room "38° 58.212' N  176° 27.978' W", ink soft, not phone, when yet
  button position-phone: lines "38° 58.212' N" "76° 27.978' W", room "176° 27.978' W", only phone, unless lost gone yet ais
  button lost-phone: lines "No position" "for 40 s", room "176° 27.978' W", ink warn, only phone, when lost
  button gone-phone: lines "No position" "for 3 min", room "176° 27.978' W", ink warn, only phone, when gone
  button yet-phone: lines "No position" "yet", room "176° 27.978' W", ink soft, only phone, when yet
  button connect: sign boat, words "Connect a GPS", not phone, when ais
  button connect-phone: lines "Connect" "a GPS", only phone, when ais

  number speed: label "Speed", value "5.2", room "00.0", unit "kn", side center, unless lost gone yet ais
  number speed-old: label "Speed", value "5.2", room "00.0", unit "kn", age "40 s", side center, when lost
  number speed-none: label "Speed", value "– –", room "00.0", unit "kn", ink soft, side center, when gone yet
  number depth: label "Depth", value "5.4", room "00.0", unit "m", side center, unless ais
  number course: label "Course", value "327°", room "000°", side center, unless lost gone yet ais
  number course-old: label "Course", value "327°", room "000°", age "40 s", side center, when lost
  number course-none: label "Course", value "– –", room "000°", ink soft, side center, when gone yet

  button ships: sign ships, words "Closest 1.2 nm", more "14 ships", side right, only desktop, unless lost gone yet ais pass alarm silent
  button ships-tablet: sign ships, words "1.2 nm", side right, only tablet, unless lost gone yet ais pass alarm silent
  button ships-sign: sign ships, side right, only phone, unless pass alarm silent ais
  button ships-pass: sign ships, words "Pass 0.3 nm", more "in 12 min", side right, when pass
  button ships-alarm: sign warning, words "Pass 0.1 nm", more "in 4 min", side right, state alarm, when alarm
  button ships-far: sign ships, words "14 ships", more "distance unknown", side right, not phone, when lost gone yet
  button ships-only: sign ships, words "14 ships", more "distance unknown", side right, when ais
  button ships-silent: sign ships, words "AIS lost", more "4 min", ink warn, side right, when silent

  button follow: sign boat, words "Follow", side right, state chosen, only desktop, unless ais
  button follow-sign: sign boat, side right, state chosen, not desktop, unless ais

hang over: under top, wide phone, unless rest
  strip old: sign warning, words "Old charts may be missing a danger", ink warn, end next, when warning two
  strip past: sign warning, words "Zoomed in ×2.0 past the survey", ink warn, when two
  strip cross: sign cross, words "Severn River", below "38° 58.640' N  76° 27.310' W, 0.7 nm, 051°", when cross

window charts: under chart chart-sign chart-phone, width 320, when choose
  row c-noaa: picture noaa, words "Charts on this device"
  row c-own: picture own, words "Chesapeake"
  row c-satellite: picture satellite, words "Satellite picture"
  row c-all: words "All charts"

float gps: at foot right, when none
  button gps-connect: sign boat, words "Connect a GPS"
  button gps-close: sign close

float calm: at 430 700, two phone, calm, when rest
  button calm-position: sign boat, words "38° 58.212' N  76° 27.978' W", not phone
  button calm-phone: lines "38° 58.212' N" "76° 27.978' W", only phone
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
moment cross    "The chart was moved by hand, and the cross shows"  follow rest, follow-sign rest
moment turned   "The chart is turned"
moment choose   "A press on the chart"   chart chosen, chart-sign chosen, chart-phone chosen, c-noaa chosen
moment rest     "Lookout rests"

show open on desktop tablet phone by day
show lost on desktop by day
show two on phone by day
show cross on tablet by day
show open on phone by night
show choose on phone by day
show rest on tablet phone by night
show rest on desktop by day
devices open on phone phone-notch phone-plain android android-corner tablet phone-side android-side plain-side mac
compare foot: open pass alarm silent lost gone yet ais none rest on desktop
compare foot: open pass alarm silent lost gone yet ais none rest on tablet
compare foot: open pass alarm silent lost gone yet ais none rest on phone
compare top: open turned warning two cross choose on desktop
compare top: open turned warning two cross choose on phone
compare top: two cross choose on phone-side
compare foot: alarm lost ais none rest on phone-side
draw top on desktop
draw boat on desktop
draw boat on desktop at lost
draw boat on tablet
draw top on phone
draw boat on phone
draw over on desktop at two
draw charts on desktop at choose
draw gps on desktop at none

table "When something is lost" "What" "What the app does"
  "The position" "The boat bar stays. A warning with the time stands in the place of the position, and never an old position. A position that a person took out of the bar comes back for that time"
  "Speed and course" "They come from the GPS too. They turn soft, with a clock and their age. After 2 minutes two dashes stand in their place"
  "Depth" "It goes on, as it does not need the GPS"
  "Follow" "It is off, and follows again by itself when the position is back"
  "The ships" "Their number stays. No distance is shown, as nobody knows it"

table "The edge of the screen" "Where" "What the app does"
  "Everywhere" "The color of a bar goes to the edge of the glass, and its buttons and words stay inside what the device leaves free. The chart goes behind all of it"
  "An island, a notch, or a hole" "The chart bar begins at the edge, and its buttons stand below the clock. Nothing stands beside the island"
  "The line or the buttons at the foot" "The boat bar goes down to the edge, and its buttons stand above"
  "On its side" "Each side keeps free what the device asks for. An iPhone asks for the same at both sides, so nothing moves when it is turned the other way"
  "One line or two" "From 710 free points on, the boat bar has one line, as on a tablet. With less it has two, as on a phone. A phone on its side can have either"
  "A very narrow phone" "The button of the scale gives up to 12 of its width, and nothing else changes. All fits from 352 points on"
  "A MacBook with a notch" "In full screen macOS puts the app below the notch, and the strip beside it is black. In a window nothing changes"
  "At rest" "The chart fills the glass. The card goes to and fro only inside what the device leaves free"

table "Warnings" "What" "What the app does"
  "Where" "Each hangs from the chart bar in a row of its own, so none hides another"
  "How long" "It can't be closed. It goes when its reason goes"
  "A press" "The one about old charts opens the page Charts"
  "An alarm of a ship" "Its banner stays as it is today, and is not in this file"

table "The boat bar" "What" "What the app does"
  "How many numbers" "As many as have room: speed, then depth, then course. An old one leaves first. Each keeps the room of its longest value"
  "A press" "Ships opens the list of the ships. The numbers are no buttons"
  "No room for Follow" "On a tablet and a phone it is a sign without its word"
  "Connect a GPS" "With nothing connected it floats at the right foot. After a press on its cross it is only in Settings, Boat data"
  "At rest" "The chart bar goes. The boat bar becomes a card that goes slowly to and fro"

table "The chart bar" "What" "What the app does"
  "The chart" "Its button is there only with two or more charts to choose from"
  "The scale" "Its button is 184 wide for every scale, so minus and plus never move"
  "A phone" "Two fingers zoom, so it has no minus and no plus. Day, Dusk, and Night are in Settings"
  "The cross" "Its place hangs from the chart bar, as a hand covers the foot. With a mouse the same row has the place of the pointer"

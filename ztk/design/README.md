# The design of the screens

This is step 4 of [the plan](../PLAN.md): how the chart screen and its panels look on a phone, a tablet, and a computer, by day and at night. The widgets are real widgets of ztk. The chart is a picture that tile57 made from the cell US5MD1MC. The boat, the vessels, and all numbers are made up, and nothing moves.

| | Day | Night |
|---|---|---|
| Phone | [chart](pictures/phone-day.webp), [alarm and old depth](pictures/phone-day-alarm-old-depth.webp), [chart moved](pictures/phone-day-moved.webp), [no depth](pictures/phone-day-no-depth.webp) | [chart](pictures/phone-night.webp), [alarm and old depth](pictures/phone-night-alarm-old-depth.webp), [chart moved](pictures/phone-night-moved.webp), [no depth](pictures/phone-night-no-depth.webp) |
| Tablet | [chart](pictures/tablet-day.webp), [alarm and old depth](pictures/tablet-day-alarm-old-depth.webp) | [chart](pictures/tablet-night.webp), [alarm and old depth](pictures/tablet-night-alarm-old-depth.webp) |
| Computer | [chart](pictures/computer-day.webp), [alarm and old depth](pictures/computer-day-alarm-old-depth.webp) | [chart](pictures/computer-night.webp), [alarm and old depth](pictures/computer-night-alarm-old-depth.webp) |

## The panels

| | Day | Night |
|---|---|---|
| Settings, the sections | [phone](pictures/phone-day-settings.webp) | [phone](pictures/phone-night-settings.webp) |
| Settings, the depths | [phone](pictures/phone-day-depths.webp), [tablet](pictures/tablet-day-depths.webp), [computer](pictures/computer-day-depths.webp) | [phone](pictures/phone-night-depths.webp), [tablet](pictures/tablet-night-depths.webp), [computer](pictures/computer-night-depths.webp) |
| Charts | [phone](pictures/phone-day-charts.webp), [tablet](pictures/tablet-day-charts.webp), [computer](pictures/computer-day-charts.webp) | [phone](pictures/phone-night-charts.webp), [tablet](pictures/tablet-night-charts.webp), [computer](pictures/computer-night-charts.webp) |
| A vessel in alarm | [phone](pictures/phone-day-vessel.webp), [tablet](pictures/tablet-day-vessel.webp), [computer](pictures/computer-day-vessel.webp) | [phone](pictures/phone-night-vessel.webp), [tablet](pictures/tablet-night-vessel.webp), [computer](pictures/computer-night-vessel.webp) |
| The report of an object | [phone](pictures/phone-day-object.webp), [tablet](pictures/tablet-day-object.webp), [computer](pictures/computer-day-object.webp) | [phone](pictures/phone-night-object.webp), [tablet](pictures/tablet-night-object.webp), [computer](pictures/computer-night-object.webp) |
| Settings, display | [phone](pictures/phone-day-display.webp) | [phone](pictures/phone-night-display.webp) |
| Settings, text | [phone](pictures/phone-day-text.webp) | [phone](pictures/phone-night-text.webp) |
| Settings, vessels | [phone](pictures/phone-day-vesselpage.webp) | [phone](pictures/phone-night-vesselpage.webp) |
| Settings, alarms | [phone](pictures/phone-day-alarms.webp), [tablet](pictures/tablet-day-alarms.webp), [computer](pictures/computer-day-alarms.webp) | [phone](pictures/phone-night-alarms.webp) |
| Settings, connections | [phone](pictures/phone-day-connections.webp) | [phone](pictures/phone-night-connections.webp) |
| Settings, plugins | [phone](pictures/phone-day-plugins.webp) | [phone](pictures/phone-night-plugins.webp) |
| Settings, advanced | [phone](pictures/phone-day-advanced.webp) | [phone](pictures/phone-night-advanced.webp) |
| All vessels | [phone](pictures/phone-day-vessels.webp), [tablet](pictures/tablet-day-vessels.webp), [computer](pictures/computer-day-vessels.webp) | [phone](pictures/phone-night-vessels.webp) |
| First start, 1: welcome | [phone](pictures/phone-day-welcome.webp) | [phone](pictures/phone-night-welcome.webp) |
| First start, 2: the charts | [phone](pictures/phone-day-source.webp) | [phone](pictures/phone-night-source.webp) |
| First start, 3: the depths | [phone](pictures/phone-day-setup.webp), [tablet](pictures/tablet-day-setup.webp), [computer](pictures/computer-day-setup.webp) | [phone](pictures/phone-night-setup.webp) |
| First start: the waters of NOAA | [phone](pictures/phone-day-waters.webp), [tablet](pictures/tablet-day-waters.webp), [computer](pictures/computer-day-waters.webp) | [phone](pictures/phone-night-waters.webp) |
| First start: the rules of the charts | [phone](pictures/phone-day-terms.webp) | [phone](pictures/phone-night-terms.webp) |
| First start, 4: the download | [phone](pictures/phone-day-ready.webp) | [phone](pictures/phone-night-ready.webp) |
| Before a plugin is installed | [phone](pictures/phone-day-consent.webp) | [phone](pictures/phone-night-consent.webp) |
| Go to a place | [phone](pictures/phone-day-search.webp), [tablet](pictures/tablet-day-search.webp), [computer](pictures/computer-day-search.webp) | [phone](pictures/phone-night-search.webp) |
| A marker | [phone](pictures/phone-day-marker.webp), [tablet](pictures/tablet-day-marker.webp), [computer](pictures/computer-day-marker.webp) | [phone](pictures/phone-night-marker.webp) |

- **The numbers of the boat stay on the screen** on a tablet and a computer, and the boat itself too. On a phone, the settings and the charts cover them, and a vessel or an object does not.
- **A depth has minus and plus,** so nobody types on a boat that moves.
- **The page says what the chart really draws.** This chart has depth lines only at 1.8, 3.6, 5.4, and 9.1 m. So a safety line of 2 m is drawn at 3.6 m, and the row says that.
- **A file that does not open has its name and the reason.**
- **The report says a light in words first,** and then as the chart writes it. The facts of Buoy 5 are from the cell. The chart sets, the download, and "2 more here" are made up.
- **The list of vessels starts with the one that passes closest,** and says how close and when. A vessel in alarm has the octagon. pages.tcl works out the numbers from the places and speeds on the chart.
- **A state has a word and a sign with its own shape:** a dot, a cross, or a ring.
- **The first start asks for the draft and the room below the keel,** and the depths come from them. The chart opens before the download is complete.
- On a wide screen, a card stands beside its object. On a phone it is a sheet above the numbers.

## Signs that work without color

- **An old value** has a clock with its age beside its name, thin digits, and a dashed line below them. When it is too old to use, dashes replace the number, and the age stays. After how many seconds a value is old, and when it goes away, is open.
- **An alarm** has an octagon with an exclamation mark. The same octagon is around the vessel on the chart, so the banner and the vessel belong together.

## Decided by Jeremy, 2026-12-23

- The depth numbers of the chart show at first, with a switch in the settings.
- A tap on open water opens the report. A mouse click does not.
- The settings with the depths, the charts, a vessel, and the report of an object.
- The list of vessels, the first start with its three steps, and the other pages of the settings.
- The waters of NOAA, the rules of the charts, the download, the question before a plugin, "Go to", and a marker.
- The two signs above, for an old value and for an alarm.

## Make the pictures again

`./pictures.sh US5MD1MC.000 FOLDER` writes them as PNG files in about 20 seconds. `chart.tcl` is the chart screen, `panels.tcl` has the panels, `pages.tcl` has the other pages and the first start, and `views.py` has the part of the chart for each device. The pictures here are the same as WebP, made with ztk 1.0.0-beta.28 and tile57 0.4.0.

The script stops when a text of a panel lies on another text or on a control, and when an icon is lost.

The regions of NOAA come from src/noaa.zig, and the coast from vendor/gshhg. The number of charts, the size, and the time of the download are made up. The plugin Tide Clock is made up too.

## Not checked

Sunlight, wet hands, and a real device. The light descriptions and the depth numbers overlap on a phone. That is the drawing of the chart in tile57, and not this screen.

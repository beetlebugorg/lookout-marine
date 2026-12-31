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

- **The numbers of the boat stay on the screen** on a tablet and a computer, and the boat itself too. On a phone, the settings and the charts cover them, and a vessel or an object does not.
- **A depth has minus and plus,** so nobody types on a boat that moves.
- **The page says what the chart really draws.** This chart has depth lines only at 1.8, 3.6, 5.4, and 9.1 m. So a safety line of 2 m is drawn at 3.6 m, and the row says that.
- **A file that does not open has its name and the reason.**
- **The report says a light in words first,** and then as the chart writes it. The facts of Buoy 5 are from the cell. The chart sets, the download, and "2 more here" are made up.
- On a wide screen, a card stands beside its object. On a phone it is a sheet above the numbers.

## Signs that work without color

- **An old value** has a clock with its age beside its name, thin digits, and a dashed line below them. When it is too old to use, dashes replace the number, and the age stays. After how many seconds a value is old, and when it goes away, is open.
- **An alarm** has an octagon with an exclamation mark. The same octagon is around the vessel on the chart, so the banner and the vessel belong together.

## Decided by Jeremy, 2026-12-23

- The depth numbers of the chart show at first, with a switch in the settings.
- A tap on open water opens the report. A mouse click does not.
- The two signs above, for an old value and for an alarm.

## Make the pictures again

`./pictures.sh US5MD1MC.000 FOLDER` writes them as PNG files in about 20 seconds. `chart.tcl` is the chart screen, `panels.tcl` has the panels, and `views.tcl` has the part of the chart for each device. The pictures here are the same as WebP, made with ztk 1.0.0-beta.28 and tile57 0.4.0.

## Make the pictures of the real app

The pictures above are the design, drawn before the app. These two scripts take pictures of the app itself, with the made-up boat of the tests. Run them in `ztk/`:

- `QUIET=100 ZTK_SCALE=2 test/core/boat.sh zig-out/bin/lookout design/shots.tcl CHART.pmtiles FOLDER` writes six pictures for the website, the README, and the guide: `lookout-laptop-day.png`, and the same for `panel` (the 7-inch screen of a Raspberry Pi) and `phone`, each by day and by night. All show the Severn River off Annapolis at 1:20,000. It takes 20 seconds.
- `MOVE=1 QUIET=100 test/core/boat.sh zig-out/bin/lookout design/parts.tcl CHART.pmtiles FOLDER` writes the window with a number at each part: an SVG for the website, the same as a PNG for the book, and the list of the parts.

`CHART.pmtiles` is the cell US5MD1MC, made by the tile57 of the pin. A chart that an older tile57 made shows the sign "Old charts may be missing a danger" in each picture.

## Not checked

Sunlight, wet hands, and a real device. The light descriptions and the depth numbers overlap on a phone. That is the drawing of the chart in tile57, and not this screen.

## The pictures of the guide

`guide.sh` takes them with the real app, a made-up boat, and made-up ships, and with no window. Each one is the whole window, in one of two sizes: `desktop`, or `phone` for small screens. Only `chart-tall`, for the top of the first page, is taller, and `device-tablet` has the size of a tablet. The count of new editions in `new-editions` is made up too.

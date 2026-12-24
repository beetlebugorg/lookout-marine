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

## Marks and routes

The design for [lookout-marine#58](https://github.com/beetlebugorg/lookout-marine/issues/58) and [lookout-marine#55](https://github.com/beetlebugorg/lookout-marine/issues/55). The phone has 360 points here. All marks and routes are made up.

| | Day | Night |
|---|---|---|
| The marks | [phone](pictures/narrow-day-marks.webp), [computer](pictures/computer-day-marks.webp) | [phone](pictures/narrow-night-marks.webp), [computer](pictures/computer-night-marks.webp) |
| One mark | [phone](pictures/narrow-day-mark.webp), [computer](pictures/computer-day-mark.webp) | [phone](pictures/narrow-night-mark.webp), [computer](pictures/computer-night-mark.webp) |
| A mark, to change | [phone](pictures/narrow-day-markedit.webp), [computer](pictures/computer-day-markedit.webp) | [phone](pictures/narrow-night-markedit.webp), [computer](pictures/computer-night-markedit.webp) |
| The routes | [phone](pictures/narrow-day-routes.webp), [computer](pictures/computer-day-routes.webp) | [phone](pictures/narrow-night-routes.webp), [computer](pictures/computer-night-routes.webp) |
| A new route | [phone](pictures/narrow-day-newroute.webp), [computer](pictures/computer-day-newroute.webp) | [phone](pictures/narrow-night-newroute.webp), [computer](pictures/computer-night-newroute.webp) |
| A route, to change | [phone](pictures/narrow-day-route.webp), [computer](pictures/computer-day-route.webp) | [phone](pictures/narrow-night-route.webp), [computer](pictures/computer-night-route.webp) |
| The active route | [phone](pictures/narrow-day-active.webp), [computer](pictures/computer-day-active.webp) | [phone](pictures/narrow-night-active.webp), [computer](pictures/computer-night-active.webp) |

- **One new button, "Places",** opens the marks, the routes, and the tracks. The nearest mark comes first, with its distance and its course from the boat.
- **A mark is a pin with a sign.** The point of the pin is the place. The sign says what it is, so the color is not needed.
- **There is no red and no green for a mark,** because those belong to the buoys and the lights.
- **A finger does not hide the point that it moves.** The picked point of a route has a handle 78 points below it, and the finger moves the handle. A mark moves in the same way after a long press.
- **A mistake costs nothing.** Undo takes back each step, so the app asks no question before it removes a point.
- **A plus in the middle of a leg** puts a new point there.
- **A new route needs one thumb:** the chart moves below the cross, and one large button adds the point. A long press on the chart adds one too, and on a computer a click.
- **The panel says that nobody checked the route against the depths.** That line stays until the app can check it.

- **The active route looks different without color too:** a heavy dotted line, and a ring around the next point. Each other route is a plain line.
- **The colors are those of S-52:** `PLRTE` (red) for the active route and `APLRT` (orange) for each other one, by day and at night. The shape of each sign is ours, because S-52 names the signs and does not show them in the parts that we have.

**Not decided:** whether the lines at night are bright enough on a real screen in the dark. S-52 has them this dark on purpose. A lighter line is a choice against S-52.

## Signs that work without color

- **An old value** has a clock with its age beside its name, thin digits, and a dashed line below them. When it is too old to use, dashes replace the number, and the age stays. After how many seconds a value is old, and when it goes away, is open.
- **An alarm** has an octagon with an exclamation mark. The same octagon is around the vessel on the chart, so the banner and the vessel belong together.

## Decided by Jeremy, 2026-12-23

- The depth numbers of the chart show at first, with a switch in the settings.
- A tap on open water opens the report. A mouse click does not.
- The two signs above, for an old value and for an alarm.

## Make the pictures again

`./pictures.sh US5MD1MC.000 FOLDER` writes them as PNG files in about 20 seconds. `chart.tcl` is the chart screen, `panels.tcl` has the panels, and `views.py` has the part of the chart for each device. The pictures here are the same as WebP, made with ztk 1.0.0-beta.28 and tile57 0.4.0.

## Not checked

Sunlight, wet hands, and a real device. The light descriptions and the depth numbers overlap on a phone. That is the drawing of the chart in tile57, and not this screen.

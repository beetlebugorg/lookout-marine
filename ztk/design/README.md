# The design of the chart screen

This is step 4 of [the plan](../PLAN.md): how the chart screen looks on a phone, a tablet, and a computer, by day and at night. The widgets are real widgets of ztk. The chart is a picture that tile57 made from the cell US5MD1MC. The boat, the vessels, and all numbers are made up, and nothing moves.

| | Day | Night |
|---|---|---|
| Phone | [chart](pictures/phone-day.webp), [alarm and old depth](pictures/phone-day-alarm-old-depth.webp), [chart moved](pictures/phone-day-moved.webp), [no depth](pictures/phone-day-no-depth.webp) | [chart](pictures/phone-night.webp), [alarm and old depth](pictures/phone-night-alarm-old-depth.webp), [chart moved](pictures/phone-night-moved.webp), [no depth](pictures/phone-night-no-depth.webp) |
| Tablet | [chart](pictures/tablet-day.webp), [alarm and old depth](pictures/tablet-day-alarm-old-depth.webp) | [chart](pictures/tablet-night.webp), [alarm and old depth](pictures/tablet-night-alarm-old-depth.webp) |
| Computer | [chart](pictures/computer-day.webp), [alarm and old depth](pictures/computer-day-alarm-old-depth.webp) | [chart](pictures/computer-night.webp), [alarm and old depth](pictures/computer-night-alarm-old-depth.webp) |

## Signs that work without color

- **An old value** has a clock with its age beside its name, thin digits, and a dashed line below them. When it is too old to use, dashes replace the number, and the age stays. After how many seconds a value is old, and when it goes away, is open.
- **An alarm** has an octagon with an exclamation mark. The same octagon is around the vessel on the chart, so the banner and the vessel belong together.

## Decided by Jeremy, 2026-12-23

- The depth numbers of the chart show at first, with a switch in the settings.
- A tap on open water opens the report. A mouse click does not.
- The two signs above, for an old value and for an alarm.

## Make the pictures again

`./pictures.sh US5MD1MC.000 FOLDER` writes them as PNG files in about 15 seconds. `chart.tcl` is the design, and `views.py` has the part of the chart for each device. The pictures here are the same as WebP, made with ztk 1.0.0-beta.28 and tile57 0.4.0.

## Not checked

Sunlight, wet hands, and a real device. The light descriptions and the depth numbers overlap on a phone. That is the drawing of the chart in tile57, and not this screen.

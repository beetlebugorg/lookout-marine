---
id: ais-traffic
title: AIS traffic
sidebar_position: 9
---

# AIS traffic

Lookout shows every vessel that your AIS receiver hears, and raises an alarm for one
that will pass close. It needs a [connection](instrument-connections.md) that has
AIS.

A vessel without AIS, or with its AIS off, is not on the chart.

## Reading the target symbols

A vessel is a magenta triangle, pointing where it is heading. A target that
reports no heading is pointed along its course over ground instead, and one
that reports neither is left pointing north.

Two lines run out of the triangle, the same pair as on
[your own boat](your-boat.md#reading-the-boat-the-heading-line-and-the-course-line).

- **The heading line** is solid and short. It is where the vessel's bow points.
  A target that has not reported a heading flies no heading line.
- **The course vector** is dashed and reaches as far as the vessel will travel
  in the time you set. A vessel under about 0.4 knots flies no vector, so a
  ship at anchor is a bare triangle.

## Reading a target's details

Rest the pointer on a vessel, and its data shows beside it. Click it, or tap it with a
finger, and a card stays open. The card follows the vessel.

| Row | What it is |
|---|---|
| Speed | Over ground, in knots. |
| Course | Over ground, in degrees true. |
| Heading | Where the bow points. Missing when the vessel does not send it. |
| Passes at | How close it will pass. |
| Passes in | How long until then. |
| Last report | How old this data is. |

The two rows about the pass need the position of your own boat. They go when the
vessel is past its nearest point.

## Reading the aids to navigation

An aid to navigation broadcasts its own position, and draws as a diamond rather
than a triangle.

- **A filled diamond** is a real mark: a buoy or a beacon with a transmitter on
  it.
- **A broken diamond** is a virtual mark. A shore station is broadcasting the
  aid and there is nothing in the water. Do not expect to sight anything there,
  by day or by night.

An aid flies no heading line and no vector, and never has a CPA. Its card gives
the MMSI, the kind of mark, whether it is virtual, and whether it says it is on
station.

An aid that reports itself **off position** is amber on the
chart. The mark has moved off the
position the chart gives it. Do not take a fix from it until you can see where
it now is.

## Listing the vessels around you

Choose **Vessels around you** in the menu. On a small screen, it is under **More**.

![The list of the vessels around you](../img/vessels.webp)

Each row has the name, the distance, the bearing, and the speed. It also says how close the
vessel passes and when. Press a button at the top to sort by it, and press it again to
turn the order around. The closest pass is first at the start.

A vessel in the collision alarm stays at the top, with the word **Alarm** in red.
Press a row to see that vessel on the chart. The chart then stops following your
boat.

## Setting the collision alarm

Lookout works out for each vessel, once a second, how close it will pass and when. Two
limits on the page **Alarms** decide when that is an alarm.

![The page Alarms](../img/settings-alarms.webp)

- **Closest approach (CPA).** Alarm when a vessel passes closer than this. It starts
  at half a nautical mile, and goes from 0.05 to 5.
- **Time to closest approach (TCPA).** Alarm only when the pass is this soon. It starts
  at 10 minutes, and goes from 1 to 60.
- **Collision alarm.** Off silences the tone and takes the red color away.

Both limits must be true at once. A ship that passes 50 meters away in an hour is no
alarm yet. A vessel that is past its nearest point is none either.

## Answering a collision alarm

![A collision alarm for a vessel that passes close](../img/alarm.webp)

- The vessel turns red on the chart.
- A red banner names it. With more than two, the banner has a count.
- A tone sounds at once, and again every ten seconds.

Look around, and act. Then press **OK** to end the tone. The same vessel can raise a new
alarm when it has left the limits and comes back.

:::warning Keep a lookout
Do not leave the screen and expect to be called. The tone comes out of the speaker of
your device, and can be too quiet to hear. If the device has no sound, the banner says
**This computer makes no sound.** Lookout must run, and needs your position and AIS.
:::

Without a position of your own, no alarm can come. The vessels still show.

## Setting how far the course vectors reach

![The page Vessels](../img/settings-vessels.webp)

**Course vectors**, on the page **Vessels**, is how many minutes ahead each
vessel's dashed line is drawn. Six minutes is the start, and it takes 1 to 24. A
longer vector shows which ships are converging on you. A shorter one keeps a
crowded harbor readable. It changes the vessels' lines only, not your own
boat's.

## Hiding the targets that are not moving

**Hide targets under**, on the same page, leaves out any vessel
slower than the speed you give. It starts at zero, which shows everything,
moored ships included, and takes up to 5 knots.

A limit of half a knot leaves out moored and anchored vessels and keeps the ones
under way. Aids to navigation are never hidden by it.

## Dropping a target that has stopped reporting

A vessel that has not been heard for three minutes comes off the chart and out
of the list. It comes back the moment it reports again.

An aid to navigation transmits about every three minutes, so the same rule would
take a mark off that is sitting exactly where it should be. An aid is given ten
minutes instead.

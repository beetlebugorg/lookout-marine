---
id: ais-traffic
title: AIS traffic
sidebar_position: 9
---

# AIS traffic

Lookout shows every ship that your AIS receiver hears, and raises an alarm for one
that will pass close. It needs a [connection](instrument-connections.md) that has
AIS.

A ship without AIS, or with its AIS off, is not on the chart.

## Reading the symbols of the ships

A ship is a magenta triangle, pointing where it is heading. A ship that
reports no heading is pointed along its course over ground instead, and one
that reports neither is left pointing north.

Two lines run out of the triangle, the same pair as on
[your own boat](your-boat.md#reading-the-boat-the-heading-line-and-the-course-line).

- **The heading line** is solid and short. It is where the ship's bow points.
  A ship that has not reported a heading flies no heading line.
- **The course line** is dashed and reaches as far as the ship will travel
  in the time you set. A ship under about 0.4 knots flies no course line, so a
  ship at anchor is a bare triangle.

**A red circle with a cross in it is somebody in need:** a person in the water, a life
raft, or an emergency beacon. It is larger than a ship, it stands at the top of the
list, and no setting hides it. When the beacon falls silent, its last place stays on the
chart for ten minutes. **Its first signal sounds the alarm,** near or far, and the switch of
the collision alarm does not stop it. A beacon in a test shows
"only a test" and makes no sound.

## Reading the data of a ship

Rest the pointer on a ship, and its data shows beside it. Click it, or tap it with a
finger, and a card stays open. The card follows the ship.

| Row | What it is |
|---|---|
| Speed | Over ground, in knots. |
| Course | Over ground, in degrees true. |
| Heading | Where the bow points. Missing when the ship does not send it. |
| Passes at | How close it will pass. |
| Passes in | How long until then. |
| Pass | Why it has no distance: the ship moves away, keeps its distance, or its pass is unknown. |
| Last report | How long since the ship last sent its position. |

The two rows about the pass need the position and the course of your own boat. When
your boat moves and its course is missing, the chart shows "No own course: no collision
alarm". When the ship is past its nearest point, the card shows "moves away" in their
place. A ship that is under way and sends no course has an unknown pass, and never
"moves away".

## Reading the aids to navigation

An aid to navigation broadcasts its own position, and draws as a diamond rather
than a triangle.

- **A filled diamond** is a real mark: a buoy or a beacon with a transmitter on
  it.
- **A broken diamond** is a virtual mark. A shore station is broadcasting the
  aid and there is nothing in the water. Do not expect to sight anything there,
  by day or by night.

An aid flies no heading line and no course line, and never has a CPA. Its card gives
the MMSI, the kind of mark, whether it is virtual, and whether it is on station.

An aid that reports itself **off position** is amber on the
chart. The mark has moved off the
position the chart gives it. Do not take a fix from it until you can see where
it now is.

## Listing the ships around you

Press the ships in the bar. The list is also in **Settings**, on the page **Ships**.

![The list of the ships around you](../img/ships.webp)

Each row has the name of the ship, how close it passes and when, its bearing, and its
speed. The distance is at the right side. Press a button at the top to sort by it, and
press it again to turn the order around. The closest pass is first at the start.

When nobody can work out how close a ship passes, its row shows "Pass not known". It
stands above the ships that move away. A ship with no name has its number, the MMSI, in
place of it, and so have two ships with the same name.

A ship in the collision alarm stays at the top, with the word **Alarm** in red.
Press a row to see that ship on the chart. The chart then stops following your
boat.

## Setting the collision alarm

Lookout works out for each ship, once a second, how close it will pass and when. Two
limits on the page **Alarms** decide when that is an alarm.

![The page Alarms](../img/settings-alarms.webp)

- **Collision alarm.** Off silences the tone and takes the red color away.
- **Closer than.** Alarm when a ship passes closer than this. That distance is the closest
  approach (CPA). It starts at half a nautical mile, and goes from 0.05 to 5.
- **Sooner than.** Alarm only when the pass is this soon (TCPA). It starts at 10 minutes,
  and goes from 1 to 60.

The distance is true only while both keep their course and speed. It goes from one GPS to
the other, and not from hull to hull. A large ship is some hundred meters long.

Both limits must be true at once. A ship that passes 50 meters away in an hour is no
alarm yet. A ship that is past its nearest point is none either.

When a ship moves and sends no course over the ground, Lookout takes its way from its
heading. When both are missing there is no nearest point, and Lookout sounds the alarm
when the ship itself is closer than your limit.

## Answering a collision alarm

![A collision alarm for a ship that passes close](../img/alarm.webp)

- The ship turns red on the chart.
- A red banner names it. With more than two, the banner has a count.
- A tone sounds at once, and again every ten seconds.

Look around, and act by the rules of the road. AIS can be wrong, and small boats often have
none. Then press **OK** to end the tone.

To see where the ship is, touch the words of the banner. The chart then shows the ship and
your boat together. That does not end the tone. **Back to boat** takes the chart back. A
banner with no arrow beside **OK** has no place to show.

When you do not answer and the danger ends, the banner stays, so that you learn of it
later. It shows when the ship **was clear**, and from when to when it was close. It is not
red, and two low notes sound every 30 seconds until you press **OK**.

The same ship sounds again when it was clear of you for half a minute and comes back.

:::warning Keep a lookout
Do not leave the screen and expect to be called. The tone comes out of the speaker of
your device, and can be too quiet to hear. If the device has no sound, the banner shows
**This device makes no sound.** Lookout must run, and needs your position and AIS.
:::

Without a position of your own, no collision alarm can come. The ships still show. When
the position stops for half a minute, an alarm sounds.

## Setting how far the course lines reach

![The page Ships](../img/settings-ships.webp)

**Course lines**, on the page **Ships**, is how many minutes ahead each
ship's dashed line is drawn. Six minutes is the start, and it takes 1 to 24. A
longer line shows which ships are converging on you. A shorter one keeps a
crowded harbor readable. It changes the ships' lines only, not your own
boat's.

## Hiding the ships that are not moving

**Hide ships slower than**, on the same page, leaves out any ship
slower than the speed you give. It starts at zero, which shows everything,
moored ships included, and takes up to 5 knots.

A limit of half a knot leaves out moored and anchored ships and keeps the ones
under way. It never hides an aid to navigation, a ship that has not sent its speed, a life
raft, a person in the water, or an emergency beacon.

:::warning A hidden ship is still there
A hidden ship still sounds the collision alarm, and then it shows on the chart. Until then
neither the chart nor the list has it. Set the limit back to zero before you sail.
:::

## Recognizing a ship that has stopped reporting

A ship that no longer sends its position first looks old. Only an outline with a cross is
left, at the last place that it reported. Its two lines are gone. The ship can be
somewhere else by now. Later it goes off the chart and out of the list.

| What | Looks old after | Goes after |
|---|---|---|
| A ship faster than 2 knots | 1 minute | 3 minutes |
| A ship at 2 knots or less | 6 minutes | 10 minutes |
| A ship that has not sent its speed | 1 minute | 10 minutes |
| An aid to navigation | 6 minutes | 10 minutes |

A ship at anchor and an aid send only every three minutes, so they have more time.

The chart cannot know why the reports stopped. The ship can be behind land, or its
transmitter is off. Do all ships look old at the same time? Then look at your own receiver
first.

A red ship stays red while it looks old.
One new position makes a ship look normal again.

---
id: your-boat
title: Your boat on the chart
sidebar_position: 8
---

# Your boat on the chart

Your boat shows as soon as a [connection](instrument-connections.md) carries a
position. You need no other setting.

## Reading the boat, the heading line and the course line

The boat is the outline of a hull, turned to where its bow points. It has a fixed
length of twelve meters, as you cannot set your own yet. It never gets smaller
than about 9 mm on the screen.

Two lines run out of it.

- **The heading line** is short and always has the same length. It shows where the
  bow points, from the compass. It goes when the boat lies
  still over the ground, and comes back at one knot.
- **The course line** has a small circle on its end. It shows your way over the
  ground, from the GPS. It reaches as far as you travel in six minutes: at one knot it
  is as long as the heading line, and longer when you go faster. To change the six
  minutes, open **Ships** in the settings, and set **Course line** under **Own ship**.
  **Course lines** is for the other ships.

In still water the two lines lie on top of each other. In a tide they do not, and
the angle between them is your drift.

A magnetic compass is enough. Lookout adds the variation that your GPS or your Signal
K server sends, and shows the true heading. If nobody sends the variation, Lookout
does not guess one: the boat then behaves as with no compass, and the line of **Own
ship** under **Plugins** shows "magnetic compass, no variation". A GPS that sends the
variation, or a compass with the variation set in it, ends that.

With no compass on the boat, the hull and both lines follow the course over
ground. You cannot see a tide in them then. A GPS knows a course only while the boat
moves. The hull starts to follow the course at one knot, and stops below about 0.7 knots.
Then it keeps its last direction, and the heading line goes, but the course line can still
show. At anchor the hull does not show how the boat swings.

## Reading the port and starboard laylines

If your instruments send the true wind direction, two more lines run out of the boat,
one for each tack. Each is one nautical mile long, red for the port tack and green for
the starboard tack. While the bow points to windward they show the course close to the
wind. When the boat turns away from the wind they show the course before it. They go as
soon as the wind data stops.

Set the angles under **Display** in the settings. They begin at 45 degrees upwind
and 170 degrees downwind, both from the true wind.

## Reading the track astern

The blue line behind the boat shows where you have been. It keeps the last six
hundred positions, and takes a new one only when the boat has moved some meters.

The track is not saved. It begins empty each time the app starts.

## Holding the boat on the screen

Press **Boat**, and the chart follows your boat. The boat then stays in the
lower part of the screen, so you see more of the water ahead.

The button has the outline of a boat, and it stands in the bar. While the
chart follows, it is quiet, and a press ends it.

Drag the chart, and it stops following. Zoom, and it goes on.

## Turning the chart course up

1. Press **North** in the bar. A card opens.
2. Press **Course up**. Your course over the ground then points up, and the chart goes on
   turning with your boat. The button says **Course** now.

To go back, press the button again, and then **North up**. Without a position of your boat,
**Course up** cannot be pressed.

## Hearing an alarm for shallow water

**From the depth sounder.** An alarm sounds when the water below the sounder is less than
your draft and the water that you want under the keel. Type your
[draft](mariner-settings.md#setting-the-safety-line-and-the-colors-of-the-water) first.
Without it, Lookout assumes a small boat, and the alarm says so.

**From the chart.** While your boat moves at 1.5 knots or more, Lookout looks along its
course. For water that is shallower than your safety line, and for land, the alarm sounds
20 to 30 seconds before you reach it. For a rock, a wreck, or another danger, it sounds
about a minute before. The alarm names the nearest danger, so for a rock behind a shoal it
sounds only after the shoal.

:::warning No alarm does not mean that the way is clear
Lookout knows only what your charts have, and a chart can be old or lack a rock. It looks
straight along your course, and not around a bend. It does not warn you of buoys, of areas
with a rule, or of a bridge or a cable that is too low. In water that is already shallower
than your safety line, it does not sound again for the depth.
:::

When you see **Not looking ahead**, Lookout cannot search, and no alarm from the chart will
sound. It has no chart of this water, only a picture or an online chart, or your GPS sends
no course or no speed.

## Losing the position and getting it back

If no position arrives for five seconds, the boat turns into an open outline at the
last place that it reported. Its two lines go. The bar shows how long there has been no position.

**The open outline is not where you are.** It is where you were. It stays until a new
position comes, also after you press OK on the alarm. It goes when you change or switch
off the connection that gave the position.

When the position comes back, the boat shows again. The chart follows it again if
it did so before.

A gap of a few seconds is normal in a marina or under a bridge. A gap that does not
end is the GPS itself, or the connection. See
[why no boat shows](instrument-connections.md#working-out-why-no-boat-shows).

<!-- not here: The course line -->

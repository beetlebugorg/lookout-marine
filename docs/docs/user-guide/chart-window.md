---
id: chart-window
title: Chart window
sidebar_position: 2
---

# Chart window

The chart fills the window. A bar at the bottom has the numbers of your boat. It is
always there. Everything else on the chart is small and stays at the edges.

## Finding the parts of the window

![The chart window, with a number at each part](../img/window-parts.svg)

1. **Scale.** The line is as long as the distance beside it.
2. **Back to boat.** Shows your boat, and keeps it on the screen.
3. **Position.** Where your boat is. Press it to copy it, to send it, or to show a code that
   another phone reads with its camera. With no boat it shows **Connect a GPS**.
4. **Speed.** Over the ground, in knots.
5. **Depth.** As your depth sounder sends it. Most send the water under the sensor, and
   not under the keel.
6. **Course.** Over the ground, in degrees from true north. When your boat sends the wind,
   the wind stands beside it.
7. **Menu.** Your charts, your instruments, the colors for the night, all settings, and
   the other commands.
8. **Compass.** The needle points north. Press it, and north is up again.
9. **Zoom buttons.** One step closer, or one step away. A narrow window begins without
   them: use two fingers. You can [put them into the bar](#choosing-the-numbers-in-the-bar),
   and also take them out.

**Back to boat** is blue when a press brings the chart back to your boat. While the chart
follows your boat, the button is quiet. The status line, at the foot of the bar, shows
one thing that Lookout tells you, such as **Old charts may be missing a danger**. On a Mac, the menu bar
of the system has the commands too.

## Reading a number that is old

A number that your boat sent some time ago shows a clock and its age. After two
minutes it becomes a dash.

With no boat data, the bar shows only **Connect a GPS**. Press it to
[connect your instruments](instrument-connections.md). Each number comes with the first
value of its instrument.

When the position stops, the bar shows for how long, such as **No position for 40 s**.
It never shows an old position.

After half a minute without a position, an alarm sounds: **No position**. Lookout
cannot warn you of a ship until the position is back. Press **OK** to end the tone,
and look at the [state of the connection](instrument-connections.md#reading-the-state-of-a-connection).
No alarm comes when you switch the connection off, or never had one.
A GPS that hangs, and sends the same time and place again and again, counts as silent.
When the position comes back before you press **OK**, the alarm stays, with
the words **The position was lost**.

## Using the menu

Press the three lines at the right end of the bar.

![The menu above the bar, with its nine buttons](../img/menu.webp)

- **Go to a place**, **Ships around you**, and **Show all charts** change where you look.
- **Night** or **Day** changes the colors at once. **Full screen** and **Change this bar**
  are beside it.
- **Charts** has your charts, the charts of NOAA, and online charts. **Boat data** has the
  connections to your instruments, and **Settings** has all [settings](mariner-settings.md).

On an iPhone and an iPad, **Scale** stands in the place of **Full screen**. On other devices
it is in **Settings**, on the page **Display**. With a mouse, a right click on the chart has
**More for the chart**.

## Choosing the numbers in the bar

1. Press the three lines in the bar, then **Change this bar**. What is not in the bar
   stands above it.
2. Drag a number, the zoom buttons, or the position into the bar, or out of it. A number
   and the zoom buttons go to another place in it too. A press does it as well.
3. Press **Done**.

A number that you put there stays, also with no data. So put **Depth** there, and you see it
when the depth sounder sends nothing.

While your boat has no position, that stands in the bar, also when you took the position
out. Lookout remembers your choice. **Automatic** gives it back to the app: it shows what your
boat sends and what has room.

## Judging distance and scale

A thin line on the chart, just above the bar, shows a round distance. When you zoom, it gets
clear for two seconds and shows the scale too, such as 1:11,406, and the kind of chart, such
as Harbor. You can [go to another scale](moving-the-chart.md#going-to-a-scale) from the menu.

**Zoomed in ×1.4 past the survey** means that the chart is shown 1.4 times larger
than its survey supports. What you see is larger, not more accurate.

**Zoom in for a more detailed chart** means that another chart with more detail covers
this water. Zoom in, and it comes. Until then the chart that you see can lack a danger
that the other one has.

**Drawing the chart...** on gray ground with thin lines means that a chart belongs there and is
not on the screen yet. It comes in a moment. **This chart did not open** on the same ground
means that a part of its file could not be read. The page **Charts** names a file that fails
as a whole. Do not take gray ground for free water.

## Using a small window or a phone

A narrow window has the button **Back to boat**, the position, and the menu in one line at
the foot of the bar. The position of the cross has the sign of the cross. Press the position,
and it opens large. In each window a warning has a line of its own at the top of the bar.

![The window of a phone, with a number at each part](../img/phone-parts.svg)

1. **Lookout line.** Names what lies under the cross. Press it for the report.
2. **Cross.** Move the chart until a thing is under it, or tap the thing.
3. **Scale.** The line is as long as the distance beside it.
4. **Numbers.** What your boat sends, or the numbers that you choose.
5. **Position.** Of the cross or of your boat. The word before it shows which.
6. **Menu.** Charts, Boat data, Night, Settings, and more.
7. **Compass.** The needle points north. Press it, and north is up again.
8. **Back to boat.** Shows your boat, and keeps it on the screen.

The menu and each page fill a small screen, with large signs. The cross at the top closes them.

![The menu on a phone, over the whole screen](../img/phone-menu.webp)

## Letting the screen rest

On a screen that is always on, press F11 for the whole screen. After three minutes with no
touch, only the chart, its scale, and the numbers of your boat stay.

![The screen at rest, with the boat and its numbers](../img/rest.webp)

Touch the screen, and all buttons come back. An alarm or a lost position brings them back at
once. An open page or report waits ten minutes.

The screen does not rest while your boat is outside of the picture.

## Asking what is on the chart

With a mouse, press the right button and choose **What is here?**

With a finger, tap the place. The chart brings it under the cross in the middle,
and a line at the top names it. Press that line, and it grows into the report. Pull the
report down to see the rest. Push it up to close it.

A finger that rests on the chart opens a small card with the same name, and moves
nothing.

![The report of a depth area](../img/report.webp)

The report lists what the chart knows about the object, and which chart it comes from. **Next** goes to the other objects at this place, with a count.
**Chart data** shows the values as they are in the file. **Copy** copies
the whole report as text.

## Dropping a marker

Press the right button, or let a finger rest, and choose **Drop a marker**. It
gets a name at once. Open the menu on the marker to rename or remove it.

## Waiting while the chart loads

The first start prepares the symbols of the chart and takes a few seconds. Later
starts skip that work. The status line shows the progress. You can move the
chart meanwhile.

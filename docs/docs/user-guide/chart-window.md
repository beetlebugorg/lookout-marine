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
2. **Status line.** One thing that Lookout tells you, such as **Old charts may be missing a danger**.
3. **Position.** Where your boat is. Press it to go to another place, to copy the position, or
   to send it. With no boat it shows **Connect a GPS**.
4. **AIS.** The ship that comes closest, and how many there are. It comes with the
   [first ship that your boat hears](#seeing-the-ships-in-the-bar).
5. **Speed.** Over the ground, in knots.
6. **Depth.** As your depth sounder sends it. Most send the water under the sensor, and
   not under the keel.
7. **Course.** Over the ground, in degrees from true north. When your boat sends the wind,
   the wind stands beside it.
8. **Zoom buttons.** One step away, or one step closer. A narrow window begins without
   them: use two fingers. You can [put them into the bar](#choosing-what-stands-in-the-bar),
   and also take them out.
9. **Go to.** The magnifying glass with a pin in it. Type a position, and the chart shows that place.
10. **Boat.** Shows your boat, and keeps it on the screen.
11. **North.** The needle points north. Press it to choose what is at the top of the chart.
12. **Settings.** Your charts, your instruments, the colors for the night, and all else that
    you can change.

**Boat** is blue when a press brings the chart back to your boat. While the chart
follows your boat, the button is quiet. The status line stands at the top of the bar. On a Mac, the
menu bar of the system has the commands too.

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

## Opening the settings

Press **Settings** at the right end of the bar. The [settings](mariner-settings.md) open above the
bar, so you see your numbers all the time. Press the button again to close them.

- **Charts** has your charts, the charts of NOAA, and online charts.
- **Boat data** has the connections to your instruments.
- **Boat bar** has a switch for each part of the bar.

## Seeing the ships in the bar

The bar shows the closest ship as soon as your boat hears one. Press it for the
[list of all ships](ais-traffic.md#listing-the-ships-around-you).

| The bar shows | What it means |
|---|---|
| **Pass 0.40 nm**, in 12 min · 3 | Three ships. The closest pass will be 0.40 nautical miles, in 12 minutes. |
| **0.28 nm** | The closest ship is there now. Lookout cannot tell how close it will pass, or it moves away. |
| Red letters | A ship is in the [collision alarm](ais-traffic.md#setting-the-collision-alarm). |
| **Person in the water**, 0.40 nm | Somebody in need, and how far away. A rescue transmitter and an emergency beacon have their own words. |
| 0.40 nm, **heard 4 min ago** | The last place of somebody in need, or of a ship in the alarm, that went silent. |
| **No targets** | Your receiver sends, and it hears no ship. |
| **Lost** | No report came for 3 minutes or more. Ships can be there. |
| **No data** | Nothing was heard since the start. Press it to connect a receiver. |

A narrow bar has no name above these words, so it shows **No AIS targets**, **AIS lost**, and
**No AIS data**.

Many boats have no AIS, so keep a lookout with your eyes too.

## Choosing what stands in the bar

1. Hold a finger on the bar, or press the right button of the mouse on it. Then choose
   **Edit this bar**. What is not in the bar stands above it.
2. Drag a number, a button, or the position into the bar, or out of it. The numbers, **Go to**,
   **Boat**, **North**, and the zoom buttons go to any other place in it too. A press does it
   as well.
3. Press **Done**.

**Settings** always stays at the right end. While the chart is turned, **North** is in the bar,
also when you took it out.

Switch **Words under the symbols** off, and the buttons show only their symbols. The bar is a little
lower then. The numbers and the position keep their names.

**Day and night** is a button for the colors. It is not in the bar until you put it there.

A number that you put there stays, also with no data. So put **Depth** there, and you see it
when the depth sounder sends nothing.

While your boat has no position, that stands in the bar, also when you took the position
out. Lookout remembers your choice. **Automatic** gives it back to the app: it shows what your
boat sends and what has room.

## Changing the chart from the bar

The bar can also show the number of the chart in the middle of the window, such as
US5OAKFF. It appears by itself when you add an online chart or a picture of a chart, and
the bar has the room. You can also
[put **Chart** into the bar](#choosing-what-stands-in-the-bar). The zoom buttons can then go,
to make room.

Press it, and a card opens:

- The row at the top has the number of the chart. Press it for the
  [facts of this chart](many-charts.md#looking-up-the-facts-of-a-chart).
- The pictures are your favorite charts. Press one, and it shows. Your place stays the same.
- The switches turn each set of your own charts on and off.
- **All charts** opens the page **Charts**.

## Judging distance and scale

A thin line on the chart, just above the bar, shows a round distance. When you zoom, it gets
clear for two seconds and shows the scale too, such as 1:11,406, and the kind of chart, such
as Harbor. Tap it to [go to another scale](moving-the-chart.md#going-to-a-scale).

**Zoomed in ×1.4 past the survey** means that the chart is shown 1.4 times larger
than its survey supports. What you see is larger, not more accurate.

**Zoom in for a more detailed chart** means that another chart with more detail covers
this water. Zoom in, and it comes. Until then the chart that you see can lack a danger
that the other one has.

**Drawing the chart...** on gray ground with thin lines means that a chart belongs there and is
not on the screen yet. It comes in a moment. **This chart did not open** on the same ground
means that a part of its file could not be read. The page **Charts** names a file that fails
as a whole. Do not take gray ground for free water.

**Chart** in the bar tells how far new charts are. **US5MD1MC, 40 %** is a download of one chart,
and **12 charts, 40 %** is one of more charts. **Getting ready, 40 %** means that Lookout prepares
charts, and **12 tiles** means that 12 parts of an online chart are on their way. **No network, 12
missing** means that 12 parts of the online chart are not there. Do not take the holes for free
water. A phone shows **40 %** and, for missing parts, a warning sign, with the words at the top of
the bar. Press the chart there to read the rest.

## Using a small window or a phone

A narrow window has the settings, the position, and the buttons for your boat and for north
in one line at the foot of the bar. There they are symbols with no word. The ships and the chart
have a line at the top of it. The position of the cross has the
symbol of the cross. In each window a warning has a line of its own at the top of the bar.

![The window of a phone, with a number at each part](../img/phone-parts.svg)

1. **Lookout line.** Names what lies under the cross. Press it for the report.
2. **Cross.** Move the chart until a thing is under it, or tap the thing.
3. **Scale.** The line is as long as the distance beside it.
4. **Status line.** One thing that Lookout tells you.
5. **AIS.** The ship that comes closest, and how many there are.
6. **Sensors.** What your boat sends, or the numbers that you choose.
7. **Go to.** The magnifying glass with a pin in it. Type a position, and the chart shows that place.
8. **Position.** Of the cross or of your boat. The symbol before it shows which.
9. **Boat.** Shows your boat, and keeps it on the screen.
10. **North.** The needle points north. Press it to choose what is at the top of the chart.
11. **Settings.** Charts, Boat data, the colors, and more.

Each page fills a small screen down to the bar. The cross at the top closes it.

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

<!-- not here: Pass 0.40 nm; heard 4 min ago -->

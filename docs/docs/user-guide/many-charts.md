---
id: many-charts
title: Many charts and their updates
sidebar_position: 2
---

# Many charts and their updates

A coast has hundreds of charts, and some of them change each week. Lookout looks
after them as one map. This page takes you from the first download to a chart that is
too old.

## Getting charts as you move the map

With one switch, Lookout gets the charts of NOAA for the place on your screen, and new
editions of the NOAA charts that you have. It is off until you switch it on, and it works
only for the waters of the United States. The charts come as copies from our own server.

1. Press **Settings** in the bar, then **Charts**. Under **Charts from NOAA**, press
   **Get charts**. When you have some already, it is **Get more charts**.
2. Switch on **Get charts as I move the map**. The first time, read the agreement of NOAA
   and press **I agree**.
3. Move the chart to your harbor, and zoom in. When the chart rests, Lookout gets what is
   missing there.
4. Wait until the line under the switch says **All charts for this place are here**.

Lookout gets only the charts that your screen can show at this zoom. From far away, that
is the wide chart. The chart of the harbor comes when you zoom in. After your place, the
wide charts of all other waters of the United States come too.

:::warning A place that you did not look at has no detailed chart
There is no network at sea. Before you leave, get the whole water, as in the next section.
:::

### Seeing where a better chart is missing

A thin violet outline on the chart marks a place where NOAA has a chart with more detail
than the one you see. The words at the outline say what happens with it:

- **Better chart on its way:** Lookout is getting it. The outline goes when the chart is
  there.
- **Better chart not here:** nothing is getting it, for example because there is no
  network or the switch is off. The chart that you see can lack a danger there. Do not
  steer by it.

The outline also shows when the switch is off, as soon as the list of NOAA is on your
device. With no list there is no outline, so its absence does not prove that you have the
best chart.

### Knowing what it costs on the network of a phone

| What comes | Download |
|---|---|
| The charts of one harbor | 1 to 5 MB |
| The wide charts of all waters, one time | 28 MB |
| The list of all charts, at most one time a day | 1 MB |

The sizes of the charts are from the list of NOAA of 25 December 2026. For the first row,
we counted five harbors, from Seattle to Miami, on the screen of a phone.

On a mobile network, or when your device saves data, Lookout says **Paused: this network may
cost money**, and waits: no chart and no list loads by itself. **Use it until I close
Lookout** gets them all the same, for each place that you look at. For the list alone, press
**Get the list, 1 MB** when you have no charts of NOAA yet, or **Check now, 1 MB**.

:::warning Linux and Windows do not tell Lookout what a network costs
Does your computer use the internet of your phone? Then switch **Get charts as I move the
map** off, and set **Check for updates** to **Never**.
:::

### Reading the line under the switch

| Lookout says | What it means |
|---|---|
| **Getting 3 charts for this place** | They are on their way. Until then you see a wider chart with less detail |
| **All charts for this place are here** | You have what NOAA has. With **by the list of** and a date, the list is older than two days, and NOAA can have newer charts |
| **Waiting for the network** | The charts that you have still draw. Lookout tries again by itself |
| **Our server does not answer. Trying again in 5 minutes** | The charts that you have still draw. You need to do nothing |
| **2 charts for this place could not be downloaded** | NOAA lists them, and Lookout did not get them. Do not steer by the wider chart there |
| **This device is almost full** | Lookout gets no more charts. Free some space, and it goes on |

The button **Stop** ends each download, and it also switches off **Get charts as I move the
map**. Switch it on again when you want it.

## Choosing your waters

Press **Settings** in the bar, then **Charts**, and then **Get charts** or **Get more
charts**. Under **Download an area**, press your water on the map, or its switch in the list.
The line at the bottom shows the number of charts and the size.

On the page **Charts**, the charts that you have from NOAA are one row, **On this device**.
Its switch takes them off the map, and deletes nothing.

| Water | Charts | Download |
|---|---|---|
| Northeast | 887 | 109 MB |
| Mid-Atlantic | 941 | 103 MB |
| Southeast | 1,038 | 97 MB |
| Gulf Coast | 829 | 100 MB |
| Great Lakes | 955 | 58 MB |
| California | 443 | 59 MB |
| Pacific Northwest | 528 | 61 MB |
| Pacific Islands | 490 | 46 MB |
| Alaska | 1,206 | 209 MB |

The table is of December 2026. NOAA adds charts and takes charts away.

Keep about eight times the size of the download free on the disk. The Mid-Atlantic
needs 770 MB when all of its charts are ready: 270 MB for the files of NOAA, and
500 MB for the charts that Lookout makes from them. The page **Charts** shows the
first number only.

:::tip Get your charts at home
A harbor often has slow internet, and the sea has none. After the download, Lookout
needs no connection for these charts.
:::

## Using the chart while the rest gets ready

Press **Download**, read the agreement of NOAA, and press **I agree**. Lookout
then makes its own chart from each file. The wide charts come first.

![The coast at San Francisco, with orange boxes over the charts that are not ready yet](../img/charts-loading.webp)

- **After some seconds, you see the whole coast.** The harbors come into it, one after
  the other.
- **An orange box marks a chart that is not ready yet.** The wide chart shows through
  it, with less detail. Do not steer by the wide chart there.
- **You can move, zoom, and close the page.** The work goes on.

On a computer with four cores and a fast connection, the first coast of the
Mid-Atlantic was there after 13 seconds. All of its charts were ready after about 70
seconds. We did not measure a Raspberry Pi with so many charts yet.

## Seeing which scales you have

Press **Charts**. The colored bar under each name shows how the charts divide into
scales, from **Overview** for a whole ocean to **Berthing** for one pier. Press the name
of a folder to see how many it has of each.

A harbor without a harbor chart is not empty in Lookout. It draws the most detailed
chart that you have there, and that can be a coastal one.

## Looking up the facts of a chart

[Press the chart in the bar](chart-window.md#changing-the-chart-from-the-bar), and then the
row with the number of the chart. You see its scale,
its edition and how old it is, since when it is on this device, and if there is a newer one.

The last lines tell what Lookout knows of the file:

| It shows | What it means |
|---|---|
| **Checked on** a day | Lookout compared the file with a signed list, and it is the same file as at NOAA. |
| **Downloaded from NOAA** | Lookout downloaded it, and did not compare it with the list. |
| **Not from our list** | You added this chart yourself. |

## Getting new editions

A **new edition** replaces a chart. An **update** changes some things in it, such as a
light or a wreck. Lookout fetches both in the same way.

1. Open **Charts**, and press **Get more charts**.
2. Choose **Each day** or **Each start** under **Check for updates**. It is on
   **Each day** when you install Lookout.
3. When the status line, at the top of the bar, shows **NOAA has new editions**, press it.
4. The page shows, for example, **3 updates from NOAA**. Press the blue button under it,
   such as **Download 3 updates, 2 MB**.

Lookout fetches only the charts that changed, so three charts take some seconds. You
can use the chart meanwhile.

The line also comes at the next start, and without the internet, until you have the new
editions. With nothing new, the page **Charts** says **Up to date** and **Checked today**. Read this
before a passage: after more than a week with no look, it says **NOAA may have newer charts**.

:::warning No message does not mean that your charts are new
Lookout looks only for the charts of NOAA. Our server can be behind NOAA for a time: the
page **Charts** then says **2 of your charts are out of date**. For all other charts, you
must look for new editions yourself.
:::

## Knowing what an old chart means

Lookout has these messages about a chart that you must not trust.

| Message | What it means | What to do |
|---|---|---|
| **NOAA has new editions** | NOAA changed the chart after you got it. A new wreck or a moved buoy can be missing | Press the line, and then the blue button, such as **Download 3 updates, 2 MB** |
| **NOAA has withdrawn charts** | NOAA does not list the chart any more. It gets no updates, and Lookout does not draw it any more | Press the line. When NOAA has a chart in its place, press **Download** at the foot of the page. Leave the water switched on: a press on it switches it off |
| **2 of your charts are out of date**, on the page **Charts** | NOAA has newer ones, and our server does not have them yet | Press the line to see which charts they are. Do not steer by them alone until the new ones come |
| **2 charts are missing here**, on the page **Charts from NOAA** | NOAA has them, and our server does not have them yet. The map can show fewer dangers there | Press the line to see which charts they are. Do not steer by the wider chart there |
| **2 charts did not load**, on the page **Charts** | Our server has them, and your device did not get them. The map can show fewer dangers there | Press **Try again** |
| **Old charts may be missing a danger** | A newer file is in your folder, or an older Lookout made the chart | Press the line, press the name of the folder, and then the blue button, such as **Get 2 files ready**. With no such button, the source files are gone: get these charts again |
| **1 chart is missing an update**, on the page **Charts** | The file of an update is damaged or missing. The status line shows **Old charts may be missing a danger** | Press the name of the folder to see which chart it is. Get its files again and add them. For charts from NOAA, press **Download all again** on that page |
| **2 files not ready**, on the page **Charts** | Lookout made no chart from these files yet | Press the name of the folder, and then **Get 2 files ready** |

With **Get charts as I move the map** switched on, Lookout gets new editions by itself, and
the first message does not come. It comes back when they cannot come, such as with no
network or on a full disk.

A chart that is old still draws, and one that NOAA has withdrawn does not. An old chart with
a warning is better than an empty sea, but it is not a chart to steer by.

## Adding charts from other offices

Press **Charts**, and then **Add a folder**. A chart of an office is often one file that
ends in `.000`, with its updates as `.001`, `.002`, and so on. Add the whole folder, so
that the updates come too.

For a new update, copy its file beside the `.000` file of the same name. At the next
start, Lookout shows **Old charts may be missing a danger**. Get the file ready, and the update
is in the chart.

:::warning Lookout does not look for updates of these charts
It knows the list of NOAA, and no other. Ask the office that sold you the chart.
:::

## Making room on the disk

Press the water on the page **Charts from NOAA** to switch it off, and then
**Remove**. Lookout asks first. A chart that another of your waters needs stays.

For a folder of your own, press its name on the page **Charts**, and then **Remove**.
Lookout deletes the charts that it made. Your own files stay.

Next: [reading a harbor at each scale](chart-window.md).

<!-- not here: Get the list, 1 MB; Check now, 1 MB; Our server does not answer. Trying again in 5 minutes; Download 3 updates, 2 MB; 2 of your charts are out of date; 2 charts are missing here; 2 charts did not load -->

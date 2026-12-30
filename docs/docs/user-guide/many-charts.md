---
id: many-charts
title: Many charts and their updates
sidebar_position: 2
---

# Many charts and their updates

A coast has hundreds of charts, and some of them change each week. Lookout looks
after them as one map. This page takes you from the first download to a chart that is
too old.

## Choosing your waters

Press **Settings** in the bar, then **Charts**, and then **Charts from NOAA**. Press your
water on the map, or its switch in the list. The line at the bottom shows the number of
charts and the size.

When you have charts from NOAA, the page **Charts** has them in the list, with the name
**NOAA**. Press this name to open **Charts from NOAA** again.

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

Press **Download**, read the three rules of NOAA, and press **I agree**. Lookout
then makes its own chart from each file. The wide charts come first.

![The Chesapeake Bay, with orange boxes over the charts that are not ready yet](../img/charts-coming.webp)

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

<!-- not here: The app looked today at 08:14 -->

## Looking up the facts of a chart

Press the chart in the bar, and then the row with the number of the chart. You see its scale,
its edition and how old it is, since when it is on this device, and if there is a newer one.

The last lines tell what Lookout knows of the file:

| It shows | What it means |
|---|---|
| **Checked on** a day | Lookout compared the file with a signed list, and it is the same file as at NOAA. |
| **Loaded from NOAA** | Lookout loaded it, and did not compare it with the list. |
| **Not from our list** | You added this chart yourself. |

## Getting new editions

A **new edition** replaces a chart. An **update** changes some things in it, such as a
light or a wreck. Lookout fetches both in the same way.

![The page Charts from NOAA with the button Get 3 new editions](../img/new-editions.webp)

1. Open **Charts**, and press **NOAA** in the list.
2. Choose **Each day** or **Each start** under **Check for updates**. It is on
   **Each day** when you install Lookout.
3. When the status line, at the foot of the bar, shows **NOAA has new editions**, press it.
4. Press the blue button, such as **Get 3 new editions**.

Lookout fetches only the charts that changed, so three charts take some seconds. You
can use the chart meanwhile.

The line also comes at the next start, and without the internet, until you have the new
editions. The page shows the time of the last look,
such as **The app looked today at 08:14**. Read this date before a passage.

:::warning No message does not mean that your charts are new
Lookout asks only NOAA, and only for the charts that you took from NOAA. For all other
charts, you must look for new editions yourself.
:::

## Knowing what an old chart means

Lookout has five messages about a chart that you must not trust.

| Message | What it means | What to do |
|---|---|---|
| **NOAA has new editions** | NOAA changed the chart after you got it. A new wreck or a moved buoy can be missing | Press the line, and then the blue button, such as **Get 3 new editions** |
| **NOAA has withdrawn charts** | NOAA does not list the chart any more. It gets no updates. When your charts come from our server, Lookout does not draw it any more | Press the line. When NOAA has a chart in its place, press **Download** at the foot of the page. Leave the water switched on: a press on it switches it off |
| **Old charts may be missing a danger** | A newer file is in your folder, or an older Lookout made the chart | Press the line, press the name of the folder, and then the blue button, such as **Get 2 files ready**. With no such button, the source files are gone: get these charts again |
| **1 chart is missing an update**, on the page **Charts** | The file of an update is damaged or missing. The status line shows **Old charts may be missing a danger** | Press the name of the folder to see which chart it is. Get its files again and add them. For charts from NOAA, press **Download all again** on that page |
| **2 files not ready**, on the page **Charts** | Lookout made no chart from these files yet | Press the name of the folder, and then **Get 2 files ready** |

A chart that is old still draws, but one of our server that NOAA has withdrawn does not. An old chart with a warning is better than an empty
sea, but it is not a chart to steer by.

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

Press the water on the page **Charts from NOAA** to switch it off, and then **Take
away**. Lookout asks first. A chart that another of your waters needs stays.

For a folder of your own, press its name on the page **Charts**, and then **Remove from
the list**. Lookout deletes the charts that it made. Your own files stay.

Next: [reading a harbor at each scale](chart-window.md).

<!-- not here: The app looked today at 08:14 -->

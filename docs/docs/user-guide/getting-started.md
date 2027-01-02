---
id: getting-started
title: Getting started
sidebar_position: 1
---

# Getting started

:::warning Not for navigation
This is a prototype. Keep your official charts and your paper backup.
:::

:::note This guide is about the new beta
The beta is a new app, and it is not out yet. You can
[build it from source](../developer-guide/building.md) today. The older releases, 0.3.0 and before, are another
app that looks different.
:::

## Installing Lookout

Download the file for your system from the [releases](https://github.com/beetlebugorg/lookout-marine/releases).

| System | What it runs on |
|---|---|
| Mac | A Mac with Apple silicon and macOS 15 or later. We tried it on macOS 27 |
| Linux | A 64-bit PC with a Vulkan driver |
| Raspberry Pi | A Raspberry Pi 5 with a 64-bit Raspberry Pi OS. We did not try a Raspberry Pi 4 |
| Windows | Windows 10 or later, x64 |

There is no build for phones and tablets yet.

### Installing on a Mac

Open the `.dmg` and drag Lookout to Applications.

### Installing on Linux

On Debian 12, Ubuntu 24.04, and later ones, take the `.deb` and type `sudo apt install ./` with the name of
the file. Lookout is then in the menu of your programs.

On other systems, unpack the archive into a folder of your own. It has one folder,
`usr`. Start `usr/bin/lookout-marine` in it.

The app needs Vulkan, which most desktops have.

### Installing on a Raspberry Pi

[Raspberry Pi](raspberry-pi.md) has each step, from the empty card to a screen that
is always on.

### Installing on Windows

Unzip the archive where you want to keep it, then run `LookoutMarine.exe`.

The build has no signature. Windows can stop the first start with **Windows
protected your PC**. Choose **More info**, then **Run anyway**. Do this only for a file
that you downloaded from the [releases](https://github.com/beetlebugorg/lookout-marine/releases)
of Lookout.

![A drawing of the warning of Windows. 1 marks More info, and 2 marks Run anyway](../img/windows-warning.svg)

This is a drawing. The window on your PC can look a little different. **Run anyway**
shows only after you press **More info**.

### Updating to a new release

Download the new file and put it in the place of the old one. Your charts,
connections, and settings stay.

## Setting up at the first start

The app comes with a map of the world and no charts. The first screen asks where your
charts come from.

![The first screen of Lookout](../img/start.webp)

- **Get free charts from NOAA.** For the waters of the United States.
- **Choose an online chart.** A map from the internet. It needs a connection for the
  parts that you have not seen yet.
- **Open charts on this device.** For S-57 or S-101 charts that you already have as files. A
  window opens at once, where you choose them.
- **Set up later.** Closes the screen. You find all of this again when you press
  **Settings** in the bar, then **Charts**.

**Go on** leads to the next step, and the arrow leads back. **Later** ends the setup.

With charts from NOAA, you see the rules of NOAA first. When you press **I agree**, the
overview charts of all waters load, about 28 MB. Meanwhile you choose the waters that you
want in detail. The download goes on while you set the depths for your boat and connect
your instruments. The last page shows how far it is, and **Show the chart** closes it. With
an online chart, the depths are left out.

### Setting the depths for your boat

Type the draft of your boat, and choose how much water must be left under the keel.
**Go on** works as soon as there is a draft. If you do not know it now, press **Later**.

![The page Your boat, with the depths for a draft of 1.8 meters](../img/your-boat.webp)

The picture shows at once what your chart will color as danger, shallow, safe, and deep.

:::warning The water can be lower than on the chart
The depths of a chart are for low water. A tide or the wind can take the water lower
still. Waves take more, and a survey can be old. Leave room for that.
:::

You can change this later. It is on the page
[Depths](mariner-settings.md#setting-the-safety-line-and-the-colors-of-the-water) in the
settings.

### Connecting your instruments

The page **Connect** looks for NMEA 0183 gateways and Signal K servers on the network of your
boat. Press **Connect** beside one that it found. With no find, press **Add** and type the
address. The line **Position** tells when your boat is on the chart.

You can go on without instruments. The bar at the foot keeps **Connect a GPS** for later.

## Getting your charts

### Getting charts from NOAA

Choose your waters on the map or in the list, such as **Northeast**, from Maine to New
Jersey. The foot of the page shows how many charts that is, and how large the download is.
Press **Download**. If you did not accept the agreement of NOAA yet, read it and press
**I agree**. Then the download starts.

You can also switch on **Get charts as I move the map**, at the top of the page. Lookout
then gets the charts of each place that you move to. This needs the internet, so
get your waters before you leave.

NOAA has new editions each week, and you are the one who must have the newest.
**Check for updates** can do that at each start, or each day. The status line,
at the top of the bar, then shows **NOAA has new editions**. See
[many charts and their updates](many-charts.md).

### Getting charts of other countries

Lookout reads charts in the format S-57, and in the newer S-101, that are not
encrypted. Most chart offices
sell their charts, and most encrypt them with S-63. Lookout cannot read those yet.

## Opening your charts

Press **Settings** in the bar, then **Charts**.

- **Add a folder** takes a folder with many charts, or with `.zip` files as you
  downloaded them. When one of them is damaged or not whole, Lookout names it, and the
  others still come in. Get that one again.
- **Add a file** takes a `.zip` as you downloaded it, one chart, or a picture of a
  chart. See [raster charts](raster-charts.md).

Add the whole download, and not one chart. Lookout then draws the most detailed
chart at each place, and fills the rest from the wider ones.

## Waiting while Lookout prepares the charts

A chart file has the data of a survey, and no drawing. Lookout makes its own chart
from each file, one time. The wide charts come first, so you see all of your
waters early.

You can use the chart meanwhile. The status line shows the count. Press it to
open **Charts**, where **Stop** is.

Your files stay where they are, and Lookout never writes to them.

With many charts, a start can take some seconds. After three seconds, a line below the
beetle tells what Lookout does, such as **Opening your charts…**.

## Finding your water

- Press **Go to** in the bar. Type a position such as `38 58.3 N 76 27.7 W`.
- Or connect your instruments, and press **Boat**, the button
  with the outline of a boat.

At the next start, the chart opens where you left it.

Next: [the chart window](chart-window.md), and
[moving the chart](moving-the-chart.md).

<!-- not here: Windows protected your PC; Run anyway -->

---
id: raspberry-pi
title: Raspberry Pi
sidebar_position: 10
---

# Raspberry Pi

A Raspberry Pi 5 and a touch screen make a chart plotter that you can build into the boat.
This page goes from the empty card to the first chart.

:::warning Not for navigation
Lookout is a prototype. Keep your official charts and your paper backup, also when the
screen is built into the boat.
:::

## Choosing the parts

| Part | What we use | Good to know |
|---|---|---|
| Board | Raspberry Pi 5 with 4 GB | Lookout takes 0.4 GB with the map of the world, and 0.7 GB with all charts of NOAA |
| Screen | 7 inches, 720 by 1280 points, touch | The bar goes over the whole width, so a small screen has room for the chart |
| Disk | 64 GB or more | All charts of NOAA take 6.3 GB |
| System | Raspberry Pi OS, 64-bit, of December 2026 | A 32-bit system does not work |

We tried each step of this page on that board, with Raspberry Pi OS Lite and the compositor
Weston. We did not try a Raspberry Pi 4, and not the desktop of Raspberry Pi OS.

## Installing the package

:::note This page is about 1.0.0-beta1 and newer
When the releases do not list 1.0.0-beta1 yet, [build Lookout from source](../developer-guide/building.md).
The older releases, 0.3.0 and before, are another app that looks different.
:::

Download `lookout-marine_VERSION_arm64.deb` from the
[releases](https://github.com/beetlebugorg/lookout-marine/releases). Open a terminal in the
folder of the file, and type this with the name of your file:

```sh
sudo apt install ./lookout-marine_VERSION_arm64.deb
```

The package has 14 MB and brings all six plugins. `lookout-marine` starts the app. It puts
**Lookout Marine** into the menu of a desktop too.

## Going through the first start

Lookout shows the map of the world and asks where your charts come from. A finger is
enough for all of it.

![The first screen of Lookout on a small screen](../img/phone-start.webp)

Take your own waters first. **All** charts of NOAA are 7,236, and the Pi needs about 13
minutes to make them ready after the download.
[Getting your charts](getting-started.md#getting-your-charts) has the steps.

## Filling the screen

Press F11, or press the right button on the chart and choose **Full screen**. The title of the
window goes away. Lookout starts in full screen from then on, also after the power was off.

F11 again brings the title back, and so does **Leave full screen** in the same menu.

## Leaving the screen on

Lookout comes to rest after three minutes with no touch, which protects the screen. Only the chart, its scale, and the
numbers of the boat stay, on a card that moves a little every five seconds.

It rests only when all of this is true:

- The window fills the screen.
- The boat is on the part of the chart that you see, when it has a position.
- No alarm waits, and no charts are being made ready.

**One touch brings all back.** That touch opens nothing and presses nothing. An alarm, a lost
position, and a lost source of boat data bring all back by themselves.

## Updating Lookout

Download the new file and install it as you did the first one. Your charts, your
connections, and your settings stay.

## Removing Lookout

```sh
sudo apt remove lookout-marine
```

This takes the program away and leaves what is yours. First keep a copy of what you need:
see [Files and backups](files-and-backups.md). To remove the rest too, delete these four
folders in your home folder:

| Folder | What is in it |
|---|---|
| `.local/share/lookout-marine` | Charts, markers, and plugins |
| `.local/share/lookout` | What the plugins remember |
| `.config/lookout-marine` | Settings |
| `.cache/lookout` | What Lookout can make again |

## Solving problems

| What you see | What to do |
|---|---|
| `Unable to locate package` | The `./` before the name is missing, or you are in another folder |
| The title of the window is there, and the screen never rests | Press F11 |
| "Old charts may be missing a danger" in the status line | An older Lookout made some of your charts. Press the words, and open the set that is marked |
| "Boat unknown" beside the cross | No position comes in. See [Instrument connections](instrument-connections.md) |

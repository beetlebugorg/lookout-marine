# Lookout Marine

**A chartplotter for your own computer, with the free official charts of NOAA.**

![San Francisco Bay in Lookout: a boat sails toward the Golden Gate Bridge, on the free charts of NOAA](https://beetlebug.org/lookout-marine/img/chart.webp)

The pictures show the new beta. The version to download today, 0.3.0, still looks different.

> **Not for navigation.** Lookout is a prototype. Nobody has certified it. Always have official charts aboard.

You choose your waters in the United States, and Lookout gets the charts and draws them by the rules of the IHO. You type the draft of your boat, and dark blue is water that is too shallow for it.

It is one app, the same on a Mac, on Linux, on a Raspberry Pi, and on Windows.

<table>
  <tr valign="top">
    <td><img src="https://beetlebug.org/lookout-marine/img/night.webp" alt="The same water in the colors for the night, with the position, speed, and depth of the boat"><br><b>At night</b> the whole app goes dark, the bar too.</td>
    <td><img src="https://beetlebug.org/lookout-marine/img/alarm.webp" alt="A red alarm at the top of the chart: a ship passes very close"><br><b>When a ship with AIS comes too close,</b> or a person is in the water, you see it and hear it.</td>
  </tr>
</table>

## What it does

- **Charts.** NOAA charts for the waters you choose, your own S-57 cells, and native S-101 datasets. Raster charts (MBTiles, BSB/KAP) go below them, and online charts come from a link.
- **Depths for your boat.** The colors and the safety line follow the draft that you type.
- **Your boat.** Position, course, speed, and depth from NMEA 0183 over TCP or from a Signal K server. When the GPS falls silent, Lookout shows that the position is lost.
- **Other ships.** AIS ships on the chart, a list with the closest one first, and an alarm for the one that passes too close. A ship without AIS is not on the chart.
- **What is that?** Pick a place on the chart, and read what is there in words.
- **Plugins.** Small WebAssembly programs in a sandbox. Each one names what it wants to reach, and gets no more.

Routes, an anchor watch, tides, and builds for phones are not there yet.

## Try it

**The beta is not out yet.** The files for a Mac, Linux, a Raspberry Pi, and Windows will be on the [page of the releases](https://github.com/beetlebugorg/lookout-marine/releases), and the [guide](https://beetlebug.org/lookout-marine/) has each step.

You can also build it yourself.

On a Mac, about 15 minutes the first time:

```sh
xcode-select --install
git clone https://github.com/beetlebugorg/lookout-marine
cd lookout-marine
sh scripts/try-on-a-mac.sh mac
```

The script gets Zig, builds Lookout, and starts it. The same line starts it the next time, much faster. For an app to put into your Applications folder:

```sh
sh scripts/package-mac.sh 1.0.0-mine
open LookoutMarine-1.0.0-mine-macos-arm64.dmg
```

On Ubuntu 24.04 or Debian 13, with [Zig 0.17.0](https://ziglang.org/download/):

```sh
sudo apt install libvulkan-dev libpng-dev libwebp-dev glslc mesa-vulkan-drivers
git clone https://github.com/beetlebugorg/lookout-marine
cd lookout-marine
zig build lib plugins -Doptimize=ReleaseFast
cd ztk
zig build -Doptimize=ReleaseFast
zig-out/bin/lookout
```

At the first start, press **Get free charts from NOAA**.

## How it is made

| Part | What it does |
|---|---|
| [tile57](https://github.com/beetlebugorg/tile57) | Reads the charts, and applies the S-101 Portrayal Catalogue of the IHO: its rules choose each symbol, color, and label |
| [charttable](https://github.com/beetlebugorg/charttable) | Draws the chart on the graphics card, with Metal, Vulkan, or Direct3D 12 |
| [ztk](https://github.com/beetlebugorg/ztk) | The window, the buttons, and the pages |
| This repository | The core in Zig with its [C interface](include/lookout.h), the plugins, and the app in `ztk/` |

## Help us

A clear description of what you need on your boat is worth more to us than a patch. So is a report of what went wrong. [Open an issue](https://github.com/beetlebugorg/lookout-marine/issues).

Lookout has the [MIT license](LICENSE). The parts of others that it carries, and their terms, are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

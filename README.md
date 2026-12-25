# Lookout Marine

**A chart app for your boat. It draws official ENC charts, and shows your boat and the traffic around you on them.**

> **Not for navigation. Not an ECDIS.** Lookout is a prototype. It is not certified, not type approved, and it has never been through conformance testing. It follows the IHO standards in part.

![A boat off Annapolis in Lookout, by day](docs/docs/img/chart.webp)

## Installing Lookout

Lookout runs on the Mac, on Linux, on a Raspberry Pi 5, and on Windows. The files are on the page of the [releases](https://github.com/beetlebugorg/lookout-marine/releases), and [Getting started](https://beetlebug.org/lookout-marine/user-guide/getting-started/) has the steps for each system. There is no build for phones and tablets yet.

## Getting charts

For the waters of the United States, choose your area in the app. It gets the free charts of NOAA and prepares them.

For other waters, add a folder or a `.zip` with S-57 charts. Lookout draws the best chart for the scale that you look at. It cannot read charts that are encrypted with S-63 yet.

- **Pictures under the chart.** MBTiles and BSB/KAP show under the ENC, which leaves out its depth colors there. These pictures are not official charts, and Lookout cannot check them. Cruisers publish MBTiles for coasts that the ENC covers poorly. Two large free collections are [The Chart Locker](https://chartlocker.brucebalan.com/) and [SV Ocelot](https://hackingfamily.com/Cruise_Info/Equipment/Chart_Downloads.htm).
- **Online charts.** Choose one from the list, such as Open Waters Seascape, or add the link of any MapLibre style.

## Your boat and the traffic around you

Connect an NMEA 0183 gateway or a Signal K server over the network of your boat. The chart then shows your boat with its course, its track, and its laylines, and the bar shows position, speed, course, and depth.

Ships with AIS show on the chart and in a list, with the closest pass first. An alarm warns of a ship with AIS that will pass close. A boat that sends no AIS is not on the chart, so keep a lookout.

![A collision alarm for a ship that passes close](docs/docs/img/alarm.webp)

## The symbols of the IHO

Lookout runs the S-101 Portrayal Catalogue. Its rules choose the symbols and colors of an ENC. A few things are our own, such as figures in feet and the marks of your boat and the ships. An S-57 chart converts into the model of S-101 first.

You set the colors for day, dusk, and night, how much the chart shows, the safety line and the depth colors, and the text. Refer to [mariner settings](https://beetlebug.org/lookout-marine/user-guide/mariner-settings/).

## Your own line on the chart, in two commands

Your boat, AIS, NMEA 0183, Signal K, and the laylines are plugins. You can write your own in Zig:

```sh
zig build new-plugin -- org.example.downwind "Downwind line"
zig build try-plugin
```

The first command writes a plugin with its manifest and a test. The second one draws a chart of Annapolis with the line of your plugin on it, and saves the picture as `try-plugin.png`.

A plugin is a WebAssembly module in a sandbox, with a manifest that states what it may reach. It can read the data of the boat, publish its own, and draw on the chart. Refer to [the plugin guide](https://beetlebug.org/lookout-marine/developer-guide/plugins/).

## One app on a Zig core, written with AI

The chart, the charts library, and the plugins are in a core in Zig, behind one C ABI. The screens are one app in Tcl on [ztk](https://github.com/beetlebugorg/ztk), with the same screens on each system. AI writes the code, and a person decides what it does.

## For developers

```sh
zig build && zig build plugins && zig build test
```

The core is a static library with a C ABI ([`include/lookout.h`](include/lookout.h)), so you can put a chart in your own native app. The architecture and the plugin guide are in [the documentation](https://beetlebug.org/lookout-marine/).

Two pieces of it are projects of their own, each a Zig library behind its own C ABI. [tile57] is the chart engine: ISO 8211 and S-57 decode, the conversion to S-101, the portrayal catalog, and the tiles it bakes from a cell. [charttable] is the renderer: it renders a MapLibre style and its vector tiles on the GPU through Metal, Vulkan or Direct3D 12, which is also what puts a pasted style link on screen as the chart.

Contributions are welcome, and so are AI tools. A clear set of requirements, or a rough prototype of what you want, is more useful than a patch.

MIT licensed. Refer to [LICENSE](LICENSE). The components the app carries, and their terms, are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

[tile57]: https://github.com/beetlebugorg/tile57
[charttable]: https://github.com/beetlebugorg/charttable

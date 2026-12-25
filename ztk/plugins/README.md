# The plugins of Lookout Marine

**This is a proposal. No code uses it yet.** `lookout.wit` is the interface. The plugins of today still use the old one (`docs/docs/developer-guide/plugins/wire.md`).

A plugin is one WebAssembly module and a manifest. It is a program of ztk that can also reach the boat:

| Import | What it gives | Functions |
|---|---|---|
| `tk` | Its panel: buttons, fields, text, a canvas. It is the window API of ztk, with no change | 91 |
| `lookout` | The boat, the ships, a layer on the chart, a number in the bar, alarms, the network, settings | 54 |

So a program that runs in ztk today is a panel of Lookout with no change. The kits for Rust, Go, C, and JavaScript come from the same generator as those of ztk.

## A plugin in one picture

```
 the boat ──► work part ── tell ──► panel
              own thread            in its frame on the canvas of Lookout,
              no `tk`               only while it is open
                 │                      │
                 ├─ layer on the chart  ├─ layer on the chart
                 ├─ alarms              │
                 └─ number in the bar   └─ number in the bar
```

Most plugins need one of the two parts. The wind panel has no work part. AIS has no panel. A heavy plugin keeps its work off the thread of the screen, so it cannot hold up a finger.

## Events

There is one way for all of them. A function that can cause something takes a callback, and the host calls the plugin back:

```zig
pub fn app_init() void {
    const dial = tk.canvas(tk.root());
    boat.watch(&.{ "environment.wind.speedTrue", "environment.wind.directionTrue" }, struct {
        fn wind() void {
            draw(dial, boat.value("environment.wind.speedTrue"), boat.value("environment.wind.directionTrue"));
            boat.bar("Wind", boat.value("environment.wind.speedTrue"), .meters_per_second, boat.healthOf("environment.wind.speedTrue"));
        }
    }.wind);
}
```

- One callback runs at a time, and the values stay the same until it returns.
- An event that comes in this time waits.
- A watch calls back at most 10 times each second, with the newest values.
- It also calls back when a value gets old or goes away, so a plugin never shows an old boat as a live one.

## There is no bus

Plugins talk through the values of the boat. A plugin publishes a path with its own ID, such as `org.example.polar.target`, and another one watches it. The person sees who writes what, and the age and the source come with it. The bus of version 1 had one writer, `nmea0183`, and no reader in this repository.

## Rights

The manifest asks, and the person says yes to each one. A call without its right gives nothing and writes a line into the record of the plugin.

| Right | What the person reads |
|---|---|
| `read-boat`, `write-boat` | Read your instruments. Give values to the boat |
| `read-ships`, `write-ships` | Read the ships around you. Add ships |
| `draw` | Draw on the chart |
| `panel` | Show a panel and a number in the bar |
| `alarm` | Raise alarms |
| `tcp`, `udp`, `http`, `web-socket` | Connect to: and the names of the hosts |
| `store`, `files` | Keep its own data. Read a file that you open for it |

- No plugin can open a window, read the disk, or start a program. The host has no function for it.
- `tk.call` reaches only the commands that a safe interpreter has.
- The memory and the work of each part have a limit. A part that goes over it stops, and the app says so. An endless loop costs the plugin its place and not the app.
- The app draws the name of the plugin above its panel. An alarm is above each plugin.

## Two decisions

**Who paints the layer?** charttable, in the frame of the chart, as today. The chart is not on the canvas of ztk: charttable draws it on its own thread. A layer that ztk paints on top can come one frame later than the chart, and then a line swims while a finger moves the chart. The plugin does not see this. It has a layer with lines, areas, signs, and texts. When the chart itself goes onto the canvas of ztk one day, no plugin changes.

**One version until the end.** The version is 1.0.0. After the alpha, a function never changes and never goes away. New ones can come. So all six plugins below move over before the alpha, and what they need is in the interface before it is a promise.

## The plugins, in their order

| | Plugin | What it proves | Lines today |
|---|---|---|---|
| 1 | Wind, a new one, in the place of `windline` and `canvasdemo` | A panel, a number in the bar, a line on the chart, at night and on a phone | 24 |
| 2 | `laylines` | Settings, and a layer that follows the boat | 281 |
| 3 | `ownship` | The sign that must never be wrong | 610 |
| 4 | `nmea0183` | The network, and values with a source | 3,188 |
| 5 | `signalk` | WebSocket, and lists of servers | 1,901 |
| 6 | `ais` | The collision alarm. It goes last | 1,764 |

Each one runs beside the old one on the same recording first. It takes over when both give the same. For `signalk` and `nmea0183`, that includes the 57 cases that Cole ran on 25 December. After the sixth one the old interface goes away, with its kit of 6,248 lines.

## What goes away

- The bus, the frames of a plugin canvas, the 18 kinds of events, and all JSON between the app and a plugin.
- The tables. A plugin that wants one builds it in its panel. The list of the ships is a part of the app, and AIS gives it the closest pass as fields of the ship.
- The Zig kit of today. The new one comes from the generator, as for each other language.

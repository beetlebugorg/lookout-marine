---
title: Plugin reference
---

# Plugin reference

Each function that a plugin can call, from `ztk/app/guests/lookout.wit`. This page is made from that file, so change the file and not the page. The panel of a plugin also has the 91 functions of ztk, in `tk.wit`.

The modules write a name in the way of their language. `layer-line` is `lookout.boat.layerLine` in Zig.

- **Units:** meters, meters per second, degrees from true north, kelvin, and seconds.
- **A failure** gives 0, false, NaN, an empty text, or the first case of an enum. `last-error` then says why in one sentence.
- **A callback** is the function that Lookout calls when something happens. Read [Events and values](events.md).

```wit
type callback = s32
type handle = s32
type item = s32
```

## The boat

**Rights:** `read-boat`, `write-boat`.

```wit
value: func(path: string) -> f64
```

A path has the name of Signal K, such as "environment.wind.speedTrue". All values stay the same until the plugin returns. NaN is no value.

With more than one source for a value, the app takes the first good one in the order that the person gave them, and goes to the next when it gets old.

```wit
position: func() -> list<f64>
```

LAT LON of one source, never a mix of two. An old one comes too, so look at `age` or `health-of` first.

```wit
age: func(path: string) -> f64
```

The seconds since the value came. "navigation.position" is the position.

```wit
enum health { none, old, good }
health-of: func(path: string) -> health
```

`old` is a value that is too old to act on. Draw it as old.

```wit
watch: func(paths: list<string>, c: callback) -> handle
```

Calls back after a change of one of these, and when one of them gets old or goes away. At most 10 times each second.

```wit
publish: func(source: string, paths: list<string>, values: list<f64>, age: f64) -> bool
publish-position: func(source: string, lat: f64, lon: f64, age: f64) -> bool
```

Gives values to the boat, all of them or none. `age` is how old they are, in seconds. NaN says that the source has no value any more. This is also how a plugin talks to other plugins: a path with the ID of the plugin in front, such as "org.example.polar.target", is its own.

## Ships and marks of AIS

**Rights:** `read-ships`, `write-ships`.

```wit
enum ship-field { mmsi, lat, lon, speed, course, heading, age, kind, aid, virtual, off-place, distress, test }
```

Speed, course, and heading are those of the ship. `age` is the time since its last place. `kind` is the number of the type of an aid, or -1. The last five are 1 or 0: an aid, an aid that exists only on the radio, an aid that left its place, a beacon of distress, and a beacon that somebody only tests.

```wit
ships: func() -> list<f64>
ship-name: func(mmsi: f64) -> string
```

All ships in one list: the 13 fields of the first ship, then of the next one.

```wit
ships-watch: func(c: callback) -> handle
```

After a change, and when a ship goes away. A ship gets old with no event.

```wit
ship-publish: func(source: string, name: string, fields: list<f64>) -> bool
```

Gives one ship with its 13 fields. NaN leaves a field as it is, and so does an empty name. Infinity as the speed, the course, or the heading says that the ship has none now: with an old one, an alarm of a collision can stay away. The core finds a beacon of distress by its MMSI.

## The layer on the chart

**Right:** `draw`.

```wit
enum color { boat, ship, danger, track, port, starboard, warning, own }
enum symbol { boat, ship, aid, virtual-aid, distress, mark, dot, ring }
layer-line: func(points: list<f64>, c: color, width: f64, dash: bool) -> item
layer-area: func(points: list<f64>, c: color, opacity: f64) -> item
layer-symbol: func(s: symbol, lat: f64, lon: f64, turn: f64, c: color) -> item
layer-text: func(lat: f64, lon: f64, text: string, c: color) -> item
item-coords-set: func(i: item, points: list<f64>)
```

One layer for each plugin, below each alarm and above the chart. The points are LAT LON LAT LON ... An item stays until the plugin deletes it, and the app moves it with the chart in the same frame. The names are those of the canvas of `tk`.

```wit
item-old: func(i: item, on: bool)
```

Something that is too old to act on: the app draws an outline and no fill.

```wit
item-turn: func(i: item, turn: f64)
item-color: func(i: item, c: color)
```

Turns a symbol: degrees clockwise from north.

```wit
item-follow: func(i: item, on: bool)
```

The item moves with the boat between two positions of the GPS. A symbol and a text stand on the boat then. A line keeps its shape, and its first point is on the boat.

```wit
item-ship: func(i: item, mmsi: f64)
```

The symbol is this ship. Its alarm and its row on the page "Ships around you" then open its card.

```wit
item-bind: func(i: item, c: callback)
item-card: func(i: item, title: string, lines: list<string>)
item-delete: func(i: item)
```

A tap on a symbol or a text. The app shows its card too: the title, or the name of the plugin, and the lines. "Speed: 5 kn" is a line with a name.

```wit
view: func() -> list<f64>
view-watch: func(c: callback) -> handle
```

WEST SOUTH EAST NORTH and the scale of the part of the chart that shows.

## The look of the app

These need no right.

```wit
type rgba = u32
enum shade { card, ink, soft, line, accent, warn, bad }
color-of: func(s: shade) -> rgba
```

A widget has the colors of the app already. This is for a drawing of the plugin: 0xRRGGBBAA, as `tk` takes it.

```wit
look-watch: func(c: callback) -> handle
```

Calls back when these colors change, as at night.

```wit
enum unit { none, meters, meters-per-second, degrees, kelvin, seconds, percent }
in-words: func(value: f64, u: unit) -> string
```

A number in words, in the units of the person: "12.4 kn", "24 ft", "075°".

## The bar at the foot

**Right:** `panel`.

```wit
bar: func(name: string, value: f64, u: unit, h: health)
```

One number of the plugin, which the app draws like speed and depth. A press opens the panel. The app greys it when it is `old`. The name has 24 letters at most, and it cannot be one of a number of the boat, such as "Speed".

## Alarms

**Right:** `alarm`.

```wit
enum level { alarm, warning, notice }
alarm: func(key: string, l: level, title: string, text: string, mmsi: f64) -> bool
```

One `key` is one alarm. A second call changes its words. `mmsi` is the ship that it is about, which the app then shows on the chart, or 0. After the person answered an alarm it goes away when nobody repeats it for 2 minutes.

```wit
alarm-over: func(key: string, text: string)
```

Its reason is over. Only the person puts away an alarm that sounded, and `text`, if there is one, says what happened: "The ship passed at 0.4 nm".

```wit
enum ship-state { fine, old, warning, danger }
ships-judge: func(fields: list<f64>)
```

What the plugin found out about each ship, for the page "Ships around you". Each call replaces the last one. A ship has four numbers: its MMSI, how near it comes in meters, the seconds until then, and the number of its state. Seconds below 0 mean that it moves away. Meters with no seconds mean that it keeps its distance. NaN is unknown. The page has the ships of this list, and those with `danger` stand first.

## The network

**Rights:** `tcp`, `udp`, `http`, `web-socket`. Each one needs its hosts in the manifest.

```wit
enum net-event { opened, data, closed }
tcp: func(host: string, port: s32, c: callback) -> handle
udp: func(port: s32, c: callback) -> handle
web-socket: func(url: string, c: callback) -> handle
http-get: func(url: string, c: callback) -> handle
```

Each one calls back when it opens, with each piece of data, and at its end. The app does not try again by itself. A piece of TCP has 65,536 bytes at most. A host is a name or an address, and the manifest names each one: "local" is all of the network of the boat.

```wit
send: func(h: handle, data: list<u8>) -> bool
event-net: func() -> net-event
```

For TCP and WebSocket. A WebSocket sends and gets text only.

```wit
event-data: func() -> list<u8>
```

The data, or why it closed. For `http-get`, all of the body with `closed`.

```wit
event-status: func() -> s32
```

The status of HTTP, such as 200, or the code that a WebSocket closed with. 0 when no answer came.

## Settings

These need no right.

```wit
setting: func(key: string) -> string
```

The manifest names the settings, and the app shows them. It also names the services that the app looks for in the network of the boat. A list has items, and `setting` gives a field of one: "servers/local/host". A switch gives "1" or "0".

```wit
setting-items: func(key: string) -> list<string>
settings-watch: func(c: callback) -> handle
```

The ID of each item, in the order of the person.

## Its own data

**Right:** `store`.

```wit
store-get: func(key: string) -> list<u8>
store-set: func(key: string, data: list<u8>) -> bool
```

It stays when the app closes: 1,000,000 bytes in all, and 65,536 for one key. An empty value removes the key.

## For each plugin, with no right

```wit
tell: func(message: list<u8>)
told: func(c: callback) -> handle
timer: func(seconds: f64, again: bool, c: callback) -> handle
```

Between the two parts of one plugin.

```wit
end: func(h: handle)
```

Ends a watch, a timer, or a connection.

```wit
now: func() -> f64
clock: func() -> f64
```

Seconds since 1970, and a clock that never jumps.

```wit
enum state { starting, running, waiting, stopped, notice }
status: func(source: string, s: state, text: string)
```

One line for the person, on the page of the plugin. `source` is the ID of an item of a list, such as one connection, or a name of the plugin. The text of a `notice` stands on the chart too, such as "No ships heard for 3 min".

```wit
script: func() -> string
last-error: func() -> string
log: func(text: string)
```

The text of main.tcl of a plugin that is written in Tcl.

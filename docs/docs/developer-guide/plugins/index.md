---
id: index
title: Plugins
sidebar_position: 1
---

# Plugins

A plugin is a WebAssembly module and a small JSON manifest. You write the module
and compile it to wasm. The manifest says who the plugin is and what it is
allowed to do. Lookout loads the pair, runs the module in a sandbox, and gives it
a fixed set of calls into Lookout.

You write one to get something off your boat and onto the chart. **You write it
in Zig,** with the SDK `plugins/common/lk2.zig`. The target is
`wasm32-freestanding`, and a module is 80 to 170 KB.

One rule comes first: **a plugin is single-threaded, and it runs only while the
host is calling into it.** No threads, no sleeping. Do the work in the handler and return; to wake up later,
ask for a timer.

Start with [Build your first plugin](build-your-first.md): a manifest, one
file, and a dashed line drawn on a real chart, with every command on the way.
[Recipes](recipes.md) is what to read next, one page with a dozen things a
plugin might do and a complete short listing for each.
[The plugin SDK](sdk/index.md) is the reference both of them call.

## What you can build

There are two jobs. Most plugins do one of them; some do both.

**Publish.** Turn a data source into values the whole app can use. Your plugin
opens a TCP connection to something on the boat's network, such as a NMEA 0183
multiplexer or a Signal K server, parses what comes back, and writes values
into the **vessel store**. That store is Lookout's single table of current boat
data, keyed by path: `navigation.position`,
`environment.depth.belowTransducer`, and so on. It can write AIS contacts into
the **AIS store** the same way, keyed by MMSI. Position, heading, course and
speed in the vessel store are what put the boat on the chart and drive follow
mode and course-up. Without a publishing plugin, Lookout has no position.

**Draw.** Put your own geometry on the chart. Your plugin posts objects
(symbols, lines and filled areas, in longitude and latitude) to the **overlay**,
a retained layer the core draws along with the chart. Retained means you post an
object once and it stays until you replace it or delete it. Laylines, a guard
ring, a route, an anchor-watch circle, a tide arrow, the track you have sailed.

What a plugin does not do is touch the machine. Inside the module there is no
socket, no file, no thread and no frame. You ask the host, Lookout's plugin
runtime. If your manifest asked for the permission, the host does it.

```
        the boat's network              the mariner's settings
                │                                │
                ▼                                ▼
   ┌───────────────────────────────────────────────────────┐
   │  your plugin:  <id>.wasm  +  <id>.manifest.json       │
   │  Zig · single-threaded                                │
   └──────────────┬────────────────────────────────────────┘
                  │  the calls into Lookout, each one checked
                  │  against your manifest
                  ▼
   ┌───────────────────────────────────────────────────────┐
   │  the host   sockets, timers, events, one thread for   │
   │             your plugin and nobody else's             │
   │             the vessel store · the AIS store          │
   │             the overlay                               │
   └──────────────┬────────────────────────────────────────┘
                  ▼
          the core renders the frame
```

## Where your plugin shows up

Your manifest can declare settings: numbers and toggles. They appear in the
app's settings window as ordinary chart settings, filed under the topic they
belong to: a collision-alarm limit sits under Alarms beside every other alarm.
The app does not say which plugin added a setting.

The Plugins page of the settings window lists every plugin. It shows the status
line of your plugin and a switch for each permission. It is also where the
mariner installs a plugin and removes one.

Write your labels for someone at the helm setting up a boat, not for someone
administering software.

## What runs today

Five plugins ship inside Lookout and are the worked examples: `nmea0183` and
`signalk` publish, and `ownship`, `ais` and `laylines` draw.

Plugins run in Lookout on macOS, Linux, Windows, Android and iOS. The same
`.wasm` file runs on all of them, so you compile your plugin once.

Your module is interpreted on every platform, by the WebAssembly engine of
[ztcl]. There is no JIT: iOS refuses a process that asks the operating system for
executable pages at run time. Interpreted code runs well short of native speed, so
keep event handlers small.

Lookout's own plugins run the same way. A package you install carries
`manifest.json` and one `.wasm` and nothing else. A package holding anything more
is refused by name, native code above all: nothing could check that it stays
inside its own memory.

The host is in each build of Lookout. `-Dplugins=false` leaves it out.

Built and usable today:

- [The imports](wire.md#the-imports) and [the capabilities](wire.md#the-capabilities).
- WASI preview1, bounded to a language floor: no filesystem, no sockets, no
  environment, no sleeping. A plugin made with the SDK does not need it.
- The vessel store, with an election between competing sources and one 5 s
  staleness window, and the AIS store, MMSI-keyed and aged.
- The retained overlay: symbols, lines, areas, canvases, colour tokens, pick
  payloads for hover and tap, and an own-ship anchor the core moves for you every
  frame.
- Tables: a dialog that your plugin fills and the mariner sorts.
- Packages: one `.lkplug` file that a mariner installs from the settings window.
- The bus: named topics on which plugins send each other frames.
- Settings: number, toggle and text fields declared in your manifest, grouped
  into Lookout's own settings tabs, applied hot without a restart.
- Lists: a group the mariner adds rows to, delivered as a JSON array with a
  stable id per row. The `nmea0183` and `signalk` plugins each use one to hold
  several TCP connections at once, each with its own socket and its own pause
  switch. Both file their list under the same settings tab, so one Connections
  page holds a section per plugin.
- Per-row status: a status may carry an `items` array, one entry per row, so an
  app can show "connected, 44 msg/s" beside one connection and "paused" beside
  another.
- One dispatch thread per plugin, a 1 s watchdog, a per-plugin event queue with
  backpressure, and a fault path that erases everything a dead plugin drew.
- `lookout-plugin-dev`, a harness that runs your plugin against a recorded log
  and renders the result to a PNG.

## The wire protocol is version 1 and unstable {#the-abi-is-version-0-and-unstable}

Your module reports the protocol version it speaks. It is 1, and Lookout refuses
any module that reports another number. The number confirms that the module and
Lookout agree on the protocol today; it does not promise the protocol will stay
the same.

Everything on [the wire protocol page](wire.md) can change: event kinds, payload formats,
capability names, the manifest schema. There is no deprecation period and no
compatibility shim, and the version number is not raised for every change, so a
plugin built against an older Lookout may still load and then misread what it is
handed. What that means for you:

- Pin the Lookout commit you built and tested against, and treat moving to a
  newer one as work.
- Re-run your plugin in [the dev harness](dev-harness.md) after every move. It
  prints the store, the overlay and the denied calls, which is where a silent
  protocol change shows up first.
- Expect the plugins in `plugins/` to change with the core. They are built
  in the same tree, and the protocol changes when they need something different.
  Nothing holds it still for a plugin outside this tree.

## Where to go next

| Page | What it is |
|---|---|
| [Build your first plugin](build-your-first.md) | The walkthrough in Zig: a directory, a manifest, a module, the harness, Lookout |
| [Recipes](recipes.md) | One recipe per thing you might want to do, with the permissions it needs |
| [The plugin SDK](sdk/index.md) | The API you write against: the entry points, inputs, drawing, settings, connections |
| [The wire protocol](wire.md) | The reference under the SDK: imports, event kinds, payload formats, the manifest |
| [The rules](rules.md) | The rules the host enforces, and the reason behind each one |
| [The dev harness](dev-harness.md) | `lookout-plugin-dev`: the replay log, what it prints, and golden tests |

## The code worth reading

The plugins that ship with Lookout are worked examples of everything on these
pages. Read them in this order; each one adds something.

```
plugins/common/lk2.zig     the plugin library: inputs, draw, settings, connections
plugins/common/lk.zig      the raw shim under it: the externs, a scratch arena, JSON helpers
plugins/laylines/          two close-hauled lines from the true wind, the simplest one
plugins/windline/          one line downwind, and the shortest plugin there is
plugins/ownship/           the boat: symbol, heading line, course vector, track
plugins/nmea0183/          TCP clients, NMEA 0183 and AIVDM parsing, publishing, a settings list
plugins/signalk/           a second publisher: a JSON line protocol, a unit conversion, one seam per transport
plugins/ais/               targets, CPA/TCPA, the collision alarm, aids to navigation
src/plugin/                the host: the imports, the grants, the stores, the watchdog
```

`nmea0183` and `signalk` are worth reading as a pair. They do the same job from
two protocols and land in the same stores, so what differs between them is the
part that is yours to write: the wire format, the units, and how a source behaves
when it cannot tell which vessel a value belongs to.

Read `src/plugin/` when this documentation and Lookout disagree. The code is the
authority.

[ztcl]: https://github.com/beetlebugorg/ztcl

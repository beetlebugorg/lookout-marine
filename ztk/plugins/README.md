# The plugins of the new app

`lookout.wit` is the interface, version 2. **It is a proposal: no plugin uses it, and the app still speaks version 1** (`docs/docs/developer-guide/plugins/wire.md`).

## What is different

| Version 1 | Version 2 |
|---|---|
| Each position, ship, line, and row is JSON text | Records with types. JSON is left for the settings and the manifest |
| Each failure is -1, and the reason is only in the log | A named error, and a sentence for it |
| A bad object is left out, and the rest goes on | The same for values and ships: a wrong depth never costs the position beside it. For the rest, all of a call or nothing, so a fault shows at the first try |
| 27 functions, with one way to close for each kind of handle | 29 functions, with one `close`, and one `send` for TCP and WebSocket |
| An alert goes away only with the plugin | `alert-end` ends it when its reason is over |
| 18 kinds of events, three of them for a WebSocket | 15 kinds, the same ones for each connection |
| A clock stops a plugin that runs too long | Units of work stop it, so it stops at the same place on each machine |
| A plugin that failed is off until the next start of the app | It starts again three times, with a longer wait each time |

## What stays

- The rights in the manifest, with their names and their lists of servers.
- One event at a time. A plugin has no thread and cannot sleep.
- The chart shows an object until the plugin changes it. The app draws no frame for a plugin.
- SI units, and colors as names, so day and night are right.
- The settings and the tables stand in the manifest, so a screen can show them with no plugin running.

## What a screen needs

`lookout::plugin` hides the version, so a page does not change when a plugin moves to version 2. Two things are new for it: a state `restarting` with the reason, and the time of the next start.

## The order

1. The core moves to Zig 0.17.
2. The engine of ztcl takes the place of WAMR, still with version 1.
3. `tools` makes the host side and the Zig kit from `lookout.wit`. `windline` is the first test.
4. `ownship`, `nmea0183`, `signalk`, `laylines`, then `ais`, the last one because it has the alarm.
5. Version 1 goes away.

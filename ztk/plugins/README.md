# The plugins of the new app

`lookout.wit` is the interface, version 2. **It is a proposal: no plugin uses it, and the app still speaks version 1** (`docs/docs/developer-guide/plugins/wire.md`).

## What is different

| Version 1 | Version 2 |
|---|---|
| Each position, ship, line, and row is JSON text | Records with types. JSON is left for the settings and the manifest |
| Each failure is -1, and the reason is only in the log | A named error, and a sentence for it |
| A bad object is left out, and the rest goes on | The same for values and ships: a wrong depth never costs the position beside it. For the rest, all of a call or nothing, so a fault shows at the first try |
| 27 functions, with one way to close for each kind of handle | 30 functions, with one `close`, and one `send` for TCP and WebSocket |
| An alert ends 2 minutes after the person acknowledged it | `alert-end` says that its reason is over. Only a person ends an alarm |
| 18 kinds of events, three of them for a WebSocket | 15 kinds, the same ones for each connection |
| A clock stops a plugin that runs too long | Units of work stop it, so it stops at the same place on each machine |
| A connection is a number of a row, which moves when the person deletes the row above | `source` gives a number that stays with the item |
| A tap on a ship shows ready text, and the table shows units | Both have numbers, and the app writes them in the units of the person |

## What stays

- The rights in the manifest, with their names and their lists of servers.
- One event at a time. A plugin has no thread and cannot sleep.
- The chart shows an object until the plugin changes it. The app draws no frame for a plugin.
- SI units, and colors as names, so day and night are right.
- The settings and the tables stand in the manifest, so a screen can show them with no plugin running.

- A plugin that fails starts again after 1, 5, and 30 seconds, and has its three starts back after 5 minutes without a fault.
- A plugin that can raise alarms and does not start again leaves an alarm of the app: "AIS targets has stopped". Its own alerts are gone, and silence would say that all is well.

## What a screen needs

`lookout::plugin` hides the version, so a page does not change when a plugin moves to version 2. New for it are the states `retrying` and `waiting`. `waiting` names the setting that is missing, so a page can show a button to it.

## The order

1. The core moves to Zig 0.17.
2. The engine of ztcl takes the place of WAMR, still with version 1.
3. `tools` makes the host side and the Zig kit from `lookout.wit`. `windline` is the first test.
4. `ownship`, `nmea0183`, `signalk`, `laylines`, then `ais`, the last one because it has the alarm.
5. Version 1 goes away.

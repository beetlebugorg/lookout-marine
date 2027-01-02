# The plugins of Lookout Marine

**To write a plugin, read [the guide](../../docs/docs/developer-guide/plugins/index.md).** This page is for who works on the interface itself.

[`lookout.wit`](../app/guests/lookout.wit) is the interface, and all plugins of the app use it.

## The files

| File | What it has |
|---|---|
| `../app/guests/lookout.wit` | The interface. The app reads this file at its start, so a new function is one line here and one proc in `app/guest.tcl` |
| `make.sh` | Builds a plugin from a folder, and its package |
| `reference.tcl` | Writes the reference page of the guide from the WIT file |
| `ring/` | The first plugin of the guide. It is no part of the app |
| `tcl/` | The module that runs a plugin in Tcl, and three plugins: `ring`, `test-boat`, and `sounder`. `tcl/links.tcl` is `lookout::links`, as `lookout/links.zig` is for Zig. `zig build guests` builds the module too |
| `lookout.tcl`, `lookout/` | Writes the Zig module from the two WIT files, with their comments |
| `wind/` | The wind panel, 110 lines. `../app/guests` has its manifest |
| `laylines/` | The laylines, 98 lines |
| `../../plugins/nmea0183/work.zig` | NMEA 0183 in 180 lines. |
| `../../plugins/signalk/work.zig` | Signal K over TCP and WebSocket, 220 lines, with the same `lookout.Links` for its connections |
| `../../plugins/ownship/work.zig` | The boat, its two lines, and its track, 150 lines. `lookout.Line` and `lookout.Symbol` show, move, and hide a drawing |
| `../../plugins/ais/work.zig` | The ships on the chart and the collision alarm. The ruling is `../../plugins/ais/judge.zig` |
| `../app/guest.tcl` | The host: the frame, the rights, and each function |
| `../app/guest/package.tcl` | A plugin from a file: the checks, the question, and its place on the disk |
| `../app/guest/record.tcl` | The record of what each plugin did |
| `../test/app/guest/bad.zig` | A plugin that loops, reads with no right, and wants a file |

Use exactly Zig 0.17.0, from [ziglang.org](https://ziglang.org/download/): another version gives other bytes, so nobody could check a package against the source.

`zig build` in `ztk/` builds the plugins of the app, and `zig build guests` only them. Both write them into `../app/guests`, where `ztk test` reads them. Git has no wasm file:

```sh
cd ztk && zig build guests
(cd plugins && ztk --headless --allow file,channels reference.tcl)
ztk test test/app/guest.test test/app/guide.test
```

## Adding a function

1. Add it to `lookout.wit`, with a comment for the reference. From the first release that takes plugins of strangers, a function never changes and never goes away.
2. Add `guest::do::NAME` to a file of `../app/guest`, and its right to `rights` in `../app/guest.tcl`. A function with no right in that list does not run.
3. Say in `guest::About` what the record has of it.
4. Run `lookout.tcl` and `reference.tcl`.
5. Give it a line in `interface.txt`. `interface.tcl` prints all lines. After that first release a new line has a new version, which also goes into `lookout.wit` and into `api` of `../app/guest/package.tcl`.

`test/app/guide.test` is red when a function changes and its line does not, also after a new pin of ztk that changes `tk.wit`. In CI, `interface.sh` compares the lines with those of the last release. No test sees a change of the meaning, such as knots in place of meters per second. That is for the reader.

## The record of what a plugin did

Each plugin has a page "What it did". It has each value that the plugin read or gave, each server that it reached with the number of bytes, each alarm, and each thing that it was not allowed. The names are in it, and never a value: no position, and no more of a URL than its server.

| | |
|---|---|
| Where | `plugin-record.jsonl` in the folder of `settings.json`. A file has 1 MB at most, and four older ones stay |
| A line | One JSON object: the plugin, the SHA-256 of its module, what it did, how many times, and how many bytes |
| How often | The first time gives a line at once. The next times count, and one line has the sum each hour |
| Against a change | `prev` has the SHA-256 of the line before, and `sig` the Ed25519 signature of the line. The page checks each line when it opens |

A line that somebody changed, added, or took out of the middle shows on the page. Who owns the computer can still throw the whole record away, or cut its end off. A plugin has no way to the file (`app/guest/record.tcl`).

## Two decisions

**Who paints the layer?** charttable, in the frame of the chart, as today. The chart is not on the canvas of ztk: charttable draws it on its own thread. A layer that ztk paints on top can come one frame later than the chart, and then a line swims while a finger moves the chart. The plugin does not see this. It has a layer with lines, areas, signs, and texts. When the chart itself goes onto the canvas of ztk one day, no plugin changes.

**One version until the end.** The version is 1.0.0. From the first release that takes plugins of strangers, a function never changes and never goes away. New ones can come. So all plugins of the app moved over before the alpha, and what they need is in the interface before it is a promise.


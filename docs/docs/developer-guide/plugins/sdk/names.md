---
id: names
title: Names and limits
---

# Names and limits

Every public name of the SDK, for a look while you write. The other pages show how to use
them. `lk` is `@import("lk2")`.

## Functions and types

| Name | What it is | Page |
|---|---|---|
| `lk.plugin(P)` | registers the plugin | [The plugin SDK](index.md#registering-the-plugin) |
| `lk.subscribeNumber(path, InputOpts)` | an input with an `f64` | [Subscribing to data](subscribing.md) |
| `lk.subscribePosition(path, InputOpts)` | an input with a `Point` | [Subscribing to data](subscribing.md) |
| `lk.subscribeAis(AisOpts)` | the AIS targets, each an `lk.Target`: `targets`, `find`, `heard` | [Subscribing to data](subscribing.md#reading-ais-targets) |
| `lk.subscribeAlso(paths) i32` | paths beside the inputs | [The raw calls](raw.md#reading-a-path-that-is-no-input) |
| `lk.Point` | a latitude and a longitude, with `destination`, `bearingTo`, `distanceTo`, `valid` | [Drawing on the chart](drawing.md#working-with-positions) |
| `lk.nm(n)`, `lk.knots(mps)`, `lk.normalizeDeg(d)`, `lk.wrapLon(d)` | units and angles | [Drawing on the chart](drawing.md#working-with-positions) |
| `lk.Chart` | what `draw` gets: `line`, `symbol`, `area`, `canvas`, `status`, `degraded` | [Drawing on the chart](drawing.md) |
| `lk.Color`, `lk.Sym`, `lk.Anchor` | the colors, the symbols, and `fixed` or `ownship` | [Drawing on the chart](drawing.md) |
| `lk.Canvas` | what `c.canvas` gives you | [Drawing with a canvas](canvas.md) |
| `lk.table(TableOpts)` | a dialog with rows: `isOpen`, `upsert`, `remove` | [Subscribing to data](subscribing.md#filling-a-dialog) |
| `lk.Publish`, `lk.Upsert` | batches of values, and of AIS targets | [Publishing data](publishing.md) |
| `lk.Hold(Values)`, `lk.sourceId(name)` | keeps each value on one source: `take`, `drop` | [Publishing data](publishing.md#keeping-to-one-receiver-of-a-stream) |
| `lk.Variation`, `lk.trueHeading(magnetic, variation)` | a true heading from a magnetic one: `set`, `get` | [Publishing data](publishing.md#making-a-true-heading-from-a-magnetic-one) |
| `lk.Echo`, `lk.mmsiOf(text)` | knows your own transponder from a ship: `here`, `hides` | [Publishing data](publishing.md#leaving-out-your-own-transponder) |
| `lk.busPublish(topic, bytes) i32` | sends a frame to other plugins | [Subscribing to data](subscribing.md#the-bus) |
| `lk.ViewBox` | the chart on the screen, for `onView` | [Subscribing to data](subscribing.md#reading-the-chart-view) |
| `lk.Num`, `lk.Flag`, `lk.Text`, `lk.Tab` | the kinds of a setting, and the tab of a group | [Adding settings](settings.md) |
| `lk.settings(G)` | the settings that are in force | [Adding settings](settings.md) |
| `lk.connections(ConnOpts)`, `lk.Endpoint` | a list of connections, and where one goes | [Connecting to instruments](connections.md) |
| `lk.Str(n)` | a text of at most `n` bytes: `text`, `set`, `append`, `clear`, `full`, `eql` | [Connecting to instruments](connections.md#the-connection-object) |
| `lk.say(State, fmt, args)` | the status line, from any place | [Drawing on the chart](drawing.md#posting-the-status-line) |
| `lk.alert(Severity, title, body)`, `lk.alertKeyed(key, …)` | an alert | [Logging, clocks and alerts](alerts.md) |
| `lk.clearAlert(key)` | the end of an alert | [Logging, clocks and alerts](alerts.md) |
| `lk.log(Level, fmt, args)`, `lk.nowMs()`, `lk.monoMs()`, `lk.scratch()` | the log, the clocks, and memory for one call | [Logging, clocks and alerts](alerts.md) |
| `lk.raw` | timers, storage, the network, files | [The raw calls](raw.md) |

## Kinds with fixed values

| Name | Values |
|---|---|
| `lk.Color` | `ownship`, `target`, `target_danger`, `track`, `layline_port`, `layline_stbd`, `warning` |
| `lk.Sym` | `ownship`, `target`, `aton`, `aton_virtual`, `target_old`, `aton_old` |
| `lk.Anchor` | `fixed`, `ownship` |
| `lk.State` | `starting`, `running`, `degraded`, `stopped` |
| `lk.Severity` | `alarm`, `warning`, `notice`, `caution` |
| `lk.SourceKind` | `derived`, `sent` |
| `lk.Level` | `debug`, `info`, `warn`, `err` |
| `lk.Tab` | `display`, `depths`, `text`, `charts`, `vessels`, `alarms`, `connections`, `advanced` |
| `lk.ColumnType` | `distance`, `speed`, `bearing`, `duration`, `number`, `text`, `flag` |
| `Canvas.Space` | `points`, `geo` |
| `Canvas.Weight` | `regular`, `bold` |
| `Canvas.Cap` | `butt`, `round`, `square` |
| `Canvas.Join` | `miter`, `round`, `bevel` |
| `Canvas.Align` | `left`, `center`, `right` |

## Options of a declaration

A field without a default must be there.

| Type | Fields and defaults |
|---|---|
| `lk.InputOpts` | `label = ""`, `max_age_ms = 5_000`, `optional = false` |
| `lk.AisOpts` | `max = 128`, `max_age_ms = 600_000`, `aton_max_age_ms = 1_800_000`, `turns = null` |
| `lk.TableOpts` | `key`, `title`, `menu`, `columns`, `sort = null`, `at = null` |
| `lk.Column` | `key`, `label = ""`, `type` |
| `lk.TableSort` | `key`, `ascending = true` |
| `lk.TableAt` | `lat`, `lon`: the names of two fields of a row |
| `Canvas.Opts` | `at = null`, `anchor = .fixed`, `space = .points`. Only a canvas on own ship can leave out `at`. |

The options of `lk.ConnOpts` are in [Connecting to instruments](connections.md#the-declaration).

## Calls of a canvas

An angle is in degrees, and grows clockwise on the screen. For `arc`, 0 points along `x`.

| Call | What it does |
|---|---|
| `beginPath()`, `closePath()` | begins an empty path, and joins its end to its start |
| `moveTo(x, y)`, `lineTo(x, y)` | sets the pen, and draws a line |
| `quadTo(cx, cy, x, y)` | a curve with one control point |
| `bezierTo(c1x, c1y, c2x, c2y, x, y)` | a curve with two control points |
| `arc(cx, cy, r, from_deg, to_deg, ccw)` | a part of a circle |
| `fill()`, `stroke()` | paints the path, or its line |
| `clip()` | keeps what comes next inside of the path |
| `fillStyle(Style)`, `strokeStyle(Style)` | `.rgba`, `.token`, `.linear`, or `.radial`. A `Stop` of a gradient has `t` from 0 to 1, and a `ColorSpec`: `.rgba` or `.token`. |
| `lineWidth(w)`, `lineCap(Cap)`, `lineJoin(Join)` | the line, in points of the screen |
| `font(size_pt, Weight)`, `textAlign(Align)`, `fillText(text, x, y)` | text. `y` is the base line. |
| `translate(dx, dy)`, `rotate(deg)`, `scale(sx, sy)` | moves, turns, or scales what comes next |
| `screenAligned(on)` | keeps what comes next level when the chart turns |
| `save()`, `restore()` | keeps the styles and the transform, and brings them back |
| `done()` | ends the canvas. Call it one time. |

## Limits

Each limit below is a constant of `lk`, so your code can use it.

| Constant | Value | What happens over it |
|---|---|---|
| `max_objects` | 1024 | The object is not drawn, and the status line shows how many are not. |
| `scene_bytes` | 256 KiB | The object waits for the next call. The status line shows how many wait. |
| `max_object_id` | 48 bytes | The id is cut. |
| `max_canvas_cmds` | 2048 | The rest of the canvas is not drawn. |
| `max_canvas_text` | 256 bytes | The text is cut. |
| `max_canvas_stops` | 8 | The other stops are left out. |
| `max_columns` | 16 | The plugin does not compile. |
| `max_rows` | 256 | The other rows are left out. |
| `max_row_id` | 32 bytes | The row is left out. |
| `table_bytes` | 128 KiB | The row waits for the next update. |
| `max_subscribe_paths` | 16 | `subscribeAlso` answers -1. |

| Constant | Value | What it is |
|---|---|---|
| `default_max_age_ms` | 5 s | how long an input is fresh |
| `default_draw_rate_ms` | 1 s | the time between two calls of `draw` |
| `default_ais_max_age_ms` | 10 minutes | how long a vessel stays |
| `default_aton_max_age_ms` | 30 minutes | how long an aid to navigation stays |
| `table_min_interval_ms` | 950 ms | the time between two updates of a table |
| `nm_m` | 1852 | the metres of a nautical mile |
| `api_version` | 1 | the version of the wire protocol |

[The raw calls](raw.md#staying-inside-the-budgets) has the limits of memory, time, and the
network.

## Tests of a manifest

The manifest repeats what the code declares. These functions compare the two in a test of
your plugin.

| Call | What it does |
|---|---|
| `lk.expectManifest(text, .{Settings})` | fails when the settings of the manifest are not those of the code, and prints the right ones |
| `lk.expectTables(text, .{Targets})` | the same, for the tables |
| `lk.groupList(Settings)` | the groups of the settings, as a list of types |
| `lk.settingsJson(.{Settings})`, `lk.tablesJson(.{Targets})` | the text for the manifest |
| `lk.tableJson(TableOpts)` | the text of one table |

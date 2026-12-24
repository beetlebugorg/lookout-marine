# Demos that play by themselves

The app uses itself as a person does: each finger goes through the real window, and a soft circle shows it.

```sh
zig-out/bin/lookout demo/play.tcl demo/annapolis.demo           # one time
zig-out/bin/lookout demo/play.tcl demo/annapolis.demo -again    # again and again, for a table
```

A path of a chart (`.pmtiles`) at the end opens this chart too. A touch, a click, or a key stops the demo, and the app goes on from there.

**The boat of a demo is not real.** So no file of the app itself can start it, "Demo" stands at the top for as long as a demo plays, and the boat ends with it. Do not play a demo on a boat that is under way.

| Demo | What it shows |
|---|---|
| `annapolis.demo` | A boat sails from the bay to the mouth of Spa Creek |
| `what-is-that.demo` | A press on two buoys and on a light, and the app says what they are |
| `night.demo` | The harbor by day and by night |
| `depth.demo` | A safety line of 3 meters in place of 10, and the water that is deep enough shows. Only for a device that no boat uses: when a person stops it in the middle, the safety line stays where it was then |

## A demo is a text

One step in each line, and `#` begins a comment. Places are degrees, latitude first. An unknown word is an error with its line.

| Step | What it does |
|---|---|
| `start LAT LON ZOOM` | The chart is there at once, with no finger |
| `boat TIMES KNOTS LAT LON LAT LON ...` | A boat sails this way, `TIMES` faster than real, and says `KNOTS`. It sends NMEA 0183 on port 10110 of this device, where the app looks by itself |
| `move LAT LON SECONDS` | Drags until this place is in the middle, with as many strokes as it needs |
| `zoom LEVELS SECONDS` | Two fingers. 1 is twice as large, -1 is half |
| `tap LAT LON` | A press on this place of the chart |
| `tap NAME` | A press on the control that has this name for a person |
| `try NAME` | The same, and nothing when no such control shows. For a step that only one size of window has |
| `wait SECONDS` | |

`test/core/demo.tcl` is the test of the player. It needs a display: with none, the time is not real, and each press becomes a long one.

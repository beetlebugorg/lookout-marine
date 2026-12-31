# Demos that play by themselves

The app uses itself as a person does: each finger and each click goes through the real window. A small window gets a finger, with a soft circle. A wide one gets a mouse, with a pointer.

```sh
zig-out/bin/lookout demo/play.tcl demo/annapolis.demo           # one time
zig-out/bin/lookout demo/play.tcl demo/annapolis.demo -again    # again and again with no seam, for a table
zig-out/bin/lookout demo/play.tcl demo/annapolis.demo -finger   # or -mouse, whatever the window is
zig-out/bin/lookout demo/play.tcl demo/film-phone.demo -size 390x844    # a window of this size
```

The demo begins when its chart is there: before the first step it waits until the chart has something in the middle of the first `start`, for up to three minutes. When none comes, it stops with a line that names the place, and with `-again` it waits anew.

A path of a chart (`.pmtiles`) at the end opens this chart too. A touch, a click, or a key stops the demo, and the app goes on from there, with the settings that the person had before.

**The boat and the ship of a demo are not real.** So no file of the app itself can start them, and "Demo" stands at the top for as long as a demo plays. The app keeps a ship for three minutes after its last report, so "Demo" stays at the top until then. Do not play a demo on a boat that is under way.

| Demo | What it shows |
|---|---|
| `annapolis.demo` | One minute on board. The boat sails in between buoys 7 and 8, and a person looks around |
| `anchorage.demo` | A person on board looks for a place to anchor, and the boat sails on |
| `what-is-that.demo` | A press on two buoys and on a light, and the app says what they are |
| `cross.demo` | The cross on a touch screen: a finger moves the chart, the cross names what lies under it, and a press opens the report |
| `night.demo` | The harbor by day and by night |
| `film.demo` | The film at the top of the website, on a computer. `scripts/film.sh` films it |
| `film-phone.demo` | The end of that film, on a phone: a finger moves the chart, and the cross says the depth under it |
| `depth.demo` | A safety line of 3 meters in place of 10, and the water that is deep enough shows. |

## A demo is a text

One step in each line, and `#` begins a comment. Places are degrees, latitude first. An unknown word is an error with its line.

| Step | What it does |
|---|---|
| `start LAT LON ZOOM` | The first view. The demo shows it when its picture is whole. In a new round a hand goes back there |
| `way LAT LON LAT LON ...` | The way of the boat. It turns in a bow at each corner, inside the line |
| `depths DEPTH DEPTH ...` | The depth in meters at each point of the `way` before, as the chart prints it there. Between two points it changes evenly. With no such line, the depth comes from the depth area under the boat, and in deep water such an area is too wide to fit the soundings |
| `boat METERS KNOTS` | The boat is on the way, this far from its start, and sails at its true speed. In a new round it sails on. Near the end of the way it begins anew at the next `boat` that finds it off the screen. It sends NMEA 0183 on port 10110 of this device, where the app looks by itself, with the depth of the chart |
| `speed KNOTS SECONDS` | The boat goes to this speed in this time |
| `ship METERS DEGREES SECONDS ?NAME?` | A made-up ship comes from this far away, so many degrees to the right of the bow, and crosses 100 meters behind the boat after this time. So the app warns of it, and `tap "OK, *"` answers. Its way is straight: look on the chart that it crosses no land |
| `back SECONDS` | A press on "Back to boat", and the wait until the chart is there |
| `move LAT LON SECONDS` | Drags until this place is in the middle, with as many strokes as it needs. A short way is quicker than `SECONDS`, because a finger that begins so slowly is a long press |
| `zoom LEVELS SECONDS` | Two fingers, or the wheel. 1 is twice as large, -1 is half |
| `tap LAT LON` | Opens the report of what is there. A finger taps the place, the chart brings it under the cross, and the finger presses its name in the line at the top. A mouse uses the menu of the chart, "What is here?" |
| `tap NAME` | A press on the control that has this name for a person. `*` stands for any text. Day, Dusk, and Night stand in the settings: it opens them first, and closes them |
| `try NAME` | The same, and nothing when no such control shows. For a step that only one size of window has |
| `swipe NAME POINTS` | A finger goes this far down from the control NAME, or up with a minus. A mouse does nothing |
| `wait SECONDS` | |

With `finger` or `mouse` before it, a step is only for this form.

The film sails into San Francisco Bay, and all other demos sail at Annapolis. Each way must pass `test/core/way.tcl` with the chart of its water: no land, at least 3 meters of water, 50 meters from each danger, and each buoy on its right side.

`test/core/demo-numbers.tcl` compares what the boat sends with the chart. It plays a demo once, and then each depth has to fit the depth area and the printed depths near the boat. The heading, the course, and the speed have to fit the places. Run it for each new way, with the charts (`.000`) of its water:

```sh
xvfb-run -a zig-out/bin/lookout test/core/demo-numbers.tcl demo/film.demo US5MD1MC.000
```

`test/core/demo.tcl` is the test of the player. It needs a display: with none, the time is not real, and each press becomes a long one.

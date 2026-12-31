---
title: The view of the chart
---

# The view of the chart

`lookout::chart` opens a chart, moves the view, and gives its place. `lookout::raster` shows pictures of charts, and `lookout::font` gives the chart letters that its own font does not have.

## Opening a chart

| Verb of `lookout::chart` | Kind | What it does |
|---|---|---|
| `open PATHS ?-behind PATHS?` | Action | Opens a list of prepared charts in place of the open ones. Those of `-behind` come to the picture when all of them are open. An empty list shows the coastline of the world |
| `close` | Action | Closes the chart |
| `state` | State | `none`, `opening`, `open`, or `failed` and a sentence. `opening symbols` is the first start on a device, which draws the symbols one time |
| `building` | State | 1 while the chart draws a new picture, else 0 |
| `withdrawn` | State | 1 when the producer withdrew the open chart |
| `outdated -command CMD` | Question | The paths of the open charts that an older version of Lookout prepared. Prepare them again: an old one can miss a danger |
| `waiting` | State | How many files of `open … -behind PATHS` are not in the picture yet |
| `sooner PATHS` | Action | Those of the paths that still open behind the picture come to it before the others |
| `loading -command CMD` | Question | 1 until the charts of each `sooner` before are in the picture or are refused, else 0 |
| `refused ?-command CMD?` | State, Question | How many chart files did not open, or failed while they were drawn. With a command, a list of each path and its reason |
| `lacking -command CMD` | Question | The paths of the open charts that draw from their own file and lack an update, as its file is damaged or missing. Such a chart looks complete, so tell the person |
| `faults` | State | A number that changes each time that `refused` or `lacking` have other files |
| `memory low` | Action | Frees memory that the chart can fill again |

A prepared chart is a `.pmtiles` file. [`lookout::library prepare`](library.md) makes one from a `.000` file.

The chart opens with an overview, or at the place of the last time. Call `fit` one time when it is open:

```tcl
bind . <<LookoutChart>> {
    if {[lookout::chart state] eq "open"} {
        lookout::chart fit
        bind . <<LookoutChart>> {}
    }
}
lookout::chart open {/home/me/charts/US5MD1MC.pmtiles}
```

```tcl
% lookout::chart state
open
% lookout::chart building
0
```

## Reading the view

| Verb of `lookout::chart` | Kind | What it gives |
|---|---|---|
| `view` | State | `LON LAT ZOOM ROTATION` of the middle of the chart. The rotation is in degrees |
| `scale` | State | The number under the line of the scale: 25000 is 1:25,000 |
| `overscale` | State | How many times the chart is larger than its producer made it, and at least 1. Warn the person above 1.05 |
| `finer` | State | About the zoom at which a chart with more detail comes on the screen, for some place in the view. 0 when none waits: no better chart is open there, or the chart is not larger than its survey |
| `remembered` | State | 1 when the settings have a place of the last time |
| `place X Y -command CMD` | Question | `LON LAT` of a point of the widget |
| `water X Y DISTANCE -command CMD` | Question | 48 lengths: how far the water goes from a point, at most `DISTANCE`, which is at most 64 points. The first length is up, and the others go around clockwise. On land each length is 0 |

```tcl
% lookout::chart view
-76.47 38.97 14.17 0.0
% lookout::chart place 0 0 -command answer
ok {-76.50 38.99}
% lookout::chart finer
0.0
```

`water` is for a drawing that must stay on the water, such as a ripple under a finger. It is not for finding a route.

## Moving the view

| Verb of `lookout::chart` | Kind | What it does |
|---|---|---|
| `pan DX DY` | Action | Moves the chart by points |
| `fling VX VY` | Action | Lets the chart glide on after a pan, in points per second |
| `zoom STEPS ?-at {X Y}? ?-ease BOOL? ?-symbol BOOL?` | Action | One step makes the chart two times larger, and a step of -1 two times smaller. The point of `-at` stays where it is. With `-symbol 1` and a symbol at that point, the symbol stays |
| `rotate X0 Y0 X1 Y1` | Action | Turns the chart as a finger that goes from the first point to the second |
| `northup` | Action | Puts north up again |
| `go LON LAT ?-zoom Z? ?-scale N? ?-rotation DEGREES? ?-ease BOOL?` | Action | Goes to a place. Give the zoom or the scale, not both |
| `fit ?-detail BOOL? ?-ease BOOL?` | Action | Shows all open charts. With `-detail 1` it shows the chart with the most detail |
| `glide SECONDS` | Action | How long the way to a new view takes from now on. With 0 the chart jumps |
| `trip` | State | The number of the long way whose view is on the screen. It is `away` while the chart goes a long way, and until the picture of the new view is there. A point of the screen is another place for the chart then, so take no tap |
| `motion` | State | For a test: the two pictures of a long way as they were drawn last, or nothing when the chart is at its place |

```tcl
% lookout::chart go -76.48 38.98 -scale 10000
% lookout::chart scale
10000.0
% lookout::chart zoom -1 -ease 0
% lookout::chart scale
20000.0
```

`-ease 0` makes one move jump and leaves `glide` as it is.

## Following the boat

| Verb of `lookout::chart` | Kind | What it does |
|---|---|---|
| `follow ?BOOL?` | State, Action | With a value, the boat stays in the middle or not. With no value, it gives `off`, `on`, or `waiting` |
| `foot POINTS` | Action | The app covers so much of the foot of the chart, such as with a bar. The boat stands at three quarters of the free height above it, and an area that reaches above it has its sign there. 0 at the start |
| `courseup ?BOOL?` | State, Action | The same for a chart that turns with the course |

`waiting` means that the chart follows as soon as the boat has a position. [The boat and the ships](boat.md) says how a script gives one. `pan`, `go`, and `fit` turn `follow` off.

```tcl
% lookout::chart follow 1
% lookout::chart follow
waiting
% lookout::chart go -76.47 38.97 -scale 25000
% lookout::chart follow
off
```

## Holding a widget at a place

A pin has a name and a place. At each new picture, the chart gives the place of the pin in the widget, so your label can stand there.

| Verb of `lookout::chart` | Kind | What it does |
|---|---|---|
| `pin NAME LON LAT` | Action | Sets a pin, or moves the one with this name |
| `unpin NAME` | Action | Takes the pin away. A name that is not there is no error |
| `pins` | State | `NAME {X Y} ...`, in points of the widget |

There are 64 pins at most, and a name has 64 bytes at most.

```tcl
% lookout::chart pin mooring -76.47 38.97
% lookout::chart pins
mooring {400.0 300.0}
```

## Drawing on the chart

| Verb of `lookout::chart` | Kind | What it does |
|---|---|---|
| `draw SOURCE ?BATCH?` | Action | Draws the batch under the name `SOURCE`. With no batch, all drawings of this name go away |

A batch is JSON. `set` has the objects to draw or to change, and `del` the names of those that go. A point is the longitude and then the latitude. The chart moves the drawings in the same frame.

```tcl
% lookout::chart draw script {{"set":[{"id":"way","kind":"polyline","pts":[[-76.48,38.97],[-76.46,38.98]],"color":"route","width_pt":2}]}}
% lookout::chart draw script {{"del":["way"]}}
% lookout::chart draw script
```

A plugin draws with less work and with checked names. Read [Drawings and alarms](../plugins/chart.md).

## Showing a raster chart

`lookout::raster` has the pictures of charts that are in the [library](library.md).

| Verb of `lookout::raster` | Kind | What it does |
|---|---|---|
| `list` | State | A dict for each layer: `name`, `here` when it covers this view, `shown`, and `active` when it is the one on the screen here |
| `select INDEX` | Action | Shows the layer at this place in the list. -1 shows none |
| `next` | Action | Shows the next layer of this view |
| `hidechart ?BOOL?` | State, Action | With 1, the chart does not cover the picture |

```tcl
% lookout::raster list
% lookout::raster select 3
no picture "3"
LOOKOUT raster ARGS
```

## Adding letters of another script

The font of the chart has Latin letters. For a name in Japanese, give the chart a font of the system.

| Verb of `lookout::font` | Kind | What it does |
|---|---|---|
| `has LETTER ?FILE?` | State | 1 when the font has this one letter. With no file, it asks the font of the chart |
| `use FILE` | Action | Takes the missing letters from this font. An empty name takes the font away |

```tcl
% lookout::font has A
1
% lookout::font has 日
0
% lookout::font has AB
expected one letter but got "AB"
LOOKOUT font ARGS
```

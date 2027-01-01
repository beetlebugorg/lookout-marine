---
title: Settings of the chart
---

# Settings of the chart

`lookout::mariner` has the settings of the chart display: the colors, the depths, and what is shown. A change is on the chart and in the settings file at once. `lookout::setup` has what the app remembers.

## Reading and changing a setting

| Verb of `lookout::mariner` | Kind | What it does |
|---|---|---|
| `list` | State | The names of the settings |
| `get ?NAME?` | State | The value of one, or a dict of all |
| `set NAME VALUE ...` | Action | Changes them all, or none when one value is wrong |
| `info NAME` | State | A dict with `type`, `value`, `default`, and the limits |
| `languages` | State | The languages of the names on the open charts, such as `zho` |

`get` gives the new value directly after `set`. All other state waits for the next picture.

```tcl
% lookout::mariner set safety-depth 5 shades 2
% lookout::mariner get safety-depth
5.0
% lookout::mariner info safety-depth
type depth value 5.0 default 10.0 min 0.0 max 660.0 step 1.0
% lookout::mariner info category
type choice value ... default ... values {base standard other}
% lookout::mariner set scheme red
bad scheme "red": must be one of day, dusk, night
LOOKOUT mariner ARGS
```

## Finding the name of a setting

| Name | Values |
|---|---|
| `scheme` | `day`, `dusk`, `night` |
| `category` | `base`, `standard`, `other`. Each one has the one before it in it |
| `boundaries` | `symbolized`, `plain` |
| `far-out` | 1 or 0. With 1, an object shows at each zoom, also where the chart hides it to keep the picture clear |
| `simple-symbols`, `sectors` | 1 or 0 |
| `depth-unit` | `meters`, `feet`. It changes the numbers on the chart, not the values here |
| `shades` | `2` or `4` colors of the water |
| `shallow-contour`, `safety-contour`, `deep-contour`, `safety-depth` | Meters, from 0 to 660 |
| `soundings` | `category`, `on`, `off` |
| `names`, `light-descriptions`, `other-text` | 1 or 0 |
| `language` | A code of `languages`, or empty for the name that the chart shows |
| `data-quality`, `isolated-dangers`, `callouts`, `meta-bounds`, `overscale` | 1 or 0 |
| `size` | The size of the symbols, from 1 to 2 |
| `text-size`, `sounding-size` | Saved, but they change nothing on the chart yet |
| `dates`, `mark-dates` | 1 or 0 |
| `date` | `YYYYMMDD`, or empty for today |

## Coloring your widgets like the chart

| Verb of `lookout::mariner` | Kind | What it gives |
|---|---|---|
| `shown` | State | The scheme of the picture that is on the screen |
| `color TOKEN ?SCHEME?` | State | A color of the chart as `#rrggbb`, by its name in the S-52 standard |

After `set scheme night` the chart needs a moment for its new picture. Change your widgets when `shown` changes, at `<<LookoutMariner>>`, and no part of the window is bright alone.

```tcl
% lookout::mariner color DEPVS day
#61b7ff
% lookout::mariner color DEPVS night
#071727
% lookout::mariner color SEA
no color "SEA" on the chart
LOOKOUT mariner ARGS
```

## Getting the depths of a boat

| Verb of `lookout::mariner` | Kind | What it does |
|---|---|---|
| `depthplan DRAFT CLEARANCE UNIT` | State | The depths for a boat, in whole `meters` or `feet`, and a drawing of the ground. It changes no setting |
| `boat ?DRAFT CLEARANCE ?NAME VALUE ...??` | State, Action | Keeps the draft and the water under the keel, in meters, and the settings behind them. With no word, it gives the two numbers, or nothing |
| `byhand` | State | 1 when a person chose the depths, and 0 when they come from the boat |

```tcl
% lookout::mariner depthplan 1.8 0.6 meters
draft 1.8 clearance 0.6 rounded 2.0 safety-depth 3.0 shallow-contour 3.0 safety-contour 5.0 deep-contour 10.0 clearances {0.3 0.6 1.0 1.5} max 30.0 lines ... spots ...
% lookout::mariner boat 1.8 0.6 safety-depth 3 shallow-contour 3 safety-contour 5 deep-contour 10
% lookout::mariner boat
1.8 0.6
% lookout::mariner byhand
0
```

`lines` has four lines of 49 heights: the shore, the safety depth, the safety contour, and the deep water. `spots` has the numbers of the drawing as `{X Y DEPTH BOLD}`. Both are in parts of the size of the drawing, from 0 to 1.

## Remembering the first start

| Verb of `lookout::setup` | Kind | What it does |
|---|---|---|
| `done ?BOOL?` | State | 1 after a person went through the setup. With a value, it keeps it for the next start |
| `full ?BOOL?` | State | The same for a window that fills the screen |
| `lines ?BOOL?` | State | The same for the pointer of a mouse: 1 when it has lines to the edges of the chart. The app draws them, with a new value from the next move of the mouse |
| `guests ?TEXT?` | State | What the person allows each plugin, as the app writes it. A script leaves it alone |
| `old ID` | State | The settings that this plugin had with version 1 of the plugin interface, as JSON, or nothing |
| `bar ?NAMES?` | State | The numbers that a person chose for the bar at the foot, as a text with commas, such as `speed,depth,wind`. Empty when the app chooses. A text of more than 159 bytes is an error |
| `favorites ?CHARTS?` | State | The charts that a person marked with a star, as the app writes them. Empty when nobody chose. A text of more than 3999 bytes is an error |
| `damaged` | State | The path of the copy of a settings file that would not read at this start. Empty when nothing was wrong. The path of `settings.json` itself: the file could not be moved, and nothing is saved until a person moves it |

```tcl
% lookout::setup done
0
% lookout::setup done 1
1
```

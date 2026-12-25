---
title: The chart commands
---

# The chart commands

Lookout is a program with the chart, the plugins, and the settings in it. The window around the chart is written in Tcl. Each button of the app calls a command such as `lookout::chart zoom 1`, and your script can call the same ones.

`lookout SCRIPT.tcl ?ARGUMENT ...?` starts Lookout with your script in place of the app.

## Writing a chart app in a few lines

Save this as `small.tcl`:

```tcl
package require Tk
pack [ttk::frame .bar] -fill x
pack [ttk::button .bar.in -text "Zoom in" -command {lookout::chart zoom 1}] -side left
pack [ttk::button .bar.out -text "Zoom out" -command {lookout::chart zoom -1}] -side left
pack [ttk::label .bar.scale] -side right
pack [lookout::view .chart -width 800 -height 600] -fill both -expand 1

lookout::chart open $argv
bind . <<LookoutChart>> {
    if {[lookout::chart state] eq "open"} {
        lookout::chart fit
        bind . <<LookoutChart>> {}
    }
}
bind . <<LookoutView>> {
    .bar.scale configure -text [lookout::format scale [lookout::chart scale]]
}
```

The event `<<LookoutChart>>` comes again for each change of the chart. So the script takes its binding away after the first `fit`; else each zoom would jump back.

Start it with a chart:

```sh
lookout small.tcl US5MD1MC.pmtiles
```

![The small app: two buttons and the scale above the harbor of Annapolis](../../img/commands-small.webp)

`lookout::view PATH ?-width N? ?-height N? ?-background COLOR?` makes the widget that shows the chart. The program has one chart at a time. Put your buttons beside it or above it, as with each other widget.

## State, actions, and questions

A command is `lookout::AREA VERB ?ARGUMENT ...? ?-OPTION VALUE ...?`. There are three kinds, and the tables of these pages name the kind of each verb.

| Kind | What it does |
|---|---|
| State | Returns the value at once. The value is the one of the last picture |
| Action | Returns an empty value at once. The chart does the work soon after |
| Question | Has the option `-command`. The answer comes later, as one call of your command |

A question calls your command with two more words: `ok` and the value, or `error` and a sentence. It calls one time, also when the chart closes before the answer.

The examples on these pages use this command for the answers:

```tcl
proc answer {result value} { puts [list $result $value] }
```

`puts` writes to the error output of the program.

A line that starts with `% ` is what you write. The lines below it are the answer. `...` stands for text that the page leaves out, and long numbers are rounded. All examples show the harbor of Annapolis, chart US5MD1MC of NOAA, in a window of 800 by 600.

| Page | Areas |
|---|---|
| [The view of the chart](chart.md) | `chart`, `raster`, `font` |
| [Objects and marks](objects.md) | `pick`, `marker` |
| [Settings of the chart](settings.md) | `mariner`, `setup` |
| [Chart files](library.md) | `library`, `online`, `noaa` |
| [The boat and the ships](boat.md) | `boat`, `alert`, `table` |
| [Plugins](plugins.md) | `plugin` |
| [Text for a person](formats.md) | `format`, `parse`, `build` |


```tcl
% lookout::chart scale
25000.0
% lookout::chart zoom 1
% lookout::chart scale
12500.0
% lookout::chart place 400 300 -command answer
ok {-76.47 38.97}
```

An action does not change the state before the next picture. So a script that zooms and then reads the scale in the next line reads the old scale. Read it at the event `<<LookoutView>>`.

## Units of the values

- A distance is in meters, a speed in meters per second, a direction in degrees from true north, and a time in seconds.
- A place is always `LON LAT`, in this order.
- A point is `X Y` in points of the chart widget, from its top left corner.
- A record is a dict, and a list of records is a list of dicts. A key with no value is not in the dict.

Only [`lookout::format`](formats.md) makes text for a person.

## Listening for a change

An event says that something changed. It has no data: read the state again. Several events of one name that wait become one.

| Event of `.` | Read again |
|---|---|
| `<<LookoutView>>` | `chart view`, `chart scale`, `chart overscale`, `chart pins` |
| `<<LookoutFollow>>` | `chart follow`, `chart courseup` |
| `<<LookoutChart>>` | `chart state`, `chart building`, `chart withdrawn`, `mariner languages` |
| `<<LookoutBoat>>` | `boat position`, `boat value` |
| `<<LookoutAlerts>>` | `alert list` |
| `<<LookoutMariner>>` | `mariner get`, `mariner shown` |
| `<<LookoutLibrary>>` | `library list`, `library charts`, `library progress` |
| `<<LookoutRaster>>` | `raster list` |
| `<<LookoutOnline>>` | `online state`, and a picture that was `pending` |
| `<<LookoutNoaa>>` | `noaa state` |
| `<<LookoutPlugins>>` | `plugin list`, `table list` |
| `<<LookoutTable>>` | `table rows` of each table that is open |

## Handling an error

A wrong word or a wrong number is an error of Tcl at once. Its error code is `LOOKOUT AREA REASON`.

| Reason | What is wrong |
|---|---|
| `VERB` | The area has no such verb |
| `ARGS` | The count of the arguments, or a word that must be one of a list |
| `OPTION` | The verb has no such option, or two options do not go together |
| `NUMBER`, `BOOL`, `POINT` | The value has the wrong type, or is out of its limits |
| `PLACE` | The longitude or the latitude is out of its limits |
| `FULL` | There is no more room, for example for one more pin |

```tcl
% lookout::chart zoom fast
expected a number but got "fast"
LOOKOUT chart NUMBER
% lookout::chart go -76 98
expected a longitude and a latitude but got "-76 98"
LOOKOUT chart PLACE
```

## Text from outside

The name of a vessel, of a chart, or of a file comes from outside, and it can be `[exit]`. A command gives such text as a value and never runs it. Do the same in your script: put it into a widget with `-text`, or into a list. Do not join it into a script.

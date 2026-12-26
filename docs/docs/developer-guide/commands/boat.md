---
title: The boat and the ships
---

# The boat and the ships

`lookout::boat` has the numbers of the boat, `lookout::alert` has the alarms, and `lookout::guest` has the ships around you.

The examples show a boat that is simulated, and a ship that comes toward it. To get the numbers of your own boat, connect the instruments in the app, or give the address of a Signal K server to its [plugin](plugins.md#changing-the-settings-of-a-plugin). Your script has the same settings as the app.

## Reading the numbers of the boat

| Verb of `lookout::boat` | Kind | What it gives |
|---|---|---|
| `position` | State | `state live lon L lat L`, `state lost`, or `state none` |
| `value PATH ...` | State | A dict for each path: `value`, `age` in seconds, and `state`, or only `state none` |

A path is a name of Signal K. The first call with a path starts to read it and says `none`. The event `<<LookoutBoat>>` comes when the number is there. A program can read up to 32 paths.

```tcl
% lookout::boat position
state live lon -76.4767 lat 38.9763
% lookout::boat value navigation.speedOverGround environment.depth.belowTransducer
...
% lookout::boat value navigation.speedOverGround environment.depth.belowTransducer
{value 3.09 age ... state live} {value 4.2 age ... state live}
```

| Path | Unit |
|---|---|
| `navigation.speedOverGround` | Meters per second |
| `navigation.courseOverGroundTrue` | Degrees |
| `environment.depth.belowTransducer` | Meters |

**Show a lost number as lost.** A number with `state lost` keeps its last value. Gray it out or take it away: a depth of a minute ago is not the depth of now. A lost position has no numbers at all.

## Showing and confirming an alarm

| Verb of `lookout::alert` | Kind | What it does |
|---|---|---|
| `list` | State | A dict for each alert, the most urgent one first |
| `ack ID` | Action | Confirms the alert |
| `place ID -command CMD` | Question | Where the ship of the alert and the boat are on the screen |

```tcl
% lookout::alert list
{id 1 severity alarm title {AIS CPA alarm} body {899000001 is closing inside your CPA limit} plugin org.beetlebug.ais raised ... acknowledged 0}
% lookout::alert place 1 -command answer
ok {vessel {... ...} ...}
% lookout::alert ack 1
% lookout::alert list
{id 1 ... acknowledged 1}
```

`severity` is `notice`, `warning`, or `alarm`. `raised` is in seconds since 1970. An alert stays in the list after `ack` and goes when the danger is over.

`place` gives a dict with `vessel` and `boat`, each with x and y in points of the widget. One that nobody knows is not in the dict. A place can be outside of the widget. Use the places to keep your message away from the danger that it is about.

Your script must show an alarm and sound it. The commands do neither.

## Listing the ships

| Verb of `lookout::guest` | Kind | What it does |
|---|---|---|
| `ships` | State | The ships that the boat hears, in two parts: their numbers and their names |

The first part has 13 numbers for each ship, one ship after the other: the MMSI, the latitude, the longitude, the speed, the course, the heading, the age, the number of the kind of an aid, and five that are 1 or 0. Those five say that it is an aid, a virtual aid, an aid that left its place, a beacon of distress, and a beacon that somebody only tests. The speed is in meters per second and the age in seconds. `NaN` is a value that nobody sent, and it is never 0. The second part is a dict from the MMSI to the name.

```tcl
% lookout::guest ships
{899000001 38.98575 -76.46451 4.11 225.0 225.0 0.4 -1 0 0 0 0 0} {}
```

The first call starts the list, and it is empty. Ask again after `<<LookoutShips>>`.

How near a ship comes is not in this list. The plugin `org.beetlebug.ais` finds that out.

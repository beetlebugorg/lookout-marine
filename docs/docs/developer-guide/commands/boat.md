---
title: The boat and the ships
---

# The boat and the ships

`lookout::boat` has the numbers of the boat, `lookout::alert` has the alarms, and `lookout::guest` has the ships around you.

In the app, the plugins bring these numbers from the instruments. A script of its own runs no plugins, so it gives the numbers itself.

## Giving the boat its numbers

| Verb of `lookout::guest` | Kind | What it does |
|---|---|---|
| `open ID GRANTS` | Action | Makes a place for a source with this ID. `GRANTS` is JSON: a `name`, and the rights in `caps` |
| `call ID WHAT HANDLE TEXT MORE ?-command CMD?` | Action, Question | Gives something to Lookout, as below |
| `close ID FAULT` | Action | Ends the source. Its values, ships, and alarms go away. `FAULT` is 0 |
| `take` | State | The events of the connections of all sources, after `<<LookoutGuests>>` |
| `cores` | State | How many times the chart core started. After a new start, open each source again |

`HANDLE` is 0 and `MORE` is empty for these four:

| `WHAT` | Its right in `caps` | What it gives |
|---|---|---|
| `publish` | `vessel.publish` | Values of the boat |
| `ships` | `ais.publish` | Ships |
| `alarm` | `alerts.raise` | An alarm |
| `alarm-over` | `alerts.raise` | The end of the reason for an alarm |

`TEXT` is JSON, with the time `ts` in milliseconds since 1970. This gives the boat a place, a speed, a depth, and a ship that comes toward it:

```tcl
% set at [clock milliseconds]
...
% lookout::guest open org.example.script {{"name":"My script","caps":["vessel.publish","ais.publish","alerts.raise"]}}
% lookout::guest call org.example.script publish 0 [string map [list NOW $at] {{"source":0,"updates":[
    {"path":"navigation.position","value":{"lat":38.9763,"lon":-76.4767},"ts":NOW},
    {"path":"navigation.speedOverGround","value":3.09,"ts":NOW},
    {"path":"environment.depth.belowTransducer","value":4.2,"ts":NOW}]}}] ""
% lookout::guest call org.example.script ships 0 [string map [list NOW $at] {{"source":0,"targets":[
    {"mmsi":899000001,"lat":38.98575,"lon":-76.46451,"sog":4.11,"cog":225,"heading":225,"ts":NOW}]}}] ""
```

Give each value again when a new one comes. A value that nobody repeats gets old, and a boat with old numbers must not look like one with good ones.

## Reading the numbers of the boat

| Verb of `lookout::boat` | Kind | What it gives |
|---|---|---|
| `position` | State | `state live lon L lat L`, `state lost`, or `state none` |
| `value PATH ...` | State | A dict for each path: `value`, `age` in seconds, and `state`, or only `state none` |

A path is a name of Signal K. The first call with a path starts to read it and gives `none`. The event `<<LookoutBoat>>` comes when the number is there. A program can read up to 32 paths.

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
| `ais.reports` | The number of ships that the core knows. Its age is that of the last report of any ship, and it is lost after 3 minutes with none |

**Show a lost number as lost.** A number with `state lost` keeps its last value. Gray it out or take it away: a depth of a minute ago is not the depth of now. A lost position has no numbers at all.

## Showing and confirming an alarm

| Verb of `lookout::alert` | Kind | What it does |
|---|---|---|
| `list` | State | A dict for each alert, the most urgent one first |
| `ack ID` | Action | Confirms the alert |
| `place ID -command CMD` | Question | Where the ship of the alert and the boat are on the screen |
| `show ID X0 Y0 X1 Y1` | Action | Moves the chart so that the ship and the boat are both in the box |

A key that ends in `:` and an MMSI belongs to that ship.

```tcl
% lookout::guest call org.example.script alarm 0 {{"key":"near:899000001","severity":"alarm","title":"A ship comes near","body":"899000001 is ahead of you"}} "" -command answer
ok ...
% lookout::alert list
{id 1 severity alarm title {A ship comes near} body {899000001 is ahead of you} plugin org.example.script raised ... ended 0 acknowledged 0 place 1}
% lookout::alert place 1 -command answer
ok {vessel {... ...} ...}
% lookout::alert ack 1
% lookout::alert list
{id 1 ... acknowledged 1 place 1}
```

`severity` is `notice`, `warning`, or `alarm`. `raised` is in seconds since 1970. `ended` is 1 when the danger is over, and `place` is 1 when the alert has a ship on the chart. An alert stays in the list after `ack` and goes when the danger is over.

`place` gives a dict with `vessel` and `boat`, each with x and y in points of the widget. One that nobody knows is not in the dict. A place can be outside of the widget. Use the places to keep your message away from the danger that it is about.

`place` in the list is 1 when the core knows where the ship is. Then `show` can bring the ship and the boat into a box of the widget, in points. Give the part that your script does not cover. `show` does not confirm the alert, and the chart stops following the boat.

Your script must show an alarm and sound it. The commands do neither.

## Listing the ships

| Verb of `lookout::guest` | Kind | What it does |
|---|---|---|
| `ships` | State | The ships that the boat hears, in two parts: their numbers and their names |

The first part has 13 numbers for each ship, one ship after the other: the MMSI, the latitude, the longitude, the speed, the course, the heading, the age, the number of the kind of an aid, and five that are 1 or 0. Those five say that it is an aid, a virtual aid, an aid that left its place, a beacon of distress, and a beacon that somebody only tests. The speed is in meters per second and the age in seconds. `NaN` is a value that nobody sent, and it is never 0. The second part is a dict from the MMSI to the name.

```tcl
% lookout::guest ships
...
% lookout::guest ships
{899000001 38.98575 -76.46451 4.11 225.0 225.0 ... -1 0 0 0 0 0} {}
% lookout::guest close org.example.script 0
```

The first call starts the list, and it is empty. Ask again after `<<LookoutShips>>`.

How near a ship comes is not in this list. In the app, the plugin of the ships finds that out and raises the alarm. **A script of its own has no collision alarm.**

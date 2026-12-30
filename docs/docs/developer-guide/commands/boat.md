---
title: The boat and the ships
---

# The boat and the ships

`lookout::boat` has the numbers of the boat, `lookout::alert` has the alarms, and `lookout::table` has the lists of the plugins, such as the ships around you.

The examples show a boat that is simulated, and a ship that comes toward it. To get the numbers of your own boat, connect the instruments in the app, or give the address of a Signal K server to its [plugin](plugins.md#changing-the-settings-of-a-plugin). Your script has the same settings as the app.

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

```tcl
% lookout::alert list
{id 1 severity alarm title {AIS CPA alarm} body {899000001 is closing inside your CPA limit} plugin org.beetlebug.ais raised ... acknowledged 0 place 1}
% lookout::alert place 1 -command answer
ok {vessel {... ...} ...}
% lookout::alert ack 1
% lookout::alert list
{id 1 ... acknowledged 1 place 1}
```

`severity` is `notice`, `warning`, or `alarm`. `raised` is in seconds since 1970. An alert stays in the list after `ack` and goes when the danger is over.

`place` gives a dict with `vessel` and `boat`, each with x and y in points of the widget. One that nobody knows is not in the dict. A place can be outside of the widget. Use the places to keep your message away from the danger that it is about.

`place` in the list is 1 when the core knows where the ship is. Then `show` can bring the ship and the boat into a box of the widget, in points. Give the part that your script does not cover. `show` does not confirm the alert, and the chart stops following the boat.

Your script must show an alarm and sound it. The commands do neither.

## Listing the ships

| Verb of `lookout::table` | Kind | What it does |
|---|---|---|
| `list -command CMD` | Question | The tables of the plugins with their columns |
| `open PLUGIN KEY BOOL` | Action | Marks the table as on the screen, or not |
| `rows PLUGIN KEY ?-sort COLUMN? ?-down BOOL? -command CMD` | Question | The rows in their order |

`PLUGIN` and `KEY` are the values `plugin` and `key` of the table in `list`. A plugin sends rows only while its table is open, so open it before you ask, and close it when the page goes.

```tcl
% lookout::table list -command answer
ok {{plugin org.beetlebug.ais key targets title {AIS Targets} ... columns {{key name label Ship type text} {key mmsi label MMSI type text} {key range label Range type distance} ...
% lookout::table open org.beetlebug.ais targets 1
% lookout::table rows org.beetlebug.ais targets -sort range -command answer
ok {{id t899000001 at {... ...} cells {{} 899000001 ... alarm {}}}}
% lookout::table open org.beetlebug.ais targets 0
```

A row is a dict: `id`, `at` with `LON LAT` or nothing, and `cells`, one for each column. A value that nobody sent is empty, and never 0. A row with an alarm stays at the top in each order.

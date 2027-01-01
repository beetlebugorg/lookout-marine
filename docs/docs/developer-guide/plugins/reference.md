---
title: Plugin reference
---

# Plugin reference

Each command that a plugin in Tcl can call. The comment after a command says what it gives.

- **Words in a command:** a list is a list of Tcl, as in `{38.97 -76.46}`. For yes and no write 1 and 0.
- **A word of a fixed set** stands as it is, such as `danger` for a color. This page names each set before the first command that uses it.
- **Units:** meters, meters per second, degrees from true north, kelvin, and seconds.
- **A failure** gives 0, NaN, an empty text, or the first word of a set. `lookout::last-error` then says why in one sentence.
- **SCRIPT** is what Lookout runs when something happens. Read [Events and values](events.md).

A [plugin in Zig](zig.md) has the same functions. `lookout::layer-line` is `lookout.boat.layerLine` there, and `ztk/app/guests/lookout.wit` has the types. This page is made from that file, so change the file and not the page.

## Short forms

```tcl
lookout::work SCRIPT
lookout::panel SCRIPT
```

The part that always runs, and the panel. Both run after all of `main.tcl`, so a procedure can stand below them.

```tcl
lookout::place                                  ;# LAT LON, or an empty list
```

The position, when it is good enough to act on.

```tcl
lookout::line NAME ?-color COLOR? ?-width POINTS? ?-dash 1? ?-follow 1?
NAME show POINTS
NAME color COLOR
NAME hide
```

One line on the chart as a command of its own.

```tcl
after MS SCRIPT                                 ;# a handle
after cancel HANDLE
```

Runs a script one time. The widgets of a panel are on the page [Panels and the bar](panels.md).

```tcl
lookout::links LIST -line CMD ?OPTION VALUE ...?
lookout::link send ID BYTES                     ;# 1 or 0
lookout::link field ID KEY                      ;# a text
lookout::link count ID ?N?
lookout::link drop ID
```

Keeps the connections of a list in the settings, as [Sources of data](data.md#keeping-the-connections-of-the-person) shows. A plugin has one `lookout::links`. It runs each command with the ID of the connection first:

| Option | What it is |
|---|---|
| `-line CMD` | Runs with ID and LINE, for each whole line |
| `-data CMD` | Runs with ID and BYTES, for each piece as it comes. Give this one or `-line` |
| `-opened CMD`, `-closed CMD` | Run when a connection opens and when it ends |
| `-changed CMD` | Runs when the person changed something in the list, and at the start |
| `-gone CMD` | Runs when the person switched it off, removed it, or changed its address |
| `-note CMD` | Gives words that stand after the rate |
| `-beat CMD` | Runs every 2 seconds, with no ID |
| `-dial CMD` | Runs with ID and SCRIPT, and gives the handle of a connection, such as the one of `lookout::web-socket` |
| `-address KEYS` | The fields that say where it is: `host port` |
| `-counts WORD` | What it counts: `msg` |
| `-none TEXT` | The words for an empty list |

`field` gives a field of the item, such as its name. `count` adds to the rate, which you need only with `-data`. `drop` ends a connection, and Lookout dials it again.

## The boat

**Rights:** `read-boat`, `write-boat`.

```tcl
lookout::value PATH                             ;# a number
```

A path has the name of Signal K, such as "environment.wind.speedTrue". All values stay the same until the plugin returns. NaN is no value.

With more than one source for a value, the app takes the first good one in the order that the person gave them, and goes to the next when it gets old.

```tcl
lookout::position                               ;# a list of numbers
```

LAT LON of one source, never a mix of two. An old one comes too, so look at `age` or `health-of` first.

```tcl
lookout::age PATH                               ;# a number
```

The seconds since the value came. "navigation.position" is the position.

**HEALTH** is one of `none`, `old`, `good`.

```tcl
lookout::health-of PATH                         ;# HEALTH
```

`old` is a value that is too old to act on. Draw it as old.

```tcl
lookout::watch PATHS SCRIPT                     ;# a handle
```

Calls back after a change of one of these, and when one of them gets old or goes away. At most 10 times each second.

```tcl
lookout::publish SOURCE PATHS VALUES AGE        ;# 1 or 0
lookout::publish-position SOURCE LAT LON AGE    ;# 1 or 0
```

Gives values to the boat, all of them or none. `age` is how old they are, in seconds. NaN says that the source has no value any more. This is also how a plugin talks to other plugins: a path with the ID of the plugin in front, such as "org.example.polar.target", is its own.

## Ships and marks of AIS

**Rights:** `read-ships`, `write-ships`.

**SHIP-FIELD** is the place of each number of a ship, in this order: `mmsi`, `lat`, `lon`, `speed`, `course`, `heading`, `age`, `kind`, `aid`, `virtual`, `off-place`, `distress`, `test`.

Speed, course, and heading are those of the ship. `age` is the time since its last place. `kind` is the number of the type of an aid, or -1. The last five are 1 or 0: an aid, an aid that exists only on the radio, an aid that left its place, a beacon of distress, and a beacon that somebody only tests.

```tcl
lookout::ships                                  ;# a list of numbers
lookout::ship-name MMSI                         ;# a text
```

All ships in one list: the 13 fields of the first ship, then of the next one.

```tcl
lookout::ships-watch SCRIPT                     ;# a handle
```

After a change, and when a ship goes away. A ship gets old with no event.

```tcl
lookout::ship-publish SOURCE NAME FIELDS        ;# 1 or 0
```

Gives one ship with its 13 fields. NaN leaves a field as it is, and so does an empty name. Infinity as the speed, the course, or the heading says that the ship has none now: with an old one, an alarm of a collision can stay away. The core finds a beacon of distress by its MMSI.

## The layer on the chart

**Right:** `draw`.

**COLOR** is one of `boat`, `ship`, `danger`, `track`, `port`, `starboard`, `warning`, `own`.

**SYMBOL** is one of `boat`, `ship`, `aid`, `virtual-aid`, `distress`, `mark`, `dot`, `ring`.

```tcl
lookout::layer-line POINTS COLOR WIDTH DASH     ;# an item
lookout::layer-area POINTS COLOR OPACITY        ;# an item
lookout::layer-symbol SYMBOL LAT LON TURN COLOR ;# an item
lookout::layer-text LAT LON TEXT COLOR          ;# an item
lookout::item-coords-set ITEM POINTS
```

One layer for each plugin, below each alarm and above the chart. The points are LAT LON LAT LON ... An item stays until the plugin deletes it, and the app moves it with the chart in the same frame. The names are those of the canvas of `tk`.

```tcl
lookout::item-old ITEM ON
```

Something that is too old to act on: the app draws an outline and no fill.

```tcl
lookout::item-turn ITEM TURN
lookout::item-color ITEM COLOR
```

Turns a symbol: degrees clockwise from north.

```tcl
lookout::item-follow ITEM ON
```

The item moves with the boat between two positions of the GPS. A symbol and a text stand on the boat then. A line keeps its shape, and its first point is on the boat.

```tcl
lookout::item-ship ITEM MMSI
```

The symbol is this ship. Its alarm and its row on the page "Ships around you" then open its card.

```tcl
lookout::item-bind ITEM SCRIPT
lookout::item-card ITEM TITLE LINES
lookout::item-delete ITEM
```

A tap on a symbol or a text. The app shows its card too: the title, or the name of the plugin, and the lines. "Speed: 5 kn" is a line with a name.

```tcl
lookout::view                                   ;# a list of numbers
lookout::view-watch SCRIPT                      ;# a handle
```

WEST SOUTH EAST NORTH and the scale of the part of the chart that shows.

## The look of the app

These need no right.

**SHADE** is one of `card`, `ink`, `soft`, `line`, `accent`, `warn`, `bad`.

```tcl
lookout::color-of SHADE                         ;# a number
```

A widget has the colors of the app already. This is for a drawing of the plugin: 0xRRGGBBAA, as `tk` takes it.

```tcl
lookout::look-watch SCRIPT                      ;# a handle
```

Calls back when these colors change, as at night.

**UNIT** is one of `none`, `meters`, `meters-per-second`, `degrees`, `kelvin`, `seconds`, `percent`.

```tcl
lookout::in-words VALUE UNIT                    ;# a text
```

A number in words, in the units of the person: "12.4 kn", "24 ft", "075°".

## The bar at the foot

**Right:** `panel`.

```tcl
lookout::bar NAME VALUE UNIT HEALTH
```

One number of the plugin, which the app draws like speed and depth. A press opens the panel. The app greys it when it is `old`. The name has 24 letters at most, and it cannot be one of a number of the boat, such as "Speed".

## Alarms

**Right:** `alarm`.

**LEVEL** is one of `alarm`, `warning`, `notice`.

```tcl
lookout::alarm KEY LEVEL TITLE TEXT MMSI        ;# 1 or 0
```

One `key` is one alarm. A second call changes its words. `mmsi` is the ship that it is about, which the app then shows on the chart, or 0. After the person answered an alarm it goes away when nobody repeats it for 2 minutes.

```tcl
lookout::alarm-over KEY TEXT
```

Its reason is over. Only the person puts away an alarm that sounded, and `text`, if there is one, says what happened: "The ship passed at 0.4 nm".

**SHIP-STATE** is one of `fine`, `old`, `warning`, `danger`.

```tcl
lookout::ships-judge FIELDS
```

What the plugin found out about each ship, for the page "Ships around you". Each call replaces the last one. A ship has four numbers: its MMSI, how near it comes in meters, the seconds until then, and the number of its state. Seconds below 0 mean that it moves away. Meters with no seconds mean that it keeps its distance. NaN is unknown. The page has the ships of this list, and those with `danger` stand first.

## The network

**Rights:** `tcp`, `udp`, `http`, `web-socket`. Each one needs its hosts in the manifest.

**NET-EVENT** is one of `opened`, `data`, `closed`.

```tcl
lookout::tcp HOST PORT SCRIPT                   ;# a handle
lookout::udp PORT SCRIPT                        ;# a handle
lookout::web-socket URL SCRIPT                  ;# a handle
lookout::http-get URL SCRIPT                    ;# a handle
```

Each one calls back when it opens, with each piece of data, and at its end. The app does not try again by itself. A piece of TCP has 65,536 bytes at most. A host is a name or an address, and the manifest names each one: "local" is all of the network of the boat.

```tcl
lookout::send HANDLE DATA                       ;# 1 or 0
lookout::event-net                              ;# NET-EVENT
```

For TCP and WebSocket. A WebSocket sends and gets text only.

```tcl
lookout::event-data                             ;# a text
```

The data, or why it closed. For `http-get`, all of the body with `closed`.

```tcl
lookout::event-status                           ;# a number
```

The status of HTTP, such as 200, or the code that a WebSocket closed with. 0 when no answer came.

## Settings

These need no right.

```tcl
lookout::setting KEY                            ;# a text
```

The manifest names the settings, and the app shows them. It also names the services that the app looks for in the network of the boat. A list has items, and `setting` gives a field of one: "servers/local/host". A switch gives "1" or "0".

```tcl
lookout::setting-items KEY                      ;# a list
lookout::settings-watch SCRIPT                  ;# a handle
```

The ID of each item, in the order of the person.

## Its own data

**Right:** `store`.

```tcl
lookout::store-get KEY                          ;# a text
lookout::store-set KEY DATA                     ;# 1 or 0
```

It stays when the app closes: 1,000,000 bytes in all, and 65,536 for one key. An empty value removes the key.

## For each plugin, with no right

```tcl
lookout::tell MESSAGE
lookout::told SCRIPT                            ;# a handle
lookout::timer SECONDS AGAIN SCRIPT             ;# a handle
```

Between the two parts of one plugin.

```tcl
lookout::end HANDLE
```

Ends a watch, a timer, or a connection.

```tcl
lookout::now                                    ;# a number
lookout::clock                                  ;# a number
```

Seconds since 1970, and a clock that never jumps.

**STATE** is one of `starting`, `running`, `waiting`, `stopped`, `notice`.

```tcl
lookout::status SOURCE STATE TEXT
```

One line for the person, on the page of the plugin. `source` is the ID of an item of a list, such as one connection, or a name of the plugin. The text of a `notice` stands on the chart too, such as "No ships heard for 3 min".

```tcl
lookout::last-error                             ;# a text
lookout::log TEXT
```

The text of main.tcl of a plugin that is written in Tcl.

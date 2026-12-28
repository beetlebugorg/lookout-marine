---
title: Marine text formatters
---

# Marine text formatters

`lookout::format` makes text of a number, `lookout::parse` reads what a person typed, and `lookout::build` names the version. All of it is state, and it needs no chart.

## Writing a place and a scale

| Verb of `lookout::format` | What it gives |
|---|---|
| `position LON LAT ?-short BOOL?` | Degrees and minutes with three decimals, and with `-short 1` two |
| `scale NUMBER` | `1:25,000` |
| `band NUMBER` | The word for charts of this scale: `Berthing`, `Harbor`, `Approach`, `Coastal`, `General`, or `Overview` |

```tcl
% lookout::format position -76.47 38.97
38°58.200'N 076°28.200'W
% lookout::format position -76.47 38.97 -short 1
38°58.20'N 076°28.20'W
% lookout::format scale 25000
1:25,000
% lookout::format band 10000
Harbor
```

## Reading what a person typed

| Verb of `lookout::parse` | What it gives |
|---|---|
| `position TEXT` | `LON LAT` |
| `scale TEXT` | The number |

Each verb gives nothing for a text that it cannot read, and no error, because a person types it letter by letter.

```tcl
% lookout::parse position "38 58.2N 76 28.2W"
-76.47 38.97
% lookout::parse position "38.97, -76.47"
-76.47 38.97
% lookout::parse scale 25k
25000.0
% lookout::parse scale hello
```

A person writes the latitude first, and the commands take the longitude first. `parse` turns the order.

## Naming the version

`lookout::build` gives the day and the commit of the source, such as `Build of 2027-01-02, 3f9889b`. In a release, the version comes first: `1.0.0 (2027-01-02, 3f9889b)`. A source with no git gives only the version, or nothing.

```tcl
% lookout::build
...
```

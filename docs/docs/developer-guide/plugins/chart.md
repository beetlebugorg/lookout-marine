---
title: Drawings and alarms
---

# Drawings and alarms

Your plugin has one layer on the chart. It lies above the chart and below each alarm. The right is `draw`.

## Drawing on the chart

An item is a line, an area, a symbol, or a text. Its points are latitude and longitude, one after the other. It stays until you delete it.

```tcl
package require lookout

lookout::work {
    lookout::line course -color port -width 1.5 -dash 1
    course show {38.97 -76.46 38.99 -76.45}

    set buoy [lookout::layer-symbol mark 38.99 -76.45 0 warning]
    lookout::item-card $buoy "The finish" {"Leave it to port" "Next: 0.4 nm"}
}
```

`lookout::line course` makes a command `course` for one line. `course show POINTS` draws the line or moves it, `course color COLOR` changes its color, and `course hide` takes it away.

The other items have a command each, and it gives the number of the item:

| Command | What it draws |
|---|---|
| `lookout::layer-symbol SYMBOL LAT LON TURN COLOR` | A symbol: `boat`, `ship`, `aid`, `virtual-aid`, `distress`, `mark`, `dot`, or `ring` |
| `lookout::layer-text LAT LON TEXT COLOR` | A text |
| `lookout::layer-area POINTS COLOR OPACITY` | An area |
| `lookout::item-coords-set ITEM POINTS` | Moves it |
| `lookout::item-delete ITEM` | Takes it away |

- **Lookout draws, and the plugin does not.** It moves your items with the chart in the same frame. Do nothing when the chart moves.
- **A color is a name,** such as `port` or `danger`. So it is right by day and by night.
- **`lookout::line course -follow 1`**, or `lookout::item-follow ITEM 1`, moves an item with the boat, between two positions of the GPS.
- **`item-card`** is what the person reads after a tap. `item-bind` also runs your script.
- **An old thing must look old.** `lookout::item-old ITEM 1` draws a symbol with an outline and no fill.
- A plugin has 2,000 items at most, and an item 5,000 points.

## Drawing the ships

`lookout::ships` gives all ships in one list, with 13 numbers for each one. [Plugin reference](reference.md) names them. A ship gets old with no event, so draw them again with a timer too. `item-ship` ties a symbol to a ship. Its alarm and its row on the page "Ships around you" then open the card of your symbol.

Hundreds of ships are work for a [plugin in Zig](zig.md). The plugin of the ships is one: `plugins/ais/work.zig`.

## Raising an alarm

```tcl
package require lookout

set battery electrical.batteries.house.voltage
set seen 0
set low 0

lookout::work {
    lookout::watch $battery look
    lookout::timer 60 1 look
}

proc look {} {
    global battery seen low
    if {[lookout::health-of $battery] ne "good"} {
        # No number is not a good number. The alarm of a low battery stays.
        if {$seen} { lookout::alarm silent warning "No value of the battery" "The last one is old" 0 }
        return
    }
    set seen 1
    lookout::alarm-over silent "The value is there again"
    set volts [lookout::value $battery]
    if {$volts < 12.0} { set low 1 }
    if {$volts > 12.4} { set low 0 }
    if {$low} {
        lookout::alarm low alarm "Low battery" "The house battery fell below 12.0 V" 0
    } else {
        lookout::alarm-over low "The battery is above 12.4 V again"
    }
}
```

- The words after `lookout::alarm` are the key, the level, the title, the text, and the MMSI of a ship, or 0. One key is one alarm, and a second call with it changes the words.
- `alarm-over` says that the reason is gone. **Only the person puts away an alarm that sounded.**
- Repeat an alarm while its reason is there. After the person answered it, an alarm that nobody repeats for 2 minutes goes away.
- The level `alarm` sounds. `warning` and `notice` are for what can wait.
- For a plugin that does not come with the app, Lookout writes its name and id before the text.
- The app calls again for an alarm that it could not take at once.

**An alarm that comes too often is one that nobody hears.** So the example has two limits. The alarm starts below 12.0 V, and its reason is over above 12.4 V. A battery that goes up and down between the two stays one alarm.

**No value must not look like "all is well".** So the example warns when the value stops.

Lookout already watches the depth, the anchor, and the ships. Do not make a second alarm for one of them. With two limits, nobody knows which one to believe.

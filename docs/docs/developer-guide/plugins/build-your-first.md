---
title: Build your first plugin
---

# Build your first plugin

This plugin draws a ring around the boat, one mile away. The person can choose another distance, and the panel says how long the boat needs to the ring.

You need Lookout 1.0.0-beta1 or newer on a computer, and a text editor. When the [releases](https://github.com/beetlebugorg/lookout-marine/releases) do not list it yet, [build Lookout from source](../building.md). The releases 0.3.0 and before take no such plugin. The plugin itself needs no build.

## Writing the manifest

Make a folder `ring`. Write this file into it as `manifest.json`:

```json
{
  "id": "org.example.ring",
  "name": "Ring",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["read-boat", "draw", "panel"],
  "work": true,
  "panel": {"height": 120},
  "settings": [
    {"key": "miles", "label": "Distance", "help": "How far the ring is from the boat.",
     "kind": "number", "unit": "nm", "min": 0.1, "max": 10, "default": 1}
  ]
}
```

- `id` is yours for all time. Start it with a domain that you own.
- `rights` is what the plugin may do. Lookout shows them to the person, and a call without its right does nothing.
- `work` says that the plugin has a part that always runs.
- `panel` says that it has a panel, and how high it is at its start.
- `settings` is all that you need for a page with this setting.

## Writing the plugin

Write this file into the same folder as `main.tcl`:

```tcl
# A ring around the boat, at a distance that the person chooses.
package require lookout

# The part that always runs: the ring on the chart
lookout::work {
    lookout::line ring -color boat -dash 1
    lookout::watch navigation.position draw
    lookout::settings-watch draw
    draw
}

proc draw {} {
    lassign [lookout::place] lat lon
    # An old position is no place for a ring.
    if {$lat eq ""} { ring hide; return }
    # One minute of latitude is one nautical mile.
    set far [expr {[lookout::setting miles] / 60.0}]
    set turn [expr {acos(-1) / 180}]
    set points {}
    for {set a 0} {$a <= 360} {incr a 5} {
        lappend points [expr {$lat + $far * cos($a * $turn)}] \
            [expr {$lon + $far * sin($a * $turn) / cos($lat * $turn)}]
    }
    ring show $points
}

# The panel, while it is open
lookout::panel {
    label .words -textvariable words
    pack .words -pady 40
    lookout::watch navigation.speedOverGround say
    lookout::settings-watch say
    say
}

proc say {} {
    set speed [lookout::value navigation.speedOverGround]
    if {[lookout::health-of navigation.speedOverGround] ne "good" || $speed < 0.1} {
        set ::words "The boat does not move."
    } else {
        set ::words "The ring is [format %.0f [expr {[lookout::setting miles] * 1852 / $speed / 60}]] minutes away."
    }
}
```

- `lookout::work` runs one time, when the plugin starts. It draws the ring and says what it wants to hear about.
- `lookout::line` makes a line with the name `ring`. `ring show` draws it or moves it, and `ring hide` takes it away.
- `lookout::watch` calls `draw` when the position changes, and also when it gets old. So the ring goes away when the GPS stops.
- `lookout::panel` runs when the person opens the panel. It has the widgets of Tk, such as `label` and `button`.

## Trying the plugin

1. Open Lookout.
2. Drag the file `manifest.json` onto the chart.
3. Read what the plugin wants to do, and press **Install**.

You see no ring yet, as the boat has no position. The next section gives it one.

Lookout runs the plugin from your folder until you close the app. Then drag the file onto the chart again, or name it when you start Lookout from a terminal: `lookout-marine ring/manifest.json`. **Save a file, and the plugin starts again by itself.** Lookout says so on the chart.

## Sailing at your desk

With no instruments the boat has no position, so the ring stays away. This second plugin gives Lookout a boat. Make a folder `test-boat` with these two files, and open its `manifest.json` in the same way.

`manifest.json`:

```json
{
  "id": "org.example.test-boat",
  "name": "Test boat",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["write-boat"],
  "work": true
}
```

`main.tcl`:

```tcl
# A boat that is not there. It sails north from Annapolis, to try a plugin at a desk.
package require lookout

lookout::work {
    set start [lookout::now]
    lookout::status main running "This boat is not real."
    lookout::timer 1 1 sail
    sail
}

proc sail {} {
    # 5 knots are 5 minutes of latitude in an hour.
    set north [expr {([lookout::now] - $::start) * 5.0 / 3600 / 60}]
    lookout::publish-position main [expr {38.95 + $north}] -76.45 0
    # The speed is in meters per second, and the course in degrees.
    lookout::publish main {navigation.speedOverGround navigation.courseOverGroundTrue} {2.57 0} 0
}
```

The boat is near Annapolis now, and the ring moves with it. To see both:

1. Press **Boat** in the bar. The chart goes to the boat.
2. Press **+** until the scale is about 1:50,000. From farther away, the ring is too small to see.
3. Open **Settings**, **Plugins**, **Ring**. The panel says "The ring is 12 minutes away."
4. Press **Settings, and what it may do**, and change **Distance**. The ring grows or shrinks at once.

**Use this only at your desk.** The position is not real. It goes when you close Lookout.

## Finding a fault

- When the plugin stops with a fault, its page in **Settings**, **Plugins** says why, such as `invalid command name "rang"`. Correct the file and save it, and the plugin starts again. The terminal also says in which part the fault is.
- `lookout::log "text"` writes a line to the terminal that started Lookout. So does `puts`.
- After a function that failed, `lookout::last-error` says why in one sentence, such as "it has no right to draw".
- The page **What it did** of the plugin shows what Lookout refused.

## Giving the plugin to somebody else

Put the two files into one zip file with the ending `.lkplug`:

```sh
cd ring
zip ../ring.lkplug manifest.json main.tcl
```

That one file is the plugin. Another person drags it onto the chart, reads what it wants to do, and presses **Install**. It then starts with each start of the app.

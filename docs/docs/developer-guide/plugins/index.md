---
title: Plugins
---

# Plugins

A plugin adds something of your own to Lookout: a panel, a line on the chart, a number in the bar, an alarm, or a new source of data. The ships, the laylines, NMEA 0183, and Signal K are plugins too, and they use the same interface as yours.

![The plugin of the guide: a ring around the boat, and its panel](../../img/plugin-ring.webp)

**A plugin is two text files: a manifest, and a script in Tcl.** You need no compiler. Save the script, and Lookout runs the new one at once.

[Build your first plugin](build-your-first.md) makes the ring of this picture in 43 lines.

## What a plugin can do

| You want to | Read |
|---|---|
| React to a new wind, a tap, or a timer | [Events and values](events.md) |
| Draw on the chart, or raise an alarm | [Drawings and alarms](chart.md) |
| Show a panel, or a number in the bar | [Panels and the bar](panels.md) |
| Bring data from an instrument or a server | [Sources of data](data.md) |
| Give the person something to choose | [Settings](settings.md) |
| Hand your plugin to somebody else | [Rights and packages](packages.md) |
| Look up a function | [Plugin reference](reference.md) |
| Draw thousands of things, or decode a fast stream | [Plugins in Zig](zig.md) |

## The two parts of a plugin

The script can have two parts, and you can leave one out.

```
 the boat ──► work part ── tell ──► panel part
              always runs            runs while its panel is open
              `lookout::work`        `lookout::panel`
                 │                      │
                 ├─ the chart           ├─ widgets
                 ├─ alarms              ├─ the chart
                 └─ the bar             └─ the bar
```

- **The work part** runs from the start of the app to its end, in a thread of its own. It has no widgets. A slow plugin cannot hold up the chart.
- **The panel part** runs while the person has the panel open. It has widgets too, such as a label and a button.
- Each part has a memory of its own. They talk with `tell`.

## What Lookout does for you

- It draws your lines and symbols, and moves them with the chart. Your plugin does nothing while a finger moves the chart.
- It changes the colors at night.
- It writes each number in the units of the person.
- It says when a value is too old to use.
- It draws the page of your settings.
- It starts your work part again after a fault.

## What a plugin cannot do

A plugin reads no file, starts no program, and opens no window. It reaches the network only at the hosts in its manifest, and only after the person said yes. Lookout writes down what it did, and the person can read that. Read [Rights and packages](packages.md).

## The promise of version 1

The interface is `lookout:plugin@1.0.0`. It can still change until the first release that takes plugins from other people. From then on, these rules hold:

- **In version 1, no function changes and none goes away.** Its name, its types, and its meaning stay, with its units.
- **A later 1.x only adds.** A plugin for 1.0.0 gets no new case of an enum, so it never meets one that it does not know.
- **A change that breaks a plugin makes version 2.0.0.** Lookout refuses a plugin for another first number, or for a newer version than its own, before any of its code runs.
- **To close a security hole, a function can give less or refuse in any version.** It keeps its name and its types, and the release notes say it. So check the result of each call.

## When to write a plugin in Zig

Write your plugin in Tcl first. Zig is for the few that need the top speed, such as one that draws each ship of a busy harbor. The functions are the same, so you can move a plugin later. Read [Plugins in Zig](zig.md).

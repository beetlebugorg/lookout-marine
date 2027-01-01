---
title: Panels and the bar
---

# Panels and the bar

A panel is a page of the app with your widgets in it. The right is `panel`, and the manifest needs `"panel": {"height": 330}`. Lookout writes the name of the plugin above it.

## Building a panel

The panel part has the widgets of Tk. `.` is the panel, and you put widgets into it.

```tcl
package require lookout

lookout::panel {
    set presses 0
    set words "Nothing yet"
    label .words -textvariable words
    button .more -text "Press me" -command pressed
    pack .words .more -pady 8
}

proc pressed {} {
    incr ::presses
    set ::words "$::presses times"
}
```

- A widget has the colors of Lookout already, by day and by night.
- `lookout::in-words $speed meters-per-second` gives "12.4 kn", in the units of the person.
- The panel is as wide as the page. It can be 320 points wide on a phone.
- The panel part starts new each time the person opens the panel. Keep what must stay in the work part, or with `store-set`.

## Choosing a widget

| Command | What it makes |
|---|---|
| `label`, `button`, `entry` | A text, a button, a field to type in |
| `checkbutton`, `radiobutton`, `scale` | Something to choose |
| `listbox`, `canvas` | A list, and a place for a drawing |
| `frame` | A box for other widgets |

| Command | What it does |
|---|---|
| `.words configure -text "New"` | Changes an option |
| `.words cget -text` | Gives an option |
| `.name get`, `.name insert 0 "Anna"` | Reads a field, and writes into it |
| `pack .words -side top -fill x -expand 1 -padx 8 -pady 8` | Puts a widget into the panel |
| `bind .words <Button-1> pressed` | Runs a script after an event |
| `destroy .words` | Takes a widget away |

This is a small part of Tk. `grid`, `place`, `ttk`, menus, and windows of your own are not there. For a dial or another rich drawing, write a [plugin in Zig](zig.md). The wind panel is one: `ztk/plugins/wind/main.zig`.

## Showing a number in the bar

Each plugin can have one number in the bar, beside the speed and the depth:

```tcl
package require lookout

set path environment.wind.speedTrue

lookout::work {
    lookout::watch $path show
    show
}

proc show {} {
    global path
    lookout::bar Wind [lookout::value $path] meters-per-second [lookout::health-of $path]
}
```

Lookout writes the unit, makes an old number pale, and opens your panel after a press. The bar shows the numbers of plugins when the window has the room. The page "Boat data" always has them.

A plugin cannot take the name of a number of the boat, such as "Speed" or "Depth".

---
title: Panels and the bar
---

# Panels and the bar

A panel is a page of the app with your widgets in it. The right is `panel`, and the manifest needs `"panel": {"height": 330}`. Lookout writes the name of the plugin above it.

## Building a panel

The panel part has all of ztk: labels, buttons, fields, lists, and a canvas. `lookout.tk.root()` is the panel, and you put widgets into it.

```zig
const lookout = @import("lookout");
const tk = lookout.tk;
var words: tk.Widget = .none;
var presses: u32 = 0;
var room: [40]u8 = undefined;

export fn app_init() void {
    words = tk.label(tk.root());
    tk.setStr(words, .text, "Nothing yet");
    tk.pack(words, .top, .none, false, 0, 8);
    const button = tk.button(tk.root());
    tk.setStr(button, .text, "Press me");
    tk.onCommand(button, pressed);
    tk.pack(button, .top, .none, false, 0, 8);
}

fn pressed() void {
    presses += 1;
    tk.setStr(words, .text, @import("std").fmt.bufPrint(&room, "{d} times", .{presses}) catch return);
}
```

- A widget has the colors of Lookout already, by day and by night.
- For a drawing on a canvas, `boat.colorOf(.ink)` gives a color. Ask again in `lookWatch`, as the colors change at night.
- `boat.inWords(speed, .meters_per_second, &room)` gives "12.4 kn", in the units of the person.
- The panel is as wide as the page. It can be 320 points wide on a phone.
- The panel part starts new each time the person opens the panel. Keep what must stay in the work part, or with `storeSet`.

The wind panel is a full example with a dial: `ztk/plugins/wind/main.zig`.

## Showing a number in the bar

Each plugin can have one number in the bar, beside the speed and the depth:

```zig
const lookout = @import("lookout");
const boat = lookout.boat;
const path = "environment.wind.speedTrue";

export fn work_init() void {
    show();
    _ = boat.watch(&.{path}, show);
}

fn show() void {
    boat.bar("Wind", boat.value(path), .meters_per_second, boat.healthOf(path));
}
```

Lookout writes the unit, makes an old number pale, and opens your panel after a press. The bar shows the numbers of plugins when the window has the room. The page "Boat data" always has them.

A plugin cannot take the name of a number of the boat, such as "Speed" or "Depth".

---
title: Drawings and alarms
---

# Drawings and alarms

Your plugin has one layer on the chart. It lies above the chart and below each alarm. The right is `draw`.

## Drawing on the chart

An item is a line, an area, a sign, or a text. Its points are latitude and longitude, one after the other. It stays until you delete it.

```zig
const kit = @import("kit");
const boat = kit.boat;

var course: kit.Line = .{ .color = .port, .width = 1.5, .dash = true };
var buoy: kit.Sign = .{ .sign = .mark, .color = .warning };

export fn work_init() void {
    course.show(&.{ 38.97, -76.46, 38.99, -76.45 });
    buoy.show(38.99, -76.45, 0);
    boat.itemCard(buoy.item, "The finish", &.{ "Leave it to port", "Next: 0.4 nm" });
}
```

`kit.Line` and `kit.Sign` keep the item for you. `show` makes it or moves it, and `hide` takes it away. For an area or a text, call `boat.layerArea` and `boat.layerText`.

- **Lookout draws, and the plugin does not.** It moves your items with the chart in the same frame. Do nothing when the chart moves.
- **A color is a name,** such as `.port` or `.danger`. So it is right by day and by night.
- **`follow = true`** moves an item with the boat, between two positions of the GPS.
- **`itemCard`** is what the person reads after a tap. `itemBind` also calls your function.
- **An old thing must look old.** `grow(true)` of a sign draws it with an outline and no fill.
- A plugin has 2,000 items at most, and an item 5,000 points.

## Drawing the ships

`ships` gives all ships in one list, with 13 numbers for each one. [Plugin reference](reference.md) names them. A ship gets old with no event, so draw them again with a timer too. `itemShip` ties a sign to a ship. Its alarm and its row on the page "Ships around you" then open the card of your sign.

The plugin of the ships is in `plugins/ais/work.zig`.

## Raising an alarm

```zig
const kit = @import("kit");
const boat = kit.boat;
const depth = "environment.depth.belowTransducer";

export fn work_init() void {
    _ = boat.watch(&.{depth}, look);
}

fn look() void {
    if (boat.healthOf(depth) != .good) return;
    if (boat.value(depth) < 3) {
        _ = boat.alarm("shallow", .alarm, "Shallow water", "Less than 3 m under the transducer", 0);
    } else {
        boat.alarmOver("shallow", "The water is deeper again");
    }
}
```

- The first word is the key. One key is one alarm, and a second call with it changes the words.
- `alarmOver` says that the reason is gone. **Only the person puts away an alarm that sounded.**
- Repeat an alarm while its reason is there. After the person answered it, an alarm that nobody repeats for 2 minutes goes away.
- `.alarm` sounds. `.warning` and `.notice` are for what can wait.
- The app calls again for an alarm that it could not take at once.

An alarm that comes too often is one that nobody hears. This example has no answer for a depth that goes up and down around 3 m. A plugin for a real boat needs one, and it also needs to say when the depth is missing.

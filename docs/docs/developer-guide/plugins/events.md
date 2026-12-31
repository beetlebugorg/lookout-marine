---
title: Events and values
---

# Events and values

A plugin waits. Something happens on the boat, Lookout calls your function, and your function does its work and returns. There is one way for all events.

## Hearing about an event

A function that can cause an event takes a callback as its last parameter:

```zig
const lookout = @import("lookout");

export fn work_init() void {
    _ = lookout.boat.watch(&.{ "environment.wind.speedTrue", "environment.wind.directionTrue" }, wind);
    _ = lookout.boat.timer(60, true, minute);
}

fn wind() void {
    const speed = lookout.boat.value("environment.wind.speedTrue");
    if (speed > 15) lookout.boat.log("It blows.");
}

fn minute() void {
    lookout.boat.log("One minute more.");
}
```

| Call | Your function runs |
|---|---|
| `watch` | After a change of one of these values, and when one gets old or goes away |
| `shipsWatch` | After a change of the ships, and when one goes away |
| `settingsWatch` | When the person changed a setting |
| `viewWatch` | When the chart shows another place |
| `lookWatch` | When the colors change, as at night |
| `timer` | After so many seconds, one time or again and again |
| `itemBind` | When the person taps your sign on the chart |
| `told` | When the other part of your plugin sent something |
| `tcp`, `udp`, `webSocket`, `httpGet` | When the connection opens, brings data, or closes |

Each call gives a handle. `end` stops the event with this handle.

## The order of events

- **One at a time.** While your function runs, the next event waits. You need no lock.
- **The values stand still.** All values stay the same until your function returns. Two reads of the speed give the same speed.
- **The newest values.** `watch` calls at most 10 times each second. When the boat sends more, you get the newest values and never a long line of old ones.
- **No event from yourself inside of your call.** A `tell` or a new value arrives after your function returned.
- **What you draw shows together.** All that one event draws comes in one frame.

A function that runs too long, such as an endless loop, is stopped. The plugin stops with it.

## Reading a value of the boat

A value has a path. The paths are those of Signal K: `navigation.position`, `navigation.speedOverGround`, `environment.depth.belowTransducer`.

| Call | What it gives |
|---|---|
| `value(path)` | The number, or NaN with none |
| `position(&at)` | Latitude and longitude, of one source |
| `healthOf(path)` | `good`, `old`, or `none` |
| `age(path)` | The seconds since it came |

**Look at `healthOf` before you act on a value.** A GPS that lost its power leaves its last position behind, and that place looks like any other. `lookout.place()` gives the position only when it is good.

A boat can have two sources for one value, such as two GPS. Lookout takes the first good one, in the order of the person, and goes to the next when it gets old.

## Talking to another plugin

There is no bus. Plugins talk with values, as the instruments do. Put your id before the path, and the value is yours:

```zig
const lookout = @import("lookout");

export fn work_init() void {
    _ = lookout.boat.publish("polar", &.{"org.example.polar.target"}, &.{3.6}, 0);
}
```

Another plugin watches `org.example.polar.target`. It gets the age and the health with it, as with each other value. The sender needs the right `write-boat`, and the reader `read-boat`. A value that you do not repeat gets old by itself.

## Talking between the two parts

`tell` sends bytes to the other part of the same plugin, and `told` hears them:

```zig
const lookout = @import("lookout");
var words: lookout.tk.Widget = .none;
var room: [100]u8 = undefined;

export fn work_init() void {
    lookout.boat.tell("The work part runs.");
}

export fn app_init() void {
    words = lookout.tk.label(lookout.tk.root());
    lookout.tk.pack(words, .top, .none, false, 0, 10);
    _ = lookout.boat.told(heard);
}

fn heard() void {
    lookout.tk.setStr(words, .text, lookout.boat.eventData(&room));
}
```

What the work part tells while no panel is open is lost. So the panel asks for what it needs when it starts. What the panel tells while the work part still starts waits for it. At most 100 messages wait.

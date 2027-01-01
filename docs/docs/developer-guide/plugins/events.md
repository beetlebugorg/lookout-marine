---
title: Events and values
---

# Events and values

A plugin waits. Something happens on the boat, Lookout runs your script, and your script does its work and returns. There is one way for all events.

## Hearing about an event

A command that can cause an event takes a script as its last word. Here the script is the name of a procedure:

```tcl
package require lookout

lookout::work {
    lookout::watch {environment.wind.speedTrue environment.wind.directionTrue} wind
    lookout::timer 60 1 minute
}

proc wind {} {
    set speed [lookout::value environment.wind.speedTrue]
    if {$speed > 15} { lookout::log "It blows." }
}

proc minute {} { lookout::log "One minute more." }
```

| Command | Your script runs |
|---|---|
| `watch` | After a change of one of these values, and when one gets old or goes away |
| `ships-watch` | After a change of the ships, and when one goes away |
| `settings-watch` | When the person changed a setting |
| `view-watch` | When the chart shows another place |
| `look-watch` | When the colors change, as at night |
| `timer` | After so many seconds, one time or again and again |
| `item-bind` | When the person taps your symbol on the chart |
| `told` | When the other part of your plugin sent something |
| `tcp`, `udp`, `web-socket`, `http-get` | When the connection opens, brings data, or closes |

Each command stands in the namespace `lookout`, such as `lookout::watch`. It gives a handle, and `lookout::end` stops the event with this handle.

`lookout::timer 60 1 minute` runs `minute` every 60 seconds. With `0` in place of `1` it runs one time. `after 500 minute` does that too, in milliseconds.

## The order of events

- **One at a time.** While your script runs, the next event waits. You need no lock.
- **The values stand still.** All values stay the same until your script returns. Two reads of the speed give the same speed.
- **The newest values.** `watch` calls at most 10 times each second. When the boat sends more, you get the newest values and never a long line of old ones.
- **No event from yourself inside of your call.** A `tell` or a new value arrives after your script returned.
- **What you draw shows together.** All that one event draws comes in one frame.

A script that runs too long, such as an endless loop, is stopped. The plugin stops with it.

## Reading a value of the boat

A value has a path. The paths are those of Signal K: `navigation.position`, `navigation.speedOverGround`, `environment.depth.belowTransducer`.

| Command | What it gives |
|---|---|
| `lookout::value PATH` | The number, or NaN with none |
| `lookout::position` | A list of latitude and longitude, of one source |
| `lookout::health-of PATH` | `good`, `old`, or `none` |
| `lookout::age PATH` | The seconds since it came |

**Look at `health-of` before you act on a value.** A GPS that lost its power leaves its last position behind, and that place looks like any other. `lookout::place` gives the position only when it is good, and an empty list otherwise.

A boat can have two sources for one value, such as two GPS. Lookout takes the first good one, in the order of the person, and goes to the next when it gets old.

## Talking to another plugin

There is no bus. Plugins talk with values, as the instruments do. Put your id before the path, and the value is yours:

```tcl
package require lookout

lookout::work {
    lookout::publish polar org.example.polar.target 3.6 0
}
```

Another plugin watches `org.example.polar.target`. It gets the age and the health with it, as with each other value. The sender needs the right `write-boat`, and the reader `read-boat`. A value that you do not repeat gets old by itself.

## Talking between the two parts

The two parts share no variable. `tell` sends a text to the other part of the same plugin, and `told` hears it:

```tcl
package require lookout

lookout::work {
    lookout::told asked
}
proc asked {} {
    if {[lookout::event-data] eq "news?"} { lookout::tell "The work part runs." }
}

lookout::panel {
    label .words -textvariable words
    pack .words -pady 10
    lookout::told {set words [lookout::event-data]}
    lookout::tell "news?"
}
```

What the work part tells while no panel is open is lost. So the panel asks for what it needs when it starts, as the one above does. What the panel tells while the work part still starts waits for it. At most 100 messages wait.

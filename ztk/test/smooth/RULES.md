# The rules of motion

Each part of Lookout that changes its place or its size on the screen follows these rules. The recorder in this folder tests them for each interaction of `list.tcl`. The times and the curves are in `app/motion.tcl`, and only there.

## The rules

1. **Nothing jumps.** A part that gets a place or a size 3 points or more away from its last one goes there over several pictures. The report names a part that does not as "Jump".
2. **Nothing goes back.** On one way, each step goes in the same direction. The report names a way that turns as "Step back".
3. **A way has no jump in its middle.** No step after the first is more than four times the step before it, and in a way of six steps or more none is more than a third of the way. The report names one as "Jump in the middle".
4. **A way starts small.** The first picture of a way of 24 points or more has no more than a third of it. The report names one that has more as "Too much at once".
5. **A motion goes with the screen.** A way has one step for each picture of the screen, so its pictures come at one beat. The report names one that does not as "Not with the screen". This rule needs a true window.
6. **One part does not push another in one picture.** When a part moves or grows, the parts beside it glide to their new places with it. They do not wait and then jump.
7. **A press never waits for a motion.** A part on its way takes a press in its last place. A second press in the middle of a way turns it around from where it is.
8. **An alarm and a warning never fade.** An alarm, and a sign that says "do not trust this", come at once and in full. An alarm can glide to another place when a page opens below it. It is in full all the time.
9. **Less motion is respected.** When the system asks for less motion, each part is at its end at once, with no way.

## The times

| What | Milliseconds |
|---|---|
| A page or a report grows out of the bar | 340 |
| It goes back into the bar | 240 |
| The bar opens and closes, and a part glides to a new place | 150 |
| A part comes softly | 220 |
| It goes softly | 150 |
| A small part fades | 150 |
| The chart goes to another place | 420 |
| The chart goes a short way | 300 |

A way gets slower to its end. No way ends with a bounce.

## How to keep them in code

- **A part that the layout places** (the boat button, the scale, the alarm) uses `motion::put W FORM ?place options?`. A new FORM glides, and the same FORM follows at once. So a resize of the window follows the finger, and a change of the layout glides.
- **What a press on the boat bar opens** uses `motion::rise` and `motion::out`, and nothing else. The guide is `docs/docs/developer-guide/sheets.md`.
- **Another card or report** uses `motion::in` and `motion::out`.
- **An edge that grows** uses `motion::grow`.
- **No file but `motion.tcl` has a timer for a motion.** A new kind of motion gets a proc there.

## What the recorder does not test yet

- Rule 6 shows in the recorder as a "Jump" of the part beside. Rule 7 has tests of the screen in `test/app/motion.test`, and none in the recorder.
- Rules 8 and 9 have no test in the recorder.
- A finger that moves or pinches the chart, the keyboard, an alarm that comes, the first start, and a download are not in `list.tcl`.
- Lost pictures on a true device. With no display the pictures come from a software renderer.

## What does not keep the rules today

The report of a run has the list for each size. On 25 December 2026, at 390 by 844: 12 of 27 interactions keep rules 1, 2, and 4. Rule 3 is new and not counted in that number. Rule 5 fails for each motion, as `motion.tcl` makes its steps with a timer of 12 ms.

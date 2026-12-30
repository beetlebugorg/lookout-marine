---
id: sheets
title: Sheets of the boat bar
sidebar_position: 4
---

# Sheets of the boat bar

A press on a part of the boat bar opens a sheet. Each sheet moves in the same way, so a
person always knows where it comes from and where it goes: out of the bar, and back into it.

## How a sheet moves

- **It rises.** Its foot stands on the upper edge of the bar, and its top edge goes up.
  Its left and right edges never move
- **It goes back the same way,** down into the bar
- **What is in it moves with its top edge.** Nothing in it is scaled, and nothing fades
- **340 ms up, 240 ms down,** and faster with a mouse. It starts fast and ends softly

## Where it stands

| Window | Width | Place |
|---|---|---|
| Phone | As wide as the bar, also for a small menu | From edge to edge |
| Wide | As wide as what is in it needs | Over the part of the bar that opened it. Near an edge it moves in, so that all of it shows |

A sheet over its part of the bar is as high as its rows need. The settings take the whole
room above the bar.

**A sheet always has a lower edge of its own.** When the rows need more than the room, they
scroll, and a strip with the word "More" stands between them and the bar. So no row looks
cut off behind the bar. A press on the strip goes down by one page. At the end of the rows the
word goes, and the strip stays, so nothing jumps.

## With a finger and with a mouse

On a Mac and on Windows the app begins with the sizes for a mouse. After the first touch of a
finger the next page has those for a finger, and they stay. The open page keeps its rows: none
of them may move under the finger. Linux has them from the start, as many boat computers
have a touch screen. The code asks `$app::mouse`.

| | Finger | Mouse |
|---|---|---|
| A sheet opens | 340 ms | 200 ms |
| A sheet closes | 240 ms | 150 ms |
| A row in the list of the settings | 48 high, words 17 | 32 high, words 15 |

## Opening, closing, and changing

- **A second press on the same part closes it.** Escape does it too, and so does the cross
  of a sheet that has one
- **Only one sheet is open.** A press on another part sends the open one down, and the new
  one rises at the same time
- **A press on another part while a page is open** can bring another page. The first one goes
  at once then, and the new one rises
- **Another page in the same sheet** keeps the sheet where it is, and the new rows are there
  at once. Nothing fades: words that fade beside a switch that doesn't look like a blink
- **A finger can pull a page down.** After about a third of its height, or with a quick
  push, it closes. With less it goes back up
- **A press wins at once.** In the middle of a motion it turns the sheet around from where it
  is, and nobody waits for the end

## What does not move

- A sheet stands on the bar and grows upward. So a row that comes and goes stands **above** what a finger presses, and never below it. The pictures of "Show the chart as" keep their place that way
- An alarm is there at once. It never moves, and it never fades
- When the system asks for less motion, a sheet is there at once, and gone at once
- What a press on the **chart** opens is no sheet of the bar, and has its own motion

## Adding a sheet

Give the sheet its last place with `place`, and call `motion::rise`. To close it, call
`motion::out`:

```tcl
place .mine -x $left -y $onbar -anchor sw -width $width
motion::rise .mine

motion::out .mine
```

Add its name and its way to close to `screen::Alone`, so that only one sheet is open. Then add
one line to `sheets` in `ztk/test/app/motion.test`. The test opens and closes each sheet on
a phone and in a wide window, and it fails when an edge moves that must stay.

Ask `motion::here .mine` if it is open. `winfo exists` also says yes to one that is on its way
down.

Use no other motion for a part that the bar opens.

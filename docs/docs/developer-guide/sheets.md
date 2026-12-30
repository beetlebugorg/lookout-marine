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
- **340 ms up, 240 ms down.** It starts fast and ends softly

## Where it stands

| Window | Width | Place |
|---|---|---|
| Phone | As wide as the bar, also for a small menu | From edge to edge |
| Wide | As wide as what is in it needs | Over the part of the bar that opened it. Near an edge it moves in, so that all of it shows |

A sheet is as high as its rows need. When the rows need more than the room above the bar, it
scrolls. On a small window the settings take the whole room.

## Opening, closing, and changing

- **A second press on the same part closes it.** Escape does it too, and so does the cross
  of a sheet that has one
- **Only one sheet is open.** A press on another part sends the open one down, and the new
  one rises at the same time
- **Another page in the same sheet** keeps the sheet where it is, and only the rows change
- **A finger can pull a page down.** After about a third of its height, or with a quick
  push, it closes. With less it goes back up
- **A press wins at once.** In the middle of a motion it turns the sheet around from where it
  is, and nobody waits for the end

## What does not move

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

Ask `motion::here .mine` if it is open. `winfo exists` also says yes to one that is on its way
down.

Use no other motion for a part that the bar opens.

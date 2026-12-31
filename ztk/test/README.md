# The tests of the interface

A test starts the window of the app with no screen and uses it as a person does. It needs only the program `ztk` (1.0.0-beta.30 or newer): no GPU, no chart, and no display.

```sh
cd ztk && ztk test                                           # the screens of the app
cd ztk/test && ztk test                                      # the driver itself
ztk --headless --allow file,channels features.tcl -count     # how many features work, such as "22 of 133"
ztk --headless --allow file,channels features.tcl -each      # a word for each one, with its tests
```

| File | What it has |
|---|---|
| `drive.tcl` | Finds a control by its name, and clicks, taps, types, drags, and pinches. |
| `core.tcl` | A stand-in for the commands `lookout::` of the core. |
| `features.tcl` | Counts the lines of `ztk/features.md` that work: those with the mark ✓ and a test. With no `-count` it names the others. |
| `app/by-hand.txt` | Not there yet. The lines that a test with no screen cannot prove, each with its reason. |
| `app/` | The tests of the screens. `ztk/ztcl.project` names the files that they use. |
| `core/` | Scripts for the program `lookout` with the real core. |
| `driver/` | The tests of these files. |
| `smooth/` | The recorder of the motions, and the sheet of every interaction. |

## No test goes out

**No test asks a server of somebody else, not one time, and nobody does it by hand either.** A test of online charts or of downloads has a small server of its own on the same computer, with made-up tiles: see `core/online.py` and `core/noaa.py`.

`offline.py` makes sure of it. It runs a program with no way to the internet, and the test fails when it tries to go out:

```sh
python3 test/offline.py ztk test test/app/screen.test
```

`core/all.sh`, `core/noaa-speed.sh`, and `smooth/walk.sh` do this by themselves, and so does each test at GitHub. Put it before each other test that you start by hand.

## A test

```tcl
test chart.zoom-1 {the button zooms in} -setup { drive::device phone } -body {
    drive::click "Zoom in"
    core::calls
} -result {{zoom 1}}
```

- The name of a test is the ID of its line in `ztk/features.md`, a hyphen, and a number.
- When all of the line works, put ✓ after its ID in `ztk/features.md`, in the same commit.
- A check with the real core counts too. Put a comment such as `#: test library.stop-3 {what it sees}` above it in `core/*.tcl`.
- Name a control by the words that a person reads or hears. Do not use a widget path. A control with no text gets its name with `ztk::accessible -name`.
- Say what the person sees or what the core gets, not how the window is made.
- Make the test fail one time before you trust it.

The driver refuses what a person cannot do: a click on a control that is hidden, covered, outside the window, or disabled. An error in a command of the app fails the test.

Three checks are for each screen: `drive::small` gives the controls that are too small for a finger, `drive::unnamed` gives the controls that a screen reader cannot name, and `drive::frames` counts the frames of an idle window, which must be 0.

## What these tests do not prove

- The drawing of the chart, and the core itself. The stand-in gives the answers that the test wrote.
- The input, the menus, and the dialogs of each system.
- The speed.

## Every motion, recorded

No part of the app changes its place or its size without a motion. `smooth/walk.sh` goes through each interaction of `smooth/list.tcl` in the true app, with a boat that a server makes up, and writes a report:

```sh
ztk/test/smooth/walk.sh zig-out/bin/lookout 390x844 /tmp/motions     # a phone, with no window
ZTK_HEADLESS= ztk/test/smooth/walk.sh zig-out/bin/lookout 1280x800 /tmp/motions   # in a window, at the rate of the display
```

`/tmp/motions/index.html` has a line for each interaction. Each line leads to the page of that interaction: six pictures of it, a graph of each part that moves, and each part that is not even:

| Word | What it is |
|---|---|
| Jump | A part is 3 points or more off in one picture, with no way to it. This counts too when it was out of sight for a moment. |
| Step back | A part goes one way and then the other in the same motion. |
| Too much at once | The first picture is more than a third of the way. |

The rules that it tests, and the times of each motion, are in [`smooth/RULES.md`](smooth/RULES.md).

### The golden

`smooth/golden/SIZE.tsv` says what each motion should be at that size: the parts that move, how far, where they end, how long, and the form of the way. The broad gray line of each graph is the golden. `walk.sh` ends with 1 when a run is other than its golden: a part moves that did not, a part ends in another place, a way takes double the time, or a new part jumps.

**The pictures are not in the project.** Only the numbers and the rules are. `walk.sh` writes the report with its pictures into the folder that you name.

A line `known` in a golden is a fault of today that waits for its repair. After a repair, or after a motion changed by design, look at each page of the report and then write the golden and its report anew (this needs python3 with Pillow, for the small pictures):

```sh
GOLDEN=write ztk/test/smooth/walk.sh zig-out/bin/lookout 390x844 /tmp/motions
```

The golden comes from three runs. A part that moves only in some of them has a line `sometimes`, and nothing compares it. A part that moves in each run, even in one and not even in another, has a line `either`: it must move, and never the whole way in one picture.

Each run begins with an empty home, and the vessel of the server is ten miles off but in `alarm-ok`. So two runs begin alike. When a new interaction gives many lines `sometimes`, look for what is other at its start.

### On each push

**Each push** runs `FIRM=1 walk.sh` at the three sizes, one after the other, in about five minutes. At the same time they would take each other's pictures, and a motion would look like a jump. It fails for what a person sees at once and what is the same on each machine: a part that jumps or steps back and did not, one that moves and did not, one that does not move any more, and an interaction that is gone. What is other than the golden is done twice more, and it counts only if it is other all three times. The time and the form of a way hang on the load of the machine, so they do not count there.

`lookout test/smooth/judge.tcl` tests the recorder itself with made-up ways. `test/smooth/golden.sh APP` tests the goldens: a page that opens in one picture must be red at each size.

### With a true window

`ZTK_HEADLESS= sh test/smooth/walk.sh APP SIZE FOLDER` shows the window. Only then one more rule counts, "Not with the screen": the pictures of one motion come at one beat, so the longest time between two of them is not more than one and a half times the shortest. A motion that a timer steps fails it, and a motion with one step for each picture of the screen passes.

### What it does not see

On a slow computer the app leaves some motions out. In the recorder they are always on, so a busy machine and a free one give the same report.

The recorder looks at the box of each widget each 4 ms (`smooth/smooth.tcl`). It does not see the chart, and not a fade or a move that the style sheet makes. With no window the rate of the pictures means nothing: for lost pictures, run it in a window on the device.

A new interaction is one line of `smooth/list.tcl`: its name, its words, what brings the app to its start, and what a person does.

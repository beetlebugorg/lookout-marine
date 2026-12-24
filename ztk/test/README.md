# The tests of the interface

A test starts the window of the app with no screen and uses it as a person does. It needs only the program `ztk` (1.0.0-beta.29 or newer): no GPU, no chart, and no display.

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

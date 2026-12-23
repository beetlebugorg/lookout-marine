# Attacks on the new app

Step 9 of [the plan](PLAN.md). Each line is something that goes wrong on a real boat or that somebody does on purpose. A line is done when a test does it and the app does what the last column says.

**State** is `core` when a test of the core has it, `open` when nobody has tried it, and `rule` when the structure must rule it out, because a test finds it only by luck.

## The two crashes of the old apps

Both have a fix on main. v0.2.0 has neither.

- **#95, the scan reads freed rows.** The core keeps the old rows since `fbb682c0`. The test "a reader walks every row while scans land" in `src/chartsets.zig` crashes with the code before that commit, and passes now. **One case is left, and the header allows it:** a second thread that calls `rescan`, `add`, `remove`, or a switch frees the rows under a reader. This crashes today. So `threads.sets` below is a rule for the new app.
- **#98, the end of the Vulkan device.** The core did not change. The Linux shell avoids it since `77b45924`: with no charts, it opens an empty chart. Each open still closes the old handle first (`linux/src/engine/controller.c:804`). So an open that fails can bring the crash back. A damaged chart is no such failure, because the core skips it. A lost surface or no device is one. The new app has the same danger, because ztk and the core draw in one process.

## Threads and memory

| ID | Attack | State | What must happen |
|---|---|---|---|
| `threads.sets` | A scan lands, and a second thread changes the list, while the library page reads it | rule | One thread makes all calls of `lookout_chart_sets_*` and copies each row before it returns to Tcl |
| `threads.borrow` | A script keeps a value from `lookout::` and reads it after the next change | rule | No command gives Tcl a pointer or a borrowed string |
| `threads.close` | The window closes during a download, a prepare, and a pick at the same time | open | The app ends in 2 seconds, with no crash and no half chart in the library |
| `threads.answer` | An online chart answers after its chart is closed, or two times | open | The answer is dropped |
| `memory.day` | 24 hours with the boat moving, 200 vessels, and the settings opened each minute | open | The memory at the end is at most 10 % above that of the first hour |

## The surface of the chart

| ID | Attack | State | What must happen |
|---|---|---|---|
| `surface.last` | Remove the last chart set, 20 times | open | The window goes on drawing (#98) |
| `surface.refused` | The new surface or the new device is refused | open | A message, the widgets still draw, and a second try works |
| `surface.background` | The app goes to the background and comes back, 50 times, also during the first drawing | open | `lookout_detach_surface` before the surface goes, and no frame until the next attach |
| `surface.resize` | The window changes its size on each frame, down to 1 by 1 and to 0 | open | No crash, and the right size at the end |
| `surface.move` | The window goes to a screen with another scale, and that screen is unplugged | open | Sharp text, and the window comes to the other screen |
| `surface.gpu` | The graphics driver restarts, or the computer sleeps for a night | open | The chart comes back with no restart of the app |

## Charts and files

| ID | Attack | State | What must happen |
|---|---|---|---|
| `charts.cut` | A chart that is cut off at each tenth of its length | open | The other charts draw, and the library names the bad one |
| `charts.gone` | The USB stick with the charts is pulled out while they draw | open | The app goes on, and the set says that its folder is gone |
| `charts.zip` | An archive with `../` in a name, a link, two equal names, and 100 GB of zeros | open | Nothing is written outside the folder, and the disk does not fill |
| `charts.full` | The disk is full during a prepare and during a save of the settings | open | The old charts and the old settings are still whole |
| `charts.killed` | The app is killed at 50 random times during a prepare | open | The next start opens the old charts, and prepares again |
| `files.drop` | A drop of a folder with 10,000 files, a file with no read right, and a name with a line break or `[exit]` | open | No freeze, a message, and no part of a name runs as a script |

## Data from the boat

A wrong picture is worse than a crash here: a person steers by it.

| ID | Attack | State | What must happen |
|---|---|---|---|
| `data.old` | The GPS stops, and its connection stays open | open | The position looks old in the time that the core gives, and the alarms say that they do not work |
| `data.jump` | The position jumps 50 miles, or to 0, 0 | open | The jump is visible. No course line is drawn across it as if the boat had sailed it |
| `data.junk` | NMEA with wrong checksums, `NaN`, 1 MB with no line end, and 10,000 lines a second | open | Wrong lines are dropped, and the chart keeps its speed |
| `data.names` | A vessel with the name `[exit]`, `$x`, `{`, or with letters that change the direction of the text | open | The name shows as text. It runs nothing and does not move other text |
| `data.crowd` | 4,096 vessels and one more | open | The nearest ones stay, and the app says that some are left out |
| `alarm.lost` | A collision alarm while a dialog is open, in full screen, and with the settings in front | open | The alarm is in front of all of it, and it sounds |

## Plugins

| ID | Attack | State | What must happen |
|---|---|---|---|
| `plugin.loop` | A plugin that never returns | open | The core ends it after about 1 second. The chart does not stop, and the page says why |
| `plugin.text` | A title, a table cell, or an alarm with Tcl code or a very long word | open | It shows as text, cut off in its place |
| `plugin.fake` | An alarm of a plugin that looks like one of the app | open | The banner names the plugin |
| `plugin.rights` | An update of a plugin that asks for more rights | open | The new right does not count before a person says yes |
| `plugin.junk` | A `.lkplug` file that is no archive, has no manifest, or has 1 GB | open | A message, and nothing is installed |

## The app itself

| ID | Attack | State | What must happen |
|---|---|---|---|
| `app.two` | Two copies of the app run with the same settings | open | No setting is lost, or the second copy says no |
| `app.settings` | A settings file of 0 bytes, of junk, and of a newer version | open | The app starts, and the old file is kept beside the new one |
| `app.script` | Each text from outside goes into a command, a `-command` option, or `subst` | rule | A script is built only with `list`. A search over the code finds each other place |
| `app.idle` | One hour with no input and no data | open | No frame, and no use of the CPU |

The numbers of seconds and percent are proposals. The rest is what [AGENTS.md](../AGENTS.md) and the headers ask for already.

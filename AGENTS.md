# Lookout Marine: the map

A cross-platform S-57/S-101 chartplotter. A Zig core renders and holds state;
each platform has a native shell; wasm plugins bring the boat's data in and
draw on the chart.

Read these pages before you work:

0. [PROCESS.md](PROCESS.md), the work model: one coordinator, one worker for
   each platform, and the loop of test and land.
1. [WRITING.md](WRITING.md), before you write code comments, commits, issues,
   or docs.
2. This page, before you open a file. It has the map, so you do not read 16,000
   lines to find where something is.
3. [docs/dev/ztk-port.md](docs/dev/ztk-port.md), before you work on the ztk
   shell.

## Where things are

| Path | What it is |
|---|---|
| `src/` | the core: rendering, camera, raster underlay, the C API |
| `src/plugin/` | the plugin host: WAMR, the broker, the stores, sockets |
| `plugins/common/` | the plugin SDK the plugins import |
| `plugins/<name>/` | the shipped plugins: nmea0183, signalk, ownship, ais, laylines |
| `apple/LookoutMarine/` | the macOS and iOS shell, SwiftUI. THE REFERENCE SHELL |
| `android/`, `linux/`, `windows/` | the other shells |
| `ztk/` | the ztk shell: one Tcl and Zig app for every platform that ztk runs on |
| `docs/dev/` | plans, task lists, and reports. Not published |
| `include/lookout.h` | the C API every shell calls. Read this first for anything cross-shell |
| `specs/plugins/` | design contracts, gitignored. Read the one for your feature BEFORE coding |
| `docs/docs/` | the published site. See docs/STYLE.md, its rules are enforced |
| `test/` | host-level tests that need WAMR |

## The big files, by section

Do not read these end to end. Grep for the section you need.

- `src/plugin/broker.zig` (2.3k) plus `src/plugin/broker/` (eleven parts):
  every host call a plugin can make, the capability checks, the
  overlay/store/table/chrome sinks, budgets. `broker.zig` holds the Broker
  struct and dispatch; the parts hold caps, budgets, tables, the queue,
  sockets, http, ws, storage, the registry JSON and the natives table. Each
  part carries its own tests. `broker.zig` has a comptime block referencing
  every part: without it a part's tests go dead, because a re-export alone
  does not pull them into a test build.
- `src/plugin/host.zig` (4k): the manifest parser, plugin load and unload,
  install and uninstall, grants, the registry JSON the shells read, restart
  with backoff.
- `src/overlay.zig` (3k): the retained overlay scene, the canvas command VM,
  tessellation, the dash and stroke geometry.
- `plugins/common/lk2.zig` (2.7k): the SDK. `lk.plugin(@This())` wires a
  module by looking up EXACT declaration names: inputs, draw, draw_rate_ms,
  Settings, Connections, onData, onEvent, onStart, onShutdown.
- `src/root.zig`: the core's public Zig surface, and the test collector.

## Invariants you must not break

- **Units are SI on every boundary.** Metres, metres per second, degrees
  true. Convert only in text a mariner reads.
- **Colours are palette tokens, never RGB**, except inside a plugin canvas
  where the author owns night. The core resolves tokens per scheme.
- **Idle means idle.** A boat runs off a battery, so anything that wakes on a
  clock must stop when there is nothing left to change: no repaint without a
  reason to repaint, no timer that keeps ticking after it has said everything
  it has to say, no poll that could be an event. A plugin's update heartbeat
  stops once every input it declared has gone stale and it has been told once.
  Work that costs nothing when idle is a feature, not an optimisation.

## The gates

Every change runs these. Never trust a pipe's exit code; check the command's.

```sh
zig build && zig build plugins && zig build test
./zig-out/bin/lookout-plugin-dev --chart ~/Charts/ENC_ROOT/US5MD1MC/US5MD1MC.pmtiles \
  --plugins zig-out/plugins --replay test/annapolis.nmea --rate 20 --until 410 \
  --view -76.4767,38.9763,15
```

The day-run bar passes when there is **exactly one CPA alarm** (MMSI
899000101), every plugin reads `live, 0 denied call(s)`, and it exits 0.

`zig build` alone does NOT rebuild plugin wasm. Run `zig build plugins`. A
stale wasm has sent this project chasing a phantom bug more than once.

The bake has a gate of its own, `zig build bake-host`. It bakes the three cells
in `test/cells/`, one each from bands 3, 4 and 5 and 13.8 KB for all three, and
checks the order, the counters, the cancel and where each chart landed.

`LOOKOUT_BAKE_ARCHIVE=<exchange-set.zip>` adds the archive path: entry names,
the mirrored output, nothing unzipped. That test skips without it.

macOS: `xcodebuild -project apple/LookoutMarine.xcodeproj -scheme LookoutMarine
-configuration Debug -derivedDataPath apple/build-mac`.

## Traps that have cost real time

- **The app runs at 2x, the harness at 1x.** A bug can live in the gap.
- **A test build collects a file's tests only if it ANALYSES the file.** A
  re-export is not enough. Every test-bearing `.zig` must therefore be named in
  build.zig, on `pure_test_roots` or `reached_test_files`; the `test` step
  fails for one that is not. Being listed is a claim, not a proof: prove a new
  entry by making one of its tests fail and checking the suite names it.
- **Check disk before a big build**: `df -h /System/Volumes/Data`. The caches
  here fill 100 GB fast.
- **"Behind main" on this branch may be ancestry, not content.** `feat/plugins`
  was rebuilt at some point, so main's work is here under different SHAs and
  the commit count lies. Before merging anything, ask what is actually missing:
  `git cherry HEAD origin/main` compares by patch and prints `+` only for a
  commit whose content you really lack. In August every one of main's 104
  non-merge commits came back `-`, and a merge would have re-applied all of
  them as 159 conflicts.
- **`grep` in this shell is a gitignore-aware wrapper**, not `/usr/bin/grep`. A
  recursive sweep from the repo root silently skips ignored paths and reports
  clean when the string is still on disk. Verify with `git grep -n --untracked`
  for what ships, and `command grep -rn <dir>` for one ignored directory.
  `command grep -rn .` from the root walks `.zig-cache` and takes minutes.
## Rules

1. Do one item at a time. Do what the item says and stop at its scope.
2. Run the gates before each commit. A test that did not run is skipped or
   blocked. It is not a pass.
3. Do not change a golden file to make a test pass.
4. Do not name an AI model or an AI vendor in a file or in a commit message.
5. Keep local paths and private data out of the repository.
6. Stop only your own processes, by PID.
7. Do not change the ztk repository. A request for ztk goes to the
   coordinator of ztk, and a line in `docs/dev/ztk-requests.md`.
8. Each number in a doc is measured. Give the command, the date, and the
   machine.

## Token use

Use as few tokens as the work permits. These rules apply to your thoughts, to
the messages between agents and sessions, and to the tool calls. The text that
a person reads follows WRITING.md.

- Write in short form: symbols, issue numbers, paths, and key words.
- State a decision one time. Do not list the options that you do not use.
- A message to an agent has the goal, the scope, the rules that differ from
  this file, and the form of the report. Point to a file or an issue.
- An agent reports one line for each item: the issue, the commit, the state.
- Limit each output: `grep -n`, `sed -n A,Bp`, `head`, `tail`. Send a long
  build to the background with its output in a log file.

## Commits and lands

- Follow the commit rules in WRITING.md: a subject line with no body, no
  attribution lines, co-author lines, or session links.
- Open no pull request. Work on a branch, with no merge commit.
- Name the issue in each commit: `#N` for a part of the work, `Closes #N` for
  the last part.
- Only the coordinator lands on `main` (PROCESS.md). It rebases the branch on
  `main`, runs the gates, and pushes with a fast-forward.
- Do not push, add a remote, or make a tag, unless the user or the coordinator
  asks.

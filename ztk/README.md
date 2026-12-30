# The structure of the new app

This is step 3 of [the plan](PLAN.md). It says how the new app is built, so that many people can build parts of it at the same time: the threads, the commands `lookout::`, the events, and the folders.

**State:** the chart thread and `lookout::chart` exist (`src/`), with tests that need no GPU. The rest is a design. It comes from reading `include/`, `src/`, the old apps, and ztk. What is not proven has the word "open" and a name.

## The app in one picture

```
 app/*.tcl        the screens: widgets, layout, words
    |  lookout::AREA COMMAND ...          ^  <<Lookout...>> events, answers
    v                                     |
 src/areas/*.zig  the commands, one file for each area        (main thread)
    |  a queue of jobs                    ^  a copy of the state
    v                                     |
 src/chart.zig    owns the chart handle, draws the frames     (chart thread)
    |
    v
 include/lookout.h   the core, with no change of its rules
```

- **The core decides, the app shows.** A rule about charts, depths, or safety stays in the core. When a screen needs a new one, it goes into the core with a test.
- **Zig first, Tcl on top.** Zig has the threads, the core, and the network. Tcl has the screens. A screen never sees a pointer, a handle, or a thread.
- **A missing piece of ztk is made in ztk,** with a test, and not here.

## Building the core and the app

The core and ztk both need Zig 0.17. The app does not import the core as Zig code yet. It links the static library that `zig build lib` makes, and calls only `include/`, as the old apps do. On Linux the two link into one program and run. **Open, Grace:** the same on each other system.

## Threads

| Thread | What it does | What it must never do |
|---|---|---|
| Main | The interpreter, the widgets, the input | Call a function that takes a `lookout *`, wait for a disk, or wait for the network |
| Chart | Owns the `lookout *`. Does the jobs, asks `lookout_frame_next`, draws, and copies the state | Touch the interpreter or a widget |
| Work | One slow job at a time: `lookout_scan_read`, `lookout_bake_sweep`, `lookout_bake_free` | Touch the interpreter or the chart |
| Network | Fetches for the core, and answers with `lookout_http_respond_chunk` | Call another function of the core |

**Why the main thread does not call the chart.** Each call with a `lookout *` takes one lock, and a frame holds that lock until it is on the screen. A comment in the Mac app gives 0.2 ms for a usual frame, and 73 ms for the slowest 1 % (`ChartController.swift`, `step`). A finger on a button would wait for that. With one owner, the main thread never waits, and no call can meet a handle that closes.

**What the main thread may call itself:** the functions with no `lookout *` that return at once. These are the formats, the depth plan, the colors, the coastline, the licenses, the settings file, the setup, and the progress of a bake.

**The chart sets belong to the main thread alone.** Only it calls the functions of the sets, and it copies each row before it returns. The core may change the list in any call, so a second thread would read rows that are gone (Paige tried it, `attacks.md`). The chart thread gets the composed list of files as a copy in its job.

The settings file, the chart sets, and the NOAA service must live longer than the chart, because it borrows them. The end of the app goes in this order: network, NOAA service, chart, chart sets, settings file.

### Jobs from the main thread to the chart

- The jobs run in order. Moves that wait are added up: ten drags of 3 points become one of 30. So a slow frame never makes a queue of old moves.
- A job wakes the chart thread. When `lookout_frame_next` says idle and no job waits, the thread sleeps with no timer.
- When it says wait, the thread sleeps for `wait_ms`. With plugins running, the core asks for that some times each second. When the plugins are quiet for 6 seconds it says idle, and `lookout_set_wake` starts the frames again.

### State from the chart to the main thread

After each frame the chart thread copies one small record: the view, the scale, follow, course up, own ship, the build, and the places of the pins. It wakes the main thread only when the record changed. The main thread always reads the last whole record, with no wait.

The record belongs to the frame that is on the screen. So a card on a vessel and the vessel under it move together.

## The surface of the chart

The chart is one widget, `lookout::view PATH ?-width N? ?-height N? ?-background COLOR?`. Buttons and panels are normal widgets placed above it. The app has one at a time. It has no bindings: `app/chart/gestures.tcl` moves the chart.

The core draws each frame out of sight, on the chart thread, and `src/surface.zig` gives it to the main thread. `src/view.zig` shows it. There are two ways, and the app takes the first one that works:

1. **A texture** that ztk samples with no copy (`chart/shared.zig`), with Metal, and with Vulkan on Wayland. `chart/README.md` has the speed.
2. **A copy of the pixels**, where ztk has no such texture: on X11, on Windows, and on a GPU that cannot share. `LOOKOUT_COPY=1` forces it.

`xvfb-run zig-out/bin/lookout test/window/view.tcl CHART OTHER-CHART` tests it in a real window.

## Commands

### Rules for each command

1. A command is `lookout::AREA VERB ?ARGUMENT ...? ?-OPTION VALUE ...?`. An area is one file in Zig and has one owner at a time.
2. **Three kinds, and no other:**
   - **State** returns at once, from the last record. `lookout::chart scale` gives `25000.0`.
   - **Action** returns at once with an empty value, and the chart does it soon. `lookout::chart zoom 1`.
   - **Question** has `-command`. The answer comes later as one call: `CMD ok VALUE`, or `CMD error MESSAGE`. It comes exactly one time, also when the chart closes.
3. A wrong word or number is an error of Tcl at once, with the error code `LOOKOUT AREA REASON`.
4. **Units are SI:** meters, meters per second, degrees true, seconds. A place is always `LON LAT`, in this order. A point is `X Y` in points of the chart widget. Only `lookout::format` makes text for a person.
5. A record is a dict, and a list of records is a list of dicts. A key that has no value is not there. A made-up 0 is never a value.
6. An action does not change what a state command returns before the next frame. The one exception is `mariner`: the app is the only one that writes it, so `get` after `set` gives the new value at once.

7. No command gives Tcl a pointer or text that the core still owns. Each answer is a copy.
8. **Text from outside is never a script.** A vessel can have the name `[exit]`. A command gives it as a value, `answer.zig` calls `-command` with a list and not with joined text, and a screen puts it into a widget with `-text` or into a list, never into a script or a binding.

### The areas

"Kind" is S for state, A for action, and Q for question. The last column has the functions of the core.

**`lookout::chart`**, the view and the camera

| Command | Kind | Core |
|---|---|---|
| `view` gives `lon lat zoom rotation` | S | `lookout_get_view` |
| `scale`, `overscale` | S | `lookout_scale_denominator` `lookout_overscale` |
| `remembered` gives 1 when the settings had a place of the chart as the app started. Each chart opens at the last place, and the app then does not call `fit` at the start | S | `lookout_set_store` `lookout_store_has` |
| `building` gives 0 or 1 | S | `lookout_is_building` `lookout_frame_next` |
| `withdrawn` gives 1 when the producer withdrew the chart that is open. The event is `<<LookoutChart>>` | S | `lookout_withdrawn` |
| `outdated -command CMD` gives the paths of the open charts that an older engine made, and that can miss a danger | Q | `lookout_charts_count` `lookout_chart_outdated` |
| `follow ?on?`, `courseup ?on?` give `off`, `on`, or `waiting` | S, A | `lookout_follow_set` `lookout_follow_active` `lookout_course_up_set` `lookout_course_up_active` |
| `pan DX DY`, `fling VX VY` | A | `lookout_pan_logical` `lookout_fling_start` |
| `zoom STEPS ?-at {X Y}? ?-ease BOOL?` | A | `lookout_zoom_at_logical` `lookout_zoom_about_logical` |
| `rotate X0 Y0 X1 Y1`, `northup` | A | `lookout_rotate_drag_logical` `lookout_reset_rotation` |
| `go LON LAT ?-zoom Z? ?-scale N? ?-rotation D? ?-ease BOOL?`, `fit ?-detail BOOL? ?-ease BOOL?`, which shows all open charts, or with `-detail` the one with the most detail | A | `lookout_set_view` `lookout_zoom_delta_for_scale` `lookout_fit_all` `lookout_fit_chart` |
| `glide SECONDS`: `go`, `fit`, `northup`, and turning `follow` or `courseup` on glide to the new view in this time. With 0 nothing eases, a zoom too. A view with no picture yet comes when it is made, or after 0.5 s; the old one stays until then. More than two zoom levels, or most of a screen, is a long way: the widget moves the last picture of the old view to its place in the new one, and the new one comes in over it (`src/way.zig`) | A | `lookout_glide_from` |
| `motion` gives the two pictures of a long way as they show now, for a test: `kind`, and `old` and `new`, each with scale, turn, x, y, and opacity. Empty when the chart is at its place | S | |
| `place X Y` gives `lon lat` | Q | `lookout_screen_to_geo` |
| `water X Y DISTANCE` gives 48 lengths: how far the charted water goes from a point, in points, at most `DISTANCE`, which is at most 64. The first is straight up on the screen, and the others follow clockwise. On land, and with no chart, each is 0. The ripple of a touch takes it to stay on the water | Q | `lookout_spot_at_logical` `lookout_water_at_spot` |
| `pin NAME LON LAT`, `unpin NAME`, `pins` gives `NAME {X Y} ...` | A, S | `lookout_geo_to_screen` |
| `open PATHS`, `close`, `state` gives `none`, `opening`, `open`, or `failed` with the reason. `opening symbols` is the first start on a device, which makes the symbols | A, S | `lookout_open_in_window` `lookout_open_charts_in_window` `lookout_charts_add` `lookout_default_view` `lookout_close` `lookout_atlas_cache_ready` |
| `draw SOURCE ?BATCH?` draws on the chart under a name, with a batch as in `lookout_overlay_draw`. With no batch all drawings of the name go. A chart that opens has none of them, so a program looks if `opens`, the count of the charts that opened, is another one | A, S | `lookout_overlay_draw` `lookout_overlay_clear` |
| `memory low` | A | `lookout_memory_warning` |

`go` and `fit` turn `follow` off, as a pan does. Otherwise the next frame takes the chart back to the boat. A `pin` has a name of 64 bytes at most, and there are 64 pins at most.

`open` starts with an overview at zoom 5. A person who opened one chart wants to see it, so the screen calls `fit` after it.

With no charts, `open {}` shows the coastline of the world. So a chart handle is always there after the start, and no screen needs a case for "no chart".

**`lookout::pick`**, what is at a place

| Command | Kind | Core |
|---|---|---|
| `at LON LAT` gives the list of objects, best first | Q | `lookout_spot_at` `lookout_picks_at_spot` `lookout_picks_all` `lookout_pick_rows` `lookout_pick_notes` `lookout_pick_source` |
| `file CELL NAME` gives `TYPE BYTES`, or an error when the chart has no such file | Q | `lookout_aux_file` |
| `symbol X Y` gives the vessel or symbol of a plugin near a point, or nothing | Q | `lookout_overlay_hit` |
| `symbol -id ID` gives the same for one that a card shows, or nothing when it is gone | Q | `lookout_overlay_info` |

- An object is a dict: `title`, `subtitle`, `chip`, `class`, `cell`, `empty`, `notes`, `rows`, `source`, `footnote`, and `raw`. `empty` says why there is nothing to read: `attributes` or `source`, or it is empty.
- A row is a dict: `label`, `value`, `depth`, and `file`, which is `text`, `picture`, or empty.
- A symbol is a dict: `id`, `lon`, `lat`, `title`, and `rows`, a list of `{KEY VALUE}`.
- A tap asks for a symbol first, and for the objects only when there is none.

**`lookout::marker`**: `list`, `at X Y`, `add LON LAT`, `rename ID NAME`, `remove ID`. All are questions, because each answer needs the chart. A marker is a dict: `id`, `name`, `lon`, and `lat`. `at` gives nothing when no marker is near, and `add` gives the new one. Core: `lookout_marker_count` `lookout_marker_get` `lookout_marker_at` `lookout_marker_add` `lookout_marker_rename` `lookout_marker_remove`.

**`lookout::mariner`**, the settings of the chart display

| Command | Kind | Core |
|---|---|---|
| `list` gives the names, in the order of the pages | S | |
| `get ?NAME?`, all of them with no name | S | `lookout_get_mariner` `lookout_store_read_mariner` |
| `set NAME VALUE ...`, all of them or none | A | `lookout_set_mariner` `lookout_store_write_mariner` |
| `shown`: the colors of the picture that is up, `day`, `dusk`, or `night`. After `set scheme` it follows some frames later, and the panels follow it | S | `lookout_scheme_shown` |
| `info NAME` gives `type`, `value`, `default`, and `values` or `min max step` | S | `lookout_mariner_defaults` |
| `languages` | S | `lookout_chart_languages` |
| `color TOKEN ?SCHEME?` as `#rrggbb`, for the scheme of now or another one | S | `lookout_s52_color` |
| `boat ?DRAFT CLEARANCE ?NAME VALUE ...??` keeps the draft and the water under the keel, in meters, and in the same write the settings behind them. Nothing when nobody said it | S | |
| `byhand` is 1 when a person chose the depths, and 0 when they come from the boat | S | |
| `depthplan DRAFT CLEARANCE UNIT` gives the depths for a boat in whole `meters` or `feet`, and the picture of the ground | S | `lookout_depth_plan` `lookout_depth_preview` |

| Page | Names | `type` |
|---|---|---|
| Display | `scheme`: day, dusk, night. `category`: base, standard, other, and each has the one before in it. `boundaries`: symbolized, plain | choice |
| | `far-out`: small things show at each zoom. `simple-symbols`, `sectors` | switch |
| Depths | `depth-unit`: meters, feet. `shades`: 2, 4. `soundings`: category, on, off | choice |
| | `shallow-contour`, `safety-contour`, `deep-contour`, `safety-depth`: always meters, 0 to 660 | depth |
| Text | `names`, `light-descriptions`, `other-text` | switch |
| | `language`: `values` has the codes of the open charts. Empty is the name that the chart shows | choice |
| Advanced | `data-quality`, `isolated-dangers`, `callouts`, `meta-bounds`, `overscale`, `dates`, `mark-dates` | switch |
| | `size`, `text-size`: 1 to 2. `sounding-size`: 1 to 1.5. S-52 3.1.5 allows none below 1 | size |
| | `date`: YYYYMMDD, or empty for today | date |

- A change is on the chart and in the settings file at once. The file is that of the old app, with the same names in it.
- `step` of a depth is one meter, or one foot (0.3048) when `depth-unit` is feet.
- A value of the file that is not in its limits goes back to the default.
- **`text-size` and `sounding-size` do nothing on the chart yet.** The core saves them, but the style that draws the chart does not read them. It is the same in the old app.
- `test/core/mariner.sh` proves the others with the picture of a real chart and a second start.

- `depthplan` is a dict. In meters: `draft`, `clearance`, `rounded`, `safety-depth`, `shallow-contour`, `safety-contour`, `deep-contour`, `clearances` with the four or five to choose from, and `max` for the draft. For the picture, in parts of its size: `lines` has the 49 heights of the shore, the safety depth, the safety line, and the deep water, and `spots` has each number as `{X Y DEPTH BOLD}`. It changes no setting. A draft of 0 gives a small boat to start with. `app/setup/depths.tcl` is the page.

The pages are `app/settings/chart.tcl` (Display, Depths, Text) and `app/settings/advanced.tcl`. They have no row for `text-size` and `sounding-size`, because those do nothing.

There are no commands that toggle. A toggle reads the value and sets the other one. So `lookout_toggle_text`, `lookout_toggle_soundings`, and `lookout_toggle_other_category` are not used.

**`lookout::library`**, the charts on this device

| Command | Kind | Core |
|---|---|---|
| `prepare PATH` makes charts of a cell (`.000`), a folder, or a `.zip`, and puts it on the list | A | `lookout_chart_sets_add` `lookout_chart_set_to_prepare` `lookout_bake_order` `lookout_bake_output_path` `lookout_bake_start` `lookout_chart_sets_note_bake` `lookout_chart_sets_rescan` |
| `progress` gives how far it is | S | `lookout_bake_poll` |
| `stop` | A | `lookout_bake_cancel` |
| `charts` gives the paths for `chart open` | S | `lookout_chart_sets_compose` |
| `list` gives the sets | S | `lookout_chart_sets_all` |
| `add PATH`, `remove PATH`, `switch PATH BOOL` | A | `lookout_chart_sets_add` `lookout_chart_sets_remove` `lookout_chart_sets_set_on` |
| `scan PATH` says what is there, before the app adds it | Q | `lookout_scan_read` `lookout_scan_zip_read` `lookout_scan_cells` `lookout_scan_raster` |

**State:** `scan` does not exist yet. A file that another app opens needs no command: `<<OpenFile>>` of ztk goes the way of a dropped file, and `.lkplug` is a plugin. `remove` leaves the prepared charts on the disk.

- `progress` is a dict: `state`, `path`, `done`, `total`, `chart`, and `reason`. The states of the work are `idle`, `reading`, `working`, and at the end `done`, `stopped`, or `failed`. `reason` has the text for the person. `left` has the seconds that are left, when the app can say it. `bands` has each scale with work, as `{NAME {done N total N} ...}`: the core goes from the wide charts to the close ones, so the count fills them in that order.
- More than one `prepare` goes in a row, and `path` says which one is at work. `stop` ends all of them. Charts that are ready stay. The settings file has the row, so when the app ends in the middle, the next start goes on by itself. What is on a stick that is not in waits for a start that finds it.
- A set is a dict: `path`, `name`, `on`, `read`, `charts`, `pictures`, `unprepared`, `refused`, `noaa`, `size`, and `bands`. `noaa` is 1 for the set that the app loaded from NOAA. While `read` is 0, the core still reads the set, and its numbers are old or 0.
- The chart draws an outline and "Chart not ready yet" where a file of a set that is on is not prepared. No command does this: the chart follows the library (`lookout_set_waiting`).
- The chart draws a thin violet outline and "Better chart on its way" or "Better chart not here" where NOAA has a more detailed chart than the one that draws. No command does this: the chart follows the look for the charts of NOAA (`lookout_set_better`).
- `<<LookoutLibrary>>` says that one of the three changed. The app does not open the charts by itself: at `done` the screen calls `chart open [lookout::library charts]`.
- The list is there again at the next start. The core reads the sets again then, so `charts` is empty for a moment, and the event says when it is not.
- The charts lie where the old app put them: `~/.local/share/lookout-marine/charts` on Linux.

**`lookout::raster`**, pictures of charts: `list`, `select INDEX`, `next`, `hidechart ?BOOL?`. The app adds a picture with `lookout::library prepare` and removes it with `lookout::library remove`, so a picture is a part of a set, like a chart. `list` has a dict for each layer: `name`, `here` (it covers this view), `shown`, `active` (it is the one on the screen here). `select -1` shows none here. The settings file keeps the choice. Core: `lookout_raster_set_count` `lookout_raster_set_name` `lookout_raster_set_name_for` `lookout_raster_set_in_view` `lookout_raster_active_index` `lookout_raster_select` `lookout_raster_cycle` `lookout_raster_shown` `lookout_raster_set_shown` `lookout_raster_add` `lookout_raster_set_enabled` `lookout_set_chart_hidden` `lookout_chart_hidden`.

**`lookout::online`**, charts by link

| Command | Kind | Core |
|---|---|---|
| `state` gives the `active` link, its `credit`, the last `problem`, `busy`, and `links` as `URL NAME ...` | S | `lookout_links_read` `lookout_links_state` `lookout_links_all` |
| `add LINK` reads a style or a TileJSON, keeps it, and shows it | A | `lookout_chart_link_add` |
| `select ?URL?` shows a chart of the list, or with no URL the chart of Lookout | A | `lookout_chart_link_select` |
| `refresh URL`, `remove URL` | A | `lookout_chart_link_refresh` `lookout_chart_link_remove` |
| `picture URL LON LAT ZOOM W H ?-render BOOL?` gives `ready PPM`, `pending`, or `none` | Q | `lookout_chart_link_picture` |
| `rest` ends the work on pictures, when the page goes | A | `lookout_chart_link_pictures_cancel` |
| `loader CMD` and `give ID BYTES STATUS` are the network | A | `lookout_set_http_provider` `lookout_http_respond_chunk` |

- An empty `active` is the chart of Lookout. The core keeps the choice, so it is there at the next start.
- `<<LookoutOnline>>` says that `state` changed. After `pending`, ask for the picture again at this event.
- The core calls the loader with `ok {get ID URL FILE}`, `ok {cancel ID}`, and `ok clear`. FILE is 1 only for what a person named. For every other request the loader reads no file of this device, so a style from the network cannot name one.
- `net::small` in `app/net.tcl` loads the tiles: six threads at most, and each one keeps its connection. An address never moves from https to http.
- The terms of the map services ask for the `credit`, so `.credit` shows it on the chart also beside a page and a report.
- A server on the boat has any name and often no https. So the program can reach each host (`src/main.zig`).

**`lookout::noaa`**, charts from NOAA

| Command | Kind | Core |
|---|---|---|
| `state` gives the service as a dict | S | `lookout_noaa_poll` `lookout_noaa_region_state` `lookout_noaa_outdated` `lookout_noaa_withdrawn` `lookout_noaa_update_check` |
| `regions` gives the waters: `id`, `name`, `box` as `{WEST SOUTH EAST NORTH}`, and the `panel` of the map | S | `lookout_noaa_regions` |
| `refresh` reads the list of NOAA | A | `lookout_noaa_refresh` |
| `cost IDS` gives `charts` and `size` of what is missing, `here` and `again` of what is here, and the waters that are `gone` with this choice | Q | `lookout_noaa_cost` `lookout_noaa_gives_back` |
| `apply IDS ?-again BOOL?` makes the device have the charts of these waters, and no others from NOAA | A | `lookout_noaa_apply` |
| `update` gets the new editions, `check never\|start\|daily` says when to look for them, `stop` ends the work | A | `lookout_noaa_update` `lookout_noaa_set_update_check` `lookout_noaa_update_due` `lookout_noaa_cancel` |
| `loader CMD` and `give ID BYTES STATUS DONE ?MARK?` are the network. MARK is what the server calls this file | A | `lookout_noaa_set_http_provider` `lookout_noaa_http_respond_chunk` `lookout_noaa_http_respond_mark` |
| `saves BOOL` says that the network can cost money: then no look for new editions begins by itself | A | |

- `state` has the list of NOAA in `catalog`, `reading`, and `problem`. The last order is in `work`: `none`, `running`, `done`, `empty`, `stopped`, `failed`, or `refused`, with a `reason`. While it runs, `loading`, `done`, `total`, `failed`, `bytes`, and `size` count the download, and `preparing`, `prepared`, and `toprepare` count the charts that the core makes. `left` is about how many seconds are left, or -1 when nobody can tell, and `waits` is 1 when no byte came for ten seconds. `bands` has the same count for each scale, as in `library progress`.
- `waters` in `state` has `charts`, `here`, and `chosen` for each id. A water is chosen when a person asked for it and all of its charts are here.
- The core opens no connection. It calls the loader with `ok {get ID URL}` and `ok {cancel ID}`. `app/net.tcl` loads the file with the `http` package of ztcl, on a thread of its own, because a secure connection blocks while it starts. `src/main.zig` names the hosts that it can reach.
- The files go into `~/.local/share/lookout-marine/downloads/NOAA` on Linux, as in the old app, so the charts that the old app loaded are there.
- `<<LookoutNoaa>>` says that `state` changed.

**`lookout::plugin`**, the plugins and their settings

| Command | Kind | Core |
|---|---|---|
| `list` gives each plugin with its state and its settings | Q | `lookout_plugins_read` `lookout_plugins_all` `lookout_plugin_settings` `lookout_plugin_setting_fields` `lookout_plugin_setting_items` |
| `config ID` gives the values, as a dict | Q | `lookout_plugins_find` `lookout_plugin_item_values` |
| `config ID DICT` changes the values in `DICT`, and gives all values | Q | `lookout_plugin_config_set` `lookout_plugin_config_get` `lookout_store_set_text` |
| `grant ID RIGHT BOOL` switches a right of the plugin on or off | Q | `lookout_plugin_grant_set` |
| `inspect PATH` reads a `.lkplug` file and installs nothing | Q | `lookout_plugin_inspect` |
| `install PATH` installs it and gives its id | Q | `lookout_plugin_config_saved` `lookout_plugin_install` |
| `uninstall ID` removes it, with all that it drew and saved | Q | `lookout_plugin_uninstall` |
| `open PATH` gives a file to the plugin that reads its kind, and says 1, or 0 when no plugin does | Q | `lookout_open_file` |

- A plugin is a dict: `id`, `name`, `version`, `origin`, `live`, `state`, `detail`, `items`, `rights`, and `settings`. Only one with the `origin` `installed` can be uninstalled. `items` has the state of each server or connection: `id`, `state` such as `connected` or `reconnecting`, and `detail`.
- A right is a dict: `id` such as `net.http`, `about` with a sentence for the person, `on`, and `only` with the servers, ports, or kinds of files that it is good for. A switch works at once, and the next start has it again.
- `inspect` gives `id`, `name`, `version`, and the sentences as `rights`. When the plugin is there already, `installed` has its `version`, its `origin`, what the new one `adds` and `drops`, what the person switched `off` and stays off, and `older`, which is 1 when the file has an older version. A file that the core refuses is an error with a sentence for the person.
- **Show `inspect` to the person and ask before `install`.** `install` asks nobody. An update keeps the settings. A right that the person switched off stays off, and a new one is on.
- A setting is a dict: `key`, `label`, `about`, `kind` (`number`, `toggle`, `text`, or `list`), `section`, `group`, and `value`. A number also has `unit`, `min`, `max`, and `default`. A `list` has its items as `value`, the shape of one item as `fields`, and `max`, `add`, `empty`, `footer`, `switch`, and `services`: what to look for on the network of the boat, each with a `type` such as `_signalk-ws._tcp` and the `values` of an item that comes from there.
- The app gives each item its `id`, for example `local`, and keeps it. A change of a list sends all items: one that is missing is deleted.
- A wrong key or value is an error, and then nothing changes.
- A change works at once. It goes into `settings.json`, and the next start has it again.
- A plugin does not say when its state changes. A screen that shows the state asks `list` once a second while it is open.

The source of the boat's numbers is a setting of a plugin. This reads a Signal K server on this device:

```tcl
lookout::plugin config org.beetlebug.signalk {
    servers {{id local name {This device} host localhost port 3000 websocket 1 enabled 1}}
} -command saved
```

The search on the network has no command of its own. `app/boat/nearby.tcl` asks `ztcl::device services` for each type in `services` while the page "Boat data" is open. `src/nearby.zig` has the list of the types that the app may look for, and `NSBonjourServices` of the iPhone has the same list. A new type needs both.

`org.beetlebug.nmea0183` has the list `connections` with `host` and `port` for a gateway with NMEA 0183.

**`lookout::alert`**: `list` is state, because an alarm may not wait for a question. `app/alarm/banner.tcl` shows it, and `app/alarm/sound.tcl` sounds an alarm with `ztcl::audio` (`src/sound.zig`). `ack ID` is an action. `show ID X0 Y0 X1 Y1` is one too: it moves the chart so that the vessel and the boat both lie in this box of the widget. `place ID -command CMD` is a question: the places of its `vessel` and of the `boat` in the widget, in points, and no key for one that nobody knows. An alert is a dict: `id`, `severity` (`notice`, `warning`, `alarm`), `title`, `body`, `plugin`, `raised` in seconds since 1970, `ended` when the danger is over and nobody answered yet, else 0, `acknowledged`, and `place`, 1 when the core knows where its vessel is. The order is of the core: the first one is the most urgent. An alert stays in the list after `ack`, until the danger is over. Core: `lookout_alerts_read` `lookout_alerts_all` `lookout_plugin_alert_ack`.

**`lookout::boat`**, the numbers of own ship. Both verbs are state. Core: `lookout_own_ship`, `lookout_boat_value`.

- `position` gives `state live lon L lat L`, `state lost`, or `state none`.
- `value PATH ...` gives a list with one dict for each path: `value V age SECONDS state live`, or `state none`. A lost number keeps its old value: show it as old. With no `value`, there is none now, as for a sounder that lost the bottom. A position is no number, so `navigation.position` has its `age` here, and its `state` means nothing: ask `position` for that. The first ask of a path says `none`, and `<<LookoutBoat>>` comes when it is there. Up to 32 paths.
- The paths of the first screen: `navigation.speedOverGround` in m/s, `navigation.courseOverGroundTrue` in degrees, `environment.depth.belowTransducer` in metres.

**`lookout::setup`**, what the app remembers from start to start: `done ?BOOL?` is state, and 1 after a person went through it one time. The next start has it again, so the app asks one time only. The flow of the core (`lookout_setup_*`) asks at each start with no chart, so the app does not use it. The steps are in `app/start.tcl` and `app/setup/`. `damaged` gives the path of a settings file that would not read at this start and that the core kept, else an empty string; the first page shows it. Core: `lookout_store_flag` `lookout_store_set_flag` `lookout_store_aside`. `full ?BOOL?` is the same for full screen, so a plotter on a boat comes back as it was. `bar ?NAMES?` is the choice of the numbers in the bar, with commas, and empty when the app chooses (`app/hud/change.tcl`). `guests ?TEXT?` is what the person chose for the plugins of `app/guest.tcl`, and `old ID` gives the settings that a plugin had with version 1 of the interface, as JSON.

**`lookout::format`** and **`lookout::parse`**, text for a person and back. `format` has `position LON LAT ?-short BOOL?`, `scale N`, and `band N`. `parse` has `position TEXT` (gives `LON LAT`) and `scale TEXT`, and gives nothing for a wrong text. Core: `lookout_fmt_position` `lookout_fmt_position_compact` `lookout_fmt_scale` `lookout_band_name` `lookout_parse_position` `lookout_parse_scale`.

**`lookout::font`**, a font of the system for names in other scripts, such as Japanese: `has LETTER ?FILE?` gives 1 when the font has the letter, and with no file it asks the font of the chart. `use FILE` is an action, and an empty name takes the font away. `app/chart/font.tcl` finds the file. Core: `lookout_label_font_covers` `lookout_font_covers` `lookout_set_fallback_font`.

**`lookout::build`** gives the day and the commit of the source, such as `2026-12-23, 3e0d5ec`, or nothing when the source has no git.

The licenses need no command: the build puts `vendor/licenses/licenses.json` beside `main.tcl`, and `app/licenses.tcl` reads it. The page About takes the version of the chart engine from the same file.

**`lookout::guest`**: a place in the core for each plugin that the app runs (`app/guest.tcl`). `open ID GRANTS` and `close ID FAULT` are actions. `call ID WHAT HANDLE TEXT MORE ?-command CMD?` is an action, and with `-command` a question: `publish`, `ships`, `alarm`, `alarm-over`, `tcp`, `udp`, `web-socket`, `http`, `send`, `end`, `load`, or `save`. `take` gives the events of the connections, a list of `{ID HANDLE KIND STATUS BYTES}`. `ships` gives `{FIELDS NAMES}`: 13 numbers for each ship, in the order of `ship-field` in `app/guests/lookout.wit`, and a dict from MMSI to name. Core: `lookout_guest_open` `lookout_guest_close` `lookout_guest_call` `lookout_guest_next` `lookout_ships`.

These parts have no command. The app does them inside: the network (`lookout_set_http_provider` `lookout_http_respond` `lookout_http_respond_chunk`), the size of the chart (`lookout_resize`), the frames (`lookout_frame_kick`), the surface that goes and comes back (`lookout_attach_surface` `lookout_detach_surface`), the settings file at the start (`lookout_store_open` `lookout_set_store`), the sets that the chart draws (`lookout_chart_sets_compose`), and the online charts of an old installation (`lookout_chart_links_import`).

## Events

An event says "this changed, read it again". It has no data. Events of the same name that wait become one. So a screen that missed one is still right after the next, and a test needs only one line: `event generate . <<LookoutAlerts>>`.

| Event on `.` | Read again |
|---|---|
| `<<LookoutView>>` | `chart view`, `scale`, `overscale`, `pins` |
| `<<LookoutFollow>>` | `chart follow`, `courseup` |
| `<<LookoutChart>>` | `chart state`, `building`, `mariner languages` |
| `<<LookoutBoat>>` | `boat position`, `boat value` |
| `<<LookoutAlerts>>` | `alert list` |
| `<<LookoutMariner>>` | `mariner get`, `mariner shown`, and the colors of the panels |
| `<<LookoutLibrary>>` | `library list`, `library progress` |
| `<<LookoutRaster>>` | `raster list` |
| `<<LookoutOnline>>` | `online list`, `online state`, a picture that was not ready |
| `<<LookoutNoaa>>` | `noaa state` |
| `<<LookoutPlugins>>` | `plugin config` |
| `<<LookoutGuests>>` | `guest take`: a connection of a plugin that the app runs has something new |
| `<<LookoutShips>>` | `guest ships` |

- `<<LookoutView>>` comes at most one time for each frame. A readout sets its text only when the text is a new one, so that a still number draws nothing.
- `<<LookoutBoat>>` also comes when a value gets old, one time. An old value must look old.
- A screen listens with `app::on WIDGET EVENT COMMAND` (`app/app.tcl`). It ends with the widget, so a closed screen gets no events.

### Input on the chart

The bindings of the chart widget are in Tcl, in `app/chart/gestures.tcl`, and call `lookout::chart pan`, `zoom`, and `rotate`. One call for each move of a finger is small work, and Tess can test each gesture with no core.

The widget gives four events for the screens, each with `%x %y`, and `%d` as `touch` or `mouse`: `<<ChartTap>>`, `<<ChartMenu>>`, `<<ChartHover>>`, and `<<ChartMoved>>` when a hand starts to move the chart. So the rule of Jeremy is one line in one place: a tap of a finger moves the chart until the place is under the cross, and a click of a mouse does not.

`chart::gestures CHART` gives the bindings to the chart widget. `chart::over WIDGET` lets the fingers through a widget that is above the chart, such as the cross. `hud::cross CHART -top N -bottom N` makes the cross in the middle of the part that no panel covers.

## Folders

```
ztk/
  PLAN.md  README.md  features.md
  build.zig  build.zig.zon     the app, with Zig 0.17
  src/
    main.zig                   the start and the end, in the right order
    c.zig                      the functions of include/
    chart.zig                  the chart thread and the jobs
    state.zig                  the record of a frame
    surface.zig                the way of a frame to the screen: a texture or a copy
    view.zig                   the widget lookout::view
    work.zig                   the work thread
    answer.zig                 the way back to the main thread: answers, events
    command.zig                what each area shares: verbs, arguments, errors
    areas/AREA.zig             the commands of one area, with their tests
  app/
    main.tcl  app.tcl          the start, app::on, the narrow and the wide form
    net.tcl                    the network
    theme.css                  the colors as tokens, by day, dusk, and night
    chart/ hud/ menu/ pick/ alarm/ settings/ library/
    noaa/ online/ boat/ vessels/ plugins/ setup/ about/
  design/                      the pictures of Faye
  test/                        the driver and the tests of Tess
```

**Rules for the folders**

- A screen is one folder in `app/` with one namespace of the same name, such as `settings::open`. It makes its widgets, and uses other screens only through their commands.
- A screen uses `lookout::` and `app::`, and no other way to the core.
- A file in `areas/` knows `command.zig`, `chart.zig`, `state.zig`, `work.zig`, and `answer.zig`, and no other area.
- A job calls the core through the table `Api` of `c.zig`. A test gives a stand-in there (`src/chart_test.zig`), so it runs with no GPU and no library of the core.
- `theme.css` is the only file with colors. A screen names a token.
- `test/` follows the names of `features.md`, and not the folders.

## What the core got

Two functions, each with tests in `src/`. They change nothing for the old apps.

1. **The numbers of the boat.** `lookout_boat_value(h, path, &value, &age_s)` gives none, lost, or live, as `lookout_own_ship` does. A lost value keeps its old number and its age, so the screen can show it as old.
2. **A wake.** `lookout_set_wake(h, wake, user)`: the core calls it when a plugin has something new and the frames have stopped. It comes one time for each stop, not for each message of the boat.

## What ztk needs

1. **A program with own commands on each system.** The web build of ztk takes a module of the app (`webWasm` with `extensions` in `build.zig`). The programs of the desktop, Android, and iOS have no such place. It must be there before the app starts on a phone.
2. **Fingers on X11.** ztk gets them there as a mouse. So a tap does not move the chart, a pinch does nothing, and the cross does not show. On Wayland, Windows, and the phones each finger has its own events, and `app/chart/gestures.tcl` gets the angle of a twist from them.
3. **The place of an open menu.** `winfo` gives 0 0 1 1 for it (found by Tess).

I take 1. The search for servers on the network of the boat can use the DNS-SD code of ztcl.

## Keys and commands of the app

`app/commands.tcl` has one table of what a person can do with a key, and the menu reads the same table. A new command is one line, `commands::define ID TEXT KEY COMMAND ?chart? ?field?`. A key belongs to the text field that a person types in, except the keys of the settings and of full screen.

## Build it and add an area

```sh
zig build lib plugins                       # in the root of the repository
cd ztk
zig build test                              # about 20 s, no core and no GPU
zig build -Doptimize=debug                  # the program zig-out/bin/lookout
ztk test --allow thread,file,channels,package  # the screens, with a stand-in for the core
ZTK_HEADLESS=1 zig-out/bin/lookout test/core/chart.tcl    # the commands with the real core
test/core/all.sh zig-out/bin/lookout CELL.000             # all scripts with the real core, or those you name after it
```

The program needs Vulkan (Mesa's software driver is enough), libpng, libwebp, and `glslc`. The builds for Linux on x86-64 and for Windows on x64 were tried. `build.zig` has the libraries of macOS from `chart/build.zig`, and nobody has run them for this program.

**For Windows,** in Git Bash with Zig 0.17: `sh scripts/package-windows.sh VERSION` makes `LookoutMarine-VERSION-windows-x64.zip`, the Windows zip of a release, and the job windows of `release.yml` runs it. It builds the core for windows-gnu, then `zig build package -Dtarget=x86_64-windows-gnu` here writes `zig-out/package/LookoutMarine/`: `LookoutMarine.exe`, with `app/` and `plugins/` beside it. `ztk bundle --runner` gives the program its icon, its name, its version, and no console window, so `main.zig` asks `ztk.appbin.own` on Windows for the app slot that the bundle needs. The app stays in `app/`.

**For Linux,** `scripts/package-linux.sh VERSION` makes a deb and a tar.gz of the app for the kind of the machine, on Ubuntu 24.04. They run with glibc 2.36 and later, on Wayland and X11, and need nothing of GTK.

**For an iPhone or iPad,** on a Mac with Xcode: `sh scripts/package-iphone.sh CHART.pmtiles` makes `zig-out/iphone/LookoutMarine.app` for the simulator, with that chart in it. The script says how to make it for a device. `main.zig` has a second start there, because UIKit calls the program. The `std.Io` of iOS opens and reads files, and each other function of it fails: use `disk.zig` for the rest.

1. Add the functions of the core to `c.zig`: the declaration, the field of `Api`, and the field of `core`.
2. Write `src/areas/AREA.zig` as `areas/chart.zig`: the verbs above, the jobs below.
3. Give the new area to the interpreter in `main.zig`, one line.
4. Write its tests with a stand-in for the core, as in `src/chart_test.zig`, and name the file in the `test` block of `chart.zig`. Add a script to `test/core/` for the real core: it found an answer that ran in the wrong frame, which the stand-in did not.

`app/page.tcl` is the panel for the settings and the charts. A page is a command that writes its rows, such as `page::on` and `page::step`, and `page::section` puts it into the list of the settings. `app/library/charts.tcl` is an example. `test/core/charts.sh zig-out/bin/lookout CHART.pmtiles` uses the page of the charts with the real core. `test/core/sets.sh zig-out/bin/lookout` adds a damaged file, stops the work, and looks at what "Remove" deletes.

`app/plugins.tcl` makes the pages "Boat data", "Ships", and "Alarms" of what the plugins say about their settings, so it knows no plugin by name. A setting goes to the page of its `section`. `plugin::Section NAME` writes these rows, also on a page that has other rows, as "Display" does.

`app/rest.tcl` is the screen at rest, for a screen that is always on. After three minutes with no touch in a window that fills the screen, only the chart, its scale, and the numbers of the boat stay, on a card in the color of the water that moves on every five seconds and never comes near the boat. It does not rest while an alarm waits, while a chart is being made, or while the boat is not on the screen. An alarm, a lost position, and a lost source of boat data bring all back at once, and so does a touch, which does nothing else. A demo comes to rest by the clock alone, also with its boat off the screen: the chart then follows the boat, and the finger of the demo stays still until something ends the rest. `rest::state` says `chart` or `rest`, and `rest::watch 0` switches it off. `QUIET=40 MOVE=1 test/core/boat.sh zig-out/bin/lookout test/core/rest.tcl CHART` tries it with the real core.

The pages about these commands are in `docs/docs/developer-guide/commands`. `test/core/reference.sh zig-out/bin/lookout US5MD1MC.000` runs each example of them and compares the answers, and it looks that each verb has its line there. It takes about a minute, and the CI runs it with the chart that is in the package of tile57. Run it when you add or change a verb.

With `ZTK_HEADLESS=1`, `after` alone jumps over the time. A script that must wait looks at `clock milliseconds`, as `wait` in `reference.tcl` does.

The other tests with the real core: `sh test/core/odd.sh zig-out/bin/lookout signalk`, and the same with `nmea0183`: what the bar shows when a source sends no value, nonsense, or nothing. The cases are in `plugins/PLUGIN/odd.tcl`. `sh test/core/ahead.sh zig-out/bin/lookout US5MD1MC.pmtiles`: a boat that sails to shallow water, with the chart of Annapolis. `test/core/names.sh zig-out/bin/lookout`, names in Japanese. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/moving.tcl`, each way to move the chart. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/pick.tcl CHART`, and `test/core/boat.sh zig-out/bin/lookout test/core/boat.tcl`, a simulated boat with a vessel on a collision course. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/alone.tcl CHART.pmtiles` looks that one chart alone has the same picture as in a set. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/nocover.tcl CHART.pmtiles` looks that a chart with no coverage shows too. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/corner.tcl US5MD1MC.pmtiles` looks that a view of the corner of an area has the sign of the area. `test/core/marks.sh zig-out/bin/lookout CHART.pmtiles` drops, renames, and removes markers over four starts, and compares a report with the core. `MOVE=1 QUIET=16 test/core/boat.sh zig-out/bin/lookout test/core/follow.tcl` has a boat that moves and turns: the chart follows it. `QUIET=30 test/core/boat.sh zig-out/bin/lookout test/core/symbols.tcl` looks at the pixels of own ship and of a vessel. `test/core/boat.sh zig-out/bin/lookout test/core/vessels.screen.tcl` opens the list of the vessels with the same boat. `test/core/signalk.sh zig-out/bin/lookout test/core/signalk.tcl` runs a small Signal K server, chooses it, and starts the app again to see that the choice stays. `NEARBY=1 test/core/signalk.sh zig-out/bin/lookout test/core/nearby.screen.tcl` finds the same server on the network; it needs a running `avahi-daemon`, `avahi-publish`, and `libnss-mdns`. `test/core/plugins.sh zig-out/bin/lookout zig-out/bin/plugins/org.beetlebug.ownship.wasm` installs, updates, and removes a plugin. `test/core/library.sh zig-out/bin/lookout` makes charts of a cell and of a zip, and starts the app again to see that they stay. `test/core/kinds.sh zig-out/bin/lookout CHART.pmtiles` adds each kind of file, S-101 too. `test/core/broken.sh zig-out/bin/lookout CHART.pmtiles` adds files that are no charts and damaged ones: each one says so by its name, and the good chart stays. `test/core/noaa.sh zig-out/bin/lookout` plays the server of NOAA with three charts: a stop in the middle, a new edition, a water that goes, and an app that is killed in a download and after a move of the chart. `test/core/online.sh zig-out/bin/lookout` plays a map service for the online charts. `test/core/scamin.sh zig-out/bin/lookout` looks that a report names what the chart shows at a scale, and not what it hides. `test/core/level.sh zig-out/bin/lookout` looks that a tap names the chart on the screen where a fine one takes the place of a wide one. `test/core/close.sh zig-out/bin/lookout CHART` sets the safety depth and closes the app at once. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/night.tcl CHART.pmtiles` looks at each picture on the way to night and to day: the panels and the chart change together. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/jump.tcl US5MD1MC.pmtiles` goes to other places and looks that no picture on the way has the sign for no chart. `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/waits.tcl US5MD1MC.000`, with new folders for `XDG_CONFIG_HOME` and `XDG_DATA_HOME`, looks that the chart says where one is not ready. `test/core/person.py zig-out/bin/lookout CELL.000` plays a person who types nonsense, goes back and forth, loses the app in the middle, and starts it again, and one who comes from 0.3.0 with 40 markers. The name of one check behind it, such as `half`, runs only that. `test/core/sharp.py zig-out/bin/lookout test/core/sharp.tcl` works out by hand where a point of the screen is, on a screen with two pixels for each point; `test/core/sharp.py` before each other command here runs that test on such a screen too. `test/sharp.sh ztk` runs the tests of the screens so.

`lookout ?CHART ...?` starts the app: it runs `app/main.tcl` beside the program. `lookout SCRIPT.tcl ?ARGUMENT ...?` runs another script. The build puts the folder `app` there. A script reads the other files with `source [file join [file dirname [info script]] NAME.tcl]`, and a style with `open`, `read`, and `ztk::style add`. The file commands use the real paths, as in wish.

The app loads the plugins from the folder `plugins` beside the program. The build puts them there, and a package must have them there too. `LOOKOUT_NMEA=HOST:PORT` gives the boat a source, until there is a screen for it. A second start gives its files to the window that is open (`app/single.tcl`), also from another session of the same person. `LOOKOUT_MULTI=1` opens one more window.

An error has the code `LOOKOUT AREA REASON`, such as `LOOKOUT chart NUMBER`. `command.zig` has the list of the reasons.

## Who can start now

| Part | Needs first | Good for |
|---|---|---|
| `c.zig`, `chart.zig`, `state.zig`, `answer.zig`, and `areas/chart.zig` as the example | nothing | Drew |
| Each screen in `app/`, with the stand-in of `test/core.tcl` | the pictures of Faye | one person for each folder |
| `areas/format.zig`, `about.zig`, `settings.zig`, `setup.zig`: no chart thread | `c.zig` | anybody |
| The other areas | `areas/chart.zig` | one person for each area |
| `net.zig` | the answer about HTTPS | Paige or Cole |

**A screen and its area can be built at the same time,** because this page is the contract between them. Who must change a command changes this page in the same commit.

**For Tess:** the stand-in has one level of names. It must know the areas, so that `core::answer {chart scale} 25000` answers `lookout::chart scale`, and it must answer a question through `-command`.

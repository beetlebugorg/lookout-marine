---
title: Chart files
---

# Chart files

`lookout::library` keeps the charts on this device, `lookout::noaa` gets them from NOAA, and `lookout::online` shows a map from a link.

## Preparing charts

Lookout does not draw a `.000` file directly. It prepares the chart one time and keeps the result.

| Verb of `lookout::library` | Kind | What it does |
|---|---|---|
| `prepare PATH` | Action | Prepares a `.000` file, a folder, or a `.zip`, and puts it on the list. More than one goes in a row |
| `progress` | State | A dict: `state`, `path`, `done`, `total`, `chart`, and `reason`. During the work also `bands`, with `done` and `total` for each kind of chart, such as `Harbor` |
| `stop` | Action | Ends all of this work. The charts that are ready stay |

The `state` is `idle`, `reading`, or `working`, and at the end `done`, `stopped`, or `failed`. `reason` has a sentence for the person. When Lookout ends in the middle, the next start goes on.

```tcl
% lookout::library prepare /nothing
% lookout::library progress
state failed path /nothing done 0 total 0 chart {} reason {there is no chart in it}
```

## Listing the charts of the device

| Verb of `lookout::library` | Kind | What it does |
|---|---|---|
| `list` | State | A dict for each set: a file or a folder with charts |
| `charts` | State | The paths of all charts that are on, for `lookout::chart open`. With a store of charts, a loaded chart that NOAA cancelled is not in it |
| `boxes` | State | The area of each chart of `charts`, in the same order, as `{WEST SOUTH EAST NORTH}`. An empty one is not known yet |
| `add PATH` | Action | Puts prepared charts on the list |
| `switch PATH BOOL` | Action | Turns a set on or off |
| `remove PATH` | Action | Takes the set off the list, and deletes the charts that Lookout prepared from it. The files of the person stay |

A set has `path`, `name`, `on`, `read`, and `size`, and the counts `charts`, `pictures`, `unprepared`, `refused`, and `outdated`. `incomplete` has the names of the prepared charts that lack an update, and `made` is the folder of the charts that Lookout made of the set. `noaa` is 1 for the set that `lookout::noaa` loads, and `bands` counts the charts of each kind. While `read` is 0, Lookout still reads the set and its counts are old.

The library does not open a chart. The event `<<LookoutLibrary>>` also comes for each step of the work, so open them only when the list is a new one:

```tcl
set shown {}
bind . <<LookoutLibrary>> {
    set now [lookout::library charts]
    if {$now ne $shown} {
        set shown $now
        lookout::chart open $now
    }
}
```

## Getting charts from NOAA

| Verb of `lookout::noaa` | Kind | What it does |
|---|---|---|
| `regions` | State | The nine waters: `id`, `name`, `box` as `{WEST SOUTH EAST NORTH}`, and `panel`, the part of the map |
| `state` | State | A dict with the list of NOAA, the work, and `waters` |
| `refresh` | Action | Reads the list of NOAA |
| `cost IDS -command CMD` | Question | What the waters cost: `charts` and `size` to load, and `here` for what is on the device |
| `origin PATHS -command CMD` | Question | Where charts came from: a dict for each path of `lookout::library charts`, and an empty one for a path with no chart. Ask for the few that a page shows |
| `apply IDS ?-again BOOL?` | Action | Makes the device have the charts of these waters, **and no other charts from NOAA** |
| `update` | Action | Loads the new editions |
| `check never`, `check start`, `check daily` | Action | When to look for new editions |
| `looks BOOL` | Action | Keeps the choice of the user, if charts for the view load by themselves. The key `looks` of `state` has it |
| `look BOOL` | Action | Looks at the view of now, after each move of the chart. With 1, the charts that it lacks load. With 0, nothing loads, and `lacks` still counts them |
| `look overview` | Action | Loads only the overview charts, first those of the view. It needs no `looks`. The app calls it when a person accepts the agreement of NOAA at the first start |
| `saves BOOL` | Action | 1 on a network that costs money. Lookout does not look for new editions by itself then |
| `stop` | Action | Ends the work |
| `loader CMD`, `give ID BYTES STATUS DONE` | Action | The network, see below |

```tcl
% lindex [lookout::noaa regions] 1
id d5 name Mid-Atlantic box {-78.5 33.8 -73.4 40.6} panel states
% lookout::noaa cost d5 -command answer
error {there is no catalogue yet}
```

`state` has `catalog`, which is 1 when the list of NOAA is there, and `reading` and `problem` about the list. `work` is `none`, `running`, `done`, `empty`, `stopped`, `failed`, or `refused`, and `reason` has the cause. `done` and `total` count the files, `bytes` and `size` the download, and `prepared` and `toprepare` the charts that Lookout makes of them. `left` is about how many seconds are left, or -1 when nobody can tell. `waits` is 1 when the download had no byte for ten seconds. `chart` has the name of the chart when the download has only one, and is empty for more.

`look` tells what the charts that load by themselves do: `off`, `done`, `getting`, `network` when NOAA does not answer, `store` when this device cannot keep a chart, `refused`, `stopped`, or `full`. `lacks` counts the charts that the view still needs, `again` has the seconds until the next try, and `own` is 1 when nobody ordered the work of now.

A dict of `origin` has `name`, `edition`, and `update`. `from` is `list` for a file that was the same as on the signed list of the store, `app` for another chart that Lookout loaded, and `person` for one that a person added. For `list`, `at` is the time of that comparison in seconds since 1970, and `hash` the SHA-256 of the file. Else they are 0 and empty.

The list of NOAA adds `title`, `scale`, and `issued`, the day of issue such as `20250903`. `issued` is empty when that list has another edition or update of the chart. `newer` is `none` for the newest chart, `here` when `update` can load a newer one, `behind` when NOAA has one that the store does not have yet, and empty when nobody can tell. `loaded` is the time when Lookout loaded the chart, and 0 for one of a person.

`from` of `state` tells where the charts come from: `noaa`, `store` for a store with copies of NOAA's charts, or `tests` for such a store with a key that everybody knows. `seen` is the time when that store last looked at NOAA, in seconds, and 0 with `noaa`. `behind` has the names of the charts here that are the newest ones of the store while NOAA has a newer one, and `unloaded` those of the charts that a person ordered and that did not come. `cancelled` has the names of the charts here that NOAA cancelled, which draw no more. `outdated` counts the charts that have an update, and `updatesize` is its size in bytes.

`waters` has a dict for each water:

| Key | What it has |
|---|---|
| `charts` | How many charts NOAA has for it |
| `here` | How many of them draw on this device |
| `chosen` | 1 when the user chose this water |
| `ordered` | 1 when the user chose it, also when some of its charts did not come |
| `absent` | With a store of charts: the names of those that the store has no file of and that are not here |
| `newer` | Of `here`, how many have a newer edition or update at NOAA |
| `waiting` | Of `here`, how many still draw an old edition while the new file is on the device |
| `older` | Of `here`, how many an older version of Lookout made. Lookout makes them again |
| `ahead` | Of `here`, how many are newer than the last list of NOAA |
| `unknown` | Of `here`, how many state no edition, so that nobody can compare them |
| `same` | When NOAA answered last, in seconds, if each chart of `here` is the one of that answer. 0 in every other case |

Show "Same as NOAA on 25 December" only with a `same` above 0. It stays as it is when a later question to NOAA fails.

## Showing a map from a link

| Verb of `lookout::online` | Kind | What it does |
|---|---|---|
| `add LINK` | Action | Reads a MapLibre style or a TileJSON, keeps the link, and shows the map |
| `state` | State | A dict: `active`, the link on the screen, its `credit`, the last `problem`, `busy`, `missing`, which is 1 while a part of the map in view did not come, `lacks`, the services of those parts, and `links` as `URL NAME ...` |
| `tiles` | State | `OPEN MISSING`: the parts of the map that are on their way or wait, and those in view that did not come. A part that is tried again counts in both |
| `select ?URL?` | Action | Shows a map of the list, or with no link the chart of Lookout |
| `refresh URL`, `remove URL` | Action | Reads the link again, or forgets it |
| `picture URL LON LAT ZOOM WIDTH HEIGHT ?-render BOOL? -command CMD` | Question | A small picture for a list: `ready PPM`, `pending`, or `none`. After `pending`, ask again at `<<LookoutOnline>>` |
| `rest` | Action | Ends the work on pictures |
| `folder` | State | Where the script can keep the files of online charts. Empty on a device with no cache |
| `loader CMD`, `give ID BYTES STATUS` | Action | The network, see below |

Show the `credit` on the screen beside the map. The map services ask for it.

## Giving Lookout the network

The chart opens no connection by itself. A script that uses `noaa` or `online` gives it a loader, and with no loader both report it in `problem`:

```tcl
% lookout::online add https://example.com/map.json
% dict get [lookout::online state] problem
No way to fetch that link.
```

The loader gets two words, `ok` and a request:

| Request | What to do |
|---|---|
| `get ID URL` | Load the URL and call `give` with the same ID, the bytes, and the status of HTTP |
| `get ID URL FILE`, from `online` | The same. Read a file of this device only when `FILE` is 1 |
| `cancel ID` | Stop this request |
| `clear`, from `online` | Forget all requests |

`noaa give` takes a file in pieces, with a `DONE` of 1 for the last one. The app does all of this in `ztk/app/net.tcl`: read it before you write your own.

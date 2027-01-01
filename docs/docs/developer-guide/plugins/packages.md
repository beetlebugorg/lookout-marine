---
title: Rights and packages
---

# Rights and packages

A plugin can do nothing until the person says yes. Then it can do what its manifest names, and no more.

## Asking for a right

| Right | What the person reads |
|---|---|
| `read-boat` | Read your instruments: position, heading, depth, wind |
| `write-boat` | Give the boat its values, such as the position |
| `read-ships` | Read the ships around you |
| `write-ships` | Add ships |
| `draw` | Draw on the chart |
| `panel` | Show its own panel, and a number in the bar |
| `alarm` | Raise alarms |
| `store` | Keep its own data |
| `tcp`, `udp`, `http`, `web-socket` | Connect to these hosts |

- **Ask for what you use, and no more.** The person reads each line before the yes.
- The person can switch off each right later. The work part then starts again, and a call without its right fails. A good plugin goes on with less.
- An update that wants more asks again. A new host is more too.
- The yes is for exactly the files that the person saw: the manifest and the code. When another program changes an installed plugin, Lookout does not run it, and the page Plugins asks again. Only a plugin that runs from your own folder starts again with no question. This finds a changed file. It is no shield against a program that runs as the same person: such a program can change the settings of Lookout too, and the yes stands there.

## The record of what a plugin did

The page "What it did" shows what the plugin read, gave, and drew, each server that it reached, and what Lookout refused. Each line has the hash of the files of the plugin, so it says which code did it. Each line is signed, and tied to the line before it, so a changed line shows. The names of values are in the record, and never the values.

Each plugin has its own record. The answers of the person, the first time at each server, and the first time of each refused thing never get old in it.

An alarm of your plugin starts with "Plugin", its name, and its id. So the person knows who raised it.

## The limits of a plugin

| | |
|---|---|
| One call of a function of the work part | 50,000,000 steps: a call or a turn of a loop is one |
| One event of the panel, with all that it asks Lookout for | 250 ms |
| All events of the panel together | A quarter of the time. A panel saves up to one second |
| Memory of the work part | 64 MB |
| Memory of the panel | 16 MB, and 2,000 widgets |
| One text of the panel | 2,000 bytes. A piece for a text widget can have 100,000 |
| A number in the bar | Its name has 24 letters at most, and is no name of a number of the boat, such as "Speed" |
| Items on the chart | 2,000, with 5,000 points each |
| Watches and timers | 200, with 32 different values |
| Its own data | 1,000,000 bytes |
| The module | 8 MB |

The panel runs in the thread of the window, so a slow panel stops all else in Lookout, also an alarm. Put long work into the work part.

A panel uses the functions of ztk, and it runs no Tcl. So `call` of `tk.wit` always fails, and `set-var` is the only way to give a variable to a widget.

After a fault, the work part starts again after 1, 5, and 30 seconds. Then Lookout says that it stopped, and the person can start it again.

## The manifest

| Key | What it is |
|---|---|
| `id` | A name such as `org.example.tides`. It never changes |
| `name` | What the person reads, 40 letters at most. A name of the app or of one of its plugins is refused, such as "Lookout" or "Alarms" |
| `version` | Three numbers. An older version than the one that is there gets a warning |
| `api` | The version of the interface that you use, `1.0.0` |
| `rights`, `hosts` | What it may do, and where. 20 hosts at most for each right |
| `work` | `true` for a plugin with a work part |
| `panel` | `{"height": 330}` for a plugin with a panel part. The number is its height at the start |
| `settings` | Read [Settings](settings.md) |

A wrong manifest gets one sentence that says what is wrong. An unknown key is wrong too, so a typing mistake does not stay hidden.

## Making a package

A package is a zip file with the ending `.lkplug`, and two files are in it: `manifest.json` and `main.tcl`. Each zip program makes one:

```sh
zip tides.lkplug manifest.json main.tcl
```

A [plugin in Zig](zig.md) has `plugin.wasm` in place of `main.tcl`, and `ztk/plugins/make.sh` makes its package.

The person opens the file with Lookout, drops it on the chart, or presses "Install a plugin…" on the page "Plugins". Lookout keeps a copy, so the file can go.

A package has no signature of its author yet. A person must know who gave them the file.

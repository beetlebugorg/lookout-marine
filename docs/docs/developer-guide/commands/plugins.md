---
title: Plugins
---

# Plugins

`lookout::plugin` lists the plugins, changes their settings, and installs new ones. To write a plugin, read [the plugin guide](../plugins/index.md).

These verbs are for the plugins that the chart core runs. The app runs a plugin of [the guide](../plugins/index.md) by itself, and installs it with `package::install` (`ztk/app/guest/package.tcl`).

All verbs of this page are questions.

## Listing the plugins

| Verb of `lookout::plugin` | What it answers |
|---|---|
| `list` | A dict for each plugin |

| Key of a plugin | What it has |
|---|---|
| `id`, `name`, `version` | What the plugin says of itself |
| `origin` | `bundled`, or `installed` for one that a person added |
| `live` | 1 while it runs |
| `state`, `detail` | How it is, and a sentence |
| `items` | The state of each connection: `id`, `state`, and `detail` |
| `rights` | A dict for each right: `id`, `about` with a sentence for the person, `on`, and `only` with its limits |
| `settings` | A dict for each setting |

A plugin does not say when its state changes. Ask again once a second while a page shows it.

```tcl
% lookout::plugin list -command answer
ok {{id org.beetlebug.ais name {Ships (AIS)} ... origin bundled live 1 ... rights {{id vessel.read about {Read your instruments: position, heading, depth, wind.} on 1 only {}} ...
```

A setting has `key`, `label`, `about`, `kind`, `section`, `group`, and `value`. The kind is `number`, `toggle`, `text`, or `list`. A number also has `unit`, `min`, `max`, and `default`. A list has its items as `value`, and `fields` says what an item has.

## Changing the settings of a plugin

| Verb of `lookout::plugin` | What it does | What it answers |
|---|---|---|
| `config ID` | | The values, as a dict |
| `config ID DICT` | Changes the values in `DICT` | All values |
| `grant ID RIGHT BOOL` | Switches a right on or off | Nothing |

A change works at once, and it is there at the next start. When one value is wrong, nothing changes.

```tcl
% lookout::plugin config org.beetlebug.ais {vector_min 12} -command answer
ok {cpa_limit 926 tcpa_limit 10 cpa_alarm 1 vector_min 12 min_sog 0}
% lookout::plugin config org.beetlebug.ais {vector_min 100} -command answer
error {"vector_min" must be from 1 to 24}
```

The value of a list has all items. An item that is missing is deleted. Give each new item an `id` of your own. This reads a Signal K server on the same computer:

```tcl
lookout::plugin config org.beetlebug.signalk {
    servers {{id local name {This computer} host localhost port 3000 websocket 1 enabled 1}}
} -command answer
```

## Installing a plugin

| Verb of `lookout::plugin` | What it does | What it answers |
|---|---|---|
| `inspect PATH` | Reads a `.lkplug` file and installs nothing | `id`, `name`, `version`, and `rights`, the sentences. `installed` when the plugin is there already |
| `install PATH` | Installs the file | The id of the plugin |
| `uninstall ID` | Removes the plugin with all that it drew and saved | Nothing |
| `open PATH` | Gives a file to the plugin that reads its kind | 1, or 0 when no plugin reads it |

**Show the rights to the person before you install.** `install` asks nobody. Call `inspect`, show the sentences, and call `install` when the person says yes.

```tcl
% lookout::plugin inspect /nothing.lkplug -command answer
error {Cannot open nothing.lkplug: FileNotFound.}
% lookout::plugin uninstall org.beetlebug.ais -command answer
error {only a plugin that a person installed can go}
```

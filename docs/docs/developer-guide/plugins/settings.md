---
title: Settings
---

# Settings

The manifest names the settings. Lookout draws them, checks what the person types, and keeps them. The plugin only reads them.

## Adding a setting

```json
{
  "id": "org.example.anchor",
  "name": "Anchor",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["read-boat"],
  "work": true,
  "settings": [
    {"key": "radius", "label": "Radius", "help": "How far the boat may swing.", "kind": "number", "unit": "m", "min": 10, "max": 500, "default": 50},
    {"key": "sound", "label": "Sound", "kind": "switch", "default": true},
    {"key": "place", "label": "Name of the place", "kind": "text", "optional": true}
  ]
}
```

| Key | What it is |
|---|---|
| `key` | The name for your code: small letters, digits, and `_` |
| `label`, `help` | What the person reads |
| `kind` | `number`, `switch`, `text`, or `list` |
| `unit`, `min`, `max`, `default` | For a number, and the last one for each kind |
| `optional` | An empty text is right |
| `group` | A heading over some settings |

## Reading a setting

```zig
const lookout = @import("lookout");
const boat = lookout.boat;
var room: [100]u8 = undefined;

export fn work_init() void {
    changed();
    _ = boat.settingsWatch(changed);
}

fn changed() void {
    const radius = lookout.number("radius");
    const sound = boat.setting("sound", &room)[0] == '1';
    if (sound and radius > 100) boat.log("A large circle, and it sounds.");
}
```

## Adding a list

A list has items, and each item has fields. The person adds as many as they need, such as the gateways of a boat. `settingItems` gives the ids, and `setting("connections/ID/host")` a field of one item. [Sources of data](data.md) has a list of connections, and the kit reads it for you.

`services` names what Lookout looks for in the network of the boat. The person then picks a gateway from a list and types no address: `"services": [{"type": "_nmea-0183._tcp", "values": {}}]`.

## Keeping data of your own

`storeSet` and `storeGet` are for what no person chooses, such as the track of the day. The right is `store`. A plugin keeps 1,000,000 bytes, and 65,536 for one key. The data go when the person uninstalls the plugin.

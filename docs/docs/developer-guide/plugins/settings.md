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

```tcl
package require lookout

lookout::work {
    lookout::settings-watch changed
    changed
}

proc changed {} {
    set radius [lookout::setting radius]
    set sound [lookout::setting sound]
    if {$sound && $radius > 100} { lookout::log "A large circle, and it sounds." }
}
```

A switch gives 1 or 0.

## Adding a list

A list has items, and each item has fields. The person adds as many as they need, such as the gateways of a boat, or places to fish:

```json
{
  "id": "org.example.places",
  "name": "Places",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["draw"],
  "work": true,
  "settings": [
    {"key": "places", "label": "Places", "kind": "list", "max": 20, "add": "Add a place", "empty": "No places yet.", "fields": [
      {"key": "name", "label": "Name", "kind": "text"},
      {"key": "lat", "label": "Latitude", "kind": "number", "min": -90, "max": 90, "default": 38.97},
      {"key": "lon", "label": "Longitude", "kind": "number", "min": -180, "max": 180, "default": -76.45}
    ]}
  ]
}
```

`lookout::setting-items places` gives the ID of each item, in the order of the person. `places/ID/name` is then the key of one field. This plugin puts a symbol and a name on the chart for each place:

```tcl
package require lookout
set items {}

lookout::work {
    lookout::settings-watch draw
    draw
}

proc draw {} {
    global items
    foreach item $items { lookout::item-delete $item }
    set items {}
    foreach id [lookout::setting-items places] {
        foreach field {name lat lon} { set $field [lookout::setting places/$id/$field] }
        lappend items [lookout::layer-symbol mark $lat $lon 0 own]
        lappend items [lookout::layer-text $lat $lon $name own]
    }
}
```

For a list of connections, read [Sources of data](data.md).

`services` names what Lookout looks for in the network of the boat. The person then picks a gateway from a list and types no address: `"services": [{"type": "_nmea-0183._tcp", "values": {}}]`.

## Keeping data of your own

`lookout::store-set KEY TEXT` and `lookout::store-get KEY` are for what no person chooses, such as the track of the day. The right is `store`. A plugin keeps 1,000,000 bytes, and 65,536 for one key. The data go when the person uninstalls the plugin.

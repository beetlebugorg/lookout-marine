---
title: Sources of data
---

# Sources of data

A plugin can bring data to the boat: from an instrument, from a server on board, or from the internet. All of Lookout then uses them, and so do the other plugins.

## Asking for a host

The manifest names each host, and the person sees them before the yes:

```json
{
  "id": "org.example.sounder",
  "name": "My sounder",
  "version": "1.0.0",
  "api": "1.0.0",
  "rights": ["tcp", "write-boat"],
  "hosts": {"tcp": ["local"]},
  "work": true,
  "settings": [
    {"key": "connections", "label": "Connections", "kind": "list", "max": 8, "add": "Add a sounder", "switch": "enabled",
     "fields": [
       {"key": "name", "label": "Name", "kind": "text", "optional": true},
       {"key": "host", "label": "Address", "kind": "text"},
       {"key": "port", "label": "Port", "kind": "number", "min": 1, "max": 65535, "default": 10110},
       {"key": "enabled", "label": "On", "kind": "switch", "default": true}
     ]}
  ]
}
```

`local` is all of the network of the boat. Another host is a name, such as `tides.example.org`. The rights are `tcp`, `udp` with its ports, `http`, and `web-socket`.

## Keeping the connections of the person

`lookout::links` does the work for a list of connections. Write this as `main.tcl`:

```tcl
# A sounder that sends the depth over TCP: one number in meters on each line.
package require lookout

lookout::work {
    lookout::links connections -line depth
}

proc depth {id line} {
    if {![string is double -strict $line]} return
    lookout::publish $id environment.depth.belowTransducer $line 0
}
```

`connections` is the key of the list in the manifest. Lookout calls `depth` for each whole line that comes, with the ID of the connection first. For each connection, `lookout::links`

- dials the host and the port, and tries again 2 seconds after it ends,
- drops one that is silent for 30 seconds,
- dials again when the person changes the address, and ends it when they switch it off,
- writes its state on the page of the plugin, such as "2 msg/s".

With `-data` in place of `-line`, you get each piece as it comes, and count with `lookout::link count $id`. To send something, such as a question to an instrument, use `lookout::link send $id "text\n"`. Each option stands in the [Plugin reference](reference.md#short-forms).

## Trying it at your desk

This small program is a sounder on your computer. Write it as `sounder.py`, and start it in a terminal with `python3 sounder.py`:

```python
import socket, time

server = socket.create_server(("127.0.0.1", 10110))
while True:
    link = server.accept()[0]
    try:
        while True:
            link.sendall(b"7.4\n")
            time.sleep(0.5)
    except OSError:
        pass
```

1. Drag the `manifest.json` of the plugin onto the chart, and press **Install**.
2. Open **Settings**, **Plugins**, **My sounder**, and press **Add a sounder**.
3. Type `127.0.0.1` as the address, and press **Connect**.

The page says "1 of 1 connected", and the bar shows a depth of 7.4 m. **Use this only at your desk,** as the depth is not real.

## Giving values to the boat

- `lookout::publish SOURCE PATHS VALUES AGE` gives all of them together.
- **SOURCE is the ID of the connection.** Lookout takes the first good source, in the order of the person.
- **AGE must be true.** It is in seconds. A server can send a value that is an hour old. Say so, and nobody takes it for a live one.
- `NaN` takes a value back, as when the sounder has no bottom.
- `lookout::publish-position` is for the position, so latitude and longitude always belong together.
- `lookout::ship-publish` gives a ship.

## Getting something from the internet

```tcl
package require lookout

lookout::work { ask }

proc ask {} { lookout::http-get https://tides.example.org/annapolis.txt answer }

proc answer {} {
    if {[lookout::event-net] ne "closed"} return
    if {[lookout::event-status] == 200} {
        lookout::store-set tides [lookout::event-data]
        lookout::status main running "The tides are here"
    } else {
        lookout::status main waiting "No tides now"
        lookout::timer 600 0 ask
    }
}
```

The manifest needs the rights `http` and `store`, and the host: `"hosts": {"http": ["tides.example.org"]}`. The body comes with `closed`, and the status is 0 when no answer came.

A boat is often offline. So this one keeps the last answer, and asks again after 10 minutes. Show the person how old an answer is.

## Saying how it goes

`lookout::status SOURCE STATE TEXT` writes one line on the page of the plugin. A `notice` also stands on the chart, such as "Plugin Tides: High water at 14:20". Lookout writes the name of the plugin before it.

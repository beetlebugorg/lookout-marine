---
id: signal-k-servers
title: Signal K servers
sidebar_position: 7
---

# Signal K servers

Signal K is an open standard for boat data. A server on the boat collects the data
of all instruments, NMEA 2000 too, and sends it in one format.

A boat can have a Signal K server and a
[gateway](instrument-connections.md). Lookout reads both at the same time.

## Adding a server

Press **Boat data** in the bar. The servers have their own part, **Signal K
servers**.

- **Signal K on this device** is for a server on the same computer. One press
  connects it.
- **Add server** is for a server elsewhere on the boat. Type its address, and press
  **Connect**.

A server has two streams. Choose the port and the switch that belong together:

| Port | WebSocket |
|---|---|
| 8375 | Off |
| 3000 | On |

If the address opens a web page of the server in your browser, that is port 3000.

A server that announces itself is in the list while the page is open. You type nothing
for it.

## Knowing what Lookout reads

Lookout takes the position, the heading, the course, the speed, the depth, the wind,
and the AIS traffic. It does not read tanks, engines, or batteries yet.

## Working out why no boat shows

The states are those of
[a gateway](instrument-connections.md#reading-the-state-of-a-connection).

**No answer.** The address is wrong, the server is not running, or the port and the
switch do not belong together.

**Connected, with the words "own ship not named".** The server does not say which
vessel is yours. Set the identity of your vessel in the server.

**Connected, and no data at all.** The server has no instruments. Its web page on
port 3000 lists what it receives.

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
and the AIS traffic. It does not read tanks, engines, or batteries.

<!-- not here: The laylines -->

Three of them have one form each that Lookout reads:

- **The heading** is the true one, `navigation.headingTrue`. With a magnetic heading
  alone, the boat points along its course.
- **The depth** is the one below the transducer, `environment.depth.belowTransducer`.
- **The laylines** need `environment.wind.directionTrue`.

The web page of the server lists the paths that it has.

<!-- not here: Allow Readonly Access -->

## Working out why no boat shows

The states are those of
[a gateway](instrument-connections.md#reading-the-state-of-a-connection).

**No answer.** The address is wrong, the server is not running, or the port and the
switch do not belong together. On port 8375 there is one more cause: the security of
the server is on. The next state says what to do.

**Connected, and nothing comes.** There are two causes. Open the web page of the
server on port 3000, and look at its data browser.

- **It lists no values.** The server has no instruments.
- **It lists values.** The security of the server is on, and it sends nothing to a
  guest. In its security settings, switch on **Allow Readonly Access**. Without it,
  port 8375 gives no answer, and port 3000 answers and sends nothing. With it, each
  device in the network of the boat can read the data without a password, the
  position of the boat too.

**Connected, with the words "own ship not named".** The server does not say which
boat is yours, so yours is not on the chart. Set the name or the MMSI of your boat in
the server.

**A boat, and a dash for the depth.** The server has a depth in another form, such as
the one below the keel. See [what Lookout reads](#knowing-what-lookout-reads).

## Seeing your own boat as a second ship

An AIS transponder on board can send your own position too. Set the MMSI of your boat
in the server, and it knows that this ship is you. If your own boat still shows as a
ship, [Your own AIS transponder](instrument-connections.md#your-own-ais-transponder)
says what Lookout hides and where to write your MMSI.

<!-- not here: Allow Readonly Access -->

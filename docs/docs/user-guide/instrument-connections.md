---
id: instrument-connections
title: Instrument connections
sidebar_position: 6
---

# Instrument connections

A connection puts your boat and the traffic around you on the chart. You need none
to read a chart.

Most boats have a **gateway**: a small box that sends the data of the instruments
over WiFi. Lookout reads NMEA 0183 over TCP, and almost every gateway has it. It
also reads [Signal K servers](signal-k-servers.md).

## Adding a connection

Join the WiFi of your boat first. Then press **Boat data** in the bar, and **Add
connection**.

![The page Boat data](../img/settings-boat-data.webp)

- **Name.** What you call it. Without a name, the page shows the address.
- **Address.** The IP address of the gateway, such as `192.168.4.1`, or its name if
  that ends in `.local`. The manual has it. Lookout connects to the network of the
  boat only, and refuses an address on the internet.
- **Port.** Most gateways use 10110.

Press **Connect**. The boat appears as soon as the first position arrives.

## Using two gateways at the same time

Add a connection for each one. All that are on feed the same chart.

If two of them send the same value, such as the position, the upper one in the list
counts. If it falls silent for five seconds, the next one takes over, and the
boat stays on the chart.

## Using two GPS receivers on one gateway

A gateway can carry more than one GPS or compass. Lookout keeps to the first one that
talks. When that one is silent for five seconds, the next one takes its place, and
keeps it. So your boat does not jump between two receivers.

NMEA 0183 names a receiver by two letters only, such as `GP` or `GN`. Two receivers
with the same letters look like one, and the boat can still jump. Then switch one of
them off, or stop it in the gateway.

## Using a magnetic compass

Lookout believes the variation that your GPS sends, and adds it to the heading of a
magnetic compass. A GPS that sends 0.0 where the true variation is another turns the
bow by that error, and nothing on the screen shows it. So check the variation in the
settings of your GPS.

## Your own AIS transponder

A second receiver on the boat hears your own transponder and sends it as a ship.
Lookout knows your number from the transponder itself (its `AIVDO` sentences) or from
a Signal K server that has the MMSI of the boat. If your own boat still shows as a
ship, write the nine digits of your MMSI into **Your MMSI** of the connection that
hears it.

Lookout hides a ship with your number only when it stands where your own boat was in
the last minute, within 50 m. That is the echo of your own transponder. At each other
place a ship with your number is shown and can ring the alarm: another boat can have
the same number, for example a tender with the number of its yacht. A ship that only
is near you and moves like you is never hidden: it can be a ship that is about to hit
you.

Lookout compares the ship with the positions of your boat that came the same way. For
a ship from an NMEA 0183 connection, the position of your boat must come from an NMEA
0183 connection too. For a ship from a Signal K server, it must come from the same
server. Without such a position, Lookout hides no ship.

## Adding a gateway that announces itself

Some gateways tell the network that they are there. While the page is open, Lookout
looks for them and lists them, and you type nothing. Most gateways do not do this, so
use the address from the manual.

## Reading the state of a connection

| The line says | What it means |
|---|---|
| **Connected** | Data arrives. |
| **Connected. Nothing comes yet.** | The gateway answers, and nothing that Lookout can read arrives. Look at the instruments, and then at the port. |
| **Connected. No data.** | The gateway was silent for the last seconds. |
| **Connecting…** | Lookout waits for the first answer. |
| **Not connected. The app tries again by itself.** | The connection broke, or the gateway sent nothing for 30 seconds. Lookout tries again every two seconds. |
| **No answer. Is the address right, and is it switched on?** | Three tries had no answer. Lookout still tries again. |
| **Refused. The address is outside what this plugin may dial.** | The address is not on the network of the boat. A name must end in `.local`. If yours does not, use the IP address. |
| **Off** | You switched it off. |

## Switching a connection off, or removing it

The switch on the row closes the connection and keeps its address. To remove it,
press the row, then **Remove**, then **Yes, remove it**.

## Seeing what a connection brings

- The position, the speed, the course, and the depth in the bar.
- [Your boat](your-boat.md) on the chart, with its lines.
- [The ships around you](ais-traffic.md), if there is an AIS receiver.
- The [laylines](your-boat.md#reading-the-port-and-starboard-laylines), if the
  instruments send the direction of the true wind.

## Checking which sentences a gateway sends

Many gateways let you choose what they pass on. For Lookout, these NMEA 0183
sentences matter:

| For | Sentence |
|---|---|
| The position | RMC or GGA |
| The speed and the course over ground | RMC or VTG |
| The heading | HDT, VHW, or HDG with a variation |
| The depth | DPT or DBT |
| The laylines | MWD |
| The ships | VDM |

A compass that sends its magnetic heading alone, with no variation, gives no
heading. The boat then points along its course. A true wind that is measured from the
bow (MWV with a T) gives no laylines.

## Working out why no boat shows

**No answer.** Look at the WiFi first: is this device on the network of the boat? Then
look at the power of the gateway, the address, and the port.

**Connected, and no boat.** The bar says **Connect a position**. The gateway sends no
position. Look at the GPS, and at
[what the gateway passes on](#checking-which-sentences-a-gateway-sends).

**Connected. Nothing comes yet.** The port can belong to something else, such as the
web page of the gateway. It answers, but not with NMEA 0183.

**Ships, and no boat.** The same: AIS comes, and your own position does not. Without
it, Lookout cannot say how close a ship will pass, and gives no alarm for it.

**A boat, and no ships.** The gateway sends no AIS. Some gateways have a port of its
own for it.

**A dash for the depth.** The depth sounder is off, or has sent nothing for two
minutes.

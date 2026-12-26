---
id: plugins
title: Plugins
sidebar_position: 12
---

# Plugins

A plugin is a small program inside Lookout. It adds something to the chart, or it
reads your instruments. Five plugins come with the app: your boat, the ships, the
laylines, and the two that read NMEA 0183 and Signal K. You can add others, which
anybody can write.

This page tells what a plugin can do on your boat, what it can never do, and how
you decide.

## Installing a plugin

1. Open the settings, press **Plugins**, and then **Install a plugin…**.
2. Choose the file. Its name ends in `.lkplug`. You can also drop the file on the
   chart.
3. Read the list **It wants to**. Nothing is installed yet.
4. Press **Install**, or **Cancel**.

Nobody checks a plugin for you. Lookout does not know who wrote it, and the file
has no signature. Take it from a person or a page that you trust.

## Reading what a plugin wants to do

Each line is one permission. The plugin gets no other.

| The line | What it means for you |
|---|---|
| Read your instruments | It knows where you are, and how fast and where you go. |
| Read AIS traffic | It knows the ships around you. |
| See the area of chart you are viewing | It knows where you look, also when you plan a trip at home. |
| Provide instrument values to the chart | The chart believes its position, depth, and wind. A bad plugin can put your boat in the wrong place. |
| Provide AIS targets to the chart | It can show ships that are not there. |
| Draw on the chart | It can draw lines, areas, and text over the chart. It cannot change the chart. |
| Raise alarms | It can sound an alarm. |
| Connect to instruments on: your own network | It can reach each device on the network of the boat, and programs on this computer that listen for connections. |
| Fetch data from, or Stream data from: names | It can reach the servers in the line, and no other. |
| Listen for broadcasts on a port | It hears what a device on your network sends there. |
| Share data with other plugins, or Read data other plugins share | It talks with other plugins under the names in the line. |
| Keep its own settings and data | It can store up to 1 MB for itself. |
| Open files you choose | It can read a file that you open for it, and no other. |

**Look at two lines together.** A plugin that reads your instruments *and* reaches
a server can tell that server where you are. Many good plugins need both, such as
one that gets the weather for your position. Ask yourself whether you trust the
server too.

## Knowing what a plugin can never do

These hold for each plugin, whatever its list says.

- **It cannot see your files.** It cannot name a file or a folder, and it cannot
  read the settings of the app or of another plugin.
- **It cannot start a program,** or change the computer.
- **It cannot change a chart.** What it draws lies on top, and goes away with the
  plugin.
- **It cannot steer.** Lookout has no permission for an autopilot. But a device on
  the network of the boat can take commands, and a plugin with the line "Connect to
  instruments" can reach it. Give that line only to a plugin that needs it.
- **It cannot stop the chart.** A plugin that hangs for a second is stopped, and it
  gets a fixed share of the memory.
- **It cannot take the place of a plugin of the app.**

## Taking a permission back

Open the settings, press **Plugins**, and then the plugin. Under **What it may do**
each permission has a switch.

A switch works at once. What the plugin drew, or gave to the chart, goes away. Its
connections end, and come back when you switch it on again. The plugin itself runs
on, and does the rest of its work.

You can do the same with the plugins of the app. Without them the chart shows no
boat, no ships, and no alarm for them.

## Updating a plugin

Install the new file in the same way. Lookout shows what is new under **New: it
wants to**. A permission that you switched off stays off, and the page lists it under
**You switched off, and it stays off**. When the file is older
than the version that you have, the page says so.

Lookout never updates a plugin by itself, and a plugin cannot update itself.

## When a plugin stops

A plugin with a fault is stopped, and what it drew goes away, so that no old
picture looks new. An alarm of it that nobody has answered stays and sounds until you
answer it. Lookout starts it again after 1, 5, and 30 seconds. When the
third try fails too, it stays off until the next start of Lookout.

An alarm tells you when it matters on the water. It sounds when the plugin brought your
position or the ships since the start, or when it can raise alarms. The alarm names what
is missing now, such as "The position and the ships from it are missing now."

A plugin that only draws, such as the laylines, stops with a line on the page **Plugins**.

## Removing a plugin

Open the settings, press **Plugins**, the plugin, and then **Uninstall**. Press it
once more to be sure. Its drawings, its settings, and its data go too.

## Writing a plugin

The [plugin guide for developers](../developer-guide/plugins/index.md) begins with
a first line on a chart.
[The capabilities](../developer-guide/plugins/wire.md#the-capabilities) lists the
name of each permission above.

---
id: roadmap
title: Roadmap
sidebar_position: 4
---

# Roadmap

This page lists what Lookout does today and what a chartplotter still needs. Nothing
in the later lists has a date.

## What works today

**The chart**

- S-57 cells and native S-101 datasets, drawn with the S-101 Portrayal Catalogue.
- Many cells opened as one library, with the most detailed chart at each point.
- Charts of NOAA, which the app gets for the waters that you choose.
- Raster charts below the ENC, and online charts from a list or a link.
- The mariner settings: colors, how much the chart shows, depths, text, and symbols.

**The pick report**

- Each object at the place you picked, with its attributes in words.
- The text files and the pictures that a cell brings along.

**Your boat**

- Position, course and heading from NMEA 0183 over TCP, or from a Signal K server.
- Speed, course, and depth on the screen, with their age when they are old.
- The boat on the chart, with a heading line, a course line, a track and laylines.
- The chart locked to the boat, with north up or course up.
- Markers that you drop on the chart and name.

**Other traffic**

- Ships with AIS and aids to navigation on the chart.
- A list of the ships, sorted by closest approach or by another column.
- A collision alarm with a banner and a tone.

**Shallow water**

- An alarm from the depth sounder, and one for shallow water, land, and dangers on your
  course. It does not warn of low bridges yet.

**Plugins**

- Your own plugins, in a sandbox, with a permission for each thing they reach.

## Reading the chart

- **Search for a name.** **Go to a place…** finds a position. It does not find a
  harbor or a buoy by its name yet.
- **The outline of a picked object.** The report marks the point you picked. It
  does not trace the line or the area that the object covers.

## Running on phones and tablets

- **Phones and tablets.** The app has screens for them. There is no build to install
  yet.

## Connecting the boat

- **The position of the device itself.** Lookout does not read the GPS of a phone,
  a tablet or a computer yet.
- **NMEA 0183 over serial, USB and UDP.** Only TCP works today.
- **More instruments on the screen**, such as wind, heading, and water temperature.

## Planning and recording a voyage

- **Waypoints and routes** on the chart, with GPX import and export.
- **The active route:** bearing and range to the next mark, and cross-track error.
- **A track that is saved**, with GPX export. The track of today starts empty each
  time the app starts.
- **More alarms:** anchor watch, cross-track error and arrival.
- **Man overboard:** one control drops a mark, and shows the way back to it.

## Working on the chart

- **An electronic bearing line** and **a variable range marker**.
- **Tides and currents** from the stations in the cell.

## Not scheduled

- **S-63** encrypted commercial cells.
- **Radar overlay**, where a platform gives a usable feed.
- **Weather (GRIB)**.

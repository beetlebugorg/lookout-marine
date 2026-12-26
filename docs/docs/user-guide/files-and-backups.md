---
id: files-and-backups
title: Files and backups
sidebar_position: 11
---

# Files and backups

You need this page when you make a backup, move to a new computer, or look for a
file. Lookout keeps all of its files in your own user account.

## Backing up your settings and markers

Close Lookout first. It writes some changes only when it closes.

Then copy two files to a safe place, such as a USB stick:

- `settings.json` has your boat, your depths, your connections, your list of charts,
  and the settings of the plugins.
- `markers.json` has the markers that you dropped on the chart. You have this file
  after the first marker.

[Finding the files on your computer](#finding-the-files-on-your-computer) says where
they are.

:::warning A backup is not a second chart
A computer can fail at the worst time. Keep your official charts aboard, on paper or
on a second device.
:::

## Moving to a new computer

1. Install Lookout on the new computer, start it one time, and close it.
2. Copy `settings.json` and `markers.json` to their folders there. They take the
   place of the new ones.
3. Copy your own chart files too, such as the ZIP file from NOAA.
4. Start Lookout, and press **Charts** in the bar.
5. Add your chart files with **Add a folder** or **Add a file**.

Lookout remembers where each chart file was. On the new computer, that place is
usually another one, so you add the files again. Lookout then prepares them again
too. Plugins that you installed yourself need a new installation.

## Finding the files on your computer

**Keep** says which files belong in a backup. Lookout can make or get the others again.

### Finding the files on a Mac

<!-- not here: Go to Folder -->

Choose **Go**, then **Go to Folder** in the Finder, and type the folder.

| What | Where | Keep |
|---|---|---|
| Settings | `~/Library/Application Support/LookoutMarine/settings.json` | Yes |
| Markers | `~/Library/Application Support/Lookout Marine/markers.json` | Yes |
| Plugins that you installed | `~/Library/Application Support/Lookout Marine/Plugins` | Yes |
| What the plugins remember | `~/Library/Application Support/lookout/plugins` | Yes |
| Prepared charts | `~/Library/Application Support/Lookout/Charts` | No |
| Charts from NOAA | `~/Documents/Charts/NOAA` | No |
| Symbols, pictures, and the list of NOAA | `~/Library/Caches/lookout` | No |

### Finding the files on Linux and a Raspberry Pi

The `~` is your home folder. A file manager hides names that begin with a dot. In most of them, Ctrl+H shows these names.

| What | Where | Keep |
|---|---|---|
| Settings | `~/.config/lookout-marine/settings.json` | Yes |
| Markers | `~/.local/share/lookout-marine/markers.json` | Yes |
| Plugins that you installed | `~/.local/share/lookout-marine/plugins` | Yes |
| What the plugins remember | `~/.local/share/lookout/plugins` | Yes |
| Prepared charts | `~/.local/share/lookout-marine/charts` | No |
| Charts from NOAA | `~/.local/share/lookout-marine/downloads/NOAA` | No |
| Symbols, pictures, and the list of NOAA | `~/.cache/lookout` | No |

`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, and `XDG_CACHE_HOME` can name other folders in
place of `~/.config`, `~/.local/share`, and `~/.cache`.

### Finding the files on Windows

Type the folder into the address bar of the Explorer, with the percent signs.

| What | Where | Keep |
|---|---|---|
| Settings | `%APPDATA%\lookout-marine\settings.json` | Yes |
| Markers | `%APPDATA%\Lookout Marine\markers.json` | Yes |
| Plugins that you installed | `%APPDATA%\Lookout Marine\Plugins` | Yes |
| What the plugins remember | `%APPDATA%\lookout\plugins` | Yes |
| Prepared charts | `%LOCALAPPDATA%\lookout-marine\Charts` | No |
| Charts from NOAA | `%LOCALAPPDATA%\lookout-marine\Downloads` | No |
| Symbols, pictures, and the list of NOAA | `%LOCALAPPDATA%\lookout` | No |

## Making room on the disk

The prepared charts take the most room. Remove a chart that you do not need in
**Charts**, with **Remove from the list**. This deletes the charts that Lookout made,
and never your own files.

You can delete the folder with the symbols and the pictures while Lookout is closed.
The next start takes longer, as Lookout makes them again. Do that at the dock: the
list of NOAA needs the internet.

## Starting with an empty Lookout

Close Lookout, and give `settings.json` another name, such as `settings-old.json`. The
next start asks you the questions of the first start again. Your markers stay, as they
are in a file of their own.

To go back, close Lookout and give the file its old name.

## Getting back a damaged file

A power failure can damage a file. Lookout does not delete what it cannot read:

- A damaged `settings.json` becomes `settings.json.broken`, and Lookout begins with
  empty settings.
- A damaged `markers.json` has a copy with a name such as
  `markers.json.broken-1766600000000-0`.

Check your depths and your alarm after that. Empty settings have those of a fresh
Lookout, and not those of your boat.

## Opening a chart from the command line

Name one or more files after the program. A chart opens in the window that is open
already, or in a new one. On Linux, in the folder of Lookout:

```sh
./lookout ~/charts/ALL_ENCs.zip
```

A plugin file, `.lkplug`, works in the same way. Lookout asks you before it installs it.

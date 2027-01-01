---
id: building
title: Building Lookout
sidebar_position: 2
---

# Building Lookout

You need **Zig 0.17.0** and the source. Zig gets all other parts for you, at the
commits that the source names.

```sh
git clone https://github.com/beetlebugorg/lookout-marine
cd lookout-marine
```

Get Zig from [ziglang.org](https://ziglang.org/download/) and put its folder on your
`PATH`. Another version of Zig does not build this source.

## Building on Linux

These steps are for Ubuntu 24.04 and for Debian 13.

1. Install the libraries and the compiler for shaders:

   ```sh
   sudo apt install libvulkan-dev libpng-dev libwebp-dev glslc mesa-vulkan-drivers
   ```

2. Build the core:

   ```sh
   zig build lib -Doptimize=fast
   ```

   The first time takes some minutes, with nothing on the screen for most of it.

3. Build the app:

   ```sh
   cd ztk
   zig build
   ```

   This takes less than a minute.

4. Start it with a chart of Annapolis, which came with the source of tile57:

   ```sh
   zig-out/bin/lookout $(find ../zig-pkg -name US5MD1MC.000 | head -1)
   ```

Lookout makes the cell into a chart first, and then opens it. With no file it offers
free charts from NOAA.

The app uses Wayland, and X11 when there is no Wayland. It needs a Vulkan driver. The
software driver of Mesa is enough to try it, and it is slow.

## Building on a Mac

The script builds everything and starts the app. It gets Zig 0.17.0 for you. The first
time takes about 15 minutes.

```sh
xcode-select --install
sh scripts/try-on-a-mac.sh mac
```

With no chart of your own, Lookout offers free ones from NOAA. Or give the script a chart
as its last word: a prepared one (`.pmtiles`), a cell (`.000`), or a zip from NOAA. After
the first build, a chart of Annapolis is there too:

```sh
sh scripts/try-on-a-mac.sh mac $(find zig-pkg -name US5MD1MC.000 | head -1)
```

The same line starts Lookout again later, after a short build. For an app to put into the
folder Applications, make the package. It needs a Mac with Apple silicon. It takes the
Zig that the script above got, or the one on your `PATH`, and it writes
`LookoutMarine-1.0.0-mine-macos-arm64.dmg`:

```sh
sh scripts/package-mac.sh 1.0.0-mine
```

An app that you build runs on your own Mac only. Apple has not checked it, so another Mac
does not open it.

## Building for an iPhone or an iPad

You need a Mac with Xcode and its iOS platform.

```sh
sh scripts/try-on-a-mac.sh iphone                  # in the simulator
DEVICE="My iPhone" sh scripts/try-on-a-mac.sh iphone   # on your own device
```

For your own device, the keychain must have your Apple identity. Xcode must have a
profile for the device. The app takes the place of an older Lookout on the device.

`scripts/package-iphone.sh` can also make `LookoutMarine.ipa`, the file that App Store
Connect takes. It needs an identity "Apple Distribution" and a profile for App Store
Connect. `BUILD` must be larger with each upload. The script sends nothing to Apple.

```sh
IPA=1 DEVICE=1 VERSION=1.0.0 BUILD=1 IDENTITY="Apple Distribution: ..." \
  PROFILE=FILE.mobileprovision sh scripts/package-iphone.sh
```

## Building on Windows

You need Windows 10 or later on x64, and Git Bash.

```sh
sh scripts/package-windows.sh 1.0.0
```

The script writes `LookoutMarine-1.0.0-windows-x64.zip`. Unpack it and start
`LookoutMarine.exe`.

## Making a package for Linux

```sh
scripts/package-linux.sh 1.0.0
```

It writes a `.deb` and a `.tar.gz` for the kind of processor that you build on: x86-64,
or arm64 on a Raspberry Pi. The packages run with Debian 12 and later.

## Choosing how fast the build is

| Option | What you get | When |
|---|---|---|
| `-Doptimize=debug`, or none | A short build, slow code, all checks | You work on this part |
| `-Doptimize=safe` | A long build, fast code, all checks | You use the app each day |
| `-Doptimize=fast` | A long build, the fastest code, no checks | The core, a release, or a measurement |

The core draws the chart, so build it with `fast` also while you work on the app. These
times are from a computer with four cores:

| Build | Time |
|---|---|
| The core with `fast` | 4 minutes |
| The app with no option | 40 seconds |
| The app with `safe` | 13 minutes, and 7 GB of memory |

A build after a change does again only what the change touches.

## Using a store of charts

A build of your own gets free charts from NOAA. The packages of Lookout get copies of
them from the store at `charts.beetlebug.org`, with a signed list:
`scripts/chart-store.sh` has its address and its key. To use a store in your own build,
give the build of the core all of this:

| Option | What it is |
|---|---|
| `-Dchart-store=https://charts.example` | The address of the store, with no `/` at the end |
| `-Dchart-store-root=KEY` | The public root key of the store, 64 letters `0-9` and `a-f` |
| `-Dchart-store-from=EPOCH.VERSION` | The oldest list that this build takes. You can leave it out |
| `-Dchart-store-test` | The key is for tests. Then the address can begin with `http://` |

Nothing else can change the address or the key: no setting, no plugin, and no file on the
device. An app with a test key says so on the page **Charts**, and it does not start as a
release. `ztk/test/core/store.sh` tests a store on your computer.

## Building with your own tile57 or charttable

Lookout always takes the commits that `build.zig.zon` names, also when a folder `tile57`
or `charttable` lies beside it. To try a change of your own in one of them, name its
folder:

```sh
zig build lib -Doptimize=fast --fork=../tile57
```

The build prints the folder and its commit. After a change that draws a symbol in another
way, delete Lookout's folder for symbols in the cache, as it keeps the old ones.

## Running the tests

| Command | What it tests | What it needs |
|---|---|---|
| `zig build test` in the root | The core | A Vulkan driver |
| `zig build test` in `ztk/` | The commands and the threads, with a stand-in for the core | Nothing more |
| `ztk test` in `ztk/` | Each screen, with a stand-in for the core | The program `ztk` |
| `ZTK_HEADLESS=1 zig-out/bin/lookout test/core/chart.tcl` in `ztk/` | The app and the real core together | The app |

None of them needs a display. The program `ztk` runs the tests of the screens. Build it
from the commit that Lookout uses:

```sh
cd ztk/zig-pkg/ztk-*/
zig build -Doptimize=debug --prefix ~/ztk
cd ../..
~/ztk/bin/ztk test --allow thread,file,channels,package
```

This `ztk` builds in 4 minutes. With it all screens take 9 minutes, so give it the one
file that you work on, such as `test/app/chart.test`. For all of them, build it with
`-Doptimize=safe`.

## Solving a failed build

| What you see | What to do |
|---|---|
| `the app needs the core` or a missing `liblookout_marine.a` | Build the core first: `zig build lib` in the root. |
| `The core in zig-out/lib is from other sources than these` | After a pull or a change of branch, build the core again: `zig build lib -Doptimize=fast` in the root. |
| `glslc` is not found | Install it. On Ubuntu it is the package `glslc`. |
| The build stops while it gets a package | Run `zig build --fetch=all` in the root and in `ztk/`, and build again. |
| The app reports that it has no Vulkan | Install `mesa-vulkan-drivers`, or the driver of your GPU. |
| The boat data is empty, and Settings has no page for ships | The plugins are not there. `app/guests` must be beside the scripts of the app. |

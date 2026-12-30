# Third party notices

Lookout Marine is MIT licensed. Refer to [LICENSE](LICENSE). The app carries the
components below, each under its own terms.

This file is written from
[vendor/licenses/licenses.json](vendor/licenses/licenses.json), which carries the
full text of every license and is what the app's Licenses screen reads. A change
to one belongs in the other.

"Ships on" names the systems. In the list, the app in [ztk/](ztk/) has the names
`ztk-linux`, `ztk-macos`, `ztk-windows`, `ztk-ios`, and `ztk-android`. `android` is the older app
in [android/](android/).

## Chart and rendering

### tile57

The S-57, S-101 and raster chart engine.

- License: MIT
- Commit: `5c2a8f183f2946bdc393122f22097857b93d7429`
- Copyright: © 2026 Jeremy Collins
- Pinned in: `build.zig.zon`
- Upstream: <https://github.com/beetlebugorg/tile57>
- Ships on: Linux, macOS, Windows, iOS, Android

### charttable

Renders the chart.

- License: MIT
- Commit: `7db1076e6363ffb4414b0d63faed47ea568a85f5`
- Copyright: © 2026 Jeremy Collins
- Pinned in: `build.zig.zon`
- Upstream: <https://github.com/beetlebugorg/charttable>
- Ships on: Linux, macOS, Windows, iOS, Android

### IHO S-101 Portrayal Catalogue

The portrayal rules: which symbol, which color, which text, at which scale.

- License: Not resolved
- Commit: `62f7773a5641fb22ad88e5508a58d668ad2a7b98`
- Copyright: International Hydrographic Organization
- Pinned in: `tile57's build.zig.zon`
- Upstream: <https://github.com/iho-ohi/S-101_Portrayal-Catalogue>
- Ships on: Linux, macOS, Windows, iOS, Android

No license stated. IHO publications are subject to the IHO's own terms.

## Images and data

### stb_image

Reads the PNG and JPEG files a chart carries.

- License: MIT or the Unlicense, at your option
- Version: 2.30
- Copyright: © 2017 Sean Barrett
- Pinned in: `vendor/stb/stb_image.h`
- Upstream: <https://github.com/nothings/stb>
- Ships on: Linux, macOS, Windows, iOS, Android

### GSHHG coastline

The world coastline baked into the basemap.

- License: GNU Lesser General Public License
- Copyright: © Paul Wessel (SOEST, University of Hawaii) and Walter H. F. Smith (NOAA Laboratory for Satellite Altimetry)
- Pinned in: `vendor/gshhg/coastline.geojson.gz`
- Upstream: <https://www.soest.hawaii.edu/pwessel/gshhg/>
- Ships on: Linux, macOS, Windows, iOS, Android

Upstream states no version. Text is LGPL 3 and the GPL 3 it incorporates. Cite as: Wessel, P., and W. H. F. Smith, A Global Self-consistent, Hierarchical, High-resolution Shoreline Database, J. Geophys. Res., 101(B4), 8741-8743, 1996.

### libwebp

Decodes the WebP tiles a chart link serves.

- License: BSD 3-Clause
- Version: 1.4.0
- Copyright: © 2010 Google Inc.
- Pinned in: `charttable's build.zig.zon`
- Upstream: <https://github.com/webmproject/libwebp>
- Ships on: Linux, macOS, Windows, iOS, Android

### libpng

Reads interlaced and 16-bit PNGs.

- License: PNG Reference Library License version 2
- Version: 1.6.59
- Copyright: © 1995-2026 The PNG Reference Library Authors
- Pinned in: `charttable's build.zig.zon`
- Upstream: <https://github.com/pnggroup/libpng>
- Ships on: Linux, macOS, Windows, iOS, Android

### zlib

Deflate compression.

- License: zlib License
- Version: 1.3.1
- Copyright: © 1995-2024 Jean-loup Gailly and Mark Adler
- Pinned in: `charttable's build.zig.zon`
- Upstream: <https://github.com/madler/zlib>
- Ships on: Linux, macOS, Windows, iOS, Android

## Platform

### Vulkan headers

The Vulkan API headers the Linux and Android builds compile against.

- License: Apache 2.0
- Version: VK_HEADER_VERSION 350
- Copyright: © 2015-2026 The Khronos Group Inc.
- Pinned in: `vendor/vulkan/include/vulkan/vulkan_core.h`
- Upstream: <https://github.com/KhronosGroup/Vulkan-Headers>
- Ships on: Linux, Android

### Vulkan loader

Finds the graphics driver and dispatches every Vulkan call the chart draws with. The Linux build links the copy the system provides.

- License: Apache 2.0
- Version: the system copy
- Copyright: © The Khronos Group Inc., LunarG, Inc., Valve Corporation and the Vulkan-Loader contributors
- Pinned in: `build.zig`
- Upstream: <https://github.com/KhronosGroup/Vulkan-Loader>
- Ships on: Linux

## Images and data of the new app

### libjpeg-turbo

Decodes JPEG pictures in the windows of ztk.

- License: IJG, BSD 3-Clause, and zlib
- Version: 3.2.1
- Commit: `5b2e0e9269f1fff760d867be97b7ba5f79188227`
- Copyright: © The Independent JPEG Group, the libjpeg-turbo Project, and others
- Pinned in: `ztk's build.zig.zon`
- Upstream: <https://github.com/libjpeg-turbo/libjpeg-turbo>
- Ships on: Linux, macOS, Windows, iOS, Android

### libwebp in ztk

Decodes WebP pictures in the windows of ztk.

- License: BSD 3-Clause
- Version: 1.6.0
- Commit: `d7bc35d2a5df1e5dac63c07936acce0f8b20079b`
- Copyright: © 2010 Google Inc.
- Pinned in: `ztk's build.zig.zon`
- Upstream: <https://github.com/webmproject/libwebp>
- Ships on: Linux, macOS, Windows, iOS, Android

The text has the patent grant of Google too.

## Windows and controls

### ztk

The toolkit of the app: its windows, its controls, and its input.

- License: BSD 2-Clause
- Version: 1.0.0-beta.30
- Commit: `6ad6e6d92eeb249450572f33c6b3193d9c9f1349`
- Copyright: © 2026 Jeremy Collins
- Pinned in: `ztk/build.zig.zon`
- Upstream: <https://github.com/beetlebugorg/ztk>
- Ships on: Linux, macOS, Windows, iOS, Android

### ztcl

The language of the screens.

- License: BSD 2-Clause
- Version: 1.0.0-beta.30
- Commit: `8772aead9a14c0135e9232cdf425c2cc4d67062b`
- Copyright: © 2026 Jeremy Collins
- Pinned in: `ztk's build.zig.zon`
- Upstream: <https://github.com/beetlebugorg/ztcl>
- Ships on: Linux, macOS, Windows, iOS, Android

### Tcl encoding tables

The tables of the text encodings in ztcl.

- License: Tcl/Tk License
- Version: as in ztcl 1.0.0-beta.30
- Copyright: © Regents of the University of California, Sun Microsystems, Inc., Scriptics Corporation, ActiveState Corporation and others
- Pinned in: `ztcl's src/encdata.zig`
- Upstream: <https://www.tcl-lang.org>
- Ships on: Linux, macOS, Windows, iOS, Android

### Zig standard library

The base of ztk, ztcl, tile57, and the app.

- License: MIT
- Version: 0.17.0
- Copyright: © Zig contributors
- Pinned in: `ztk/build.zig.zon`
- Upstream: <https://ziglang.org>
- Ships on: Linux, macOS, Windows, iOS, Android

### musl

The math functions of ztcl and of the Zig standard library.

- License: MIT
- Version: as in ztcl 1.0.0-beta.30
- Copyright: © 2005-2020 Rich Felker and others
- Pinned in: `ztcl's src/libm/NOTICE`
- Upstream: <https://musl.libc.org>
- Ships on: Linux, macOS, Windows, iOS, Android

Some files come from the fdlibm of Sun Microsystems.

### Go

The reading of numbers in the Zig standard library.

- License: BSD 3-Clause
- Version: as in Zig 0.17.0
- Copyright: © 2009 The Go Authors
- Pinned in: the Zig standard library
- Upstream: <https://go.dev>
- Ships on: Linux, macOS, Windows, iOS, Android

### Arm Optimized Routines

Math functions in the Zig standard library.

- License: MIT, or Apache 2.0 with the LLVM exception
- Version: as in Zig 0.17.0
- Copyright: © 1999-2022 Arm Limited
- Pinned in: the Zig standard library
- Upstream: <https://github.com/ARM-software/optimized-routines>
- Ships on: Linux, macOS, Windows, iOS, Android

### libghostty-vt

The terminal widget of ztk, which the app does not show.

- License: MIT
- Version: 1.0.2
- Copyright: © 2024 Mitchell Hashimoto, Ghostty contributors
- Pinned in: `ztcl's build.zig.zon`
- Upstream: <https://github.com/ghostty-org/ghostty>
- Ships on: Linux, macOS, Windows, iOS, Android

### uucode

The Unicode tables of libghostty-vt.

- License: MIT
- Version: 0.2.0
- Copyright: © 2026 Jacob Sandlund
- Pinned in: `ghostty's build.zig.zon`
- Upstream: <https://github.com/jacobsandlund/uucode>
- Ships on: Linux, macOS, Windows, iOS, Android

### Unicode data

The case, the classes, and the forms of letters, and the pinyin of the keyboard of ztk.

- License: Unicode License V3
- Version: as in ztcl 1.0.0-beta.30
- Copyright: © 1991-2026 Unicode, Inc.
- Pinned in: `ztcl's src/ucd_case.zig`
- Upstream: <https://www.unicode.org>
- Ships on: Linux, macOS, Windows, iOS, Android

### Adobe font metrics and glyph list

The widths of the standard fonts of a PDF.

- License: Adobe terms, and BSD 3-Clause
- Version: as in ztcl 1.0.0-beta.30
- Copyright: © 1985-1997, 2002-2019 Adobe
- Pinned in: `ztcl's src/pdf/fontdata.zig`
- Upstream: <https://github.com/adobe-type-tools/agl-aglfn>
- Ships on: Linux, macOS, Windows, iOS, Android

### Chromium Embedded Framework headers

The interface to a web view, which the app does not show. The framework itself is not in the app.

- License: BSD 3-Clause
- Version: as in ztk 1.0.0-beta.30
- Copyright: © 2008-2020 Marshall A. Greenblatt, 2006-2009 Google Inc.
- Pinned in: `ztk's src/webview/`
- Upstream: <https://github.com/chromiumembedded/cef>
- Ships on: Linux, macOS

## Parts of the chart engine

### Lua

Runs the portrayal rules of the chart.

- License: MIT
- Version: 5.4.7
- Copyright: © 1994-2024 Lua.org, PUC-Rio
- Pinned in: `tile57's vendor/lua/`
- Upstream: <https://www.lua.org>
- Ships on: Linux, macOS, Windows, iOS, Android

### libtess2

Cuts the areas of the chart into triangles.

- License: SGI Free Software License B 2.0
- Version: 1.0.3
- Copyright: © Silicon Graphics, Inc.
- Pinned in: `tile57's vendor/libtess2/`
- Upstream: <https://github.com/memononen/libtess2>
- Ships on: Linux, macOS, Windows, iOS, Android

### nanosvg

Draws the symbols of the chart.

- License: zlib
- Version: 2013-14
- Copyright: © 2013-14 Mikko Mononen
- Pinned in: `tile57's vendor/nanosvg/`
- Upstream: <https://github.com/memononen/nanosvg>
- Ships on: Linux, macOS, Windows, iOS, Android

### SQLite

Reads raster charts in MBTiles files.

- License: Public domain
- Version: 3.50.4
- Copyright: None: the authors gave it to the public domain
- Pinned in: `tile57's vendor/sqlite/`
- Upstream: <https://sqlite.org>
- Ships on: Linux, macOS, Windows, iOS, Android

### stb_image_write and stb_truetype

Write the pictures of the symbols, and draw the letters of the chart.

- License: MIT or public domain
- Version: 1.16 and 1.26
- Copyright: © 2017 Sean Barrett
- Pinned in: `tile57's vendor/stb/`
- Upstream: <https://github.com/nothings/stb>
- Ships on: Linux, macOS, Windows, iOS, Android

### polylabel

Finds the place of a symbol in an area.

- License: ISC
- Version: as in the pinned tile57
- Copyright: © 2016 Mapbox
- Pinned in: `tile57's src/s57/s57.zig`
- Upstream: <https://github.com/mapbox/polylabel>
- Ships on: Linux, macOS, Windows, iOS, Android

### Noto Sans

The letters on the chart.

- License: SIL Open Font License 1.1
- Version: 2.015 (Regular), 2.000 (Bold, Italic)
- Copyright: © 2022 The Noto Project Authors, 2015 Google Inc.
- Pinned in: `tile57's vendor/fonts/`
- Upstream: <https://github.com/notofonts/latin-greek-cyrillic>
- Ships on: Linux, macOS, Windows, iOS, Android

## Fonts

### Inter

The font of the app where the system has none.

- License: SIL Open Font License 1.1
- Version: 4.1
- Copyright: © 2016 The Inter Project Authors
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/rsms/inter>
- Ships on: Linux, macOS, Windows, iOS, Android

### Noto Symbols

Signs in the texts of the app that Inter lacks.

- License: SIL Open Font License 1.1
- Version: as in ztk 1.0.0-beta.30
- Copyright: © 2022 The Noto Project Authors
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/notofonts/symbols>
- Ships on: Linux, macOS, Windows, iOS, Android

### JetBrains Mono

The font for text of one width.

- License: SIL Open Font License 1.1
- Version: 2.304
- Copyright: © 2020 The JetBrains Mono Project Authors
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/JetBrains/JetBrainsMono>
- Ships on: Linux, macOS, Windows, iOS, Android

### Noto Symbols

The font for signs that the other fonts lack.

- License: SIL Open Font License 1.1
- Version: as in ztk 1.0.0-beta.30
- Copyright: © 2022 The Noto Project Authors
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/notofonts/symbols>
- Ships on: Linux, macOS, Windows, iOS, Android

### Liberation

The fonts of the older themes of ztk.

- License: SIL Open Font License 1.1
- Version: 2.1.5
- Copyright: © 2010 Google Corporation, 2012 Red Hat, Inc.
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/liberationfonts/liberation-fonts>
- Ships on: Linux, macOS, Windows, iOS, Android

### Press Start 2P

The font of the theme Pixel of ztk.

- License: SIL Open Font License 1.1
- Version: as in ztk 1.0.0-beta.30
- Copyright: © 2012 The Press Start 2P Project Authors
- Pinned in: `ztk's assets/fonts/`
- Upstream: <https://github.com/google/fonts/tree/main/ofl/pressstart2p>
- Ships on: Linux, macOS, Windows, iOS, Android

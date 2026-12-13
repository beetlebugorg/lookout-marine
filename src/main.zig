//! lookout demo: open a baked tile57 chart and render snapshots via Metal.
//!   lookout <chart.pmtiles> [--png OUT] [--lon L --lat L --zoom Z]
//! Renders day + night PNGs (night proves palette swap needs no
//! re-tessellation) and a zoomed frame, then exits. The interactive host is
//! the macOS app (apple/) — the demo is the headless render/parity tool.
const std = @import("std");

/// glibc places static TLS inside each thread's stack, and std's default
/// 256 KB per-thread signal stack is static TLS.
pub const std_options: std.Options = .{ .signal_stack_size = 128 * 1024 };
const cc = @import("c.zig").c;
const lk = @import("root.zig");
const library = lk.library;
const gpuTicksUs = @import("clock.zig").ticksUs;
const clock = @import("clock.zig");

const DEFAULT_CHART = "/home/claude/.cache/chartplotter/NOAA/tiles/d5/US5MD1MC.pmtiles";

const USAGE =
    \\lookout — render a baked tile57 chart to PNG snapshots (Metal, headless)
    \\
    \\usage: lookout <chart.pmtiles> [options]
    \\
    \\  <chart.pmtiles>   a baked tile57 PMTiles archive (or a directory of them)
    \\  --width W --height H   render size in pixels (default 1600x1200)
    \\  --png OUT         day PNG output path (default lookout.png)
    \\  --lon L --lat L --zoom Z   explicit view center + zoom (else fit the cell)
    \\  --mariner K=V[,K=V]   set mariner fields by name (e.g. data_quality=1)
    \\  --raster FILE     a picture chart (.mbtiles) under the chart; repeatable
    \\  --scan PATH       report what a folder or .zip holds, then exit
    \\  --bake-rasters IN OUT   prepare a folder of BSB/KAP sheets, then exit
    \\  -h, --help        this help
    \\
    \\Writes lookout.png (day), lookout-night.png (palette swap, no
    \\re-tessellation) and lookout-zoom.png (MVP zoom, no re-tessellation),
    \\then exits. The interactive host is the macOS app (apple/).
    \\
;

fn fileExists(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// Drive tile57_bake_rasters over a folder of BSB/KAP sheets, exactly as the
/// shells do. Isolates the C ABI from the app around it.
fn bakeRasters(alloc: std.mem.Allocator, in_dir: []const u8, out_dir: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    var s = try lk.scanCharts(alloc, io, in_dir);
    defer s.deinit();
    var ins: std.ArrayList([:0]const u8) = .empty;
    defer ins.deinit(alloc);
    var outs: std.ArrayList([:0]const u8) = .empty;
    defer outs.deinit(alloc);
    try std.Io.Dir.cwd().createDirPath(io, out_dir);
    for (s.raster) |r| {
        if (r.kind != .raster_source) continue;
        const stem = std.fs.path.stem(library.baseName(r.path));
        try ins.append(alloc, r.path);
        try outs.append(alloc, try std.fmt.allocPrintSentinel(alloc, "{s}/{s}.pmtiles", .{ out_dir, stem }, 0));
    }
    std.debug.print("baking {d} sheet(s)\n", .{ins.items.len});
    const in_ptrs = try alloc.alloc([*:0]const u8, ins.items.len);
    defer alloc.free(in_ptrs);
    const out_ptrs = try alloc.alloc([*:0]const u8, outs.items.len);
    defer alloc.free(out_ptrs);
    for (ins.items, 0..) |p, k| in_ptrs[k] = p.ptr;
    for (outs.items, 0..) |p, k| out_ptrs[k] = p.ptr;

    // Names the sheet it is about to read. A sheet that kills the process
    // leaves its name as the last line, which is how the 0-based palette was
    // found among 968 of them.
    const L = struct {
        var names: []const [:0]const u8 = &.{};
        fn progress(_: ?*anyopaque, done: u32, total: u32) callconv(.c) bool {
            if (done < names.len) std.debug.print("  {d}/{d} {s}\n", .{ done, total, library.baseName(names[done]) });
            return true;
        }
    };
    L.names = ins.items;

    var baked: u32 = 0;
    var err: cc.tile57_error = undefined;
    var workers: u32 = @intCast(@max(1, std.Thread.getCpuCount() catch 4));
    if (std.c.getenv("LOOKOUT_WORKERS")) |w| {
        workers = std.fmt.parseInt(u32, std.mem.span(w), 10) catch workers;
    }
    const st = cc.tile57_bake_rasters(in_ptrs.ptr, out_ptrs.ptr, in_ptrs.len, workers, L.progress, null, null, &baked, &err);
    std.debug.print("status {d}, baked {d} of {d}, workers {d}\n", .{ st, baked, in_ptrs.len, workers });
}

/// Print what a folder holds, the way a shell's Add Charts panel reads it.
/// It is the scan behind lookout_scan_read, from the command line.
fn scanReport(alloc: std.mem.Allocator, path: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    const t0 = clock.ticksMs();
    // A chart set is a folder or one .zip; the report is the same either way.
    var s = if (std.mem.endsWith(u8, path, ".zip"))
        try lk.scanZip(alloc, path)
    else
        try lk.scanCharts(alloc, io, path);
    defer s.deinit();
    const ms = clock.ticksMs() - t0;

    var bands = @as([7]usize, @splat(0));
    var sources: usize = 0;
    for (s.cells) |c| {
        if (c.band <= 6) bands[c.band] += 1;
        if (c.kind == .source) sources += 1;
    }
    if (s.producer) |p| {
        std.debug.print("{s}\n  {d} charts from {s} in {d} ms\n", .{ s.root, s.cells.len, &p, ms });
    } else {
        std.debug.print("{s}\n  {d} charts in {d} ms\n", .{ s.root, s.cells.len, ms });
    }
    for (bands[1..], 1..) |n, b| {
        if (n == 0) continue;
        std.debug.print("    band {d} {s:<9} {d:>5}\n", .{ b, library.bandName(@intCast(b)), n });
    }
    std.debug.print(
        "  {d:.1} GB   {d} to bake, {d} update files, {d} other files, {d} refused\n",
        .{
            @as(f64, @floatFromInt(s.totalBytes())) / (1024.0 * 1024.0 * 1024.0),
            sources,
            s.updates,
            s.other,
            s.refused,
        },
    );
    if (s.raster.len > 0) {
        std.debug.print("  {d} picture chart(s), for the raster chart list:\n", .{s.raster.len});
        for (s.raster) |r| std.debug.print("    {s}\n", .{library.baseName(r.path)});
    }
}

fn isDir(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    var d = std.Io.Dir.cwd().openDir(io, path, .{}) catch return false;
    d.close(io);
    return true;
}

// Enumerate baked archives under a directory (host glue — tile57 composes the
// paths we hand it; it does the mmap + ownership partition).
fn scanPmtiles(alloc: std.mem.Allocator, dir: []const u8) ![][:0]const u8 {
    const io = std.Io.Threaded.global_single_threaded.io();
    var d = try std.Io.Dir.cwd().openDir(io, dir, .{ .iterate = true });
    defer d.close(io);
    var w = try d.walk(alloc);
    defer w.deinit();
    var list: std.ArrayList([:0]const u8) = .empty;
    errdefer {
        for (list.items) |p| alloc.free(p);
        list.deinit(alloc);
    }
    while (try w.next(io)) |e| {
        if (e.kind == .directory or !std.mem.endsWith(u8, e.basename, ".pmtiles")) continue;
        try list.append(alloc, try std.fs.path.joinZ(alloc, &.{ dir, e.path }));
    }
    return list.toOwnedSlice(alloc);
}

// Open a single baked chart, or compose a directory of them.
fn openTarget(alloc: std.mem.Allocator, path: [:0]const u8, opts: lk.OpenOptions) !*lk.Lookout {
    if (isDir(path)) {
        const paths = try scanPmtiles(alloc, path);
        defer {
            for (paths) |p| alloc.free(p);
            alloc.free(paths);
        }
        if (paths.len == 0) return error.NoBakedCharts;
        std.debug.print("composing {d} charts from {s}\n", .{ paths.len, path });
        return lk.Lookout.openCharts(alloc, paths, opts);
    }
    return lk.Lookout.open(alloc, path, opts);
}

pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var chart_path: ?[:0]const u8 = null;
    var png_out: []const u8 = "lookout.png";
    var lon: ?f64 = null;
    var lat: ?f64 = null;
    var zoom: ?f64 = null;
    var width: u32 = 1600;
    var height: u32 = 1200;
    // --safety N: set the mariner's safety contour before the first build —
    // the depth-band verification hook (bands must move when it does).
    var safety: ?f64 = null;
    // --mariner k=v[,k=v]: set any mariner field by name before the first
    // build — the switch-verification hook (a toggle must change the render).
    var mariner_kv: ?[]const u8 = null;
    // --raster PATH: a picture chart the mariner supplied, drawn under the
    // vector chart. Repeatable — several files group into sets by provider.
    var rasters: std.ArrayList([:0]const u8) = .empty;
    defer rasters.deinit(alloc);
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-h") or std.mem.eql(u8, a, "--help")) {
            std.debug.print("{s}", .{USAGE});
            return;
        } else if (std.mem.eql(u8, a, "--png") and i + 1 < args.len) {
            i += 1;
            png_out = args[i];
        } else if (std.mem.eql(u8, a, "--lon") and i + 1 < args.len) {
            i += 1;
            lon = try std.fmt.parseFloat(f64, args[i]);
        } else if (std.mem.eql(u8, a, "--lat") and i + 1 < args.len) {
            i += 1;
            lat = try std.fmt.parseFloat(f64, args[i]);
        } else if (std.mem.eql(u8, a, "--zoom") and i + 1 < args.len) {
            i += 1;
            zoom = try std.fmt.parseFloat(f64, args[i]);
        } else if (std.mem.eql(u8, a, "--width") and i + 1 < args.len) {
            i += 1;
            width = try std.fmt.parseInt(u32, args[i], 10);
        } else if (std.mem.eql(u8, a, "--height") and i + 1 < args.len) {
            i += 1;
            height = try std.fmt.parseInt(u32, args[i], 10);
        } else if (std.mem.eql(u8, a, "--safety") and i + 1 < args.len) {
            i += 1;
            safety = std.fmt.parseFloat(f64, args[i]) catch null;
        } else if (std.mem.eql(u8, a, "--mariner") and i + 1 < args.len) {
            i += 1;
            mariner_kv = args[i];
        } else if (std.mem.eql(u8, a, "--raster") and i + 1 < args.len) {
            i += 1;
            try rasters.append(alloc, args[i][0.. :0]);
        } else if (std.mem.eql(u8, a, "--bake-rasters") and i + 2 < args.len) {
            i += 2;
            return bakeRasters(alloc, args[i - 1], args[i]);
        } else if (std.mem.eql(u8, a, "--scan") and i + 1 < args.len) {
            i += 1;
            return scanReport(alloc, args[i]);
        } else if (a[0] != '-') {
            chart_path = args[i][0.. :0];
        }
    }

    // Resolve the chart: the positional arg, else the built-in default if it
    // happens to exist on this machine.
    const chart = chart_path orelse blk: {
        if (fileExists(DEFAULT_CHART)) break :blk @as([:0]const u8, DEFAULT_CHART);
        std.debug.print("error: no chart given.\n\n{s}", .{USAGE});
        return error.NoChart;
    };

    const l = openTarget(alloc, chart, .{ .want_window = false, .width = width, .height = height }) catch {
        std.debug.print("error: could not open chart(s) '{s}'.\n", .{chart});
        return error.ChartOpenFailed;
    };
    defer l.close();

    for (rasters.items) |rp| {
        if (l.addRaster(rp)) {
            std.debug.print("raster: {s}\n", .{rp});
        } else {
            std.debug.print("raster: FAILED {s}\n", .{rp});
        }
    }

    const v = if (lon != null and lat != null and zoom != null)
        lk.View{ .lon = lon.?, .lat = lat.?, .zoom = zoom.? }
    else
        l.fitChart();
    std.debug.print("view: lon={d:.5} lat={d:.5} zoom={d:.2}\n", .{ v.lon, v.lat, v.zoom });
    l.setView(v);
    if (safety) |sc| {
        var m = l.getMariner();
        m.safety_contour = sc;
        l.setMariner(m);
        std.debug.print("safety contour = {d}\n", .{sc});
    }
    if (mariner_kv) |spec| {
        var m = l.getMariner();
        var it = std.mem.splitScalar(u8, spec, ',');
        while (it.next()) |pair| {
            const eq = std.mem.indexOfScalar(u8, pair, '=') orelse continue;
            const key = pair[0..eq];
            const val = pair[eq + 1 ..];
            var hit = false;
            inline for (comptime fieldList(@TypeOf(m))) |f| {
                if (std.mem.eql(u8, f.name, key)) {
                    switch (@typeInfo(f.type)) {
                        .bool => @field(m, f.name) = val.len > 0 and (val[0] == '1' or val[0] == 't'),
                        .int => @field(m, f.name) = std.fmt.parseInt(f.type, val, 10) catch @field(m, f.name),
                        .float => @field(m, f.name) = std.fmt.parseFloat(f.type, val) catch @field(m, f.name),
                        else => {},
                    }
                    hit = true;
                }
            }
            std.debug.print("mariner: {s} = {s}{s}\n", .{ key, val, if (hit) "" else " (UNKNOWN FIELD)" });
        }
        l.setMariner(m);
    }

    // --zoomscan: at the FIXED center, build every half-zoom from 4 to 14 and
    // report whether the CENTER of the render is chart or NODATA. The center
    // pixel is the same geo point at every zoom, so a point that reads chart
    // at one zoom and NODATA at a deeper one — while chart again deeper still —
    // is ground that vanishes when it shouldn't, caught without a device or an
    // eyeball. (NODATA = the clear colour; sampled as a 5x5 majority.)
    for (args) |a2| {
        if (std.mem.eql(u8, a2, "--zoomscan")) {
            const px_n: usize = @as(usize, l.ct.width()) * l.ct.height() * 4;
            const buf = try alloc.alloc(u8, px_n);
            defer alloc.free(buf);
            var zz: f64 = 4.0;
            while (zz <= 14.01) : (zz += 0.5) {
                l.setView(.{ .lon = v.lon, .lat = v.lat, .zoom = zz });
                try l.snapshotRgba(buf);
                var nodata_ct: u32 = 0;
                const cx = l.ct.width() / 2;
                const cy = l.ct.height() / 2;
                var dy: i32 = -2;
                while (dy <= 2) : (dy += 1) {
                    var dx: i32 = -2;
                    while (dx <= 2) : (dx += 1) {
                        const xx: usize = @intCast(@as(i32, @intCast(cx)) + dx);
                        const yy: usize = @intCast(@as(i32, @intCast(cy)) + dy);
                        const o = (yy * l.ct.width() + xx) * 4;
                        const r = buf[o];
                        const g = buf[o + 1];
                        const b = buf[o + 2];
                        // NODATA day palette ~ (147,174,187)
                        if (@abs(@as(i32, r) - 147) < 4 and @abs(@as(i32, g) - 174) < 4 and @abs(@as(i32, b) - 187) < 4) nodata_ct += 1;
                    }
                }
                std.debug.print("zoomscan z={d:.1} {s}\n", .{ zz, if (nodata_ct >= 13) "NODATA" else "chart" });
            }
            return;
        }
    }

    // --zoomout: the "rebuilding charts" spin repro. Settle at the requested
    // view, fire a burst of wheel notches outward (the shell's wheel step is
    // notches * 0.25), then pump the frame loop the way a shell does —
    // tickAnim + update — and say whether the map ever settles. Run with
    // CT_MAP_TRACE=1 to see which flag re-raises the work each update.
    for (args) |a2| {
        if (std.mem.eql(u8, a2, "--zoomout")) {
            try l.build();
            std.debug.print("zoomout: settled at z={d:.2}, firing 16 notches out\n", .{v.zoom});
            const cx = @as(f32, @floatFromInt(l.ct.width())) * 0.5;
            const cy = @as(f32, @floatFromInt(l.ct.height())) * 0.5;
            const dt = 1.0 / 30.0; // the VM's WARP frame cadence
            var fired: usize = 0;
            var it: usize = 0;
            var settled_at: ?usize = null;
            while (it < 900) : (it += 1) { // 30 s of frames
                // A fast wheel spin ACROSS frames, the way a shell delivers
                // it: two notches every third frame while builds are already
                // in flight, not one burst before the first tick.
                if (fired < 16 and it % 3 == 0) {
                    l.zoomAtLogical(-0.5, cx, cy);
                    fired += 2;
                }
                l.tickAnim(dt);
                l.ct.update();
                @import("lock.zig").sleepMs(33); // real frame pacing: builds run in wall time
                const idle_now = l.ct.idle() and !l.animating();
                if (idle_now and settled_at == null) settled_at = it;
                if (!idle_now) settled_at = null;
                // Settled and STAYED settled for a second: done.
                if (settled_at != null and it - settled_at.? > 30) break;
                if (it % 60 == 0) std.debug.print(
                    "zoomout: t={d:.1}s idle={} anim={} building={} rebuilds={d}\n",
                    .{ @as(f64, @floatFromInt(it)) * dt, l.ct.idle(), l.animating(), l.ct.m.building, l.ct.m.rebuilds },
                );
            }
            if (settled_at) |s| {
                std.debug.print("zoomout: SETTLED after {d:.1}s, {d} rebuilds total\n", .{ @as(f64, @floatFromInt(s)) * dt, l.ct.m.rebuilds });
            } else {
                const m = &l.ct.m;
                std.debug.print("zoomout: NEVER SETTLED after 30s — the spin. {d} rebuilds\n", .{m.rebuilds});
                std.debug.print(
                    "zoomout:   building={} dirty={} partial={} animating={} needsRebuild={} pendingWanted={d} tilesBusy={}\n",
                    .{ m.building, m.dirty, m.partial, m.cam.animating(), m.needsRebuild(), m.pendingWanted(), l.ct.tiles.busy() },
                );
                std.debug.print("zoomout:   camZoom={d:.3} buildZoom={d:.3} covZoom={d:.3}\n", .{ m.cam.zoom, m.buildZoom(), m.cov_zoom });
            }
            return;
        }
    }

    // --tour: a long pan+zoom SESSION in one process — hop the camera along
    // the coast at several zooms per stop, building every view. The leak
    // detector: run it and watch the process RSS; a healthy engine plateaus.
    for (args) |a2| {
        if (std.mem.eql(u8, a2, "--tour")) {
            const stops = [_][2]f64{
                .{ -83.1, 45.6 },  .{ -82.5, 44.0 },  .{ -79.5, 43.3 },  .{ -76.3, 39.0 },
                .{ -76.0, 37.0 },  .{ -75.5, 35.2 },  .{ -79.9, 32.7 },  .{ -81.4, 30.4 },
                .{ -80.1, 25.8 },  .{ -82.5, 27.8 },  .{ -88.0, 30.3 },  .{ -90.1, 29.1 },
                .{ -93.3, 29.8 },  .{ -95.0, 29.3 },  .{ -122.4, 37.8 }, .{ -123.0, 44.6 },
                .{ -122.3, 47.6 }, .{ -149.9, 61.2 }, .{ -157.9, 21.3 }, .{ -70.9, 42.3 },
            };
            var round: usize = 0;
            while (round < 3) : (round += 1) {
                for (stops) |st| {
                    var zz: f64 = 5.0;
                    while (zz <= 13.0) : (zz += 2.0) { // zoom IN...
                        l.setView(.{ .lon = st[0], .lat = st[1], .zoom = zz });
                        try l.build();
                    }
                    while (zz >= 5.0) : (zz -= 2.0) { // ...and back OUT
                        l.setView(.{ .lon = st[0], .lat = st[1], .zoom = zz });
                        try l.build();
                    }
                }
                std.debug.print("tour round {d} done\n", .{round + 1});
            }
            return;
        }
    }

    // --sweep: drive a zoom SESSION (many sequential builds through the
    // engine's per-tile geometry cache, like a real pinch), then land on the
    // requested view and snapshot. Repros cache-assembly bugs a single build
    // never sees.
    for (args) |a2| {
        if (std.mem.eql(u8, a2, "--sweep")) {
            var zz: f64 = v.zoom + 4.5;
            while (zz > v.zoom - 2.0) : (zz -= 0.31) {
                l.setView(.{ .lon = v.lon, .lat = v.lat, .zoom = zz });
                try l.build();
            }
            l.setView(v);
            break;
        }
    }

    // --bench: render the settled scene offscreen 60 times and report per-frame
    // cost. Offscreen serializes CPU encode + GPU + readback per frame, so this
    // is an upper bound on frame cost, comparable across encoder changes.
    for (args) |a2| {
        if (std.mem.eql(u8, a2, "--bench")) {
            const px_n: usize = @as(usize, l.ct.width()) * l.ct.height() * 4;
            const buf = try alloc.alloc(u8, px_n);
            defer alloc.free(buf);
            try l.snapshotRgba(buf); // build + warm
            const t0 = gpuTicksUs();
            var fi: usize = 0;
            while (fi < 60) : (fi += 1) try l.snapshotRgba(buf);
            const dt = gpuTicksUs() - t0;
            std.debug.print("bench: {d:.2} ms/frame over 60 offscreen frames\n", .{@as(f64, @floatFromInt(dt)) / 1000.0 / 60.0});
            return;
        }
    }

    // day (first render lazily builds the scene)
    try l.snapshotPng(png_out);
    std.debug.print("wrote {s} (day)\n", .{png_out});
    // night — set the mariner scheme; a palette swap only, NO re-tessellation
    var m = l.getMariner();
    m.scheme = cc.TILE57_SCHEME_NIGHT;
    l.setMariner(m);
    try l.snapshotPng("lookout-night.png");
    std.debug.print("wrote lookout-night.png (night, no re-tessellation)\n", .{});
    // camera demo: zoom 2 levels via the MVP only, no rebuild
    m.scheme = cc.TILE57_SCHEME_DAY;
    l.setMariner(m);
    l.zoomAt(2.0, @as(f32, @floatFromInt(l.ct.width())) * 0.5, @as(f32, @floatFromInt(l.ct.height())) * 0.5);
    try l.snapshotPng("lookout-zoom.png");
    std.debug.print("wrote lookout-zoom.png (zoomed via MVP only, no re-tessellation)\n", .{});
    std.debug.print("MSAA: {s}\n", .{if (l.ct.g) |g| (if (g.msaa_used) "4x" else "off (unsupported)") else "no surface"});
}

/// The fields of a struct as one list, for an inline loop.
fn fieldList(comptime T: type) [@typeInfo(T).@"struct".field_names.len]FieldItem {
    const info = @typeInfo(T).@"struct";
    var out: [info.field_names.len]FieldItem = undefined;
    for (&out, info.field_names, info.field_types, info.field_attrs) |*o, fname, ftype, fattrs| o.* = .{ .name = fname, .type = ftype, .attrs = fattrs };
    return out;
}
const FieldItem = struct {
    name: [:0]const u8,
    type: type,
    attrs: @import("std").builtin.Type.Struct.FieldAttributes,
    pub fn defaultValue(comptime f: FieldItem) ?f.type {
        return f.attrs.defaultValue(f.type);
    }
};

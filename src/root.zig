//! lookout-core: a chart-rendering widget. Open a baked tile57 chart, drive the
//! view (pan/zoom/rotate), set the full S-52 mariner state, and render — to a
//! window or offscreen. Tiles, tessellation and the GPU belong to charttable,
//! which this drives through src/ct/: you set state and render, and it rebuilds
//! only what it must.
//!
//! The API is deliberately small and orthogonal so a chartplotter (boat marker,
//! routes, tap-to-identify) can be built on top:
//!   open/close · fitChart/setView/view/resize · pan/zoom/screen<->geo ·
//!   getMariner/setMariner (ALL S-52 settings) · render/snapshot · pick.
//!
//! WHAT LIVES WHERE. Everything the mariner reads out of the chart — the
//! library, picks, aux files, the marks, the plugin layer — is here. Everything
//! that reaches the screen is charttable's: the style decides the portrayal,
//! the tile sources feed it, and its camera is the one camera. This file holds
//! no scene and no GPU handle.
const std = @import("std");
const background = @import("background.zig");
const stackprobe = @import("stackprobe.zig");
const builtin = @import("builtin");
const cc = @import("c.zig").c;
const cthost = @import("ct/host.zig"); // the renderer, behind one struct
const ctsymbol = @import("ct/symbol.zig");
pub const SharedTexture = cthost.SharedTexture;
pub const SharedHandle = @import("charttable").gpu.SharedHandle;
pub const freeSharedHandle = cthost.freeSharedHandle;
const cstyle = @import("ct/style.zig");
const craster = @import("ct/raster.zig"); // the raster underlay's data half
const ctprovided = @import("ct/provided.zig");
const clinks = @import("chartlinks.zig"); // charts by link: resolve, serve, persist
const pics = @import("pictures.zig"); // pictures of charts, for a shell's chart list
pub const noaajob = @import("noaajob.zig"); // NOAA chart catalog and downloads
pub const encunpack = @import("encunpack.zig"); // an exchange set zip into an ENC_ROOT
const camera = @import("charttable").camera; // charttable's camera IS the camera
const pick_rules = @import("pick.zig"); // what a cursor pick reports, and in what order
pub const library = @import("library.zig"); // what a folder of charts holds
const png = @import("png.zig");
const Sprite = @import("charttable").sprite.Sprite;
const ctpng = @import("charttable").png; // the renderer's decoder, for the glyph sheet
const ctglyphs = @import("charttable").glyphs;
const ctscene = @import("charttable").scene;
const ov = @import("overlay.zig");
const waiting = @import("waiting.zig"); // where a chart is not ready yet
const undrawn = @import("undrawn.zig"); // where a chart is still being drawn
const marks = @import("markers.zig"); // the mariner's own marks on the water
const sourcelist = @import("sourcelist.zig"); // the sources of a folder, from the last look
const cachedir = @import("cachedir.zig"); // where files that can be made again live

pub const Mariner = cc.tile57_mariner;
pub const Scheme = cc.tile57_scheme;

/// The wasm plugin host. `-Dplugins=false` leaves it out.
const plugins_on = @import("build_options").plugins;
/// The hash of the engine in the package list, or a dot for a folder that `--fork` names.
const engine: []const u8 = @import("build_options").engine;
const plugin_read = @import("plugins");
const phost = if (plugins_on) @import("plugin/host.zig") else struct {};
/// It has no part of the plugins, so a build without them has it too.
const shallow = @import("plugin/broker/shallow.zig");
const clock = @import("clock.zig");
pub const settings = @import("settings.zig");
/// The bake, for the host test that drives it over a real archive, and the
/// NOAA prepare that runs it over real cells.
pub const chartsets = @import("chartsets.zig");
pub const noaa = @import("noaa.zig");
pub const bakejob = @import("bakejob.zig");
pub const bake_rules = @import("shell/bake.zig");
const zips = @import("zips.zig");
const filewatch = @import("filewatch.zig");
const extent = @import("shell/extent.zig"); // the box around all charts
const frame_rules = @import("shell/frame.zig"); // when the next frame is
const Glide = @import("shell/glide.zig").Glide; // the way to a new view
const palette = @import("shell/palette.zig"); // the colours the core adds

const MAX_SCHEMES = 3; // day / dusk / night

/// The palette's name in tile57's colortables JSON, and in the sprite-atlas
/// cache key.
fn schemeName(s: Scheme) []const u8 {
    return switch (s) {
        cc.TILE57_SCHEME_DUSK => "dusk",
        cc.TILE57_SCHEME_NIGHT => "night",
        else => "day",
    };
}

/// One S-52 colour from the palette the engine draws with, as RGBA in 0..1.
///
/// The colortables are baked into tile57 and keyed by token and scheme. A
/// shell that draws its own depth legend reads them here rather than typing
/// hex in, so the legend and the chart cannot drift apart. The tokens the core
/// adds (shell/palette.zig) are looked up first.
pub fn s52Color(token: []const u8, scheme: Scheme) ?[4]f32 {
    if (palette.color(token, schemeName(scheme))) |c| return c;
    const parsed = colorTables() orelse return null;
    const root = switch (parsed.value) {
        .object => |o| o,
        else => return null,
    };
    const table = switch (root.get(schemeName(scheme)) orelse return null) {
        .object => |o| o,
        else => return null,
    };
    const hex = switch (table.get(token) orelse return null) {
        .string => |v| v,
        else => return null,
    };
    return rgbaFromHex(hex);
}

/// The colortables, parsed on the first call and kept for the life of the
/// process. They are baked into tile57 and never change, and a shell reads a
/// colour for every panel it paints.
var color_tables: ?std.json.Parsed(std.json.Value) = null;
var color_tables_read = false;
var color_tables_mu: Lock = .{};

fn colorTables() ?*const std.json.Parsed(std.json.Value) {
    color_tables_mu.lock();
    defer color_tables_mu.unlock();
    if (!color_tables_read) {
        color_tables_read = true;
        var ct: [*c]u8 = null;
        var ct_len: usize = 0;
        var err: cc.tile57_error = undefined;
        if (cc.tile57_colortables_default(&ct, &ct_len, &err) == cc.TILE57_OK and ct != null) {
            defer cc.tile57_free(ct);
            // alloc_always: the parse outlives the buffer tile57 lends.
            color_tables = std.json.parseFromSlice(std.json.Value, std.heap.c_allocator, ct[0..ct_len], .{
                .allocate = .alloc_always,
            }) catch null;
        }
    }
    return if (color_tables) |*p| p else null;
}

/// "#rrggbb" as RGBA in 0..1.
fn rgbaFromHex(hex: []const u8) ?[4]f32 {
    const body = if (hex.len > 0 and hex[0] == '#') hex[1..] else hex;
    if (body.len != 6) return null;
    var out: [4]f32 = .{ 0, 0, 0, 1 };
    for (0..3) |i| {
        const v = std.fmt.parseInt(u8, body[i * 2 .. i * 2 + 2], 16) catch return null;
        out[i] = @as(f32, @floatFromInt(v)) / 255.0;
    }
    return out;
}

/// A camera pose. rotation_deg is course-up rotation (0 = north-up).
pub const View = struct { lon: f64, lat: f64, zoom: f64, rotation_deg: f64 = 0 };

/// What an overlay hit test answers with: the object's id, its pick payload
/// and the point it draws at. Borrowed until the next overlay query.
pub const OverlayHit = ov.Store.Hit;

/// Base mariner for a build: the user's state, but with the live-gated axes
/// forced permissive so EVERY feature reaches the surface tagged, then gated
/// per-frame in the shader. Geometry-affecting fields (contours,
/// units, dates, groups…) pass through unchanged.
/// The mariner the STYLE is built from: the mariner's own settings, with only
/// the fields the style build owns rather than the mariner.
///
/// This used to force display_base/standard/other, the three text switches and
/// soundings ON. That was bring-up scaffolding — draw everything while the
/// renderer was being stood up — and it outlived its purpose: every one of
/// those is a switch in the settings pane, and forcing them here made the pane
/// lie. Turning "Other" off still drew the OTHER category, which is where the
/// data-quality overlay, the info callouts and the meta boundaries live, so
/// they stayed on screen after being switched off.
///
/// What the mariner wants ON at chart open is the OPEN path's business (see the
/// paper-chart preset in finishOpen, which sets these on `self.mariner`), not
/// this function's. Setting it there leaves the switch honest afterwards.
fn buildMarinerFrom(base: cc.tile57_mariner, sch: cc.tile57_scheme) cc.tile57_mariner {
    var m = base;
    m.scheme = sch;
    m.size_scale = 1.0; // runtime size lives in the shader uniform
    return m;
}

/// A cache root the host handed us. Android exports neither HOME nor
/// XDG_CACHE_HOME, so there this is the ONLY way to a writable cache — the path
/// exists solely as Context.getCacheDir(). Owned by cachedir.zig. Set it
/// before opening.
pub fn setCacheRoot(path: []const u8) void {
    cachedir.setRoot(path);
}

/// The folder in the cache for the files of online charts. A new version of Lookout keeps
/// it. The app makes it. Owned by `alloc`, null when this device has no cache.
pub fn onlineCacheDir(alloc: std.mem.Allocator) ?[]u8 {
    const root = cachedir.rootPath(alloc) orelse return null;
    defer alloc.free(root);
    return std.fmt.allocPrint(alloc, "{s}/lookout/online", .{root}) catch null;
}

/// What names the engine in the cache. The version alone is the same for each
/// commit between two releases. A folder that `--fork` names has a dot and no hash,
/// so delete the folder by hand after a change in it.
fn engineKey(hash: []const u8, version: []const u8) []const u8 {
    return if (hash.len == 0 or hash[0] == '.') version else hash;
}

test "a sheet of the cache draws the same, and a damaged one is drawn again" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();

    const schemes = [_]Scheme{ cc.TILE57_SCHEME_DAY, cc.TILE57_SCHEME_DUSK, cc.TILE57_SCHEME_NIGHT };
    for (schemes) |scheme| {
        l.mariner.scheme = scheme;
        var room: [64]u8 = undefined;
        const name = try Lookout.sheetName(&room, scheme, 1);

        try t.expect(l.readCache(name) == null);
        l.loadSpriteSheet(1);
        const drawn = try t.allocator.dupe(u8, l.ct.sprite.?.rgba);
        defer t.allocator.free(drawn);
        const file = l.readCache(name).?;
        defer l.alloc.free(file);

        l.loadSpriteSheet(1);
        try t.expectEqualSlices(u8, drawn, l.ct.sprite.?.rgba);
        try t.expect(l.ct.sprite.?.lookup("BOYLAT13") != null);
        try t.expect(l.ct.sprite.?.lookup("pat:DIAMOND1") != null);

        // Half of a file.
        l.writeCache(name, file[0 .. file.len / 2]);
        l.loadSpriteSheet(1);
        try t.expectEqualSlices(u8, drawn, l.ct.sprite.?.rgba);
        const again = l.readCache(name).?;
        defer l.alloc.free(again);
        try t.expectEqualSlices(u8, file, again);
    }
}

test "the cache has a folder for each engine, also between two releases" {
    const version = "0.0.0-dev";
    const old = engineKey("tile57-0.0.0-dev-AAAA", version);
    try std.testing.expect(!std.mem.eql(u8, old, engineKey("tile57-0.0.0-dev-BBBB", version)));
    try std.testing.expectEqualStrings(version, engineKey(".", version));
    // The app is built with the engine of the package list, so it has a hash.
    if (engine[0] != '.') try std.testing.expect(!std.mem.eql(u8, engine, std.mem.span(cc.tile57_version())));
}

/// The app's atlas cache directory — purgeable by the OS (it's a rebuildable
/// cache). Created here; owned by `alloc`. Null if no root can be resolved.
/// Keyed by the exact engine, so another engine never draws with the symbols of
/// this one.
pub fn atlasCacheDir(alloc: std.mem.Allocator) ?[]u8 {
    const dir = cachedir.versionedPath(alloc, engineKey(engine, std.mem.span(cc.tile57_version()))) orelse return null;
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().createDirPath(io, dir) catch {};
    return dir;
}

/// Which chart owns which ground takes the engine 4 seconds on a Pi 5 for all
/// charts of NOAA. So its answer stays in a file of the cache for the next start.
/// The engine checks each piece of it against the charts. A smaller library than
/// this takes some milliseconds, and it leaves the file to the large one.
const partition_charts = 200;
var partition_mu: Lock = .{};
var partitions_swept: std.atomic.Value(bool) = .init(false);

/// The file of the partition, in `room`, or with OF the copy that one handle works on.
/// Null: the engine works it out each time.
fn partitionFile(room: *[std.fs.max_path_bytes]u8, of: ?*const anyopaque) ?[:0]const u8 {
    var buf: [2 * std.fs.max_path_bytes]u8 = undefined;
    var fixed = std.heap.FixedBufferAllocator.init(&buf);
    const dir = atlasCacheDir(fixed.allocator()) orelse return null;
    if (of) |l| return std.fmt.bufPrintSentinel(room, "{s}/library-{x}.tpart", .{ dir, @intFromPtr(l) }, 0) catch null;
    return std.fmt.bufPrintSentinel(room, "{s}/library.tpart", .{dir}, 0) catch null;
}

/// A start that ended in the middle left its copy. A young one can be of another window.
fn oldPartitions(folder: []const u8, now: i96) void {
    const io = std.Io.Threaded.global_single_threaded.io();
    var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.kind != .file or !std.mem.startsWith(u8, e.name, "library-") or !std.mem.endsWith(u8, e.name, ".tpart")) continue;
        const s = dir.statFile(io, e.name, .{}) catch continue;
        if (now - s.mtime.nanoseconds > std.time.ns_per_hour) dir.deleteFile(io, e.name) catch {};
    }
}

/// The engine writes its answer over the file that it read. While most charts still open
/// behind the picture, that answer is only for the few near the view, and the next start
/// would have to work out all the others again. So a composition works on a copy.
fn partitionCopy(l: *const anyopaque, room: *[std.fs.max_path_bytes]u8) ?[:0]const u8 {
    const copy = partitionFile(room, l) orelse return null;
    if (!partitions_swept.swap(true, .monotonic)) {
        const io = std.Io.Threaded.global_single_threaded.io();
        oldPartitions(std.fs.path.dirname(copy).?, std.Io.Clock.real.now(io).nanoseconds);
    }
    var whole: [std.fs.max_path_bytes]u8 = undefined;
    const from = partitionFile(&whole, null) orelse return null;
    const cwd = std.Io.Dir.cwd();
    const io = std.Io.Threaded.global_single_threaded.io();
    cwd.deleteFile(io, copy) catch {};
    cwd.copyFile(from, cwd, copy, io, .{}) catch {}; // the first start has none
    return copy;
}

/// The copy is the file for the next start when it has the whole library.
fn partitionLands(l: *const anyopaque, whole: bool) void {
    var a: [std.fs.max_path_bytes]u8 = undefined;
    var b: [std.fs.max_path_bytes]u8 = undefined;
    const copy = partitionFile(&a, l) orelse return;
    const to = partitionFile(&b, null) orelse return;
    const cwd = std.Io.Dir.cwd();
    const io = std.Io.Threaded.global_single_threaded.io();
    if (whole) {
        partition_mu.lock();
        defer partition_mu.unlock();
        if (cwd.rename(copy, cwd, to, io)) |_| return else |_| {}
    }
    cwd.deleteFile(io, copy) catch {};
}

test "the copy of a start that ended in the middle goes after an hour" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    var room: [std.fs.max_path_bytes]u8 = undefined;
    const folder = room[0..try tmp.dir.realPath(io, &room)];
    for ([_][]const u8{ "library-7f00.tpart", "library.tpart", "library-1.zip" }) |name| try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "x" });
    const now = std.Io.Clock.real.now(io).nanoseconds;
    oldPartitions(folder, now);
    try tmp.dir.access(io, "library-7f00.tpart", .{});
    oldPartitions(folder, now + 2 * std.time.ns_per_hour);
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "library-7f00.tpart", .{}));
    try tmp.dir.access(io, "library.tpart", .{});
    try tmp.dir.access(io, "library-1.zip", .{});
}

test "the charts near the view do not take the place of the partition of the whole library" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const a = std.testing.allocator;
    var room: [std.fs.max_path_bytes]u8 = undefined;
    const n = try tmp.dir.realPath(io, &room);
    const was = cachedir.rootPath(a);
    defer if (was) |w| {
        cachedir.setRoot(w);
        a.free(w);
    };
    cachedir.setRoot(room[0..n]);
    const Turn = struct {
        /// The engine reads what the start before left, and writes ANSWER in its place.
        fn run(l: *const u8, read: []const u8, answer: []const u8, whole: bool) !void {
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            const file = partitionCopy(l, &buf).?;
            var text: [16]u8 = undefined;
            const cwd = std.Io.Dir.cwd();
            const had = cwd.readFile(std.testing.io, file, &text) catch "";
            try std.testing.expectEqualStrings(read, had);
            try cwd.writeFile(std.testing.io, .{ .sub_path = file, .data = answer });
            partitionLands(l, whole);
            try std.testing.expectError(error.FileNotFound, cwd.access(std.testing.io, file, .{}));
        }
    };
    const handles = [2]u8{ 0, 0 };
    try Turn.run(&handles[0], "", "near", false);
    try Turn.run(&handles[0], "", "all", true);
    try Turn.run(&handles[1], "all", "near", false);
    try Turn.run(&handles[0], "all", "all and one", true);
    try Turn.run(&handles[1], "all and one", "", true);
}

/// True when the atlas cache is already populated (the density-independent glyph
/// atlas is present) — i.e. the next open will NOT need the one-time bake. The
/// host queries this to show a "preparing symbols" message only on first run.
pub fn atlasCacheReady(alloc: std.mem.Allocator) bool {
    const dir = atlasCacheDir(alloc) orelse return false;
    defer alloc.free(dir);
    const path = std.fmt.allocPrint(alloc, "{s}/glyph.png", .{dir}) catch return false;
    defer alloc.free(path);
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

fn fileExists(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

pub const OpenOptions = struct {
    width: u32 = 1280,
    height: u32 = 960,
    want_window: bool = false,
    want_msaa: bool = true,
    /// palettes captured at build so scheme changes are instant. All three by
    /// default (day/dusk/night); index order defines the scheme<->buffer map.
    schemes: []const Scheme = &.{ cc.TILE57_SCHEME_DAY, cc.TILE57_SCHEME_DUSK, cc.TILE57_SCHEME_NIGHT },
    /// here for next time. Point this somewhere per chart-library.
    /// EMBED into a host view: hand over its CAMetalLayer (kind .metal_layer)
    /// and lookout renders/presents straight into it — the host keeps its own
    /// toolkit and event loop. Then just call render() each frame and feed
    /// input via pan/zoom/setView/resize.
    native_handle: ?*anyopaque = null,
    native_kind: cthost.NativeKind = .none,
    /// Read and write the mariner's chart links. False for a handle that
    /// draws pictures of charts, which keeps no list of its own.
    link_store: bool = true,
};

pub const NativeKind = cthost.NativeKind;

const Lock = @import("lock.zig").Lock;
const Wake = @import("wake.zig").Wake;
const Reading = @import("plugin/store.zig").Reading;
const RwLock = @import("lock.zig").RwLock;
const sleepMs = @import("lock.zig").sleepMs;

/// Everything the plugin layer needs from the core, in one heap allocation:
/// the vessel store, the AIS store, the broker that implements the ABI over
/// them, and the registry that runs the modules.
///
/// The OVERLAY store is not in here. The core draws into it too: the
/// mariner's markers are core-owned and outlive any plugin, so it belongs to
/// the handle and this layer only borrows it.
///
/// Heap-allocated and built in place because the broker holds pointers to the
/// stores beside it — moving this struct would dangle them.
const lookahead = if (plugins_on) @import("lookahead.zig") else struct {};

const PluginSystem = if (plugins_on) struct {
    alloc: std.mem.Allocator,
    vessels: phost.store.Store,
    ais: phost.aisstore.AisStore,
    br: phost.broker.Broker,
    host: phost.Host,
    /// Set by `lookAhead`, once it has a chart to ask.
    ahead: ?lookahead.Look = null,
    /// Scratch for the registry and config JSON the C ABI hands out. Borrowed
    /// by the caller until the next such call, like every other query here.
    json: std.ArrayList(u8) = .empty,

    fn create(alloc: std.mem.Allocator, overlay: *ov.Store, wake: *Wake, install_root: []const u8, saved: *phost.SavedConfigs) !*@This() {
        const self = try alloc.create(@This());
        errdefer alloc.destroy(self);
        self.* = .{
            .alloc = alloc,
            .vessels = try phost.store.Store.init(alloc),
            .ais = phost.aisstore.AisStore.init(alloc),
            .br = undefined,
            .host = undefined,
        };
        try self.vessels.setFamilyStaleness(phost.broker.ais_reports, phost.broker.ais_silent_ms);
        self.br = phost.broker.Broker.init(alloc, &self.vessels, &self.ais, .{
            .ctx = overlay,
            .applyFn = applyOverlay,
            .removeFn = removeOverlay,
        });
        self.br.news_ctx = wake;
        self.br.news_fn = news;
        var opts = optionsFromEnv();
        // Borrowed for the host's life; the Lookout's copy outlives it.
        opts.install_root = install_root;
        opts.saved = saved;
        opts.grants_in_root = true;
        self.host = phost.Host.init(alloc, &self.br, opts);
        return self;
    }

    /// Order matters: the registry stops the dispatch thread (delivering
    /// SHUTDOWN, which can still draw and publish) before the broker stops the
    /// I/O thread, and both are down before the stores they write to go. The
    /// overlay store is the handle's and outlives this.
    fn destroy(self: *@This()) void {
        const gpa = self.alloc;
        if (self.ahead) |*a| a.stop();
        self.host.deinit();
        self.br.deinit();
        self.ais.deinit();
        self.vessels.deinit();
        self.json.deinit(gpa);
        gpa.destroy(self);
    }

    /// `LOOKOUT_NMEA=host:port` is the one piece of plugin configuration the
    /// prototype carries; it reaches nmea0183 through its lk_start payload.
    fn optionsFromEnv() phost.Options {
        var opts = phost.Options{};
        const raw = std.c.getenv("LOOKOUT_NMEA") orelse return opts;
        const text = std.mem.span(raw);
        const colon = std.mem.lastIndexOfScalar(u8, text, ':') orelse return opts;
        if (colon == 0 or colon + 1 >= text.len) return opts;
        opts.nmea_host = text[0..colon];
        opts.nmea_port = std.fmt.parseInt(u16, text[colon + 1 ..], 10) catch return .{};
        return opts;
    }

    fn lookAhead(self: *@This(), chart: lookahead.Chart) void {
        self.ahead = .{ .vessels = &self.vessels, .br = &self.br, .chart = chart };
        self.ahead.?.start();
    }

    fn news(ctx: ?*anyopaque) void {
        const w: *Wake = @ptrCast(@alignCast(ctx.?));
        w.news(clock.ticksMs());
    }

    fn applyOverlay(ctx: ?*anyopaque, source: []const u8, json: []const u8) anyerror!void {
        const s: *ov.Store = @ptrCast(@alignCast(ctx.?));
        return s.applyBatch(source, json);
    }

    fn removeOverlay(ctx: ?*anyopaque, source: []const u8) void {
        const s: *ov.Store = @ptrCast(@alignCast(ctx.?));
        s.removeSource(source);
    }

    /// Everything own ship's display position and course-up need, elected and
    /// checked for staleness in one pass.
    fn readShip(vessels: *phost.store.Store, now_ms: i64) ShipRead {
        var out = ShipRead{};
        if (vessels.readElected("navigation.position", now_ms)) |r| {
            if (!r.stale and r.value == .position)
                out.fix = .{ .lon = r.value.position.lon, .lat = r.value.position.lat, .ts_ms = r.ts_ms };
        }
        out.cog_deg = number(vessels, "navigation.courseOverGroundTrue", now_ms);
        out.sog_ms = number(vessels, "navigation.speedOverGround", now_ms);
        out.heading_deg = number(vessels, "navigation.headingTrue", now_ms);
        return out;
    }

    /// A fresh elected number, or null when the path is empty or stale.
    fn number(vessels: *phost.store.Store, path: []const u8, now_ms: i64) ?f64 {
        const r = vessels.readElected(path, now_ms) orelse return null;
        if (r.stale or r.value != .number) return null;
        return r.value.number;
    }
} else struct {};

/// One position from the store, with the time it was published.
const ShipFix = struct { lon: f64, lat: f64, ts_ms: i64 };

/// The own-ship values a frame needs. A null field is missing or stale.
const ShipRead = struct {
    fix: ?ShipFix = null,
    cog_deg: ?f64 = null,
    sog_ms: ?f64 = null,
    heading_deg: ?f64 = null,
};

/// Metres per degree of latitude. The display position moves metres between
/// fixes, so a spherical step is exact enough and costs one multiply.
const M_PER_DEG: f64 = 40075016.685578488 / 360.0;

/// Own ship as the screen shows it. Fixes land about once a second and a chart
/// that only moved then would step, so the newest fix is carried forward along
/// COG at SOG. The carry stops at the staleness window: a lost GPS must not
/// keep the boat sailing.
const ShipDisplay = struct {
    /// The store's staleness window. Past it there is no display position.
    const CARRY_MS: i64 = 5_000;
    /// Below this the course a GPS reports is noise, not a heading: 0.4 kn in
    /// metres per second. Course up freezes on the last good course there.
    const COURSE_FLOOR_MS: f64 = 0.4 * 1852.0 / 3600.0;
    /// Weight of a new course in the smoothed one. About a three second lag at
    /// the 1 Hz fixes this carries, which is what stops the chart hunting.
    const COURSE_ALPHA: f64 = 0.25;

    /// A new fix is never quite where the carry was. The rest of the way to it
    /// goes over one gap between fixes and `EASE_MAX_MS` at most, so the chart
    /// under a followed boat moves evenly.
    const EASE_MAX_MS: i64 = 1_000;
    /// A fix farther away than this is a new place, and shows at once.
    const EASE_MAX_M: f64 = 200.0;

    last: ?ShipFix = null,
    prev: ?ShipFix = null,
    /// From the newest fix back to where the boat was drawn at its time, in
    /// degrees, and the length of the way in milliseconds.
    rest: [2]f64 = .{ 0, 0 },
    rest_ms: i64 = 0,
    cog_deg: ?f64 = null,
    sog_ms: ?f64 = null,
    heading_deg: ?f64 = null,
    /// The course the display position is travelling, low-passed. Course up
    /// turns the chart to this, not to the raw value.
    course_deg: ?f64 = null,

    /// Take this frame's values. A fix already held is not a new fix.
    fn observe(self: *ShipDisplay, r: ShipRead) void {
        var fresh = false;
        if (r.fix) |f| {
            const same = if (self.last) |l| l.ts_ms == f.ts_ms and l.lon == f.lon and l.lat == f.lat else false;
            if (!same) {
                self.ease(f);
                self.prev = self.last;
                self.last = f;
                fresh = true;
            }
        } else {
            self.last = null;
            self.prev = null;
            self.rest_ms = 0;
        }
        self.cog_deg = r.cog_deg;
        self.sog_ms = r.sog_ms;
        self.heading_deg = r.heading_deg;
        // Once per fix, not once per frame: the smoothing constant below is in
        // fixes, and this runs on every tick.
        if (fresh) self.trackCourse();
    }

    /// Begin the way from where the boat is drawn to the fix `f`. The values of
    /// the last fix are still in place.
    fn ease(self: *ShipDisplay, f: ShipFix) void {
        const drawn = self.at(f.ts_ms);
        self.rest_ms = 0;
        const l = self.last orelse return;
        const p = drawn orelse return;
        const gap = f.ts_ms - l.ts_ms;
        if (gap <= 0) return;
        const coslat = @max(0.01, @cos(f.lat * std.math.pi / 180.0));
        const lon = p[0] - f.lon;
        const lat = p[1] - f.lat;
        if (std.math.hypot(lon * coslat, lat) * M_PER_DEG > EASE_MAX_M) return;
        self.rest = .{ lon, lat };
        self.rest_ms = @min(gap, EASE_MAX_MS);
    }

    /// Fold this frame's course into the smoothed one. A boat under the
    /// speed floor keeps the course it had: a drifting GPS would otherwise
    /// spin the chart while the boat sits still.
    fn trackCourse(self: *ShipDisplay) void {
        const v = self.velocity() orelse return;
        const speed = @sqrt(v[0] * v[0] + v[1] * v[1]);
        if (speed < COURSE_FLOOR_MS) return;
        const raw = std.math.atan2(v[0], v[1]) * 180.0 / std.math.pi;
        const prev = self.course_deg orelse {
            self.course_deg = wrap360(raw);
            return;
        };
        // Smooth the SHORT way round: 350 and 10 degrees are 20 apart.
        var d = raw - prev;
        d -= 360.0 * @round(d / 360.0);
        self.course_deg = wrap360(prev + COURSE_ALPHA * d);
    }

    /// Where to draw own ship at `now_ms`: the newest fix carried forward, less
    /// the part of the way to that fix that is still to go. Null with no fix, or
    /// when the carry has run past the window.
    fn at(self: ShipDisplay, now_ms: i64) ?[2]f64 {
        const p = self.carried(now_ms) orelse return null;
        const gone = now_ms - (self.last orelse return p).ts_ms;
        if (gone >= self.rest_ms) return p;
        const left = 1.0 - @as(f64, @floatFromInt(@max(gone, 0))) / @as(f64, @floatFromInt(self.rest_ms));
        return .{ p[0] + self.rest[0] * left, p[1] + self.rest[1] * left };
    }

    /// The newest fix carried forward along the velocity.
    fn carried(self: ShipDisplay, now_ms: i64) ?[2]f64 {
        const l = self.last orelse return null;
        const dt_ms = now_ms - l.ts_ms;
        if (dt_ms > CARRY_MS) return null;
        if (dt_ms <= 0) return .{ l.lon, l.lat };
        const v = self.velocity() orelse return .{ l.lon, l.lat };
        const dt = @as(f64, @floatFromInt(dt_ms)) / 1000.0;
        const lat = l.lat + v[1] * dt / M_PER_DEG;
        const coslat = @max(0.01, @cos(l.lat * std.math.pi / 180.0));
        return .{ l.lon + v[0] * dt / (M_PER_DEG * coslat), lat };
    }

    /// Metres per second east and north: COG and SOG when the instruments
    /// give them, else the run between the last two fixes.
    fn velocity(self: ShipDisplay) ?[2]f64 {
        if (self.cog_deg) |c| {
            if (self.sog_ms) |sp| {
                const th = c * std.math.pi / 180.0;
                return .{ sp * @sin(th), sp * @cos(th) };
            }
        }
        const l = self.last orelse return null;
        const p = self.prev orelse return null;
        const dt = @as(f64, @floatFromInt(l.ts_ms - p.ts_ms)) / 1000.0;
        if (!(dt > 0.05)) return null;
        const coslat = @max(0.01, @cos(l.lat * std.math.pi / 180.0));
        return .{ (l.lon - p.lon) * M_PER_DEG * coslat / dt, (l.lat - p.lat) * M_PER_DEG / dt };
    }

    /// What course up turns the chart to: the smoothed display course. Null
    /// before the boat has moved, and frozen while it is stopped.
    fn upDeg(self: ShipDisplay) ?f64 {
        if (self.last == null) return null; // no fix: nothing to turn to
        return self.course_deg;
    }
};

/// The way between two world points on the screen, in the unit of the camera.
fn pixelsApart(cam: camera.Camera, a: camera.Vec2, b: camera.Vec2) f64 {
    const p = cam.worldToScreen(a);
    const q = cam.worldToScreen(b);
    return std.math.hypot(p.x - q.x, p.y - q.y);
}

/// One overlay batch describing every mark. A free function so the tests can
/// feed the same text to a bare overlay store: a canvas the store refuses
/// draws nothing and says so only in a log line.
fn markerBatch(a: std.mem.Allocator, json: *std.ArrayList(u8), list: []const marks.Marker, c: [4]f64, edge: f64) !void {
    try json.appendSlice(a, "{\"set\":[");
    for (list, 0..) |m, i| {
        if (i > 0) try json.append(a, ',');
        // `sa` first: the mark and its name hold their screen orientation
        // while the chart turns under course up. A ring with a halo under it
        // in the grey `edge`, so the mark reads on land and on water, and a
        // dot at the position itself: the ring says "about here", the dot
        // says where.
        try json.print(a, "{{\"id\":\"{d}\",\"kind\":\"canvas\",\"space\":\"points\"," ++
            "\"at\":[{d},{d}],\"cmds\":[[\"sa\"]," ++
            "[\"ss\",[{d},{d},{d},0.85]],[\"lw\",3.5],[\"P\"],[\"A\",0,0,6.5,0,360],[\"S\"]," ++
            "[\"ss\",[{d},{d},{d},{d}]],[\"lw\",2],[\"P\"],[\"A\",0,0,6.5,0,360],[\"S\"]," ++
            "[\"fs\",[{d},{d},{d},{d}]],[\"P\"],[\"A\",0,0,2.2,0,360],[\"F\"]," ++
            "[\"font\",12,\"bold\"],[\"ta\",\"left\"],", .{
            m.id, m.lon, m.lat, edge, edge, edge, c[0], c[1], c[2], c[3], c[0], c[1], c[2], c[3],
        });
        // The name, in the grey four ways round and then in magenta over it.
        // Canvas text has no outline of its own.
        try json.print(a, "[\"fs\",[{d},{d},{d},0.9]],", .{ edge, edge, edge });
        for ([4][2]f64{ .{ 11, 3 }, .{ 13, 3 }, .{ 11, 5 }, .{ 13, 5 } }) |o| {
            try json.print(a, "[\"T\",{d},{d},", .{ o[0], o[1] });
            try marks.jsonString(a, json, m.name);
            try json.appendSlice(a, "],");
        }
        try json.print(a, "[\"fs\",[{d},{d},{d},{d}]],[\"T\",12,4,", .{ c[0], c[1], c[2], c[3] });
        try marks.jsonString(a, json, m.name);
        try json.appendSlice(a, "]]}");
    }
    try json.appendSlice(a, "]}");
}

/// A bearing folded into [0, 360).
fn wrap360(deg: f64) f64 {
    const d = @mod(deg, 360.0);
    return if (d < 0) d + 360.0 else d;
}

/// What follow mode is doing, for the shell's lock control. Anything but `off`
/// means follow is on: `waiting` is armed with no usable fix.
pub const FollowState = enum(c_int) { off = 0, following = 1, waiting = 2 };

/// Follow mode: own ship held at a fixed point on screen while the chart
/// slides under it. The core owns the behaviour; a shell only draws the button
/// and calls setFollow. Camera moves go through here so every entry point
/// (frame tick, pan, zoom) obeys the same rules.
const Follow = struct {
    /// The anchor, as a fraction of the free view: horizontal centre, three quarters
    /// down, so the water ahead fills the screen.
    const anchor_x = 0.5;
    const anchor_y = 0.75;

    /// Below this the chart is not re-turned. Course-up follows a heading that
    /// wanders a tenth of a degree at a time, and every turn is a repaint.
    const ROT_DEADBAND = 0.2 * std.math.pi / 180.0;

    on: bool = false,
    /// How much of the foot of the view something covers, in logical px. The anchor
    /// is above it.
    foot: f32 = 0,
    /// Course-up: the chart turns so own ship's heading points up the screen.
    /// Independent of follow — the mariner can have either alone.
    course_up: bool = false,
    /// The fix and the camera pose the last move produced. A tick that finds
    /// both unchanged does nothing, so a placement the mercator clamp could not
    /// finish does not re-fire every frame.
    applied: ?Applied = null,

    const Applied = struct {
        fix: camera.Vec2,
        center: camera.Vec2,
        zoom: f64,
        rotation: f64,
        vw: f32,
        vh: f32,
    };

    /// The anchor in the camera's own unit (logical px).
    fn anchor(self: Follow, cam: camera.Camera) [2]f32 {
        // A foot of more than half the view is a page over the chart.
        const free = cam.vh - std.math.clamp(self.foot, 0, cam.vh / 2);
        return .{ cam.vw * anchor_x, free * anchor_y };
    }

    fn clear(self: *Follow) void {
        self.on = false;
        self.applied = null;
    }

    /// The view rotation that puts a true bearing at the top of the screen.
    /// A world bearing draws at screen bearing (bearing + rotation).
    fn rotationFor(up_deg: f64) f64 {
        const r = -up_deg * std.math.pi / 180.0;
        return r - 2.0 * std.math.pi * @round(r / (2.0 * std.math.pi));
    }

    /// True when course-up would turn the chart: it is on, a heading is fresh,
    /// and the chart is more than the deadband away from it.
    fn rotatePending(self: Follow, cam: camera.Camera, up_deg: ?f64) bool {
        if (!self.course_up) return false;
        const want = rotationFor(up_deg orelse return false);
        var d = want - cam.rotation;
        d -= 2.0 * std.math.pi * @round(d / (2.0 * std.math.pi));
        return @abs(d) > ROT_DEADBAND;
    }

    /// Turn the chart to the heading. True when it moved.
    fn rotate(self: Follow, cam: *camera.Camera, up_deg: ?f64) bool {
        if (!self.rotatePending(cam.*, up_deg)) return false;
        cam.rotation = rotationFor(up_deg.?);
        return true;
    }

    /// True when a tick would move the camera. needsRedraw asks, so a
    /// render-on-demand shell wakes for a new fix.
    fn pending(self: Follow, cam: camera.Camera, fix: ?camera.Vec2) bool {
        if (!self.on) return false;
        const w = fix orelse return false; // no fix, or stale: armed and waiting
        const p = self.applied orelse return true;
        return !(p.fix.x == w.x and p.fix.y == w.y and
            p.center.x == cam.center.x and p.center.y == cam.center.y and
            p.zoom == cam.zoom and p.rotation == cam.rotation and
            p.vw == cam.vw and p.vh == cam.vh);
    }

    /// Put the fix back on the anchor. A null fix (none yet, or stale) leaves
    /// the camera alone. True when the camera moved.
    fn apply(self: *Follow, cam: *camera.Camera, fix: ?camera.Vec2) bool {
        if (!self.pending(cam.*, fix)) return false;
        const w = fix.?;
        const a = self.anchor(cam.*);
        cam.placeAt(w, a[0], a[1]);
        self.applied = .{
            .fix = w,
            .center = cam.center,
            .zoom = cam.zoom,
            .rotation = cam.rotation,
            .vw = cam.vw,
            .vh = cam.vh,
        };
        return true;
    }

    /// A pan hands the chart back to the mariner: the pan happens and follow
    /// goes off.
    fn pan(self: *Follow, cam: *camera.Camera, dx: f32, dy: f32) void {
        self.clear();
        cam.panPx(dx, dy);
    }

    /// Where a zoom pivots: the anchor while following, whatever point the
    /// caller passed, so own ship does not drift off it.
    fn zoomFocus(self: Follow, cam: camera.Camera, x: f32, y: f32) [2]f32 {
        return if (self.on) self.anchor(cam) else .{ x, y };
    }

    fn zoomAbout(self: Follow, cam: *camera.Camera, dz: f64, x: f32, y: f32) void {
        const f = self.zoomFocus(cam.*, x, y);
        cam.zoomAbout(dz, f[0], f[1]);
    }

    fn zoomToward(self: Follow, cam: *camera.Camera, dz: f64, x: f32, y: f32) void {
        const f = self.zoomFocus(cam.*, x, y);
        cam.zoomToward(dz, f[0], f[1]);
    }
};

/// Per-frame phase timings for $LOOKOUT_PHASE_PROF. Rows accumulate in a fixed
/// buffer and the whole file is rewritten every `flush_every` frames, because
/// nothing tells a renderer when the run has ended — an .app has no stderr to
/// stream to and no natural place to close a file.
pub const FrameProf = struct {
    pub const Row = struct {
        prepare_us: i64,
        style_us: i64,
        trim_us: i64,
        overlay_us: i64,
        ct_us: i64,
        /// ct_us split three ways (ct/host.zig renderPrepare/renderPresent):
        /// the map/tile pump, the GPU upload of a changed scene, and the
        /// encode+present that blocks on the swapchain's drawable.
        ct_update_us: i64,
        ct_upload_us: i64,
        ct_present_us: i64,
        /// ct_update_us split further, from charttable's own tick: adopting a
        /// finished build, cache adoption/eviction, choosing the wanted set,
        /// the zoom-only paint refill, and starting a build.
        ct_finish_us: i64,
        ct_cache_us: i64,
        ct_want_us: i64,
        ct_refill_us: i64,
        ct_start_us: i64,
        /// The host's own share of the update span: the tile/provider pumps,
        /// the missing-symbol batch, and the atlas sync.
        ct_pump_us: i64,
        ct_serve_us: i64,
        ct_atlas_us: i64,
    };
    const cap = 4096;
    const flush_every = 60;

    path: []const u8,
    rows: [cap]Row = undefined,
    n: usize = 0,
    since_flush: usize = 0,

    pub fn record(self: *FrameProf, row: Row) void {
        if (self.n < cap) {
            self.rows[self.n] = row;
            self.n += 1;
        }
        self.since_flush += 1;
        if (self.since_flush >= flush_every) {
            self.since_flush = 0;
            self.write();
        }
    }

    pub fn write(self: *FrameProf) void {
        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(std.heap.c_allocator);
        buf.appendSlice(std.heap.c_allocator, "prepare_us,style_us,trim_us,overlay_us,ct_us,ct_update_us,ct_upload_us,ct_present_us,ct_finish_us,ct_cache_us,ct_want_us,ct_refill_us,ct_start_us,ct_pump_us,ct_serve_us,ct_atlas_us\n") catch return;
        var line: [320]u8 = undefined;
        for (self.rows[0..self.n]) |r| {
            const s = std.fmt.bufPrint(&line, "{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d},{d}\n", .{
                r.prepare_us,   r.style_us,     r.trim_us,       r.overlay_us,   r.ct_us,
                r.ct_update_us, r.ct_upload_us, r.ct_present_us, r.ct_finish_us, r.ct_cache_us,
                r.ct_want_us,   r.ct_refill_us, r.ct_start_us,   r.ct_pump_us,   r.ct_serve_us,
                r.ct_atlas_us,
            }) catch continue;
            buf.appendSlice(std.heap.c_allocator, s) catch return;
        }
        const io = std.Io.Threaded.global_single_threaded.io();
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = self.path, .data = buf.items }) catch {};
    }
};

/// The mariner settings a chart opens with: the look of a traditional paper
/// chart, using only mariner settings.
///
/// tile57's defaults are already half-way there (day scheme, four-shade
/// graduated-blue water, symbolized boundaries, full point symbols, and none
/// of the "simplified" ECDIS symbology). What is left is the content. A paper
/// chart has no display categories. The lines over a chart that is shown much
/// larger than its scale are not on paper, and stay on: they are a warning.
///
/// lookout_mariner_defaults returns this, so a host that reads the defaults
/// before opening a chart gets what the engine itself starts with. It used to
/// return tile57's defaults, where soundings follow the display category and
/// the category is STANDARD, so the first settings write from a host that had
/// read them turned soundings off.
pub fn marinerDefaults() cc.tile57_mariner {
    var m: cc.tile57_mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    // Show seabed, cables and contour labels, the OTHER content paper has.
    m.display_other = true;
    // Paper is covered in spot soundings. Show them whatever the category.
    m.soundings = 1;
    // The ECDIS-only OTHER overlays (info callouts, meta boundaries, data
    // quality) stay off in tile57's defaults, so display_other gives the paper
    // content without the ECDIS clutter. finishOpen -> applyZoomAndView
    // derives the live gates (cat_mask/sound_on/clear) from this before the
    // first render.
    return m;
}

pub const Lookout = struct {
    alloc: std.mem.Allocator,
    charts: std.ArrayList(*cc.tile57_chart) = .empty, // 1 or many, always composed
    /// Cell name -> the directory the archive sits in. A cell's referenced text
    /// and pictures live there (see tile57_aux_*), and a pick report names the
    /// cell, so this is what turns that name into files.
    chart_dirs: std.StringHashMapUnmanaged([]u8) = .empty,
    /// The texts and pictures that somebody asked for, of charts that draw from their own
    /// files. An old one is of a file that was replaced, and somebody can still read it.
    texts: std.ArrayList(struct { cell: []u8, name: []u8, bytes: []u8, old: bool = false }) = .empty,
    /// Every opened archive's path, in the order the charts were opened.
    chart_paths: std.ArrayList([:0]u8) = .empty,
    /// The files that did not open, in the order in which they came.
    refused: std.ArrayList(Refused) = .empty,
    /// See `chartLacking`.
    lacking: std.ArrayList([:0]u8) = .empty,
    /// The charts that failed while they were drawn. The composition of before still
    /// reads them, so they close after it.
    dropped: std.ArrayList(*cc.tile57_chart) = .empty,
    /// The oldest first
    behind: std.ArrayList(*Behind) = .empty,
    /// The files that changed and were opened again, and when.
    again: std.ArrayList(struct { path: []u8, at: @TypeOf(clock.ticksMs()) }) = .empty,
    /// Looks for the files that a person replaced.
    file_watch: FileWatch,
    /// The failures of the tiles that `dropFailed` has looked at.
    failures_seen: u32 = 0,
    /// A chart that failed stays open, as it is the only one. Its next good tile ends that.
    fails_alone: bool = false,
    /// A chart works again, and the places that failed before are to be asked for.
    failed_again: undrawn.Again = .{},
    /// The failed places were asked for since the last failure, so a chart that works
    /// now needs no second time.
    failed_asked: bool = false,
    /// When to look next whether the file of the chart that failed is back. Null: it did
    /// not fail because of its file.
    file_look_ms: ?i64 = null,
    /// The aux handles already opened, by cell name. Opened on first ask.
    aux: std.StringHashMapUnmanaged(?*cc.tile57_aux) = .empty,
    compose: ?*cc.tile57_compose = null, // set once the partition is built
    /// The renderer: charttable's map, surface, style, atlases and sources.
    ct: cthost.Host,
    /// charttable's camera, borrowed. There is only ever one camera, and it is
    /// the one the renderer projects with — a copy here would drift within a
    /// frame. Its zoom is in charttable's convention; the ABI's is converted in
    /// ct/host.zig, and nothing between the two touches it.
    cam: *camera.Camera = undefined,

    // The ownership-partition build (compose_open over the whole library) is slow
    // — run it on a worker thread and show a loader so the window isn't frozen.
    loading: bool = false,
    compose_thread: ?std.Thread = null,
    compose_done: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    compose_result: ?*cc.tile57_compose = null,
    /// Open with no vector chart: the raster layer is the whole display.
    /// Nothing tessellates, and every path that reads a cell steps aside.
    raster_only: bool = false,
    /// The composition the last one replaced. Closed once the new one is
    /// adopted: the render thread may still be drawing from it until then.
    compose_prev: ?*cc.tile57_compose = null,
    /// The producer withdrew what is open, so there is no composition of it. The
    /// worker writes `compose_withdrawn`, and pollCompose takes it over.
    withdrawn: bool = false,
    compose_withdrawn: bool = false,
    /// A composition is being rebuilt over a library that is already drawing.
    /// Unlike `loading` this leaves the chart on screen.
    recomposing: bool = false,
    /// True while a chartsAdd is in flight. The api lock is dropped during
    /// its file opens, and a second add entering that window would race the
    /// compose worker. Read and written under the api lock.
    adding: bool = false,

    view_dirty: bool = true, // camera/state changed since the last render (on-demand)

    /// The shell's settings file, when it has handed one over. With none
    /// attached the engine persists nothing and behaves exactly as it did.
    store: ?*settings.Store = null,
    /// True while the alarm "Lookout cannot save" is up
    save_failed: bool = false,
    /// When the alarm for it came last, by `clock.ticksMs`.
    save_told_ms: i64 = 0,
    /// The pose last written down, so a camera that has not moved is not
    /// written again, and when it was written.
    saved_view: ?View = null,
    saved_view_ms: i64 = 0,

    /// The frame loop's own state: when the last tick ran, and how many ticks
    /// in a row have found nothing to draw.
    last_tick_ms: i64 = 0,
    ticks_since_change: u32 = 0,
    /// Starts the loop of the shell again when a plugin has something new.
    wake: Wake = .{},
    last_change_ms: i64 = 0, // when the view last moved
    /// When a frame last went out for own ship's own motion (see SHIP_FRAME_MS).
    last_ship_frame_ms: i64 = 0,
    /// Where own ship was in that frame, as a world point.
    last_ship_world: ?camera.Vec2 = null,
    /// A style the host supplied, drawn instead of the engine's portrayal.
    /// Null means the chart is lookout's own. While one is set, the mariner's
    /// display settings do not shape the chart: it is the publisher's.
    alt_style: ?[]u8 = null,
    /// Whether `alt_style` is the style charttable holds now.
    ///
    /// A publisher's style is fixed: the mariner's settings do not reach
    /// inside it and neither does the SCAMIN latitude. Re-setting it costs a
    /// parse of every layer it declares and a re-fold of its sprite packs,
    /// over a second of the calling thread for a 389 layer style with 5,354
    /// sprite cells. A dirty style leaves it alone while this is true.
    alt_applied: bool = false,
    /// The alt style's sprite packs (index JSON + sheet PNG, bytes as
    /// fetched), kept so a scheme change, which rebakes the S-52 sheet and
    /// REPLACES the atlas, can fold them back in. They belong to the current
    /// alt style: setAltStyle clears them, and the chart link sends the new
    /// style's packs after.
    alt_packs: std.ArrayListUnmanaged(AltPack) = .empty,
    /// Sheets being decoded, in the order they were asked for.
    sheets: std.ArrayListUnmanaged(*SheetDecode) = .empty,
    /// Charts by link: the whole feature, from the mariner's typed link to the
    /// tiles the style names. The shell keeps one job, fetching bytes for a
    /// url. See src/chartlinks.zig.
    links: clinks.Links = undefined,
    /// Pictures of charts for a shell's chart list, and the second handle
    /// that renders them. See src/pictures.zig.
    pictures: pics.Pictures = undefined,

    // API-entry lock (see capi.locked): serializes the C ABI between the
    // host's input thread and its render thread. Distinct from engine_mu,
    // which serializes ENGINE access between API calls and the build worker;
    // api_mu is always the OUTER lock of the two.
    api_mu: Lock = .{},
    // Guards the charts and the composition against their replacement. A tile, a
    // pick, and the water around a place only read them, so they take it SHARED
    // and never wait for each other. Opening, swapping, closing, and trimming
    // take it alone. Held for the whole engine call.
    // os_unfair_lock (kernel-blocking, not a spin) because Zig 0.16 puts
    // std's mutex behind an Io, which this layer does not take.
    engine_mu: RwLock = .{},
    // One pick at a time: the engine keeps the shapes of symbols in a cache
    // that a pick fills. A tile never reads it. Always taken before engine_mu.
    pick_mu: Lock = .{},
    /// The settings that the chart on the screen was made with, for a pick. A
    /// pick runs with no api_mu, so they have a lock of their own.
    /// `viewing_groups_off` is borrowed memory, and no app sets it today. When
    /// one does, this copy must own the list.
    drawn: ?Mariner = null,
    drawn_mu: Lock = .{},
    // viewMaxZoom cache (see there).
    zl_valid: bool = false,
    zl_center: camera.Vec2 = .{ .x = 0, .y = 0 },
    zl_zoom: f64 = 0,
    zl_max: f64 = 22,
    /// The answer of `coarsestScale`, and the view that it is for.
    coarsest: ?struct { cam: camera.Camera, step: u4, scale: i32, finer: f64 } = null,
    /// Set by the host on an OS memory warning; served at the next safe point.
    trim_requested: bool = false,
    /// True while a host surface is attached and frames can run. False between
    /// detachSurface and attachSurface, when the core stands with no view.
    surface_attached: bool = false,
    /// The host's declared logical viewport, and authoritative over anything
    /// derived from the surface: across a rotation a swapchain keeps reporting
    /// the OLD extent, which inverts the aspect and skews every rotated frame.
    host_pt_w: f32 = 0,
    host_pt_h: f32 = 0,
    schemes: [MAX_SCHEMES]Scheme = undefined,
    n_schemes: usize = 0,

    /// The authoritative S-52 display state. Edit via get/setMariner.
    mariner: Mariner = undefined,
    /// The colors of the picture that is up, or null before the first one. A
    /// change of the scheme shows some frames later, when its scene is built.
    shown_scheme: ?Scheme = null,
    /// The colors of the last style, and the scene that was there before it.
    style_scheme: Scheme = cc.TILE57_SCHEME_DAY,
    style_scene: u64 = 0,
    /// The style is stale and has to be rebuilt before the next frame. Set by
    /// any mariner change: in charttable the mariner lives in the STYLE, not in
    /// a uniform, so applying one means building the style again and setting
    /// it. That is a relayout of the resident tiles and no more — the tiles
    /// themselves carry tokens and raw depths and never change.
    style_dirty: bool = true,
    /// The palette the sprite sheet was baked FOR. A symbol carries its colours
    /// in its artwork, so the sheet is what decides whether symbols and complex
    /// line styles are day-bright or night-dim, and a scheme change has to load
    /// the sheet for the new palette.
    sprite_scheme: ?Scheme = null,
    /// The density that a sheet was asked for. The sheet can have a smaller scale, where
    /// the device cannot hold it.
    sprite_density: f32 = 0,
    /// The app's atlas cache dir ($HOME/Library/Caches/lookout/...), or null.
    assets_root: ?[]u8 = null,
    atlases_ready: bool = false, // see ensureAtlases: loaded at first use, not at open
    engine_max_zoom: f64 = 24, // deepest zoom the chart/compositor serves
    /// The distinct SCAMIN denominators the open library carries, ascending.
    /// The style splits its `_scamin` layers into one bucket per value, each
    /// with a native fractional minzoom, so a feature appears at its exact
    /// display scale with no per-frame work. Collected once per composition.
    scamin: []i32 = &.{},
    /// The label languages the open charts state, as ISO 639-2 codes. A shell
    /// offers the mariner these and nothing else, because a
    /// `preferred_language` outside the set draws the portrayed name.
    /// Collected with `scamin`, from the same charts.
    languages: []const [:0]u8 = &.{},
    /// The same codes as a C pointer array, so the ABI hands them over with no
    /// allocation at the call. Rebuilt with `languages`.
    language_ptrs: []const [*:0]const u8 = &.{},
    /// The glyph face handed to the overlay store, and the em size its pixel
    /// metrics are measured at (tile57 writes it into the sheet's index).
    glyph_face: GlyphFace = undefined,
    glyph_em_px: f32 = 24,

    /// The wasm plugin layer, once something has asked for it (LOOKOUT_PLUGINS
    /// at open, or lookout_plugins_load). Null costs nothing: no threads, no
    /// stores, no runtime.
    plugins: ?*PluginSystem = null,
    /// The draft of the boat and the water below the keel, in meters. See `setBoat`.
    boat: ?shallow.Boat = null,
    /// The warning of a danger ahead. See `setAhead`.
    ahead_on: bool = true,
    /// See `noteUnread`. The thread of `lookahead` reads it.
    unread: std.atomic.Value(bool) = .init(false),
    boat_height: ?f64 = null,
    /// Where installed plugins live, on platforms whose environment names no
    /// place (Android: the files dir has no path in the environment). Set by
    /// the shell before the plugin layer comes up; null takes the platform
    /// default in plugin/host/install.zig.
    plugin_install_root: ?[]u8 = null,
    /// The plugin settings the shell saved, until their plugins load. Here and
    /// not in the plugin layer, because the shell gives them before there is one.
    plugin_saved: if (plugins_on) ?phost.SavedConfigs else void = if (plugins_on) null else {},

    /// The retained chart overlay: what plugins post and what the core draws
    /// over the chart. The handle owns it, because the marks below go into it
    /// and they exist with no plugin layer at all.
    overlay: ov.Store = undefined,
    /// The mariner's markers, read at open and written on every change.
    markers: marks.Store = undefined,
    /// The raster underlay: the mariner's picture charts, served to charttable
    /// as raster sources (ct/raster.zig).
    rasters: craster.Rasters = undefined,
    /// Host.raster_bindings points into this; refilled by ensureStyle.
    raster_bind_buf: [craster.MAX_SETS]cthost.RasterBinding = undefined,
    /// The palette the marker geometry was posted for. The marks carry their
    /// colour as RGBA rather than a plugin palette token, so a scheme change
    /// has to re-post them; comparing here is what notices.
    markers_scheme: ov.Scheme = .day,
    /// The charts that are known and not ready. Owned.
    waits: []waiting.Mark = &.{},
    /// The places that a better chart would show with more detail.
    betters: []waiting.Mark = &.{},
    /// The views that their words and their outlines were placed for, and the
    /// palette of the words.
    words_at: ?waiting.Pose = null,
    outlines_at: ?waiting.Pose = null,
    waits_scheme: ov.Scheme = .day,
    /// The places of the open charts, for the gray ground where one is not drawn yet.
    places: std.ArrayList(undrawn.Chart) = .empty,
    /// The words on that ground, and the palette that they have.
    undrawn_words: undrawn.Words = .{},
    undrawn_scheme: ov.Scheme = .day,
    /// Since when the picture is of a much wider view, see `roughFor`.
    rough_ms: ?i64 = null,
    /// What goes to the GPU above the chart while such a place is in the view: the ground,
    /// and the rest of the overlay from the same origin.
    above: std.ArrayList(ov.Vertex) = .empty,
    above_letters: std.ArrayList(ctscene.Quad) = .empty,
    above_gen: u64 = 0,
    /// The hash of `above` and `above_letters` in the generation `above_gen`.
    ground_hash: u64 = 0,
    /// The host still shows the last picture, and no render has to repeat it.
    keeps_picture: bool = false,
    /// What the last picture was drawn from. Null when it did not come to its end.
    picture: ?Drawing = null,
    /// The uniforms of the overlay on the GPU
    above_uniforms: cthost.Uniforms = std.mem.zeroes(cthost.Uniforms),
    /// The generation of the overlay that the GPU has when nothing is below it.
    plain_gen: ?u64 = null,

    /// Follow mode and course-up, off until a shell turns them on.
    follow: Follow = .{},
    glide: Glide = .{},
    /// The point of the last zoom on a symbol, and the place of that symbol.
    zoom_on: ?struct { x: f32, y: f32, ms: i64, at: ?camera.Vec2 } = null,
    /// Since when the last picture stays up, as the renderer has nothing yet
    /// for a view that the chart jumped to. 0 when it does not.
    hold_ms: i64 = 0,
    /// Own ship between fixes, and where this frame draws it (lon, lat).
    ship: ShipDisplay = .{},
    ship_at: ?[2]f64 = null,

    /// Hide the chart WHERE A PICTURE COVERS IT, and keep it everywhere else.
    /// The underlay moves in front of the whole chart instead of only its area
    /// fills, so this needs no rebuild and no second scene. Flip it over a
    /// feature: anything that moves is a real disagreement between the chart and
    /// the picture.
    chart_hidden: bool = false,

    /// The physical size multiplier for symbols and text (S-52 sizes are in
    /// millimetres). Uniform-only in charttable, so it never rebuilds a style.
    render_size_scale: f32 = 1.0,

    /// $LOOKOUT_PHASE_PROF=<path>: per-frame phase timings, written as CSV.
    /// Null unless asked for, and every probe is behind `if (prof)`. On the
    /// heap: the rows are 512 KB, and a Debug build copies an optional struct
    /// onto the stack to compare it with null.
    frame_prof: ?*FrameProf = null,
    prof_checked: bool = false,
    /// The view box last handed to the plugin broker, as min_lat, min_lon,
    /// max_lat, max_lon — so an unmoved camera skips the handoff entirely.
    last_view_box: ?[4]f64 = null,
    /// The SCAMIN latitude the current style was built at. See STYLE_LAT_DRIFT.
    style_lat: f64 = 0,
    /// The viewing date of the style in the renderer. See `viewingDate`.
    style_date: [9]u8 = @splat(0),
    /// True when the style in the renderer is for a view with north up.
    style_north_up: bool = false,
    /// The day of now on board. A test gives its own.
    today: *const fn () ?clock.Day = clock.localDay,
    /// ensureStyle's own microseconds, handed up from prepareFrame.
    prof_style_us: i64 = 0,

    // ---- lifecycle ----------------------------------------------------------
    /// Open ONE baked chart (.pmtiles).
    pub fn open(alloc: std.mem.Allocator, chart_path: [:0]const u8, opts: OpenOptions) !*Lookout {
        return openCharts(alloc, &.{chart_path}, opts);
    }

    /// Open MANY baked charts and compose them (a chart library). Bad charts are
    /// skipped; composing kicks in automatically when more than one loads.
    pub fn openCharts(alloc: std.mem.Allocator, paths: []const [:0]const u8, opts: OpenOptions) !*Lookout {
        const self = try create(alloc, opts);
        errdefer self.close();
        const t0 = clock.ticksMs();
        self.openChartPaths(paths);
        const t1 = clock.ticksMs();
        try self.finishOpen();
        const t2 = clock.ticksMs();
        std.debug.print("open: {d} charts opened in {d} ms, compose+partition in {d} ms\n", .{ self.charts.items.len, t1 - t0, t2 - t1 });
        return self;
    }

    /// What the charts that draw from their own files can keep in memory together: a
    /// quarter of the device. Under 256 MB a view runs its rules again and again,
    /// so a smaller limit is only for a device that has less than 1 GB.
    fn liveMemory(device: u64) usize {
        const mb: u64 = 1 << 20;
        return @intCast(std.math.clamp(device / 4, if (device < 1024 * mb) 128 * mb else 256 * mb, 768 * mb));
    }

    fn create(alloc: std.mem.Allocator, opts: OpenOptions) !*Lookout {
        cc.tile57_set_tiles_memory(liveMemory(std.process.totalSystemMemory() catch 0));
        const dbg = std.c.getenv("LOOKOUT_TIMING") != null;
        var t = clock.ticksMs();
        cc.tile57_warmup();
        if (dbg) {
            std.debug.print("  warmup {d} ms\n", .{clock.ticksMs() - t});
            t = clock.ticksMs();
        }
        const self = try alloc.create(Lookout);
        self.* = .{
            .alloc = alloc,
            .ct = undefined,
            .surface_attached = opts.want_window or opts.native_handle != null,
            .overlay = ov.Store.init(alloc),
            .markers = if (marks.defaultPathAlloc(alloc)) |p| blk: {
                defer alloc.free(p);
                break :blk marks.Store.open(alloc, p, clock.wallMs());
            } else marks.Store.init(alloc),
            .rasters = craster.Rasters.init(alloc),
            .file_watch = .init(alloc),
        };
        // After the struct is in place: the tile workers take a pointer to the
        // engine lock that lives in it, so the Host cannot be built before its
        // home address exists. Nothing owns anything yet if it fails, except
        // the two stores just built, so they go back by hand — close() cannot
        // run against a handle whose renderer was never created.
        self.ct = cthost.Host.init(alloc, &self.engine_mu, .{
            .width = opts.width,
            .height = opts.height,
            .want_window = opts.want_window,
            .want_msaa = opts.want_msaa,
            .native_handle = opts.native_handle,
            .native_kind = opts.native_kind,
        }) catch |e| {
            self.overlay.deinit();
            self.markers.deinit();
            self.rasters.deinit();
            alloc.destroy(self);
            return e;
        };
        self.cam = self.ct.camera();
        // The underlay's drain rides the map's own update tick.
        self.ct.raster_pump = rasterPump;
        self.ct.raster_pump_ctx = self;
        // The mariner's chart links, read before the shell can have asked for
        // anything. Beside the marks, because both are the mariner's own state
        // and neither belongs to a chart. Nothing resolves until the shell
        // supplies a fetcher (setHttpProvider).
        self.links = clinks.Links.init(alloc, self.linksSink());
        self.links.relay = .{ .ctx = self, .deliver = pics.Pictures.onRelay };
        self.pictures = pics.Pictures.init(alloc);
        if (opts.link_store) if (marks.supportDirAlloc(alloc)) |d| {
            defer alloc.free(d);
            self.links.openStore(d);
        };
        if (dbg) {
            std.debug.print("  charttable init (Metal device+shaders+pipelines) {d} ms\n", .{clock.ticksMs() - t});
            t = clock.ticksMs();
        }
        self.n_schemes = @min(opts.schemes.len, MAX_SCHEMES);
        for (0..self.n_schemes) |i| self.schemes[i] = opts.schemes[i];
        self.mariner = marinerDefaults();
        // The marks the mariner already had, on the chart before the first
        // frame: they belong to the boat, not to the cell being opened. AFTER
        // the mariner state above, because the marks are posted in the colours
        // of the palette it names.
        self.postMarkers();
        self.assets_root = atlasCacheDir(self.alloc);
        // NOT the atlases: they bake at the display density, and nothing has
        // told us what that is yet — the host cannot call resize() or
        // setPixelDensity() until this returns a handle. Baking here pinned
        // every symbol and glyph at 1.00x and then sampled it upscaled. See
        // ensureAtlases, which runs once the density is known.
        return self;
    }

    /// Load the symbol + glyph atlases, once, at the first build or draw — by
    /// which point the host has declared its density. Both are keyed on that
    /// density, so loading any earlier bakes the wrong sheet.
    ///
    /// The symbol atlas loads again whenever the mariner changes scheme, because
    /// its palette is in its pixels. The glyph atlas does not: SDF coverage is
    /// palette-independent and the scene tints each text range.
    fn ensureAtlases(self: *Lookout) void {
        const dbg = std.c.getenv("LOOKOUT_TIMING") != null;
        var t = clock.ticksMs();
        const density = self.ct.pixelDensity();
        if (self.sprite_scheme == null or self.sprite_scheme.? != self.mariner.scheme or
            self.sprite_density != density)
        {
            self.loadSpriteSheet(density);
            if (dbg) {
                std.debug.print("  loadSpriteSheet {d} ms\n", .{clock.ticksMs() - t});
                t = clock.ticksMs();
            }
        }
        if (self.atlases_ready) return;
        self.atlases_ready = true;
        self.loadGlyphSheet();
        if (dbg) std.debug.print("  loadGlyphSheet {d} ms\n", .{clock.ticksMs() - t});
    }

    /// Read `<cache>/<name>` (the app's own atlas cache), or null on any miss.
    fn readCache(self: *Lookout, name: []const u8) ?[]u8 {
        const root = self.assets_root orelse return null;
        const path = std.fmt.allocPrint(self.alloc, "{s}/{s}", .{ root, name }) catch return null;
        defer self.alloc.free(path);
        const io = std.Io.Threaded.global_single_threaded.io();
        return std.Io.Dir.cwd().readFileAlloc(io, path, self.alloc, .limited(256 * 1024 * 1024)) catch null;
    }

    /// Write `<cache>/<name>`. Best-effort: the atlas is already uploaded, so a
    /// failure just means the next open re-bakes.
    fn writeCache(self: *Lookout, name: []const u8, bytes: []const u8) void {
        const root = self.assets_root orelse return;
        const path = std.fmt.allocPrint(self.alloc, "{s}/{s}", .{ root, name }) catch return;
        defer self.alloc.free(path);
        const io = std.Io.Threaded.global_single_threaded.io();
        writeWhole(io, path, bytes) catch {};
    }

    /// Under another name first, so another window reads the old file or the new one,
    /// and never a part. A file that a power cut damages is found when it is read.
    fn writeWhole(io: std.Io, path: []const u8, bytes: []const u8) !void {
        var f = try std.Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
        defer f.deinit(io);
        try f.file.writeStreamingAll(io, bytes);
        try f.replace(io);
    }

    // The SDF label-glyph sheet: from the app cache if present, else baked
    // once from the embedded catalogue and cached. charttable takes the sheet
    // as pixels plus tile57's own index JSON — the two agree on the format
    // already (em_px, pad, per-glyph UVs and EM-unit metrics), so nothing is
    // converted here and no fontnik PBFs exist anywhere in this stack.
    //
    // ONE FACE. charttable's assets carry one atlas, so bold and italic
    // labels draw in the regular face until it grows them.
    fn loadGlyphSheet(self: *Lookout) void {
        if (self.readCache("glyph.png")) |png_b| {
            defer self.alloc.free(png_b);
            if (self.readCache("glyph.json")) |json| {
                defer self.alloc.free(json);
                if (self.giveGlyphSheet(png_b, json)) return;
            }
        }
        var assets: cc.tile57_assets = std.mem.zeroes(cc.tile57_assets);
        var err: cc.tile57_error = undefined;
        if (cc.tile57_bake_glyph_sdf(&assets, &err) != cc.TILE57_OK) return;
        defer cc.tile57_assets_free(&assets);
        if (assets.sprite_png == null or assets.sprite_json == null) return;
        const png_b = assets.sprite_png[0..assets.sprite_png_len];
        const json = assets.sprite_json[0..assets.sprite_json_len];
        if (self.giveGlyphSheet(png_b, json)) {
            self.writeCache("glyph.png", png_b);
            self.writeCache("glyph.json", json);
        }
    }

    /// Decode the sheet and hand it over. The decode is ours because
    /// charttable's glyph door takes pixels, not a PNG. It is one sheet at
    /// startup, so the cost is paid once.
    fn giveGlyphSheet(self: *Lookout, png_bytes: []const u8, json: []const u8) bool {
        var arena = std.heap.ArenaAllocator.init(self.alloc);
        defer arena.deinit();
        const img = ctpng.read(arena.allocator(), png_bytes) catch |e| {
            std.debug.print("glyph sheet: {s}\n", .{@errorName(e)});
            return false;
        };
        if (!self.ct.setGlyphSheet(json, img.rgba, img.w, img.h)) return false;
        // The em size the sheet's metrics are measured at. The overlay store
        // lays canvas text out in EM units and the atlas answers in pixels, so
        // without this every plugin label would be the wrong size.
        if (std.json.parseFromSlice(std.json.Value, self.alloc, json, .{})) |parsed| {
            defer parsed.deinit();
            if (parsed.value == .object) {
                if (parsed.value.object.get("em_px")) |v| switch (v) {
                    .integer => |i| self.glyph_em_px = @floatFromInt(i),
                    .float => |f| self.glyph_em_px = @floatCast(f),
                    else => {},
                };
            }
        } else |_| {}
        std.debug.print("glyph sheet: {d}x{d}, em {d:.0}\n", .{ img.w, img.h, self.glyph_em_px });
        return true;
    }

    /// The largest sprite-sheet texture dimension this platform can hold as ONE
    /// texture. Real iOS devices report 16384, but a 3x symbol atlas is ~10.9k px
    /// tall (~268 MB RGBA) and such a texture UPLOADS ONLY PARTIALLY on device —
    /// the un-populated rows sample black, so symbols and line-style patterns
    /// packed low in the sheet render as solid-black blobs. Cap iOS (device AND
    /// simulator) at 8192 so the bake reduces its scale to fit; macOS is fine.
    fn spriteMaxDim() u32 {
        const bi = @import("builtin");
        if (std.c.getenv("LOOKOUT_MAXDIM")) |m| {
            if (std.fmt.parseInt(u32, std.mem.sliceTo(m, 0), 10) catch null) |v| return v;
        }
        return if (bi.os.tag == .ios or bi.os.tag == .tvos) 8192 else 16384;
    }

    /// A PNG's declared size, straight out of the IHDR. The whole sheet does
    /// not have to be decoded to find out whether the device will take it —
    /// charttable decodes it if we accept it.
    fn pngSize(bytes: []const u8) ?[2]u32 {
        if (bytes.len < 24) return null;
        const w = std.mem.readInt(u32, bytes[16..20], .big);
        const h = std.mem.readInt(u32, bytes[20..24], .big);
        if (w == 0 or h == 0) return null;
        return .{ w, h };
    }

    /// The S-52 sprite sheet for the mariner's scheme, with the area patterns.
    ///
    /// To draw it takes 0.4 s, so the app cache keeps it as one file that is ready to
    /// use. The name has all that changes it: the scheme, as the artwork is colored, the
    /// density of the display, and the largest texture. The folder is that of the engine.
    /// A file that is damaged is as good as none.
    fn loadSpriteSheet(self: *Lookout, density: f32) void {
        const scheme = self.mariner.scheme;
        // Claimed before the work, not after it: a bake that fails must not be
        // retried on every frame that follows.
        self.sprite_scheme = scheme;
        self.sprite_density = density;
        var room: [64]u8 = undefined;
        const name = sheetName(&room, scheme, density) catch return;

        if (self.readCache(name)) |bytes| {
            defer self.alloc.free(bytes);
            if (Sprite.fromBytes(self.alloc, bytes)) |r| {
                const sprite, const note = r;
                self.useSprite(sprite, @bitCast(@as(u32, @truncate(note))), "cache");
                return;
            } else |_| {}
        }
        var made, const scale = self.bakeSprite(scheme, density) orelse return;
        // Before it is in use: the symbols of one chart or of another style are not in it.
        if (made.whole) if (made.sprite.toBytes(self.alloc, @as(u32, @bitCast(scale)))) |bytes| {
            defer self.alloc.free(bytes);
            self.writeCache(name, bytes);
        } else |_| {};
        self.useSprite(made.sprite, scale, "baked");
    }

    /// The density is whole: 1.33 is the sheet of another screen than 1.3333334.
    fn sheetName(room: *[64]u8, scheme: Scheme, density: f32) ![]const u8 {
        return std.fmt.bufPrint(room, "sheet-{s}@{d}-{d}.ready", .{ schemeName(scheme), density, spriteMaxDim() });
    }

    fn useSprite(self: *Lookout, sprite: Sprite, scale: f32, from: []const u8) void {
        const scheme = self.mariner.scheme;
        std.debug.print("sprite sheet {s} {d}x{d} @ {d:.2}x ({s})\n", .{ schemeName(scheme), sprite.width, sprite.height, scale, from });
        self.ct.setSprite(sprite, scale, scheme);
        self.reapplyAltSprites(); // the new sheet lost the alt style's cells
    }

    /// Draw the sheet at the density of the display. iOS cannot take the full-density
    /// result as one texture, so the scale shrinks until it fits spriteMaxDim(). The
    /// second value is that scale.
    fn bakeSprite(self: *Lookout, scheme: Scheme, density: f32) ?struct { cthost.Host.Loaded, f32 } {
        // The patterns are the same for each density.
        var pat: cc.tile57_assets = std.mem.zeroes(cc.tile57_assets);
        var err: cc.tile57_error = undefined;
        const ok = cc.tile57_bake_sprite_patterns(null, 1, scheme, &pat, &err) == cc.TILE57_OK;
        defer if (ok) cc.tile57_assets_free(&pat);
        const patterns: ?cthost.Host.Sheet = if (ok and pat.pattern_png != null and pat.pattern_json != null) .{
            .json = pat.pattern_json[0..pat.pattern_json_len],
            .png = pat.pattern_png[0..pat.pattern_png_len],
        } else null;

        const max_dim: u32 = spriteMaxDim();
        var scale: f32 = density;
        for (0..4) |_| {
            var assets: cc.tile57_assets = std.mem.zeroes(cc.tile57_assets);
            if (cc.tile57_bake_sprite_mln(null, @floatCast(scale), scheme, &assets, &err) != cc.TILE57_OK) return null;
            defer cc.tile57_assets_free(&assets);
            if (assets.sprite_png == null or assets.sprite_json == null) return null;
            const png_bytes = assets.sprite_png[0..assets.sprite_png_len];
            const size = pngSize(png_bytes) orelse return null;
            const largest = @max(size[0], size[1]);
            if (largest > max_dim) {
                const fit = @as(f32, @floatFromInt(max_dim)) / @as(f32, @floatFromInt(largest));
                scale = @max(1.0, scale * fit * 0.98); // 2% slack for packer variance
                std.debug.print("sprite sheet {d}x{d} exceeds max texture {d}; rebaking at {d:.2}x\n", .{ size[0], size[1], max_dim, scale });
                continue;
            }
            const made = cthost.Host.loadSprite(self.alloc, .{ .json = assets.sprite_json[0..assets.sprite_json_len], .png = png_bytes }, patterns) catch return null;
            return .{ made, scale };
        }
        return null;
    }

    /// A file that did not open, and the words of the engine for it.
    pub const Refused = struct {
        path: [:0]u8,
        reason: [:0]u8,
        /// Of one that opened, and failed while it was drawn.
        place: ?undrawn.Chart = null,

        fn free(self: Refused, a: std.mem.Allocator) void {
            a.free(self.path);
            a.free(self.reason);
        }
    };

    /// The file at `i` of those that did not open. One that opens later is off the list.
    pub fn chartRefused(self: *const Lookout, i: usize) ?*const Refused {
        return if (i < self.refused.items.len) &self.refused.items[i] else null;
    }

    fn noteOpened(self: *Lookout, path: []const u8) void {
        for (self.refused.items, 0..) |f, i| if (std.mem.eql(u8, f.path, path)) {
            self.refused.orderedRemove(i).free(self.alloc);
            self.faultsChanged();
            return;
        };
    }

    /// The path at `i` of the open charts that lack an update. Such a chart draws as a
    /// complete one does.
    pub fn chartLacking(self: *const Lookout, i: usize) ?[:0]const u8 {
        return if (i < self.lacking.items.len) self.lacking.items[i] else null;
    }

    fn noteLacking(self: *Lookout, path: []const u8, lacks: bool) void {
        const at = for (self.lacking.items, 0..) |p, i| {
            if (std.mem.eql(u8, p, path)) break i;
        } else null;
        if ((at != null) == lacks) return;
        self.faultsChanged();
        if (at) |i| return self.alloc.free(self.lacking.orderedRemove(i));
        const own = self.alloc.dupeSentinel(u8, path, 0) catch return;
        self.lacking.append(self.alloc, own) catch self.alloc.free(own);
    }

    /// One number for all charts of the program: another chart that opens in the place
    /// of this one has lists of its own, and a count can be the same for other files.
    var faults: std.atomic.Value(u32) = .init(0);

    fn faultsChanged(_: *Lookout) void {
        _ = faults.fetchAdd(1, .monotonic);
    }

    /// Another number each time that `chartRefused` or `chartLacking` have other files.
    pub fn chartFaults(_: *const Lookout) u32 {
        return faults.load(.monotonic);
    }

    fn noteRefused(self: *Lookout, path: []const u8, reason: []const u8) void {
        std.debug.print("skip '{s}': {s}\n", .{ path, reason });
        self.noteOpened(path);
        self.noteLacking(path, false);
        self.faultsChanged();
        const own = self.alloc.dupeSentinel(u8, path, 0) catch return;
        const why = self.alloc.dupeSentinel(u8, reason, 0) catch return self.alloc.free(own);
        self.refused.append(self.alloc, .{ .path = own, .reason = why }) catch {
            self.alloc.free(own);
            self.alloc.free(why);
        };
    }

    /// One file on its way in: the chart, or why there is none.
    const Slot = struct {
        chart: ?*cc.tile57_chart = null,
        err: cc.tile57_error = std.mem.zeroes(cc.tile57_error),
        /// The chart draws from its own file, and an update is missing or damaged.
        lacks: bool = false,

        /// Touches nothing but the file, so any thread can do it.
        fn open(path: [:0]const u8) Slot {
            var s: Slot = .{};
            if (zips.holds(path)) {
                s.chart = zips.open(path, &s.err);
            } else {
                const ask = if (isSource(path)) &cc.tile57_chart_open_tiles else &cc.tile57_chart_open;
                if (ask(path.ptr, &s.chart, &s.err) != cc.TILE57_OK) s.chart = null;
            }
            if (isSource(path)) if (s.chart) |c| {
                s.lacks = isIncomplete(c);
            };
            return s;
        }

        /// The library cannot tell this: it reads no update of a chart file.
        fn isIncomplete(chart: *cc.tile57_chart) bool {
            var out: ?[*]u8 = null;
            var len: usize = 0;
            var err: cc.tile57_error = undefined;
            if (cc.tile57_chart_report(chart, @ptrCast(&out), &len, &err) != cc.TILE57_OK) return true;
            const text = out orelse return true;
            defer cc.tile57_free(text);
            return std.mem.startsWith(u8, text[0..len], "{\"complete\":false");
        }

        fn why(self: *const Slot) []const u8 {
            const text = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&self.err.message)), 0);
            return if (text.len > 0) text else "the chart could not be read";
        }
    };

    /// The base file of a cell, as a chart office gives it. tile57 takes its updates
    /// from the same folder.
    fn isSource(path: []const u8) bool {
        return std.ascii.endsWithIgnoreCase(path, ".000");
    }

    /// Takes in what `Slot.open` brought. False when there is no chart.
    fn take(self: *Lookout, slot: *const Slot, path: [:0]const u8) bool {
        const chart = slot.chart orelse {
            self.noteRefused(path, slot.why());
            return false;
        };
        self.charts.append(self.alloc, chart) catch {
            cc.tile57_chart_close(chart);
            self.noteRefused(path, "there is not enough memory");
            return false;
        };
        self.noteOpened(path);
        self.noteLacking(path, slot.lacks);
        self.noteChartDir(path);
        return true;
    }

    /// Open every path, in parallel. A real library is thousands of cells and
    /// each open is an openat + stat + mmap and a metadata/coverage decode —
    /// mostly waiting on the filesystem (charts usually sit on Android's
    /// FUSE-backed storage), so serially this dominates the whole open.
    /// Charts land in their path's slot, so the composed order is the caller's
    /// regardless of which worker got there first.
    fn openChartPaths(self: *Lookout, paths: []const [:0]const u8) void {
        if (paths.len <= 1) {
            for (paths) |p| self.addChartPath(p);
            return;
        }
        const slots = self.openPathsToSlots(paths);
        if (slots.len == 0) {
            for (paths) |p| self.addChartPath(p); // no room for the slots: serial
            return;
        }
        defer self.alloc.free(slots);

        for (slots, paths) |*slot, p| _ = self.take(slot, p);
    }

    /// Open every path in parallel into a slots array the caller owns and
    /// frees. Touches nothing a build worker shares — safe WITHOUT the
    /// engine lock, which is what lets a whole library arrive behind a
    /// drawing chart. Empty on allocation failure: fall back to serial.
    fn openPathsToSlots(self: *Lookout, paths: []const [:0]const u8) []Slot {
        const slots = self.alloc.alloc(Slot, paths.len) catch return &.{};
        openInto(paths, slots, std.Thread.getCpuCount() catch 1);
        return slots;
    }

    /// Opens each path into its slot, on `cpus` threads with this one.
    fn openInto(paths: []const [:0]const u8, slots: []Slot, cpus: usize) void {
        @memset(slots, .{});

        const W = struct {
            fn run(ps: []const [:0]const u8, out: []Slot, next: *std.atomic.Value(usize)) void {
                while (true) {
                    const i = next.fetchAdd(1, .monotonic); // claim, don't partition: cells vary in size
                    if (i >= ps.len) return;
                    out[i] = .open(ps[i]);
                }
            }
        };

        var next = std.atomic.Value(usize).init(0);
        var threads: [8]std.Thread = undefined;
        const want = @min(@max(cpus, 1), threads.len + 1) - 1; // this thread works too
        var spawned: usize = 0;
        while (spawned < want) : (spawned += 1) {
            threads[spawned] = std.Thread.spawn(.{}, W.run, .{ paths, slots, &next }) catch break;
        }
        W.run(paths, slots, &next);
        for (threads[0..spawned]) |t| t.join();
    }

    /// Charts that open while the ones near the view are on the screen.
    const Behind = struct {
        names: std.heap.ArenaAllocator,
        paths: []const [:0]const u8,
        slots: []Slot,
        steps: []std.atomic.Value(Step),
        /// `chartsSooner` made it.
        asked: bool = false,
        thread: ?std.Thread = null,
        next: std.atomic.Value(usize) = .init(0),
        stop: std.atomic.Value(bool) = .init(false),
        done: std.atomic.Value(bool) = .init(false),

        /// What became of a file. One that is `gone` comes with other charts, before these.
        const Step = enum(u8) { waits, opens, here, gone };

        fn run(b: *Behind) void {
            // The picture needs the other half.
            const want = @max(1, (std.Thread.getCpuCount() catch 1) / 2) - 1;
            var threads: [8]std.Thread = undefined;
            var spawned: usize = 0;
            while (spawned < @min(want, threads.len)) : (spawned += 1) {
                threads[spawned] = std.Thread.spawn(.{}, work, .{b}) catch break;
            }
            b.work();
            for (threads[0..spawned]) |t| t.join();
            b.done.store(true, .release);
        }

        fn work(b: *Behind) void {
            while (!b.stop.load(.monotonic)) {
                const i = b.next.fetchAdd(1, .monotonic);
                if (i >= b.paths.len) return;
                if (b.steps[i].cmpxchgStrong(.waits, .opens, .acq_rel, .acquire) != null) continue;
                b.slots[i] = .open(b.paths[i]);
                // Somebody took it meanwhile. The slot closes with the others.
                _ = b.steps[i].cmpxchgStrong(.opens, .here, .acq_rel, .acquire);
            }
        }

        /// Takes a file away. `here` comes with its chart, or with why there is none.
        /// One that opens just now `waits`, as it then opens anew.
        fn give(b: *Behind, i: usize, slot: *Slot) Step {
            switch (b.steps[i].swap(.gone, .acq_rel)) {
                .gone => return .gone,
                .waits, .opens => return .waits,
                .here => {
                    slot.* = b.slots[i];
                    b.slots[i] = .{};
                    return .here;
                },
            }
        }

        fn left(b: *const Behind) usize {
            var n: usize = 0;
            for (b.steps) |*s| n += @intFromBool(s.load(.monotonic) != .gone);
            return n;
        }

        fn deinit(b: *Behind, gpa: std.mem.Allocator) void {
            b.stop.store(true, .monotonic);
            if (b.thread) |t| t.join();
            for (b.slots) |s| if (s.chart) |c| cc.tile57_chart_close(c);
            b.names.deinit();
            gpa.destroy(b);
        }
    };

    /// Opens `paths` on a thread of its own. They come to the picture together, with
    /// `landBehind`.
    pub fn chartsBehind(self: *Lookout, paths: []const [*:0]const u8) !void {
        const b = try self.newBehind(paths) orelse return;
        self.startBehind(b);
    }

    /// Those of `paths` that still open behind the picture come to it before the others.
    pub fn chartsSooner(self: *Lookout, paths: []const [*:0]const u8) !void {
        const all = self.behind.items.len;
        const b = try self.newBehind(paths) orelse return;
        for (b.paths, b.slots, b.steps) |p, *slot, *step| {
            step.raw = .gone;
            find: for (self.behind.items[0..all]) |other| for (other.paths, 0..) |q, i| {
                if (!std.mem.eql(u8, p, q)) continue;
                step.raw = other.give(i, slot);
                if (step.raw != .gone) break :find;
            };
        }
        if (b.left() == 0) return b.deinit(self.alloc);
        b.asked = true;
        self.startBehind(b);
    }

    fn startBehind(self: *Lookout, b: *Behind) void {
        b.thread = std.Thread.spawn(.{}, Behind.run, .{b}) catch null;
        if (b.thread == null) b.run();
        self.behind.appendAssumeCapacity(b);
    }

    /// With room for it in `behind`
    fn newBehind(self: *Lookout, paths: []const [*:0]const u8) !?*Behind {
        if (paths.len == 0) return null;
        try self.behind.ensureUnusedCapacity(self.alloc, 1);
        const b = try self.alloc.create(Behind);
        b.* = .{ .names = .init(self.alloc), .paths = &.{}, .slots = &.{}, .steps = &.{} };
        errdefer b.deinit(self.alloc);
        const a = b.names.allocator();
        const own = try a.alloc([:0]const u8, paths.len);
        for (paths, own) |p, *o| o.* = try a.dupeSentinel(u8, std.mem.span(p), 0);
        b.slots = try a.alloc(Slot, paths.len);
        @memset(b.slots, .{});
        b.steps = try a.alloc(std.atomic.Value(Behind.Step), paths.len);
        @memset(b.steps, .init(.waits));
        b.paths = own;
        return b;
    }

    /// How many files `chartsBehind` has that are not in the picture yet.
    pub fn chartsWaiting(self: *const Lookout) usize {
        var n: usize = 0;
        for (self.behind.items) |b| n += b.left();
        return n;
    }

    /// True until each file that `chartsSooner` took is in the composition that draws, or
    /// is refused.
    pub fn chartsLoading(self: *const Lookout) bool {
        for (self.behind.items) |b| if (b.asked) return true;
        return self.recomposing;
    }

    /// The charts that are open now join the picture. The composition of before draws
    /// until the new one is made.
    fn landBehind(self: *Lookout) void {
        if (self.behind.items.len == 0 or self.loading or self.recomposing or self.adding) return;
        const b = for (self.behind.items, 0..) |b, i| {
            if (!b.done.load(.acquire)) continue;
            _ = self.behind.orderedRemove(i);
            break b;
        } else return;
        defer b.deinit(self.alloc);
        const before = self.charts.items.len;
        self.engine_mu.lock();
        for (b.slots, b.paths, b.steps) |*slot, p, *step| {
            if (step.load(.acquire) == .gone) continue;
            _ = self.take(slot, p);
            slot.chart = null;
        }
        self.engine_mu.unlock();
        if (self.charts.items.len > before) self.recompose();
    }

    /// Add baked charts to the open library and compose again.
    ///
    /// Answers how many opened. A chart that does not open is skipped, as at
    /// open. The composition is rebuilt on a worker, so the chart on screen
    /// keeps drawing from the old one until the new one lands: charts arriving
    /// must never blank the display of the charts already there.
    pub fn chartsAdd(self: *Lookout, paths: []const [:0]const u8) usize {
        if (paths.len == 0) return 0;
        // Only one add may run at a time. The api lock is dropped during
        // the file opens below, so without this flag a second add could pass
        // the entry poll while the first is still running, leaving two
        // compose workers over one chart list and an unjoined thread. The
        // wait releases the api lock so the in-flight add can reacquire it
        // and finish.
        while (self.adding) {
            self.apiUnlock();
            sleepMs(2);
            self.apiLock();
        }
        self.adding = true;
        defer self.adding = false;
        // A build already running was started without these charts. Take it
        // first, then start one that has them.
        self.pollCompose(true);
        // The OPENS run outside BOTH locks: they are file reads that touch
        // nothing a build worker or another api call shares, and a whole
        // library arriving at once (the link-first startup adds thousands)
        // must not freeze the frame loop for the duration. The api lock is
        // dropped for the opens — the CALLER of the add must therefore keep
        // the handle alive until it returns (the shells' close paths already
        // serialize against it). Only the append mutates `charts`, which a
        // build worker reads, so only the append relocks.
        self.apiUnlock();
        const opened = self.openPathsToSlots(paths);
        self.apiLock();
        defer if (opened.len > 0) self.alloc.free(opened);
        self.engine_mu.lock();
        const before = self.charts.items.len;
        if (opened.len == 0) {
            // No room for the slots: serially, under the lock — slower,
            // never wrong.
            for (paths) |p| self.addChartPath(p);
        } else for (opened, paths) |*slot, p| _ = self.take(slot, p);
        const added = self.charts.items.len - before;
        self.engine_mu.unlock();
        if (added == 0) return 0;
        self.recompose();
        return added;
    }

    /// Composes the charts of now, behind the picture of before.
    fn recompose(self: *Lookout) void {
        // NOT `loading`. That flag means there is nothing to draw yet, and it
        // frees the scene and paints the loader pulse over the window. The
        // charts already open are still drawable, and a mariner adding charts
        // must not lose the chart under the boat while the rest arrive.
        self.compose_prev = self.compose;
        self.recomposing = true;
        self.compose_done.store(false, .release);
        self.compose_result = null;
        self.compose_thread = std.Thread.spawn(.{}, composeWorker, .{self}) catch blk: {
            self.composeWorker();
            break :blk null;
        };
        self.pollCompose(self.compose_thread == null);
    }

    /// A chart that draws from its own file can fail when its first tile is made, and
    /// it takes each tile with it that it has a part of. So it leaves the
    /// composition, and `chartRefused` has its name and the reason. Alone it stays,
    /// as without it there is nothing to compose.
    fn dropFailed(self: *Lookout) void {
        if (self.loading or self.recomposing or self.adding) return;
        if (self.fails_alone) self.noteWorks();
        self.lookForFile();
        if (self.failed_again.take(clock.ticksMs())) {
            self.failed_asked = true;
            self.ct.askAgain();
        }
        const failures = self.ct.tiles.failed();
        if (failures == self.failures_seen) return;
        self.failures_seen = failures;
        var left = false;
        var i: usize = 0;
        while (i < self.charts.items.len) {
            const path = self.chartPath(i) orelse break;
            var err = std.mem.zeroes(cc.tile57_error);
            const status = if (isSource(path)) cc.tile57_chart_tiles_status(self.charts.items[i], &err) else cc.TILE57_OK;
            if (status == cc.TILE57_OK) {
                i += 1;
                continue;
            }
            if (status == cc.TILE57_ERR_IO and self.openAgain(i, path)) {
                i += 1;
                left = true;
                continue;
            }
            const slot: Slot = .{ .err = err };
            self.noteRefused(path, slot.why());
            if (self.charts.items.len == 1) {
                self.fails_alone = true;
                self.failed_asked = false;
                self.file_look_ms = if (status == cc.TILE57_ERR_IO) clock.ticksMs() + file_look_every_ms else null;
                return;
            }
            self.dropped.ensureUnusedCapacity(self.alloc, 1) catch return;
            for (self.refused.items) |*f| if (std.mem.eql(u8, f.path, path)) {
                f.place = placeOfChart(self.charts.items[i]);
            };
            // A build worker reads the list.
            self.engine_mu.lock();
            self.dropped.appendAssumeCapacity(self.charts.orderedRemove(i));
            self.engine_mu.unlock();
            self.alloc.free(self.chart_paths.orderedRemove(i));
            left = true;
        }
        if (left) self.recompose();
    }

    /// The engine reads the file of a chart again by itself, so one that is back draws with
    /// no new failure. It leaves the list of `chartRefused` then.
    fn noteWorks(self: *Lookout) void {
        self.fails_alone = false;
        for (self.charts.items, 0..) |chart, i| {
            const path = self.chartPath(i) orelse return;
            const listed = for (self.refused.items) |f| {
                if (std.mem.eql(u8, f.path, path)) break true;
            } else false;
            if (!listed) continue;
            var err = std.mem.zeroes(cc.tile57_error);
            if (cc.tile57_chart_tiles_status(chart, &err) == cc.TILE57_OK) {
                self.noteOpened(path);
                self.file_look_ms = null;
                self.failed_again.due = !self.failed_asked;
            } else self.fails_alone = true;
        }
    }

    const file_look_every_ms = 5_000;

    /// The file of a chart can come back while nobody moves the map, and then nothing
    /// asks for a tile. This looks whether it is there, and asks for the failed places.
    fn lookForFile(self: *Lookout) void {
        if (!self.fails_alone) self.file_look_ms = null;
        const at = self.file_look_ms orelse return;
        const now = clock.ticksMs();
        if (now < at) return;
        self.file_look_ms = now + file_look_every_ms;
        const path = self.chartPath(0) orelse return;
        const io = std.Io.Threaded.global_single_threaded.io();
        // A chart in a ZIP is there again when the ZIP is.
        const file = if (zips.split(path)) |in| in.archive else path;
        std.Io.Dir.cwd().access(io, file, .{}) catch return;
        if (!self.failed_asked) self.failed_again.due = true;
    }

    /// How long until `dropFailed` has something to do for a chart that failed.
    fn failedMs(self: *Lookout) ?i64 {
        const now = clock.ticksMs();
        if (self.failed_again.dueIn(now)) |ms| return ms;
        return (self.file_look_ms orelse return null) - now;
    }

    const again_ms = 10_000;

    /// An update of the office can replace a chart file while its chart is open. The
    /// file of now takes its place. A file that fails again so soon after that is not
    /// one that changed, and its chart leaves.
    fn openAgain(self: *Lookout, i: usize, path: [:0]const u8) bool {
        const now = clock.ticksMs();
        for (self.again.items) |a| if (std.mem.eql(u8, a.path, path) and now - a.at < again_ms) return false;
        self.dropped.ensureUnusedCapacity(self.alloc, 1) catch return false;
        self.again.ensureUnusedCapacity(self.alloc, 1) catch return false;
        const own = self.alloc.dupe(u8, path) catch return false;
        const slot: Slot = .open(path);
        const chart = slot.chart orelse {
            self.alloc.free(own);
            return false;
        };
        for (self.again.items) |*a| {
            if (!std.mem.eql(u8, a.path, path)) continue;
            self.alloc.free(own);
            a.at = now;
            break;
        } else self.again.appendAssumeCapacity(.{ .path = own, .at = now });
        self.noteOpened(path); // one chart alone stays open when it fails, and is on the list
        self.engine_mu.lock();
        defer self.engine_mu.unlock();
        self.dropped.appendAssumeCapacity(self.charts.items[i]);
        self.charts.items[i] = chart;
        self.noteLacking(path, slot.lacks);
        return true;
    }

    const FileWatch = filewatch.Watch(Slot, placeOfFile, Slot.open, closeSlot);

    fn placeOfFile(path: []const u8) filewatch.Place {
        return if (zips.split(path)) |in| .{ .file = in.archive, .zip = true } else .{ .file = path };
    }

    fn closeSlot(slot: Slot) void {
        if (slot.chart) |c| cc.tile57_chart_close(c);
    }

    /// A person can replace the file of a chart that is open. The chart of now takes its
    /// place, and the picture of before stays until the new one is made.
    fn watchFiles(self: *Lookout) void {
        if (self.loading or self.recomposing or self.adding) return;
        const now = clock.ticksMs();
        if (self.file_watch.due(now)) {
            var from: std.ArrayList([:0]const u8) = .empty;
            defer from.deinit(self.alloc);
            for (self.chart_paths.items) |p| if (isSource(p)) from.append(self.alloc, p) catch return;
            return if (from.items.len > 0) self.file_watch.start(now, from.items) else self.file_watch.rest();
        }
        const changes = self.file_watch.changed() orelse return;
        defer self.file_watch.took();
        var new = false;
        for (changes) |c| {
            const i = for (self.chart_paths.items, 0..) |p, i| {
                if (std.mem.eql(u8, p, c.path)) break i;
            } else self.charts.items.len;
            const chart = c.now.chart orelse {
                // The old chart stays, and the list says that its file does not read.
                if (i < self.charts.items.len) self.noteRefused(c.path, c.now.why());
                continue;
            };
            self.dropped.ensureUnusedCapacity(self.alloc, 1) catch {
                closeSlot(c.now);
                continue;
            };
            if (i >= self.charts.items.len) {
                closeSlot(c.now);
                continue;
            }
            self.engine_mu.lock();
            self.dropped.appendAssumeCapacity(self.charts.items[i]);
            self.charts.items[i] = chart;
            self.engine_mu.unlock();
            self.noteOpened(c.path);
            // The texts beside a new file can be new ones too.
            for (self.texts.items) |*t| if (std.mem.eql(u8, t.cell, std.fs.path.stem(c.path))) {
                t.old = true;
            };
            self.noteLacking(self.chart_paths.items[i], c.now.lacks);
            new = true;
        }
        if (new) self.recompose();
    }

    fn closeDropped(self: *Lookout) void {
        for (self.dropped.items) |chart| cc.tile57_chart_close(chart);
        self.dropped.clearRetainingCapacity();
    }

    fn addChartPath(self: *Lookout, path: [:0]const u8) void {
        const slot: Slot = .open(path);
        _ = self.take(&slot, path);
    }

    /// The archive path of the chart at `i`, as it was opened.
    fn chartPath(self: *Lookout, i: usize) ?[:0]const u8 {
        if (i >= self.chart_paths.items.len) return null;
        return self.chart_paths.items[i];
    }

    /// The archive path of the chart at `i` when an older engine made it and it
    /// can miss a danger. Null for every other one.
    pub fn chartOutdated(self: *Lookout, i: usize) ?[:0]const u8 {
        if (i >= self.charts.items.len) return null;
        var info: cc.tile57_info = undefined;
        cc.tile57_chart_get_info(self.charts.items[i], &info);
        return if (info.outdated) self.chartPath(i) else null;
    }

    /// Record cell name -> directory for one opened archive, and keep the path
    /// itself: a single-chart open binds that archive to the renderer.
    fn noteChartDir(self: *Lookout, path: []const u8) void {
        if (self.alloc.dupeSentinel(u8, path, 0)) |owned| {
            self.chart_paths.append(self.alloc, owned) catch self.alloc.free(owned);
        } else |_| {}
        const base = std.fs.path.basename(path);
        const stem = std.fs.path.stem(base);
        const dir = std.fs.path.dirname(path) orelse ".";
        if (self.chart_dirs.contains(stem)) return;
        const k = self.alloc.dupe(u8, stem) catch return;
        const v = self.alloc.dupe(u8, dir) catch {
            self.alloc.free(k);
            return;
        };
        self.chart_dirs.put(self.alloc, k, v) catch {
            self.alloc.free(k);
            self.alloc.free(v);
        };
    }

    /// The bytes and MIME type of a file a feature of `cell` references, or null
    /// when the chart carries no such file. The bytes belong to the aux handle
    /// and stay valid until close.
    pub fn auxFile(self: *Lookout, cell: []const u8, name: []const u8) ?AuxFile {
        const handle = self.auxHandle(cell) orelse return self.textFile(cell, name);
        var buf: [512]u8 = undefined;
        if (name.len >= buf.len) return null;
        @memcpy(buf[0..name.len], name);
        buf[name.len] = 0;
        var bytes: [*c]const u8 = null;
        var len: usize = 0;
        var mime: [*c]const u8 = null;
        var err: cc.tile57_error = undefined;
        if (cc.tile57_aux_get(handle, @ptrCast(&buf), &bytes, &len, &mime, &err) != cc.TILE57_OK) return null;
        if (bytes == null or len == 0) return null;
        return .{
            .bytes = bytes[0..len],
            .mime = if (mime != null) @ptrCast(mime) else "application/octet-stream",
        };
    }

    /// The aux handle for a cell, opened on the first ask. A cell with no files
    /// caches a null so the miss costs one lookup.
    fn auxHandle(self: *Lookout, cell: []const u8) ?*cc.tile57_aux {
        if (self.aux.get(cell)) |cached| return cached;
        const at = self.chart_dirs.get(cell) orelse return null;
        var buf: [1024]u8 = undefined;
        if (at.len >= buf.len) return null;
        @memcpy(buf[0..at.len], at);
        buf[at.len] = 0;
        var handle: ?*cc.tile57_aux = null;
        var err: cc.tile57_error = undefined;
        _ = cc.tile57_aux_open(@ptrCast(&buf), &handle, &err);
        const k = self.alloc.dupe(u8, cell) catch return handle;
        self.aux.put(self.alloc, k, handle) catch self.alloc.free(k);
        return handle;
    }

    const AuxFile = struct { bytes: []const u8, mime: [*:0]const u8 };

    /// The same for a chart that draws from its own file. Nothing was prepared for it, so
    /// this looks beside that file.
    fn textFile(self: *Lookout, cell: []const u8, name: []const u8) ?AuxFile {
        const mime = zips.mimeOf(name) orelse return null;
        for (self.texts.items) |t| {
            if (!t.old and std.mem.eql(u8, t.cell, cell) and std.mem.eql(u8, t.name, name)) return .{ .bytes = t.bytes, .mime = mime };
        }
        for (self.chart_paths.items) |p| {
            if (isSource(p) and std.mem.eql(u8, std.fs.path.stem(p), cell)) break;
        } else return null;
        const at = self.chart_dirs.get(cell) orelse return null;
        self.texts.ensureUnusedCapacity(self.alloc, 1) catch return null;
        const bytes = (zips.file(self.alloc, self.assets_root orelse "", at, name) catch null) orelse return null;
        const of = self.alloc.dupe(u8, cell) catch {
            self.alloc.free(bytes);
            return null;
        };
        const called = self.alloc.dupe(u8, name) catch {
            self.alloc.free(bytes);
            self.alloc.free(of);
            return null;
        };
        self.texts.appendAssumeCapacity(.{ .cell = of, .name = called, .bytes = bytes });
        return .{ .bytes = bytes, .mime = mime };
    }

    fn finishOpen(self: *Lookout) !void {
        // A library of raster charts alone is a library. A mariner whose water
        // the ENC covers badly may carry only photographs of it, and the app
        // has to open for them. There is no vector scene in that state: the
        // raster layer draws and the chart layer has nothing to say. The host
        // adds the pictures after the open, so an empty set is not an error.
        if (self.charts.items.len == 0) {
            self.raster_only = true;
            self.loadDeveloperPlugins();
            return;
        }
        // Set an immediate view + zoom clamps from the FIRST cell — no compositor
        // needed — so the window can render right away.
        self.applyZoomAndView();
        // What the renderer draws from: tile57's compositor, also for ONE
        // chart. The compositor walks each complex line and places its symbols.
        // The archive alone has no such walk, and there the edge of a restricted
        // area loses most of its signs.
        self.refreshLibraryFacts();
        // Compose over the whole library (the slow ownership-partition build) on a
        // worker thread; the window shows a loader until it lands (see tick).
        if (self.charts.items.len > 0) {
            self.loading = true;
            self.compose_done.store(false, .release);
            self.compose_thread = std.Thread.spawn(.{}, composeWorker, .{self}) catch blk: {
                self.composeWorker(); // fallback: synchronous
                break :blk null;
            };
            self.pollCompose(self.compose_thread == null); // apply immediately if it ran sync
        }
        self.loadDeveloperPlugins();
    }

    // ---- plugins ------------------------------------------------------------

    /// LOOKOUT_PLUGINS names a directory of modules that a developer builds, and
    /// they run beside the ones of the shell, with or without a chart. A shell
    /// that wants control calls lookout_plugins_load and leaves it unset.
    fn loadDeveloperPlugins(self: *Lookout) void {
        if (plugins_on) {
            const path = std.mem.span(std.c.getenv("LOOKOUT_PLUGINS") orelse return);
            self.loadPlugins(path) catch |e| {
                std.debug.print("plugins: LOOKOUT_PLUGINS={s} not loaded: {s}\n", .{ path, @errorName(e) });
            };
        }
    }

    /// Load and start the wasm plugins in `dir` — every `<id>.manifest.json`
    /// with an `<id>.wasm` beside it, which is what `zig build plugins`
    /// installs. The plugin layer is created on the first call.
    pub fn loadPlugins(self: *Lookout, dir: []const u8) !void {
        if (plugins_on) {
            const ps = self.plugins orelse blk: {
                const created = try PluginSystem.create(self.alloc, &self.overlay, &self.wake, self.plugin_install_root orelse "", self.savedConfigs());
                self.plugins = created;
                created.lookAhead(.{ .ctx = self, .ask = askWay });
                self.tellBoat(created);
                break :blk created;
            };
            try ps.host.loadDir(dir);
            try ps.host.start();
            self.markDirty();
        } else return error.PluginsUnavailable;
    }

    /// Name the per-user plugin directory. Only before the plugin layer is up:
    /// the host reads it once at creation and caches what it resolves.
    pub fn setPluginInstallRoot(self: *Lookout, path: []const u8) !void {
        if (self.plugins != null) return error.PluginsUnavailable;
        const dup = try self.alloc.dupe(u8, path);
        if (self.plugin_install_root) |old| self.alloc.free(old);
        self.plugin_install_root = dup;
    }

    /// The overlay store's view of the renderer's glyph atlas: one metrics
    /// lookup, in the EM units the store lays out in. charttable keeps the
    /// same metrics in PIXELS at the sheet's em size, so the conversion is one
    /// divide — and `top` is y-up there against the store's y-down.
    const GlyphFace = struct {
        atlas: *const ctglyphs.GlyphAtlas,
        em_px: f32,
    };

    fn overlayGlyphLookup(ctx: *const anyopaque, cp: u21) ?ov.Glyph {
        const face: *const GlyphFace = @ptrCast(@alignCast(ctx));
        const g = face.atlas.get(cp) orelse return null;
        const s: f32 = if (face.em_px > 0) 1.0 / face.em_px else 0;
        return .{
            .u0 = g.u0,
            .v0 = g.v0,
            .u1 = g.u1,
            .v1 = g.v1,
            .off_x = g.left * s,
            .off_y = -g.top * s,
            .w = g.w * s,
            .h = g.h * s,
            .advance = g.advance * s,
        };
    }

    /// The overlay palette scheme that matches the chart's.
    /// The colors of the picture that is up. A shell changes its own ones with
    /// it, so nothing bright stands beside a dark chart. The chart of another
    /// publisher has its own colors, and there it is the scheme of the mariner.
    pub fn schemeShown(self: *const Lookout) Scheme {
        if (self.loading or self.alt_style != null) return self.mariner.scheme;
        return self.shown_scheme orelse self.mariner.scheme;
    }

    fn overlayScheme(self: *Lookout) ov.Scheme {
        return schemeOf(self.schemeShown());
    }

    fn schemeOf(scheme: Scheme) ov.Scheme {
        return switch (scheme) {
            cc.TILE57_SCHEME_NIGHT => .night,
            cc.TILE57_SCHEME_DUSK => .dusk,
            else => .day,
        };
    }

    /// Rebuild the chart overlay for this frame's zoom and scheme and hand it
    /// to the GPU layer. Cheap when nothing changed: the store returns the same
    /// generation and the backend skips the upload.
    fn updateOverlay(self: *Lookout) void {
        // Own ship's display position, the camera lock and the overlay all
        // ride this tick: the stores are current here and the frame's MVP is
        // built after it, so a move shows in this frame.
        self.tickShip();
        self.followTick();
        // The marks carry RGBA, so a scheme change re-posts them. Comparing
        // here rather than hooking every route into setMariner: there are
        // several, and one that forgot would leave a day-bright magenta on a
        // night chart.
        if (self.markers_scheme != self.overlayScheme()) self.postMarkers();
        if (self.waitsMoved()) self.postWaiting();
    }

    /// The other half, once the map has the tiles that came: what a new picture has must not
    /// be under the gray ground for one more frame.
    fn uploadOverlay(self: *Lookout) void {
        var list: std.ArrayList(undrawn.Place) = .empty;
        defer list.deinit(self.alloc);
        self.findUndrawn(&list) catch list.clearRetainingCapacity();
        // The sign has the colors of the bar, which changes with the picture.
        const sign = self.overlayScheme();
        const moved = self.undrawn_words.step(self.alloc, list.items, self.cam.*, clock.ticksMs()) catch false;
        if (moved or (self.undrawn_scheme != sign and self.undrawn_words.n > 0)) self.postUndrawn(sign);
        // Hand the store the glyph face, so canvas text lays out against the
        // same atlas the labels draw with. Idempotent: only a change marks the
        // store dirty. One face for both slots — the renderer holds a single
        // atlas, so bold canvas text draws in the regular face.
        if (self.ct.glyph_atlas != null) {
            self.glyph_face = .{ .atlas = &self.ct.glyph_atlas.?, .em_px = self.glyph_em_px };
            const src = ov.Font{ .ctx = @ptrCast(&self.glyph_face), .lookup = overlayGlyphLookup, .rev = self.ct.glyph_rev };
            self.overlay.setFonts(src, src);
        }
        // The view rotation goes in because a canvas may hold a readout level
        // on screen; the store ignores it unless one does.
        const frame = self.overlay.buildIfNeeded(self.cam.zoom, self.cam.rotation, self.overlayScheme(), self.ship_at) catch |e| {
            std.debug.print("overlay build failed: {s}\n", .{@errorName(e)});
            return;
        };
        // The overlay pass draws from the frame's OWN origin, so its MVP is
        // built for that origin. mvpOrigin wraps the x delta itself, which
        // covers the antimeridian. charttable used to want the wrap stated
        // alongside and applied it per vertex, splitting any primitive lying
        // across the half-world seam. The camera does not move between here
        // and this frame's draw.
        var u = self.ct.m.uniforms();
        u.mvp = self.cam.mvpOrigin(frame.origin);
        // The store's vertex and the renderer's overlay vertex are the same
        // 24 bytes in the same order — asserted, because a silent skew here
        // would draw the mariner's marks as noise rather than fail.
        comptime std.debug.assert(@sizeOf(ov.Vertex) == @sizeOf(ctscene.OverlayVertex));
        var over: ctscene.Overlay = .{
            .generation = 0,
            .triangles = @ptrCast(frame.verts),
            .letters = frame.letters,
            .letter_paint = frame.letter_paint,
        };
        if (list.items.len > 0) {
            if (self.withGround(list.items, frame)) {
                over.triangles = @ptrCast(self.above.items);
                over.letters = self.above_letters.items;
                u.mvp = self.cam.mvpOrigin(self.cam.center);
                // Each frame builds it, and most of them the same.
                var w: std.hash.Wyhash = .init(0);
                w.update(std.mem.sliceAsBytes(self.above.items));
                w.update(std.mem.sliceAsBytes(self.above_letters.items));
                w.update(std.mem.sliceAsBytes(frame.letter_paint));
                const hash = w.final();
                if (self.plain_gen != null or hash != self.ground_hash or self.above_gen == 0) self.above_gen += 1;
                self.plain_gen = null;
                self.ground_hash = hash;
            } else |_| {}
        } else if (self.plain_gen != frame.generation) {
            self.plain_gen = frame.generation;
            self.above_gen += 1;
        }
        over.generation = self.above_gen;
        self.above_uniforms = u;
        self.ct.setOverlay(over, u) catch |e| {
            self.picture = null;
            std.debug.print("overlay upload failed: {s}\n", .{@errorName(e)});
        };
    }

    /// The overlay source of the words on the gray ground.
    const undrawn_source = "lookout.undrawn";

    /// The places of the view where a chart is, and the picture does not have it. A chart
    /// from the network has its own rules, and a picture in place of the chart is no water.
    fn findUndrawn(self: *Lookout, list: *std.ArrayList(undrawn.Place)) !void {
        if (self.alt_style != null or self.chart_hidden or self.places.items.len == 0 or self.ct.bound == .none) return;
        var tiles: std.ArrayList(undrawn.Tile) = .empty;
        defer tiles.deinit(self.alloc);
        if (!self.roughFor(undrawn.words_after_ms)) try self.ct.sceneTiles(self.alloc, &tiles);
        var gone: std.ArrayList(undrawn.Chart) = .empty;
        defer gone.deinit(self.alloc);
        for (self.refused.items) |f| if (f.place) |p| try gone.append(self.alloc, p);
        try undrawn.places(self.alloc, list, self.cam.*, tiles.items, self.places.items, gone.items, self.ct.m.tileLevel());
    }

    /// True when for so long the picture is one that was made for a view four times wider,
    /// or more. That one lacks buoys, rocks, and depths, and it is only large.
    fn roughFor(self: *Lookout, ms: i64) bool {
        const m = &self.ct.m;
        if (!m.has_coverage or m.buildZoom() - m.cov_zoom < 2) {
            self.rough_ms = null;
            return false;
        }
        const now = clock.ticksMs();
        const since = self.rough_ms orelse now;
        self.rough_ms = since;
        return now - since >= ms;
    }

    /// Reads the places of the open charts again.
    fn notePlaces(self: *Lookout) void {
        self.places.clearRetainingCapacity();
        for (self.charts.items) |ch| if (placeOfChart(ch)) |p| self.places.append(self.alloc, p) catch return;
    }

    fn placeOfChart(ch: *cc.tile57_chart) ?undrawn.Chart {
        var info: cc.tile57_info = undefined;
        cc.tile57_chart_get_info(ch, &info);
        return if (info.has_bounds) .of(info.west, info.south, info.east, info.north, info.min_zoom) else null;
    }

    fn postUndrawn(self: *Lookout, scheme: ov.Scheme) void {
        self.undrawn_scheme = scheme;
        var json = std.ArrayList(u8).empty;
        defer json.deinit(self.alloc);
        const ink: [4]f64 = if (scheme == .day) .{ 0.09, 0.14, 0.17, 1 } else .{ 170.0 / 255.0, 183.0 / 255.0, 191.0 / 255.0, 1 };
        self.undrawn_words.write(self.alloc, &json, waitingInks(scheme), ink) catch return;
        self.replaceSource(undrawn_source, json.items);
    }

    /// The gray ground with the overlay above it, all from the middle of the view.
    fn withGround(self: *Lookout, list: []const undrawn.Place, frame: ov.Frame) !void {
        self.above.clearRetainingCapacity();
        self.above_letters.clearRetainingCapacity();
        try undrawn.draw(self.alloc, &self.above, list, self.cam.*, .of(schemeOf(self.mariner.scheme)));
        const dx = camera.wrapDx(frame.origin.x, self.cam.center.x);
        const dy = frame.origin.y - self.cam.center.y;
        try self.above.ensureUnusedCapacity(self.alloc, frame.verts.len);
        for (frame.verts) |v| {
            var w = v;
            w.x = @floatCast(v.x + dx);
            w.y = @floatCast(v.y + dy);
            self.above.appendAssumeCapacity(w);
        }
        try self.above_letters.ensureUnusedCapacity(self.alloc, frame.letters.len);
        for (frame.letters) |q| {
            var w = q;
            w.x = @floatCast(q.x + dx);
            w.y = @floatCast(q.y + dy);
            self.above_letters.appendAssumeCapacity(w);
        }
    }

    /// True when something has posted geometry the current frame does not
    /// show. The app renders ON DEMAND, so without this a symbol drawn while
    /// the chart sat idle would not appear until the mariner touched the
    /// screen. The same reason raster.wantsFrame exists.
    fn overlayWantsFrame(self: *Lookout) bool {
        if (self.markers_scheme != self.overlayScheme() or self.waitsMoved()) return true;
        return self.overlay.needsRebuild(self.cam.zoom, self.cam.rotation, self.overlayScheme(), self.ship_at);
    }

    /// True once a plugin layer is up. A shell asks so it can keep polling
    /// `needsRedraw` while it would otherwise sleep: plugin geometry arrives
    /// with no gesture behind it, and a render-on-demand loop that only wakes
    /// on input never shows it.
    pub fn pluginsActive(self: *Lookout) bool {
        if (!plugins_on) return false;
        return self.plugins != null;
    }

    /// What the overlay symbol nearest `x_pt`,`y_pt` says about itself, or
    /// null. Logical points, the same unit as every other pointer entry point.
    /// Borrowed: valid until the next call.
    pub fn overlayAt(self: *Lookout, x_pt: f32, y_pt: f32) ?[]const u8 {
        return self.overlay.pickAt(self.cam.*, x_pt, y_pt, self.ship_at);
    }

    /// The overlay symbol nearest a logical point, with its id and the anchor
    /// it draws at. A shell pins a bubble to the id and asks `overlayInfo` for
    /// it every frame. Borrowed until the next overlay query.
    pub fn overlayHit(self: *Lookout, x_pt: f32, y_pt: f32) ?ov.Store.Hit {
        return self.overlay.hitAt(self.cam.*, x_pt, y_pt, self.ship_at);
    }

    /// What that object says now, or null once it is gone.
    pub fn overlayInfo(self: *Lookout, id: []const u8) ?ov.Store.Hit {
        return self.overlay.infoFor(id, self.ship_at);
    }

    /// Every loaded plugin with its settings schema and current values, as
    /// JSON. This is what a shell renders a settings pane from. Borrowed until
    /// the next call; null when no plugin layer is up.
    pub fn pluginsJson(self: *Lookout) ?[]const u8 {
        if (!plugins_on) return null;
        const ps = self.plugins orelse return null;
        ps.json.clearRetainingCapacity();
        ps.host.registryJson(&ps.json) catch return null;
        return ps.json.items;
    }

    /// What a shell reads about the plugins: what is loaded, what each asks
    /// consent for, and what each lets the mariner set. The caller frees it.
    /// Null when no plugin layer is up.
    pub fn readPlugins(self: *Lookout) ?*plugin_read.Read {
        if (!plugins_on) return null;
        const ps = self.plugins orelse return null;
        const out = plugin_read.Read.init(self.alloc) catch return null;
        phost.read.build(&ps.host, out) catch {
            out.free();
            return null;
        };
        return out;
    }

    /// One plugin's settings, as JSON. Borrowed until the next call.
    pub fn pluginConfig(self: *Lookout, id: []const u8) ?[]const u8 {
        if (!plugins_on) return null;
        const ps = self.plugins orelse return null;
        ps.json.clearRetainingCapacity();
        ps.host.configJson(id, &ps.json) catch return null;
        return ps.json.items;
    }

    /// Change one plugin's settings. Keys the schema does not declare are
    /// ignored; the plugin hears the whole config at once and applies it.
    pub fn setPluginConfig(self: *Lookout, id: []const u8, json: []const u8) !void {
        if (!plugins_on) return error.PluginsUnavailable;
        const ps = self.plugins orelse return error.PluginsUnavailable;
        try ps.host.configSet(id, json);
    }

    /// The settings of one plugin from the last run. Before the plugin loads
    /// they wait, and it starts with them. A plugin that runs already, such as
    /// one of LOOKOUT_PLUGINS, gets them as a change.
    pub fn setSavedPluginConfig(self: *Lookout, id: []const u8, json: []const u8) !void {
        if (!plugins_on) return error.PluginsUnavailable;
        if (self.plugins) |ps| if (ps.host.find(id) != null) return ps.host.configSet(id, json);
        try self.savedConfigs().put(id, json);
    }

    fn savedConfigs(self: *Lookout) *phost.SavedConfigs {
        if (self.plugin_saved == null) self.plugin_saved = .{ .alloc = self.alloc };
        return &self.plugin_saved.?;
    }

    /// Offer a file the mariner opened to the plugins. True when one claimed
    /// the file type and now has read access to it.
    ///
    /// False means no plugin wants it, and the shell should do what it did
    /// before there were plugins — which is also what a build with no plugin
    /// layer answers, so a shell needs no second code path for one.
    pub fn openFileForPlugins(self: *Lookout, path: []const u8) !bool {
        if (!plugins_on) return false;
        const ps = self.plugins orelse return false;
        return ps.host.openFile(path);
    }

    // ---- markers ------------------------------------------------------------
    //
    // The core owns them so every shell shows the same marks and they survive
    // a restart. They draw through the overlay store, as canvases: the store
    // already carries geometry over the chart, keeps it across zoom and scheme
    // changes, and holds a canvas level on the display when the mariner turns
    // the chart. Nothing new reaches the GPU layer for this.
    //
    // The colour is S-52's mariner magenta, the colour reserved for the
    // mariner's own additions and the one the pick mark already uses. Posted
    // as RGBA rather than a palette token because the token list is the
    // PLUGIN vocabulary; a core drawing has no business growing it.

    /// The overlay source the marks are posted under. Namespaced like a plugin
    /// id, in a namespace no plugin can claim.
    const marker_source = "lookout.markers";

    /// How near a logical point must be to a mark for `markerAt` to answer it.
    /// The same reach the overlay gives a plugin symbol.
    const marker_pick_radius_pt: f64 = 14.0;

    /// Mariner magenta per palette. Day is the pick mark's own #DB198C; night
    /// is held dim, like every other night colour, so a mark does not undo a
    /// night-adapted eye.
    fn markerRgba(scheme: ov.Scheme) [4]f64 {
        return switch (scheme) {
            .day => .{ 0.858, 0.098, 0.549, 1.0 },
            .dusk => .{ 0.910, 0.435, 0.706, 1.0 },
            .night => .{ 0.557, 0.102, 0.314, 1.0 },
        };
    }

    /// The grey around a marker and its name: white by day, and black on the
    /// two dark charts. White hurts an eye that is used to the night, and
    /// the magenta of these charts is hard to read on it.
    fn markerEdge(scheme: ov.Scheme) f64 {
        return if (scheme == .day) 1 else 0;
    }

    /// Re-post every mark as an overlay canvas. Called on any change and on a
    /// scheme change; a handful of objects, so the whole set goes at once
    /// rather than tracking deltas.
    fn postMarkers(self: *Lookout) void {
        const scheme = self.overlayScheme();
        self.markers_scheme = scheme;
        self.overlay.removeSource(marker_source);
        const list = self.markers.items();
        if (list.len == 0) return;

        const c = markerRgba(scheme);
        var json = std.ArrayList(u8).empty;
        defer json.deinit(self.alloc);
        markerBatch(self.alloc, &json, list, c, markerEdge(scheme)) catch |e| {
            std.debug.print("markers: batch not built: {s}\n", .{@errorName(e)});
            return;
        };
        self.overlay.applyBatch(marker_source, json.items) catch |e| {
            std.debug.print("markers: batch refused: {s}\n", .{@errorName(e)});
        };
    }

    /// The overlay source of the charts that are not ready.
    const waiting_source = "lookout.waiting";
    const waiting_words = "lookout.waiting.words";

    /// Say on the chart where a chart is known and not ready. Takes the place
    /// of the list before it.
    pub fn setWaiting(self: *Lookout, areas: []const waiting.Area) void {
        const places = self.alloc.alloc(waiting.Mark, areas.len) catch return;
        for (areas, places) |x, *m| m.* = .{ .area = x };
        self.setMarks(&self.waits, places);
    }

    /// Say on the chart where a better one would show more. Takes the place of the
    /// list before it, and owns `places`.
    pub fn setBetter(self: *Lookout, places: []waiting.Mark) void {
        self.setMarks(&self.betters, places);
    }

    fn setMarks(self: *Lookout, list: *[]waiting.Mark, places: []waiting.Mark) void {
        const same = list.len == places.len and for (list.*, places) |x, y| {
            if (!std.meta.eql(x, y)) break false;
        } else true;
        if (same) return self.alloc.free(places);
        self.alloc.free(list.*);
        list.* = places;
        self.outlines_at = null;
        self.postWaiting();
    }

    fn waitsMoved(self: *Lookout) bool {
        if (self.waits.len + self.betters.len == 0) return false;
        const at = self.words_at orelse return true;
        return self.waits_scheme != self.overlayScheme() or at.wordsMoved(self.cam.*);
    }

    fn postWaiting(self: *Lookout) void {
        const cam = self.cam.*;
        const scheme = self.overlayScheme();
        self.waits_scheme = scheme;
        self.words_at = waiting.Pose.of(cam);
        const inks = waitingInks(scheme);
        const all = std.mem.concat(self.alloc, waiting.Mark, &.{ self.waits, self.betters }) catch return;
        defer self.alloc.free(all);
        var json = std.ArrayList(u8).empty;
        defer json.deinit(self.alloc);
        waiting.labels(self.alloc, &json, all, cam, inks) catch return;
        self.replaceSource(waiting_words, json.items);
        if (self.outlines_at) |at| if (!at.outlinesMoved(cam)) return;
        json.clearRetainingCapacity();
        waiting.outlines(self.alloc, &json, all, cam) catch return;
        self.replaceSource(waiting_source, json.items);
        self.outlines_at = waiting.Pose.of(cam);
    }

    fn waitingInks(scheme: ov.Scheme) waiting.Inks {
        var inks: waiting.Inks = switch (scheme) {
            .day => .{ .ink = .{ 0.45, 0.20, 0, 1 }, .paper = .{ 1, 1, 1, 0.9 } },
            .dusk => .{ .ink = .{ 0.94, 0.63, 0.25, 1 }, .paper = .{ 0, 0, 0, 0.8 } },
            .night => .{ .ink = .{ 0.49, 0.31, 0.03, 1 }, .paper = .{ 0, 0, 0, 0.8 } },
        };
        for (ov.resolve(.better_chart, scheme), &inks.edge) |c, *to| to.* = c;
        // The ground of the cards of the app. The color of the line is too dark for words at night.
        const card = [4]f64{ 13.0 / 255.0, 18.0 / 255.0, 21.0 / 255.0, 1 };
        inks.plate = if (scheme == .day) .{ 1, 1, 1, 1 } else card;
        inks.better = if (scheme == .night) .{ 170.0 / 255.0, 183.0 / 255.0, 191.0 / 255.0, 1 } else inks.edge;
        return inks;
    }

    fn replaceSource(self: *Lookout, source: []const u8, json: []const u8) void {
        self.overlay.removeSource(source);
        self.overlay.applyBatch(source, json) catch |e| {
            std.debug.print("{s}: batch refused: {s}\n", .{ source, @errorName(e) });
        };
    }

    /// Drop a marker at a geographic point and name it at once. Returns its
    /// id, or 0 when nothing could be stored.
    pub fn markerAdd(self: *Lookout, lon: f64, lat: f64) u64 {
        const now: i64 = clock.wallMs();
        const id = self.markers.add(lon, lat, now);
        if (id != 0) self.postMarkers();
        return id;
    }

    /// Rename one marker. An empty name keeps the old one.
    pub fn markerRename(self: *Lookout, id: u64, name: []const u8) bool {
        if (!self.markers.rename(id, name)) return false;
        self.postMarkers();
        return true;
    }

    pub fn markerRemove(self: *Lookout, id: u64) bool {
        if (!self.markers.remove(id)) return false;
        self.postMarkers();
        return true;
    }

    pub fn markerCount(self: *const Lookout) usize {
        return self.markers.items().len;
    }

    pub fn markerAtIndex(self: *const Lookout, i: usize) ?*const marks.Marker {
        const list = self.markers.items();
        if (i >= list.len) return null;
        return &list[i];
    }

    pub fn markerById(self: *const Lookout, id: u64) ?*const marks.Marker {
        return self.markers.find(id);
    }

    /// The marker nearest a LOGICAL point, or null when none is within reach.
    /// Projected with the renderer's own camera, so rotation and the
    /// antimeridian hold. The nearest wins, and a tie keeps the older mark.
    pub fn markerAt(self: *Lookout, x_pt: f32, y_pt: f32) ?*const marks.Marker {
        var best: ?*const marks.Marker = null;
        var best_d2: f64 = marker_pick_radius_pt * marker_pick_radius_pt;
        for (self.markers.items()) |*m| {
            const s = self.cam.worldToScreen(camera.lonLatToWorld(m.lon, m.lat));
            const dx = s.x - @as(f64, x_pt);
            const dy = s.y - @as(f64, y_pt);
            const d2 = dx * dx + dy * dy;
            if (d2 < best_d2) {
                best_d2 = d2;
                best = m;
            }
        }
        return best;
    }

    // ---- own ship's position ------------------------------------------------

    /// What the position readout may say. A stale fix is never presented as a
    /// live one, which is why `lost` exists: "the fix dropped" and "you never
    /// set one up" are different problems and want different answers from the
    /// mariner.
    pub const FixState = enum(c_int) { none = 0, lost = 1, live = 2 };

    /// Own ship's REPORTED position, and how much to believe it. `out` is
    /// written only for `live`.
    ///
    /// The reported fix, not the display position: the display position is
    /// carried forward along COG between fixes so the boat symbol moves
    /// smoothly, and a dead-reckoned number must never be shown as a reported value.
    /// The vessel store's own staleness is what decides; nothing here keeps a
    /// second clock.
    pub fn ownShip(self: *Lookout, out: *[2]f64) FixState {
        if (!plugins_on) return .none;
        const ps = self.plugins orelse return .none;
        const r = ps.vessels.readElected("navigation.position", phost.broker.wallMs()) orelse return .none;
        if (r.stale or r.value != .position) return .lost;
        out.* = .{ r.value.position.lon, r.value.position.lat };
        return .live;
    }

    /// A number of the boat, such as `navigation.speedOverGround`, with its
    /// age. See `Store.reading`.
    pub fn boatValue(self: *Lookout, path: []const u8) Reading {
        if (!plugins_on) return .{};
        const ps = self.plugins orelse return .{};
        return ps.vessels.reading(path, phost.broker.wallMs());
    }

    fn alertsUp(self: *Lookout) bool {
        if (!plugins_on) return false;
        const ps = self.plugins orelse return false;
        return ps.br.alertsUp();
    }

    // ---- follow mode --------------------------------------------------------

    /// Read the vessel store and recompute own ship's display position. Called
    /// on the frame tick and by the queries a shell polls, so an answer between
    /// frames is still current.
    fn tickShip(self: *Lookout) void {
        if (plugins_on) {
            const ps = self.plugins orelse return;
            const now = phost.broker.wallMs();
            self.ship.observe(PluginSystem.readShip(&ps.vessels, now));
            self.ship_at = self.ship.at(now);
        }
    }

    /// The display position as a world point, for the camera.
    fn shipWorld(self: *Lookout) ?camera.Vec2 {
        const p = self.ship_at orelse return null;
        return camera.lonLatToWorld(p[0], p[1]);
    }

    /// Turn follow mode on or off. Turning it on moves the chart at once when
    /// a fresh fix exists; with none, follow waits armed and the camera holds.
    pub fn setFollow(self: *Lookout, on: bool) void {
        if (!on) {
            // A turn to north goes on when nothing followed the ship.
            self.moveByHand();
            return self.follow.clear();
        }
        self.glide.stop();
        self.follow.on = true;
        self.follow.applied = null;
        const old = self.cam.*;
        self.tickShip();
        self.followTick();
        self.jumped(old);
    }

    /// Something covers the foot of the view, `points` high, such as a bar. While the
    /// chart follows own ship, the ship goes to its place above it at once.
    pub fn setFoot(self: *Lookout, points: f32) void {
        if (!(points >= 0) or points == self.follow.foot) return;
        self.follow.foot = points;
        if (self.follow.on) self.setFollow(true);
    }

    /// Turn course-up on or off. On, the chart turns so own ship's heading
    /// points up the screen and keeps turning with it.
    pub fn setCourseUp(self: *Lookout, on: bool) void {
        self.glide.stop();
        self.follow.course_up = on;
        if (on) {
            self.tickShip();
            self.followTick();
        }
    }

    /// What the shell's lock control shows: off, following a fresh fix, or on
    /// and waiting for one.
    pub fn followState(self: *Lookout) FollowState {
        if (!self.follow.on) return .off;
        self.tickShip();
        return if (self.ship_at != null) .following else .waiting;
    }

    /// The same three states for the course-up control.
    pub fn courseUpState(self: *Lookout) FollowState {
        if (!self.follow.course_up) return .off;
        self.tickShip();
        return if (self.ship.upDeg() != null) .following else .waiting;
    }

    /// Hold own ship on the anchor and, with course-up on, the chart on its
    /// heading. The display position moves every frame, so this runs every
    /// frame; when nothing moved it costs one comparison.
    fn followTick(self: *Lookout) void {
        // The glide holds own ship until it has arrived.
        if (self.glide.on) return;
        var moved = self.follow.rotate(self.cam, self.ship.upDeg());
        if (self.follow.apply(self.cam, self.shipWorld())) moved = true;
        if (moved) self.markDirty();
    }

    /// True when the camera has a move to make from the boat rather than from
    /// a gesture: a display position that has walked on, or a new heading
    /// under course-up.
    fn followWantsFrame(self: *Lookout) bool {
        if (!self.follow.on and !self.follow.course_up) return false;
        self.tickShip();
        if (self.follow.rotatePending(self.cam.*, self.ship.upDeg())) return true;
        return self.follow.pending(self.cam.*, self.shipWorld());
    }

    fn composeWorker(self: *Lookout) void {
        var err: cc.tile57_error = undefined;
        var c: ?*cc.tile57_compose = null;
        var room: [std.fs.max_path_bytes]u8 = undefined;
        const file = if (self.charts.items.len < partition_charts) null else copy: {
            // There can be more than one handle, and one can put its file there just now.
            partition_mu.lock();
            defer partition_mu.unlock();
            break :copy partitionCopy(self, &room);
        };
        const st = cc.tile57_compose_open(self.charts.items.ptr, self.charts.items.len, if (file) |f| f.ptr else null, &c, &err);
        if (st == cc.TILE57_OK and c != null) {
            // charttable follows the style spec's 512 px world tile, while
            // S-101 lays its linestyle figures out in 256-px-per-tile space.
            // The composed tiles' linestyle rhythms are restated in ours. The
            // same seam ct/host.zig's toCt converts.
            cc.tile57_compose_set_px_per_tile(c, 512);
            self.compose_result = c;
            self.compose_withdrawn = false;
        } else {
            self.compose_withdrawn = self.anyWithdrawn();
            std.debug.print("compose_open failed: {s}\n", .{@as([*:0]const u8, @ptrCast(&err.message))});
        }
        self.compose_done.store(true, .release);
    }

    /// Whether the producer withdrew one of the open charts. Only asked when
    /// the compositor refused them all, as it reads the report of each chart.
    fn anyWithdrawn(self: *Lookout) bool {
        // An older tile57 has no such report.
        if (!@hasDecl(cc, "tile57_chart_report")) return false;
        for (self.charts.items) |chart| {
            var out: ?[*]u8 = null;
            var len: usize = 0;
            var err: cc.tile57_error = undefined;
            if (cc.tile57_chart_report(chart, @ptrCast(&out), &len, &err) != cc.TILE57_OK) continue;
            const text = out orelse continue;
            defer cc.tile57_free(text);
            if (std.mem.indexOf(u8, text[0..len], "\"cancelled\":true") != null) return true;
        }
        return false;
    }

    // Adopt the composed set once its partition build finishes. `block` waits.
    fn pollCompose(self: *Lookout, block: bool) void {
        if (!self.loading and !self.recomposing) return;
        if (!block and !self.compose_done.load(.acquire)) return;
        if (self.compose_thread) |t| {
            t.join();
            self.compose_thread = null;
        }
        self.loading = false;
        self.recomposing = false;
        self.withdrawn = self.compose_withdrawn;
        if (self.charts.items.len >= partition_charts) partitionLands(self, self.compose_result != null and self.behind.items.len == 0);
        if (self.compose_result) |c| {
            // The engine lock, not the API lock. A build worker reads
            // `compose` on its own thread and holds this lock while tile57
            // walks it, so the swap and the close of the old one belong
            // inside it. Closing outside it frees a composition a worker is
            // in the middle of reading.
            self.engine_mu.lock();
            self.compose = c;
            const replaced = self.compose_prev;
            self.compose_prev = null;
            self.ct.tiles.setCompose(c); // before the close: a worker reads it
            if (replaced) |old| cc.tile57_compose_close(old);
            self.closeDropped();
            self.engine_mu.unlock();

            self.zl_valid = false; // new partition — the cached per-view max is stale
            self.coarsest = null;
            self.updateZoomLimits(); // refresh the zoom band; DON'T touch the view
            std.debug.print("composed {d} charts\n", .{self.charts.items.len});
            // The tiles on screen came from the old composition, so they hold
            // none of the charts just added. Point the tile workers at the new
            // one: the charts that were already there re-compose identically,
            // and the new ones fill in as their tiles land.
            //
            // The compositor serves RAW MLT, whatever the archives underneath
            // it hold, so the source's encoding is fixed at the seam.
            const was_file = self.ct.bound == .file;
            self.ct.bindComposed(c, .mlt) catch |e| {
                std.debug.print("chart source: {s}\n", .{@errorName(e)});
            };
            self.refreshLibraryFacts();
            self.notePlaces();
            if (replaced != null or was_file) self.style_dirty = true;
        } else if (self.compose == null and self.charts.items.len == 1) {
            // A chart with no coverage can own no ground, so there is no
            // composition of it. The archive alone still shows it.
            self.notePlaces();
            if (self.chartPath(0)) |p| self.ct.bindChart(p) catch |e| {
                std.debug.print("chart source: {s}\n", .{@errorName(e)});
            };
        }
        self.noteUnread();
        // The loader animated self.g.clear to a dark pulse (see render()); now that
        // we're drawing the chart again, re-derive the live state so the clear goes
        // back to the scheme's NODATA. Without this the composed view keeps the last
        // dark pulse colour as its background.
        self.deriveLive();
    }

    // Zoom-out floor: never coarser than z4 (nor below the coarsest band's data).
    // Zoom-in cap: the deepest SERVED zoom (compose_meta.max_zoom) — already native
    // + one fill-up overscale level. buildZoom clamps the scene to this, so letting
    // cam.zoom run past it only MVP-magnifies that scene into nodata-ish blur; cap
    // exactly there so cam.zoom == buildZoom at the limit and the chart stays crisp.
    /// All of these are in the RENDERER's zoom convention, because that is what
    /// they are compared against: a chart's declared min/max are tile levels,
    /// and a tile level is a charttable zoom.
    /// The basemap bakes zoom 0 through 5 (tools/basemap.zig), so zooming out
    /// past the chart data still draws a coastline. The floor is the level
    /// where the mercator square stops being larger than the screen, matching
    /// the alt-style path below.
    const MIN_ZOOM_FLOOR = 2.0;
    fn updateZoomLimits(self: *Lookout) void {
        // An alt chart is the publisher's map, not the library's: its own
        // sources say how deep it goes, and the ENC's coverage must not
        // clamp it — behind a link-first startup the library is still
        // loading, and clamping to it pinned the zoom two levels past
        // whatever had composed so far. Runs every frame, so clearing the
        // alt style restores the library band by itself.
        if (self.alt_style != null) {
            const deep = self.ct.deepestSourceZoom();
            self.engine_max_zoom = deep;
            // Web maps show the whole world; below 2 the mercator square is
            // smaller than the screen.
            self.cam.min_zoom = 2.0;
            self.cam.max_zoom = deep + OVERSCALE_ALLOW;
            self.cam.target_zoom = std.math.clamp(self.cam.target_zoom, self.cam.min_zoom, self.cam.max_zoom);
            return;
        }
        const zr = self.zoomRange();
        self.engine_max_zoom = zr[1];
        self.cam.min_zoom = @max(MIN_ZOOM_FLOOR, zr[0]);
        // Per-view cap: the deepest zoom the chart UNDER THE VIEW CENTRE can serve.
        // Over a coarse-only area every covering cell's reach is low, so the
        // library-wide max (zr[1], set by a distant deep chart) would zoom straight
        // into nodata; this caps at what's actually there.
        // Allow zooming PAST the deepest data by a bounded margin: the scene
        // stays built at the data's max zoom and the MVP magnifies it (same
        // path as a pinch between rebuilds), with the HUD showing an overscale
        // badge (lookout_overscale). S-52 permits overscale WITH indication.
        const cap = self.viewMaxZoom();
        self.cam.max_zoom = cap + OVERSCALE_ALLOW;
        // ZOOMING is capped at the data plus the overscale allowance, above.
        // PANNING is not, up to a far looser ceiling.
        //
        // This ran unconditionally, so crossing into a coarser area changed the
        // zoom under a mariner who had not asked for it: throw the chart and
        // the scale moves. The point of the cap is to stop them ending up
        // magnifying nothing, and the overscale badge already says when they
        // are past the survey, so panning may leave the scale alone until the
        // magnification is genuinely useless.
        self.cam.target_zoom = std.math.clamp(
            self.cam.target_zoom,
            self.cam.min_zoom,
            @max(self.cam.max_zoom, cap + PAN_OVERSCALE_ALLOW),
        );
    }

    /// Deepest servable zoom at the current view centre (tile57_compose_max_zoom_at),
    /// falling back to the library max for a single chart or an off-coverage point.
    /// CACHED by view position: updateZoomLimits runs every frame, and the
    /// engine query walks the partition — it measured 14% of active CPU in a
    /// gesture profile. Recomputed after ~32 screen px of pan or half a zoom
    /// level; compose adoption invalidates (zl_valid).
    fn viewMaxZoom(self: *Lookout) f64 {
        // The alt chart's depth is its sources', wherever the view sits —
        // the ENC partition under it is not what is being drawn, and its
        // answer put an overscale badge on a chart with levels to spare.
        if (self.alt_style != null) return self.ct.deepestSourceZoom();
        const c = self.compose orelse return self.zoomRange()[1];
        const thresh = 32.0 / (std.math.exp2(self.cam.zoom) * 512.0);
        if (self.zl_valid and
            @abs(self.cam.center.x - self.zl_center.x) <= thresh and
            @abs(self.cam.center.y - self.zl_center.y) <= thresh and
            @abs(self.cam.zoom - self.zl_zoom) <= 0.5)
            return self.zl_max;
        const ll = camera.worldToLonLat(self.cam.center);
        const mz = cc.tile57_compose_max_zoom_at(c, ll.x, ll.y);
        self.zl_max = if (mz > 0) @floatFromInt(mz) else self.zoomRange()[1];
        self.zl_center = self.cam.center;
        self.zl_zoom = self.cam.zoom;
        self.zl_valid = true;
        return self.zl_max;
    }

    fn applyZoomAndView(self: *Lookout) void {
        const v = self.fitChart();
        const lw, const lh = self.logicalSize();
        self.ct.m.setViewport(lw, lh);
        // The band before the pose: setView clamps into it, and a view fitted
        // to a cell outside the old band would be pulled back otherwise.
        self.updateZoomLimits();
        self.setView(v);
        self.deriveLive();
    }

    /// Re-read what the open library states about itself: the SCAMIN
    /// denominators, which the style splits its `_scamin` layers by, and the
    /// label languages, which a shell builds its language menu from. Charts
    /// arriving with new denominators need a fresh style, not just a fresh
    /// composition, so this marks the style dirty.
    fn refreshLibraryFacts(self: *Lookout) void {
        if (self.scamin.len != 0) self.alloc.free(self.scamin);
        self.scamin = cstyle.collectScamin(self.alloc, self.charts.items);
        self.freeLanguages();
        self.languages = cstyle.collectLanguages(self.alloc, self.charts.items);
        if (self.languages.len != 0) {
            if (self.alloc.alloc([*:0]const u8, self.languages.len)) |ptrs| {
                for (self.languages, ptrs) |code, *dst| dst.* = code.ptr;
                self.language_ptrs = ptrs;
            } else |_| {}
        }
        self.style_dirty = true;
    }

    fn freeLanguages(self: *Lookout) void {
        cstyle.freeLanguages(self.alloc, self.languages);
        self.languages = &.{};
        if (self.language_ptrs.len != 0) self.alloc.free(self.language_ptrs);
        self.language_ptrs = &.{};
    }

    fn zoomRange(self: *Lookout) [2]f64 {
        // The pictures decide the range when there is no survey to ask.
        if (self.charts.items.len == 0) return .{ 2, 19 };
        if (self.compose) |c| {
            var m: cc.tile57_compose_meta = undefined;
            cc.tile57_compose_get_meta(c, &m);
            return .{ @floatFromInt(m.min_zoom), @floatFromInt(m.max_zoom) };
        }
        var info: cc.tile57_info = undefined;
        cc.tile57_chart_get_info(self.charts.items[0], &info);
        return .{ @floatFromInt(info.min_zoom), @floatFromInt(info.max_zoom) };
    }

    pub fn close(self: *Lookout) void {
        // The pose to reopen on, before anything is torn down.
        self.saveView(true);
        // FIRST: the plugin threads draw into the overlay store and read the
        // GPU layer's frame through it, so they have to be stopped before
        // anything below them is torn down.
        if (plugins_on) {
            if (self.plugins) |ps| {
                ps.destroy();
                self.plugins = null;
            }
        }
        // AFTER the host: it borrows this slice for its life.
        if (self.plugin_install_root) |r| self.alloc.free(r);
        if (plugins_on) if (self.plugin_saved) |*s| s.deinit();
        // Now that nothing else can post into them.
        self.overlay.deinit();
        self.above.deinit(self.alloc);
        self.above_letters.deinit(self.alloc);
        self.markers.deinit();
        self.alloc.free(self.waits);
        self.alloc.free(self.betters);
        // BEFORE the links: the second handle's fetches are relayed through
        // them, and closing it cancels those.
        self.pictures.deinit(self);
        if (self.frame_prof) |p| std.heap.c_allocator.destroy(p);
        self.frame_prof = null;
        // BEFORE the renderer: standing the link machine down answers the
        // tiles it has outstanding, and those answers go through the renderer.
        self.links.deinit();
        self.pollCompose(true); // finish any in-flight partition build first
        self.places.deinit(self.alloc); // the build above fills it once more
        for (self.behind.items) |b| b.stop.store(true, .monotonic);
        for (self.behind.items) |b| b.deinit(self.alloc);
        self.behind.deinit(self.alloc);
        // BEFORE the composition and the charts: the renderer's tile workers
        // read the compositor, and its deinit is what stops them.
        self.ct.deinit();
        // AFTER the renderer: its cache workers hold pointers into the
        // underlay's providers until the map above has stopped.
        self.rasters.deinit();
        if (self.assets_root) |r| self.alloc.free(r);
        if (self.alt_style) |s| self.alloc.free(s);
        self.clearAltPacks();
        self.alt_packs.deinit(self.alloc);
        self.dropSheets();
        self.sheets.deinit(self.alloc);
        if (self.scamin.len != 0) self.alloc.free(self.scamin);
        self.freeLanguages();
        if (self.compose) |c| cc.tile57_compose_close(c); // BEFORE the charts
        for (self.charts.items) |ch| cc.tile57_chart_close(ch);
        self.charts.deinit(self.alloc);
        var aux_it = self.aux.iterator();
        while (aux_it.next()) |kv| {
            if (kv.value_ptr.*) |h| cc.tile57_aux_close(h);
            self.alloc.free(kv.key_ptr.*);
        }
        self.aux.deinit(self.alloc);
        for (self.texts.items) |t| {
            self.alloc.free(t.cell);
            self.alloc.free(t.name);
            self.alloc.free(t.bytes);
        }
        self.texts.deinit(self.alloc);
        var dir_it = self.chart_dirs.iterator();
        while (dir_it.next()) |kv| {
            self.alloc.free(kv.key_ptr.*);
            self.alloc.free(kv.value_ptr.*);
        }
        self.chart_dirs.deinit(self.alloc);
        self.closeDropped();
        self.dropped.deinit(self.alloc);
        self.file_watch.deinit();
        for (self.again.items) |a| self.alloc.free(a.path);
        self.again.deinit(self.alloc);
        if (self.refused.items.len + self.lacking.items.len > 0) self.faultsChanged();
        for (self.lacking.items) |p| self.alloc.free(p);
        self.lacking.deinit(self.alloc);
        for (self.refused.items) |f| f.free(self.alloc);
        self.refused.deinit(self.alloc);
        for (self.chart_paths.items) |p| self.alloc.free(p);
        self.chart_paths.deinit(self.alloc);
        self.alloc.destroy(self);
    }

    // ---- view ---------------------------------------------------------------
    fn viewToCamera(v: View, w: f32, h: f32) camera.Camera {
        const o = camera.lonLatToWorld(v.lon, v.lat);
        return .{ .origin = o, .center = o, .zoom = v.zoom, .target_zoom = v.zoom, .rotation = v.rotation_deg * std.math.pi / 180.0, .vw = w, .vh = h };
    }

    /// A BOUNDED opening view. Deliberately ONE cell's own bounds, NOT the union
    /// of a whole library — fitting a big composite would tessellate the entire
    /// library into one gigantic scene. Pan/zoom reaches the rest.
    ///
    /// For a library we fit the MOST DETAILED cell (smallest bounds area), not
    /// the first alphabetically: a US ENC's first cell is usually a tiny-scale
    /// EEZ overview (e.g. US1EEZ1M) that opens as an empty ocean rectangle. A
    /// harbor/approach cell lands the user on actual chart content instead.
    /// The pose a host should open with when it has nothing saved. fitChart
    /// alone lands on the smallest bounded CELL, which in a 2500-cell library
    /// is an arbitrary harbor; keep that centre but pull back to an overview.
    /// Hosts persist the pose themselves (each has its own store) — this is
    /// the one piece of the policy worth having in a single place.
    const DEFAULT_VIEW_ZOOM = 5.0;
    pub fn defaultView(self: *Lookout) View {
        var v = self.fitChart();
        // With no survey and no pictures there is nothing to frame, and
        // fitChart says so by returning the whole world. Pulling in to
        // DEFAULT_VIEW_ZOOM opened a fresh install on one stretch of empty
        // ocean off West Africa, at a scale the basemap has no detail for.
        const empty = self.charts.items.len == 0 and self.rasters.coverage() == null;
        if (!empty) {
            v.zoom = std.math.clamp(DEFAULT_VIEW_ZOOM, self.cam.min_zoom, self.cam.max_zoom);
        }
        v.rotation_deg = 0;
        return v;
    }

    pub fn fitChart(self: *Lookout) View {
        var west: f64 = 0;
        var south: f64 = 0;
        var east: f64 = 0;
        var north: f64 = 0;
        var has_bounds = false;
        var min_zoom: u8 = 0;
        var max_zoom: u8 = 22;
        if (self.charts.items.len == 0) {
            // No survey to frame from, so the pictures decide where to look.
            // Without this a raster-only library opens wherever the camera
            // happened to start, which is nowhere near the charts.
            if (self.rasters.coverage()) |b| {
                return .{
                    .lon = (b[0] + b[2]) * 0.5,
                    .lat = (b[1] + b[3]) * 0.5,
                    .zoom = 8,
                };
            }
            // No survey and no pictures: the opening view is the whole world.
            return .{ .lon = 0, .lat = 0, .zoom = 2 };
        } else {
            // Pick the smallest-area bounded cell as the opening view. Falls back
            // to the first cell's anchor (or the first cell) when none is bounded.
            var best_area: f64 = std.math.floatMax(f64);
            var anchor: ?View = null;
            for (self.charts.items) |ch| {
                var info: cc.tile57_info = undefined;
                cc.tile57_chart_get_info(ch, &info);
                if (info.has_bounds) {
                    const area = @abs(info.east - info.west) * @abs(info.north - info.south);
                    if (area < best_area) {
                        best_area = area;
                        west = info.west;
                        south = info.south;
                        east = info.east;
                        north = info.north;
                        min_zoom = info.min_zoom;
                        max_zoom = info.max_zoom;
                        has_bounds = true;
                    }
                } else if (anchor == null and info.has_anchor) {
                    anchor = .{ .lon = info.anchor_lon, .lat = info.anchor_lat, .zoom = info.anchor_zoom };
                }
            }
            if (!has_bounds) {
                if (anchor) |a| return a;
            }
        }
        if (!has_bounds) return .{ .lon = 0, .lat = 0, .zoom = 2 };
        return self.frameBox(.{ .west = west, .south = south, .east = east, .north = north }, min_zoom, max_zoom);
    }

    /// All open charts in one view, for "Show all". `fitChart` goes to the chart
    /// with the most detail, which is right for a first start and wrong for this.
    pub fn fitAll(self: *Lookout) View {
        var boxes: std.ArrayList(extent.Box) = .empty;
        defer boxes.deinit(self.alloc);
        for (self.charts.items) |ch| {
            var info: cc.tile57_info = undefined;
            cc.tile57_chart_get_info(ch, &info);
            if (!info.has_bounds) continue;
            boxes.append(self.alloc, .{ .west = info.west, .south = info.south, .east = info.east, .north = info.north }) catch return self.fitChart();
        }
        const box = extent.around(boxes.items) orelse return self.fitChart();
        return self.frameBox(box, 0, 22);
    }

    fn frameBox(self: *Lookout, box: extent.Box, min_zoom: u8, max_zoom: u8) View {
        const lw, const lh = self.logicalSize();
        const vw: f64 = lw;
        const vh: f64 = lh;
        const high = @abs(camera.lonLatToWorld(0, box.south).y - camera.lonLatToWorld(0, box.north).y);
        // Fitted in the RENDERER's convention (a 512 px world tile), because
        // the bounds it is clamped against are tile levels. The result crosses
        // back to the ABI's convention on the way out, once.
        const zx = std.math.log2(vw / (512.0 * @max((box.east - box.west) / 360, 1e-12)));
        const zy = std.math.log2(vh / (512.0 * @max(high, 1e-12)));
        var z = @min(zx, zy) - 0.15;
        z = std.math.clamp(z, @as(f64, @floatFromInt(min_zoom)), @as(f64, @floatFromInt(max_zoom)) + 1.0);
        return .{ .lon = extent.wrap((box.west + box.east) * 0.5), .lat = (box.south + box.north) * 0.5, .zoom = cthost.fromCt(z) };
    }

    /// Move the camera. Pan/zoom/rotate never re-tessellate; a big jump to new
    /// ground may want build() for fresh detail.
    ///
    /// A caller that wants another place reads the view and changes that. When
    /// the chart turns meanwhile, it reads a rotation on the way: that one means
    /// the end of the turn, or a chart that turns to north would stay askew.
    pub fn setView(self: *Lookout, v: View) void {
        const old = self.cam.*;
        const rotation = v.rotation_deg * std.math.pi / 180.0;
        const goal = if (@abs(rotation - old.rotation) < 1e-9) self.glide.goal() else null;
        self.glide.stop();
        self.zoom_on = null;
        self.cam.center = camera.lonLatToWorld(v.lon, v.lat);
        self.cam.zoom = cthost.toCt(v.zoom);
        self.cam.rotation = goal orelse rotation;
        // Pin the animation target to the new pose: otherwise the zoom easer
        // still aims at the PREVIOUS target and drags the view back (about a
        // stale cursor pivot) on the next frames.
        self.cam.setTarget();
        self.cam.clampY();
        self.jumped(old);
        self.markDirty();
    }

    /// The longest time that the last picture stays up after a jump.
    const hold_max_ms: i64 = 500;

    /// The view is at another place at once. Ground that the renderer has not
    /// made yet draws as the sign for "no chart here", and that is not true. So
    /// the last picture stays until the new one is ready. A host that moves the
    /// view in small steps gets each of them.
    fn jumped(self: *Lookout, old: camera.Camera) void {
        if (self.ct.m.built == null or self.sceneCovers()) {
            self.hold_ms = 0;
            return;
        }
        if (self.hold_ms != 0) return;
        const at = old.worldToScreen(self.cam.center);
        const way = std.math.hypot(at.x - old.vw / 2, at.y - old.vh / 2);
        if (way > 0.25 * @min(old.vw, old.vh) or @abs(self.cam.zoom - old.zoom) > 0.5) self.hold_ms = clock.ticksMs();
    }

    fn sceneCovers(self: *Lookout) bool {
        const m = &self.ct.m;
        if (!m.has_coverage) return false;
        const he = self.cam.halfExtents();
        return @abs(camera.wrapDx(self.cam.center.x, m.cov_origin.x)) + he.x <= m.cov_hw and
            @abs(self.cam.center.y - m.cov_origin.y) + he.y <= m.cov_hh;
    }

    fn holds(self: *Lookout) bool {
        if (self.hold_ms == 0) return false;
        if (clock.ticksMs() - self.hold_ms < hold_max_ms and (self.ct.m.scene_partial or !self.sceneCovers())) return true;
        self.hold_ms = 0;
        return false;
    }

    /// Glide from the view `from` to the one that is set now, in `seconds`. A
    /// hand on the chart ends it where it is. With follow on, own ship leads.
    pub fn glideFrom(self: *Lookout, from: View, seconds: f64) void {
        var old = self.cam.*;
        old.center = camera.lonLatToWorld(from.lon, from.lat);
        old.zoom = cthost.toCt(from.zoom);
        old.rotation = from.rotation_deg * std.math.pi / 180.0;
        self.glide.start(self.cam, old, if (self.follow.on) self.shipWorld() else null, seconds);
        if (self.sceneCovers()) self.hold_ms = 0;
        self.markDirty();
    }
    pub fn view(self: *Lookout) View {
        const ll = camera.worldToLonLat(self.cam.center);
        return .{ .lon = ll.x, .lat = ll.y, .zoom = cthost.fromCt(self.cam.zoom), .rotation_deg = self.cam.rotation * 180.0 / std.math.pi };
    }

    /// Resize the render surface (points; HiDPI density is applied internally).
    pub fn resize(self: *Lookout, width: u32, height: u32) !void {
        self.host_pt_w = @floatFromInt(width);
        self.host_pt_h = @floatFromInt(height);
        self.ct.resize(width, height);
        const lw, const lh = self.logicalSize();
        self.ct.m.setViewport(lw, lh);
        self.markDirty();
    }

    /// Give up the host's surface without closing the chart, for a shell whose
    /// window can go away while the app lives on. What goes is the GPU surface
    /// and its swapchain. What stays is everything expensive: the opened cells,
    /// the composition, the atlas bake, the CPU scene copy and the plugin layer
    /// with its alerts, so attachSurface brings the view back in milliseconds
    /// where a reopen takes seconds.
    ///
    /// Externally serialized like close: the host must have no other call in
    /// flight, and must not render again until attachSurface returns.
    pub fn detachSurface(self: *Lookout) void {
        if (!self.surface_attached) return;
        // No frames after this, so the pose has to be written down now.
        self.saveView(true);
        self.ct.detachSurface();
        self.surface_attached = false;
        // The next attach presents a frame even if nothing else moved.
        self.view_dirty = true;
        // Detached there is no frame to serve a trim at, and a warning that
        // frees nothing is exactly why the process gets killed next.
        self.serviceTrim();
    }

    /// Present on a new host surface after a detach. `kind` and `handle` are
    /// the pair lookout_open_in_window took; width and height are LOGICAL
    /// points, as everywhere else.
    ///
    /// Errors leave the engine detached rather than half-attached, so a host
    /// that cannot show a chart without a view can fall back to a reopen.
    pub fn attachSurface(self: *Lookout, kind: NativeKind, handle: *anyopaque, width: u32, height: u32) !void {
        if (self.surface_attached) return error.SurfaceAlreadyAttached;
        try self.ct.attachSurface(.{
            .width = width,
            .height = height,
            .want_window = false,
            .want_msaa = true,
            .native_handle = handle,
            .native_kind = kind,
        });
        self.surface_attached = true;
        // A fresh device holds no sheets: they go up again with the next frame.
        self.atlases_ready = false;
        self.sprite_scheme = null;
        // The new window is rarely the old one's size (a rotation while the app
        // was away), and the camera has to hear about it before the first frame.
        try self.resize(width, height);
    }

    /// The viewport in LOGICAL (device-independent) px — the single unit the
    /// camera, the portrayal and every mark size are expressed in. The
    /// framebuffer may be 2x that on a HiDPI display; pxToClip maps logical px
    /// across the whole framebuffer, so density is handled ONCE, in the
    /// projection, and never multiplied into a size again.
    fn logicalSize(self: *const Lookout) struct { f32, f32 } {
        if (self.host_pt_w > 0 and self.host_pt_h > 0) return .{ self.host_pt_w, self.host_pt_h };
        const d = if (self.ct.pixelDensity() > 0) self.ct.pixelDensity() else 1.0;
        return .{ @as(f32, @floatFromInt(self.ct.width())) / d, @as(f32, @floatFromInt(self.ct.height())) / d };
    }
    pub fn pixelDensity(self: *Lookout) f32 {
        return self.ct.pixelDensity();
    }

    /// Declare the host's scale factor instead of letting the backend infer it
    /// from the surface. Set before the first build.
    pub fn setPixelDensity(self: *Lookout, d: f32) void {
        // The density-baked sprite sheet must rebake on a late density change,
        // or every symbol samples upscaled. ensureAtlases notices by itself
        // (it compares the baked density), so nothing is forced here.
        self.ct.setPixelDensity(d);
    }

    // ---- interaction --------------------------------------------------------
    // Pan and zoom go through the follow controller: a pan turns follow off, a
    // zoom keeps it on and pivots on own ship.
    pub fn panPixels(self: *Lookout, dx: f32, dy: f32) void {
        self.moveByHand();
        self.follow.pan(self.cam, dx, dy);
        self.markDirty();
    }
    pub fn zoomAt(self: *Lookout, dzoom: f64, x_pt: f32, y_pt: f32) void {
        self.zoomByHand();
        self.follow.zoomAbout(self.cam, dzoom, x_pt, y_pt);
        self.markDirty();
    }
    pub fn screenToGeo(self: *Lookout, x_pt: f32, y_pt: f32) View {
        const ll = camera.worldToLonLat(self.cam.screenToWorld(x_pt, y_pt));
        return .{ .lon = ll.x, .lat = ll.y, .zoom = cthost.fromCt(self.cam.zoom) };
    }
    pub fn geoToScreen(self: *Lookout, lon: f64, lat: f64) [2]f32 {
        const s = self.cam.worldToScreen(camera.lonLatToWorld(lon, lat));
        return .{ @floatCast(s.x), @floatCast(s.y) };
    }
    // Mouse coords from a HiDPI window arrive in logical points — which is the
    // camera's own unit now, so they pass straight through.
    pub fn panLogical(self: *Lookout, dx_pt: f32, dy_pt: f32) void {
        self.zoom_on = null;
        self.moveByHand();
        self.follow.pan(self.cam, dx_pt, dy_pt);
        self.markDirty();
    }
    /// A zoom ends a glide that zooms too. One that only moves goes on.
    fn zoomByHand(self: *Lookout) void {
        background.handMoved();
        if (self.glide.zoom1 != null or !self.follow.on) self.moveByHand();
    }
    /// A move ends the way of a glide, and its turn goes on. With follow or
    /// course-up on, the boat says at once where the chart is and how it lies.
    fn moveByHand(self: *Lookout) void {
        background.handMoved();
        if (self.follow.on or self.follow.course_up) self.glide.stop() else self.glide.letGo();
    }
    pub fn zoomAtLogical(self: *Lookout, dzoom: f64, x_pt: f32, y_pt: f32) void {
        self.zoomByHand();
        self.follow.zoomToward(self.cam, dzoom, x_pt, y_pt); // eases in tickAnim
        self.markDirty();
    }

    /// Zoom by `dzoom` about a logical point, with no ease.
    ///
    /// For a gesture that states the zoom continuously, such as a pinch. The
    /// eased path above sets a target the camera reaches about 85 ms later,
    /// so the chart trails the fingers and arrives after they stop. This
    /// entry also clears an ease already running.
    pub fn zoomAboutLogical(self: *Lookout, dzoom: f64, x_pt: f32, y_pt: f32) void {
        self.zoomByHand();
        self.follow.zoomAbout(self.cam, dzoom, x_pt, y_pt);
        self.markDirty();
    }

    /// A zoom by a wheel, a touchpad, or a double click. On a symbol it pivots about the true
    /// place of that symbol, so the symbol stands still: the pointer is a few points beside
    /// that place, and those points would grow with the chart.
    pub fn zoomOnSymbol(self: *Lookout, dzoom: f64, x_pt: f32, y_pt: f32, eases: bool) void {
        const at = if (self.follow.on) null else self.zoomPivot(x_pt, y_pt);
        const p: [2]f32 = if (at) |w| on: {
            const s = self.cam.worldToScreen(w);
            break :on .{ @floatCast(s.x), @floatCast(s.y) };
        } else .{ x_pt, y_pt };
        if (eases) self.zoomAtLogical(dzoom, p[0], p[1]) else self.zoomAboutLogical(dzoom, p[0], p[1]);
    }

    /// One zoom has one symbol. Steps at the same point belong together until the chart
    /// stood for this long.
    const zoom_pause_ms = 400;

    fn zoomPivot(self: *Lookout, x_pt: f32, y_pt: f32) ?camera.Vec2 {
        const now = clock.ticksMs();
        if (self.zoom_on) |*z| if (z.x == x_pt and z.y == y_pt and (now - z.ms < zoom_pause_ms or self.cam.animating())) {
            z.ms = now;
            return z.at;
        };
        const at = ctsymbol.under(&self.ct.m, x_pt, y_pt);
        self.zoom_on = .{ .x = x_pt, .y = y_pt, .ms = now, .at = at };
        return at;
    }

    /// Rotate the view about its centre by the angle the cursor swept from
    /// (prev) to (cur), both logical points — a grab-and-spin (course-up)
    /// gesture. Rotation is a shader uniform, so this only redraws: markDirty
    /// sets view_dirty, and needsRebuild ignores rotation, so no scene rebuild.
    /// The plugin overlay is the one exception, and only when a canvas holds
    /// content level on screen: that geometry is turned back at build time.
    pub fn rotateDragLogical(self: *Lookout, prev_x: f32, prev_y: f32, cur_x: f32, cur_y: f32) void {
        const sz = self.logicalSize();
        const cx = sz[0] * 0.5;
        const cy = sz[1] * 0.5;
        const a0 = std.math.atan2(@as(f64, prev_y - cy), @as(f64, prev_x - cx));
        const a1 = std.math.atan2(@as(f64, cur_y - cy), @as(f64, cur_x - cx));
        background.handMoved();
        self.glide.stop();
        self.follow.course_up = false; // the mariner turned the chart by hand
        self.cam.rotation += a1 - a0;
        self.markDirty();
    }

    /// Snap the view back to north-up.
    pub fn resetRotation(self: *Lookout) void {
        self.glide.stop();
        self.follow.course_up = false; // north-up is the opposite of course-up
        if (self.cam.rotation == 0) return;
        self.cam.rotation = 0;
        self.markDirty();
    }

    /// Start a fling (momentum pan) with a logical-px/sec velocity.
    pub fn flingStart(self: *Lookout, vx: f64, vy: f64) void {
        self.moveByHand();
        self.cam.flingStart(vx, vy);
    }

    /// True while the camera is easing a zoom, coasting a fling, or gliding to
    /// a new view.
    pub fn animating(self: *Lookout) bool {
        return self.cam.animating() or self.glide.on;
    }

    /// Advance camera animations by `dt` seconds; call each frame while animating.
    ///
    /// This does NOT touch the style. It used to call deriveLive() "to refresh
    /// the SCAMIN / display-scale gates", which sets `style_dirty` — so an
    /// eased zoom or a coasting fling rebuilt the whole style and re-laid-out
    /// every resident tile, sixty times a second. Measured on the app over a
    /// six-level zoom sweep, that was 17.3 ms of a 20 ms frame, against 2.5 ms
    /// for the render itself.
    ///
    /// The premise was wrong: nothing in the style depends on the camera's
    /// ZOOM. SCAMIN is carried as one bucket layer per denominator with a
    /// native fractional minzoom, which the layout bakes into each vertex's
    /// zoom window and the shader gates against a uniform — which is exactly
    /// why buckets were chosen over a filter gate that WOULD have needed a
    /// rebuild at each crossing. The one camera-dependent style input is
    /// scaminLat, and `styleLatMoved` handles that.
    pub fn tickAnim(self: *Lookout, dt: f64) void {
        self.cam.tick(dt);
        // Nobody sees the way while the last picture stays.
        if (self.hold_ms == 0) self.glide.tick(self.cam, dt, if (self.follow.on) self.shipWorld() else null);
        self.markDirty();
    }

    /// The current view's S-52 display-scale denominator (the N in 1:N), from the
    /// authoritative camera math (center latitude + zoom). For the HUD readout.
    /// The renderer counts with the pixel of 0.28 mm of the map services on the
    /// web. SCAMIN and the symbols count with 1/96 inch, and a person compares
    /// this number with them.
    pub fn scaleDenominator(self: *Lookout) f64 {
        return self.cam.displayScale() * (0.28 / 0.2645);
    }

    // ---- mariner (ALL S-52 settings) ---------------------------------------
    pub fn getMariner(self: *Lookout) Mariner {
        return self.mariner;
    }
    /// Apply the full S-52 state.
    ///
    // ---- the frame loop -------------------------------------------------------

    /// One tick: advance what is moving, decide whether a frame is wanted, and
    /// say when to ask again. The gap is measured here and capped.
    pub fn frameStep(self: *Lookout) frame_rules.Step {
        const now = clock.ticksMs();
        self.wake.deciding();
        const dt = frame_rules.delta(self.last_tick_ms, now);
        // What moves next begins at its first tick, and not with the time the chart stood.
        defer if (!self.animating()) {
            self.last_tick_ms = 0;
        };
        self.last_tick_ms = now;

        if (self.animating()) {
            self.tickAnim(dt);
        }
        // A resolve's answer stalls on the first one without this.
        self.links.adopt();
        const seen = craster.visibleBox(self.cam.*);
        const box: clinks.Box = .{ .x0 = seen.x0, .y0 = seen.y0, .x1 = seen.x1, .y1 = seen.y1 };
        // Where the words "This chart did not open" stand, a second sentence is too much.
        self.links.look(box, self.cam.zoom, self.alt_style == null and !self.undrawn_words.failed() and self.ct.tiles.holeIn(box, self.cam.zoom, self.engine_max_zoom, self.stepNow()));
        self.dropFailed();
        self.watchFiles();
        self.landBehind();
        // After the adopt, which passes the second handle its responses.
        const pictures_busy = self.pictures.step(self);
        // The store coalesces its writes, so something has to ask it whether
        // the window has passed. A settings file written once at startup and
        // never again would otherwise never reach the disk.
        if (self.store) |s| s.tick();
        self.markers.tick(clock.ticksMs());
        self.watchSaves();
        // The same for the pose: a pan that ended inside the cadence is
        // written here, with no frame after it.
        self.saveView(false);
        // Past midnight a chart with nothing else to draw needs a frame.
        if (self.dayChanged()) self.style_dirty = true;
        const signs_ms = self.signsMs();

        var step = frame_rules.decide(.{
            .animating = self.animating(),
            .needs_redraw = self.needsRedraw(),
            // The charts far away come to the picture in a frame, and it is whole without them.
            .building = self.isBuilding() or self.behind.items.len > 0,
            .plugins_active = self.pluginsActive() and (self.wake.mustPoll(now) or self.alertsUp()),
            .ticks_since_change = self.ticks_since_change,
        });
        self.ticks_since_change = step.ticks_since_change;
        step = frame_rules.withPictures(step, pictures_busy);
        step = frame_rules.withShip(step, self.shipStepMs());
        step = frame_rules.withSigns(step, signs_ms);
        step = frame_rules.withUnsaved(step, self.unsavedMs());
        step = frame_rules.withUnsaved(step, self.failedMs());
        step = frame_rules.withUnsaved(step, self.file_watch.dueIn(clock.ticksMs()));
        self.wake.decided(step.verdict == .idle);
        return step;
    }

    /// The signs of areas that the view lacks. An alt chart has its own.
    fn signsMs(self: *Lookout) ?c_int {
        if (self.alt_style != null or self.loading) return null;
        self.tickShip();
        var m = self.getDrawn() orelse return null;
        // A larger sign needs more room.
        m.size_scale = self.render_size_scale;
        return self.ct.stepSigns(self.ship_at, self.follow.foot, m);
    }

    /// One picture of a chart for a shell's chart list. See pictures.zig.
    pub fn chartLinkPicture(self: *Lookout, url: []const u8, kind: pics.Kind, lon: f64, lat: f64, zoom: f64, w: u32, h: u32, dst: []u8) pics.Result {
        const r = self.pictures.get(self, url, kind, lon, lat, zoom, w, h, dst);
        if (r == .pending) self.ticks_since_change = 0;
        return r;
    }

    pub fn chartLinkPicturesCancel(self: *Lookout) void {
        self.pictures.cancel(self);
    }

    /// Start the loop again after a change a shell made itself.
    pub fn frameKick(self: *Lookout) void {
        self.ticks_since_change = 0;
        self.markDirty();
    }

    // ---- what the engine persists -------------------------------------------
    //
    // The pose and the mariner's display settings, in the store the shell hands
    // over. Four shells each had their own copy of this: the same fields, the
    // same three-second cadence, the same "only when it moved" rule, and four
    // chances to get one of them wrong.

    /// How often the pose is written down while the mariner is moving. A crash
    /// or a force-quit never reaches `close`, so the pose cannot only be
    /// written there.
    const view_save_ms: i64 = 3000;

    /// Attach a store. The pose and the mariner settings in it are restored at
    /// once, and everything after is written to it. Pass null to detach, which
    /// writes the pose down on the way out.
    ///
    /// The store belongs to the shell and must outlive the handle.
    pub fn setStore(self: *Lookout, s: ?*settings.Store) void {
        if (self.store != null and s == null) self.saveView(true);
        self.store = s;
        const store = s orelse return;

        var m = self.mariner;
        restoreMariner(store, &m);
        self.setMariner(m);

        if (readView(store)) |v| {
            self.setView(v);
            self.saved_view = v;
            self.saved_view_ms = clock.ticksMs();
        }
    }

    /// The saved pose, or null when there has never been one. Half a pose is
    /// no pose, and the opening view then comes from `defaultView`, the same
    /// policy every host gets.
    fn readView(store: *settings.Store) ?View {
        const g = settings.group_view;
        if (!store.has(g, "lon") or !store.has(g, "lat") or !store.has(g, "zoom")) return null;
        return .{
            .lon = store.number(g, "lon", 0),
            .lat = store.number(g, "lat", 0),
            .zoom = store.number(g, "zoom", 0),
            .rotation_deg = store.number(g, "rotation_deg", 0),
        };
    }

    /// Write the pose down. `force` writes it whatever the cadence says, for
    /// the moments the handle may be about to go away.
    ///
    /// Only when it MOVED: frames keep arriving while a plugin moves own ship, so
    /// a boat at anchor would otherwise write the same four numbers every three
    /// seconds for as long as it lay there.
    fn saveView(self: *Lookout, force: bool) void {
        const store = self.store orelse return;
        const now = clock.ticksMs();
        if (!force and now - self.saved_view_ms < view_save_ms) return;
        const v = self.view();
        if (!viewMoved(self.saved_view, v)) return;
        self.saved_view = v;
        self.saved_view_ms = now;
        writeView(store, v);
    }

    const save_again_ms = 5 * std.time.ms_per_min;

    /// The alarm of the host for a file of the person that cannot be written, and the
    /// one for marks that did not read at the start.
    fn watchSaves(self: *Lookout) void {
        if (!plugins_on) return;
        const ps = self.plugins orelse return;
        if (self.markers.damaged) {
            self.markers.damaged = false;
            ps.br.hostAlarm(.{
                .severity = .warning,
                .key = "lookout:marks",
                .title = "Some of your marks are missing",
                .body = if (self.markers.loaded)
                    "Lookout could not read all of the file with your marks. A copy of it is kept beside the settings."
                else
                    "Lookout could not read the file with your marks, so it does not save new ones.",
            }, false);
        }
        const key = "lookout:save";
        const failing = self.markers.failed or if (self.store) |s| s.failing() else false;
        const now = clock.ticksMs();
        // It comes again while it lasts: an "OK" of an hour ago does not cover the
        // changes since then.
        if (failing == self.save_failed and (!failing or now - self.save_told_ms < save_again_ms)) return;
        self.save_failed = failing;
        self.save_told_ms = now;
        if (failing) ps.br.hostAlarm(.{
            .severity = .warning,
            .key = key,
            .title = "Lookout cannot save",
            .body = "Your last changes are not on the disk yet. Perhaps it is full. Lookout tries again.",
        }, true) else ps.br.endHostAlarm(key, "Your changes are on the disk now.");
    }

    /// How long until something this handle persists may be written, or null
    /// when all of it is on the disk.
    fn unsavedMs(self: *Lookout) ?i64 {
        const marks_ms = self.markers.dueIn(clock.ticksMs());
        const store = self.store orelse return marks_ms;
        if (store.dueIn()) |ms| return @min(ms, marks_ms orelse ms);
        if (marks_ms) |ms| return ms;
        if (!viewMoved(self.saved_view, self.view())) return null;
        return view_save_ms - (clock.ticksMs() - self.saved_view_ms);
    }

    /// True when this pose is a different one from the last written down.
    fn viewMoved(saved: ?View, v: View) bool {
        const old = saved orelse return true;
        return old.lon != v.lon or old.lat != v.lat or
            old.zoom != v.zoom or old.rotation_deg != v.rotation_deg;
    }

    fn writeView(store: *settings.Store, v: View) void {
        const g = settings.group_view;
        store.setNumber(g, "lon", v.lon);
        store.setNumber(g, "lat", v.lat);
        store.setNumber(g, "zoom", v.zoom);
        store.setNumber(g, "rotation_deg", v.rotation_deg);
    }

    /// The mariner's display settings, field by field. NOT the raw struct
    /// bytes: the layout is an ABI detail, and named keys survive a field
    /// being appended.
    ///
    /// `device_scale`, `scamin_filter_gate` and the viewing groups are left
    /// out. The first belongs to this device, the next one is a debug toggle,
    /// and the last is a borrowed pointer.
    fn saveMariner(self: *Lookout) void {
        writeMariner(self.store orelse return, self.mariner);
    }

    /// The write half, over a store rather than a handle: settings are settings
    /// whether or not a chart is open, so a shell with none can still keep them.
    /// Exported as lookout_store_write_mariner.
    pub fn writeMariner(store: *settings.Store, m: Mariner) void {
        const g = settings.group_mariner;
        store.setNumber(g, "scheme", @floatFromInt(m.scheme));
        store.setNumber(g, "depth_unit", @floatFromInt(m.depth_unit));
        store.setNumber(g, "shallow_contour", m.shallow_contour);
        store.setNumber(g, "safety_contour", m.safety_contour);
        store.setNumber(g, "deep_contour", m.deep_contour);
        store.setNumber(g, "safety_depth", m.safety_depth);
        store.setFlag(g, "four_shade_water", m.four_shade_water);
        store.setFlag(g, "display_base", m.display_base);
        store.setFlag(g, "display_standard", m.display_standard);
        store.setFlag(g, "display_other", m.display_other);
        store.setFlag(g, "ignore_scamin", m.ignore_scamin);
        store.setNumber(g, "soundings", @floatFromInt(m.soundings));
        store.setFlag(g, "text_names", m.text_names);
        store.setFlag(g, "show_light_descriptions", m.show_light_descriptions);
        store.setFlag(g, "text_other", m.text_other);
        store.setFlag(g, "simplified_points", m.simplified_points);
        store.setNumber(g, "boundary_style", @floatFromInt(m.boundary_style));
        store.setFlag(g, "show_full_sector_lines", m.show_full_sector_lines);
        store.setFlag(g, "data_quality", m.data_quality);
        store.setFlag(g, "show_isolated_dangers_shallow", m.show_isolated_dangers_shallow);
        store.setFlag(g, "show_inform_callouts", m.show_inform_callouts);
        store.setFlag(g, "show_meta_bounds", m.show_meta_bounds);
        store.setFlag(g, "overscale_lines", m.show_overscale);
        store.setNumber(g, "size_scale", m.size_scale);
        store.setNumber(g, "text_size_scale", m.text_size_scale);
        store.setNumber(g, "sounding_size_scale", m.sounding_size_scale);
        store.setFlag(g, "date_dependent", m.date_dependent);
        store.setFlag(g, "highlight_date_dependent", m.highlight_date_dependent);
        store.setText(g, "date_view", std.mem.sliceTo(&m.date_view, 0));
        store.setText(g, "preferred_language", std.mem.sliceTo(&m.preferred_language, 0));
    }

    /// Overlay what the store holds onto `m`, which already holds the engine
    /// defaults and this device's scale. A key that is not there leaves the
    /// field alone, so a setting this build does not write yet keeps its
    /// default and one it no longer writes is ignored.
    /// Exported as lookout_store_read_mariner.
    pub fn restoreMariner(store: *settings.Store, m: *Mariner) void {
        const g = settings.group_mariner;
        // A value that cannot be read counts as absent, so the field keeps the
        // engine default. A shell that wrote the wrong type otherwise pushed
        // every unreadable key to 0 or false: an Apple shell migrating the old
        // UserDefaults dictionary stored every number as "true", and soundings
        // read 0 from that and went off on every launch.
        const num = struct {
            fn go(s: *settings.Store, key: []const u8) ?f64 {
                const t = s.text(g, key) orelse return null;
                return std.fmt.parseFloat(f64, t) catch null;
            }
        }.go;
        const flag = struct {
            fn go(s: *settings.Store, key: []const u8) ?bool {
                const t = s.text(g, key) orelse return null;
                if (std.mem.eql(u8, t, "true") or std.mem.eql(u8, t, "1")) return true;
                if (std.mem.eql(u8, t, "false") or std.mem.eql(u8, t, "0")) return false;
                return null;
            }
        }.go;

        if (num(store, "scheme")) |v| m.scheme = @intFromFloat(v);
        if (num(store, "depth_unit")) |v| m.depth_unit = @intFromFloat(v);
        if (num(store, "shallow_contour")) |v| m.shallow_contour = v;
        if (num(store, "safety_contour")) |v| m.safety_contour = v;
        if (num(store, "deep_contour")) |v| m.deep_contour = v;
        if (num(store, "safety_depth")) |v| m.safety_depth = v;
        if (flag(store, "four_shade_water")) |v| m.four_shade_water = v;
        if (flag(store, "display_base")) |v| m.display_base = v;
        if (flag(store, "display_standard")) |v| m.display_standard = v;
        if (flag(store, "display_other")) |v| m.display_other = v;
        if (flag(store, "ignore_scamin")) |v| m.ignore_scamin = v;
        if (num(store, "soundings")) |v| m.soundings = @intFromFloat(std.math.clamp(v, 0, 255));
        if (flag(store, "text_names")) |v| m.text_names = v;
        if (flag(store, "show_light_descriptions")) |v| m.show_light_descriptions = v;
        if (flag(store, "text_other")) |v| m.text_other = v;
        if (flag(store, "simplified_points")) |v| m.simplified_points = v;
        if (num(store, "boundary_style")) |v| m.boundary_style = @intFromFloat(v);
        if (flag(store, "show_full_sector_lines")) |v| m.show_full_sector_lines = v;
        if (flag(store, "data_quality")) |v| m.data_quality = v;
        if (flag(store, "show_isolated_dangers_shallow")) |v| m.show_isolated_dangers_shallow = v;
        if (flag(store, "show_inform_callouts")) |v| m.show_inform_callouts = v;
        if (flag(store, "show_meta_bounds")) |v| m.show_meta_bounds = v;
        // Not "show_overscale", the old key. It was off by default and each
        // change of any setting saved it, so an old file cannot tell who chose
        // "off". S-52 wants these lines on at the start.
        if (flag(store, "overscale_lines")) |v| m.show_overscale = v;
        // A zero scale is an unset field, which reads as 1.0. Saving one back
        // would turn every symbol on the chart into nothing.
        if (num(store, "size_scale")) |v| {
            if (v > 0) m.size_scale = v;
        }
        if (num(store, "text_size_scale")) |v| {
            if (v > 0) m.text_size_scale = v;
        }
        if (num(store, "sounding_size_scale")) |v| {
            if (v > 0) m.sounding_size_scale = v;
        }
        if (flag(store, "date_dependent")) |v| m.date_dependent = v;
        if (flag(store, "highlight_date_dependent")) |v| m.highlight_date_dependent = v;
        if (store.text(g, "date_view")) |v| {
            @memset(&m.date_view, 0);
            const n = @min(v.len, m.date_view.len - 1);
            @memcpy(m.date_view[0..n], v[0..n]);
        }
        if (store.text(g, "preferred_language")) |v| {
            @memset(&m.preferred_language, 0);
            const n = @min(v.len, m.preferred_language.len - 1);
            @memcpy(m.preferred_language[0..n], v[0..n]);
        }
    }

    /// Every setting lands in the STYLE here — display categories and text
    /// groups as filters, the palette as colours, the safety contour and the
    /// depth units as the values the shading and the labels are built from. So
    /// there is one path for all of them and no "live" shortcut: the style is
    /// rebuilt before the next frame and the resident tiles are laid out again.
    /// The tiles are untouched, which is what keeps this affordable.
    pub fn setMariner(self: *Lookout, m: Mariner) void {
        const scheme_changed = self.mariner.scheme != m.scheme;
        self.mariner = m;
        // The symbol artwork carries its own colours, so a palette change is a
        // different sheet, not a different uniform.
        if (scheme_changed) self.sprite_scheme = null;
        self.deriveLive();
    }

    /// What the boat needs below it, in meters, for the alarm of the sounder. `known` is
    /// false when the draft is not from the person. A draft that no boat has switches the
    /// alarm off.
    pub fn setBoat(self: *Lookout, draft: f64, clearance: f64, known: bool) void {
        const most = shallow.most;
        const ok = draft > 0 and draft <= most and clearance >= 0 and clearance <= most;
        self.boat = if (ok) .{ .draft = draft, .clearance = clearance, .known = known } else null;
        if (plugins_on) if (self.plugins) |ps| self.tellBoat(ps);
    }

    /// The warning of a danger ahead: on or off, and how high the boat is over the water in
    /// meters. With no height, or one that no boat has, a bridge is in no warning.
    pub fn setAhead(self: *Lookout, on: bool, height: f64) void {
        self.ahead_on = on;
        self.boat_height = if (height > 0 and height <= shallow.most) height else null;
        if (plugins_on) if (self.plugins) |ps| self.tellBoat(ps);
    }

    /// A chart can be on the screen, and nobody can look ahead in it: one that says nothing
    /// about its coverage, a picture, or a chart from the network. This holds only with no
    /// composition of our own charts under it. A chart that still opens is not one of them.
    fn noteUnread(self: *Lookout) void {
        const shows = self.charts.items.len > 0 or self.rasters.setCount() > 0 or self.alt_style != null;
        self.unread.store(self.compose == null and !self.loading and shows, .release);
    }

    /// What lies on a way, from the thread of `lookahead`. It takes no api_mu.
    fn askWay(ctx: *anyopaque, points: []const cc.tile57_way_point, boat: *const cc.tile57_vessel, cb: *const cc.tile57_way_cb) lookahead.Answer {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        // Shared, as for a tile: it only reads the charts.
        self.engine_mu.lockShared();
        defer self.engine_mu.unlockShared();
        var err: cc.tile57_error = undefined;
        const compose = self.compose orelse return if (self.unread.load(.acquire)) .unread else .closed;
        return if (cc.tile57_compose_way(compose, points.ptr, points.len, boat, cb, &err) == cc.TILE57_OK) .given else .failed;
    }

    fn tellBoat(self: *Lookout, ps: *PluginSystem) void {
        ps.br.setFeet(self.mariner.depth_unit == cc.TILE57_DEPTH_FEET);
        ps.br.setBoat(self.boat);
        if (ps.ahead) |*a| a.set(.{
            .on = self.ahead_on,
            .contour = self.mariner.safety_contour,
            .height = self.boat_height,
            .feet = self.mariner.depth_unit == cc.TILE57_DEPTH_FEET,
        });
    }

    fn deriveLive(self: *Lookout) void {
        // Every path that changes the mariner state comes through here,
        // including the convenience toggles, which set the field themselves
        // rather than going back through setMariner.
        self.saveMariner();
        if (plugins_on) if (self.plugins) |ps| self.tellBoat(ps);
        self.render_size_scale = if (self.mariner.size_scale == 0) 1.0 else @floatCast(self.mariner.size_scale);
        self.style_dirty = true;
        self.ct.signs.again();
        self.markDirty();
    }

    // ---- the frame ----------------------------------------------------------
    // charttable owns tiles, tessellation and coverage: it decides when the
    // scene has to be rebuilt and does it on its own worker. What is left here
    // is the state ABOVE the renderer — the mariner's style, the zoom band, the
    // overlay, the loader — and the order those are applied in around a draw.

    /// Zoom levels the camera may run past the deepest servable data.
    const OVERSCALE_ALLOW = 2.0;
    /// How far past the data a PAN may leave the view before it eases in. Four
    /// doublings is 16x magnification: past that the display is a smear and
    /// easing in is a kindness, short of that it is the mariner's business.
    const PAN_OVERSCALE_ALLOW = 4.0;

    // The zoom the chart is drawn at, clamped to the deepest band the library
    // serves. Zooming past it magnifies the deepest data (overscale) rather
    // than showing nothing.
    fn buildZoom(self: *Lookout) f64 {
        return @min(self.cam.zoom, self.engine_max_zoom);
    }

    fn markDirty(self: *Lookout) void {
        self.view_dirty = true;
        self.last_change_ms = clock.ticksMs();
    }

    pub fn apiLock(self: *Lookout) void {
        self.api_mu.lock();
    }
    pub fn apiUnlock(self: *Lookout) void {
        self.api_mu.unlock();
    }

    /// One sprite pack of the active alt style, held as fetched.
    pub const AltPack = struct {
        prefix: []u8,
        json: []u8,
        png: []u8,
    };

    /// A sprite sheet being decoded on a thread of its own.
    ///
    /// Folding a pack is a PNG decode, an index parse and a copy of every
    /// cell into the atlas. For one shipped chart that is 4096 by 4096 and
    /// 5,354 cells: 274 ms of decode and 185 ms of copying, measured, and
    /// all of it on whichever thread the shell draws from. The decode needs
    /// nothing but the bytes, so it runs here and the fold takes the pixels.
    const SheetDecode = struct {
        prefix: []u8,
        json: []u8,
        png: []u8,
        img: ?ctpng.Image = null,
        done: std.atomic.Value(bool) = .init(false),
        thread: ?std.Thread = null,
        /// Frames this has stood aside for a build. A scene that never goes
        /// quiet must not hold the cells out forever.
        waits: u16 = 0,

        /// The decoded sheet is tens of megabytes and lives for one fold, so
        /// it comes off the pages rather than the core's allocator.
        const sheet_alloc = std.heap.page_allocator;

        fn work(self: *SheetDecode) void {
            self.img = cthost.Host.decodeSheet(sheet_alloc, self.png) catch null;
            self.done.store(true, .release);
        }

        fn deinit(self: *SheetDecode, alloc: std.mem.Allocator) void {
            if (self.thread) |t| t.join();
            if (self.img) |i| sheet_alloc.free(i.rgba);
            alloc.free(self.prefix);
            alloc.free(self.json);
            alloc.free(self.png);
            alloc.destroy(self);
        }
    };

    /// Draw a chart link's style instead of the engine's portrayal, or null
    /// for lookout's own chart. The bytes are copied. Any sprite packs
    /// belong to the style they came with, so they go here. The chart link
    /// sends the new style's packs after (altSpritePack).
    pub fn setAltStyle(self: *Lookout, json: ?[]const u8) !void {
        if (self.alt_style) |old| self.alloc.free(old);
        self.alt_style = null;
        self.alt_applied = false;
        self.clearAltPacks();
        defer self.noteUnread();
        if (json) |j| self.alt_style = try self.alloc.dupe(u8, j);
        self.style_dirty = true;
        self.markDirty();
    }

    fn clearAltPacks(self: *Lookout) void {
        // The sheets on their way in belong to the style going away.
        self.dropSheets();
        for (self.alt_packs.items) |p| {
            self.alloc.free(p.prefix);
            self.alloc.free(p.json);
            self.alloc.free(p.png);
        }
        self.alt_packs.clearRetainingCapacity();
    }

    /// One MapLibre sprite pack for the active alt style: the pack's id as
    /// the icon-name prefix ("" for the spec's "default"), the index JSON
    /// and the sheet PNG as fetched. Folded into the resident
    /// atlas at once, kept so a scheme change can fold it back in, and the
    /// scene rebuilt so icons that were missing resolve. Answers how many
    /// cells landed.
    pub fn altSpritePack(self: *Lookout, prefix: []const u8, index_json: []const u8, png_bytes: []const u8) usize {
        // Sprite packs only apply while an alt style is active. Without one
        // there is no style to resolve their icons against, and storing them
        // anyway would grow the S-52 atlas again on every scheme change.
        if (self.alt_style == null) return 0;
        const p = self.alloc.dupe(u8, prefix) catch return 0;
        const j = self.alloc.dupe(u8, index_json) catch {
            self.alloc.free(p);
            return 0;
        };
        const b = self.alloc.dupe(u8, png_bytes) catch {
            self.alloc.free(p);
            self.alloc.free(j);
            return 0;
        };
        // Replace a pack re-sent under the same prefix rather than stacking
        // copies for the scheme-change replay.
        for (self.alt_packs.items, 0..) |old, i| {
            if (std.mem.eql(u8, old.prefix, prefix)) {
                self.alloc.free(old.prefix);
                self.alloc.free(old.json);
                self.alloc.free(old.png);
                _ = self.alt_packs.swapRemove(i);
                break;
            }
        }
        self.alt_packs.append(self.alloc, .{ .prefix = p, .json = j, .png = b }) catch {
            self.alloc.free(p);
            self.alloc.free(j);
            self.alloc.free(b);
            return 0;
        };
        self.startSheet(prefix, index_json, png_bytes);
        // Nothing has landed yet: the count is what the fold answers, and the
        // fold happens once the sheet is decoded. A caller that needs the
        // cells now (a snapshot) flushes first.
        return 0;
    }

    /// Read a pack's sheet on a thread, to be folded when it lands.
    fn startSheet(self: *Lookout, prefix: []const u8, index_json: []const u8, png_bytes: []const u8) void {
        const job = self.alloc.create(SheetDecode) catch return;
        job.* = .{
            .prefix = self.alloc.dupe(u8, prefix) catch {
                self.alloc.destroy(job);
                return;
            },
            .json = self.alloc.dupe(u8, index_json) catch {
                self.alloc.free(job.prefix);
                self.alloc.destroy(job);
                return;
            },
            .png = self.alloc.dupe(u8, png_bytes) catch {
                self.alloc.free(job.prefix);
                self.alloc.free(job.json);
                self.alloc.destroy(job);
                return;
            },
        };
        self.sheets.append(self.alloc, job) catch {
            job.deinit(self.alloc);
            return;
        };
        job.thread = std.Thread.spawn(.{}, SheetDecode.work, .{job}) catch blk: {
            // No thread to be had: decode here. Slower to answer, never wrong.
            job.work();
            break :blk null;
        };
        self.markDirty();
    }

    /// Fold the sheets that have finished decoding.
    ///
    /// One per call: the copy into the atlas is the other half of the cost,
    /// and two of them in one frame is a stall the mariner feels. A fold also
    /// waits for the build worker, which reads the atlas, so this stands
    /// aside while one is running.
    /// How many frames a decoded sheet waits for the build worker before it
    /// folds anyway. Half a second at 60 Hz.
    const SHEET_WAIT_MAX: u16 = 30;

    fn pumpSheets(self: *Lookout) void {
        if (self.sheets.items.len == 0) return;

        const job = self.sheets.items[0];
        if (!job.done.load(.acquire)) return;
        if (self.ct.buildingScene() and job.waits < SHEET_WAIT_MAX) {
            job.waits += 1;
            return;
        }
        if (job.thread) |t| {
            t.join();
            job.thread = null;
        }
        _ = self.sheets.orderedRemove(0);
        if (job.img) |img| {
            if (self.ct.addSpriteCells(job.prefix, job.json, img) > 0) self.markDirty();
        }
        job.deinit(self.alloc);
    }

    /// Fold every sheet, waiting for each. For the offscreen snapshot, which
    /// has to have the picture before it reads the pixels.
    fn flushSheets(self: *Lookout) void {
        while (self.sheets.items.len != 0) {
            const job = self.sheets.items[0];
            if (job.thread) |t| {
                t.join();
                job.thread = null;
            }
            _ = self.sheets.orderedRemove(0);
            if (job.img) |img| _ = self.ct.addSpriteCells(job.prefix, job.json, img);
            job.deinit(self.alloc);
        }
    }

    fn dropSheets(self: *Lookout) void {
        for (self.sheets.items) |job| job.deinit(self.alloc);
        self.sheets.clearRetainingCapacity();
    }

    /// Fold the active alt style's packs back into a freshly (re)loaded
    /// sheet — a scheme change replaces the atlas out from under them.
    fn reapplyAltSprites(self: *Lookout) void {
        for (self.alt_packs.items) |p| self.startSheet(p.prefix, p.json, p.png);
    }

    pub fn altStyleActive(self: *const Lookout) bool {
        return self.alt_style != null;
    }

    // ---- charts by link ------------------------------------------------------

    /// The renderer's half of the chart-link machine. Three calls, so the
    /// machine itself needs no renderer to be driven in a test.
    fn linksSink(self: *Lookout) clinks.Sink {
        return .{
            .ctx = self,
            .setStyle = linkSetStyle,
            .spritePack = linkSpritePack,
            .tileRespond = linkTileRespond,
        };
    }

    /// Set a link's style and hand it to the renderer AT ONCE, answering null,
    /// or why the renderer did not take it. The machine needs the verdict now: a
    /// style the core refuses drops the mariner's pick, and a refusal noticed
    /// a frame later would already have claimed the publisher's credit.
    fn linkSetStyle(ctx: *anyopaque, json: ?[]const u8) ?[]const u8 {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        self.setAltStyle(json) catch return "There is not enough memory for that chart.";
        const j = json orelse return null; // lookout's own chart always draws
        self.style_dirty = false;
        self.style_lat = self.scaminLat();
        self.ct.setStyleJson(j) catch |e| {
            std.debug.print("chart link style: {s}\n", .{@errorName(e)});
            return switch (e) {
                error.TooManySources => "That chart has too many sources of data.",
                error.OutOfMemory => "There is not enough memory for that chart.",
                else => "That chart style could not be drawn.",
            };
        };
        self.alt_applied = true;
        return null;
    }

    fn linkSpritePack(ctx: *anyopaque, prefix: []const u8, index_json: []const u8, png_bytes: []const u8) usize {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        return self.altSpritePack(prefix, index_json, png_bytes);
    }

    fn linkTileRespond(ctx: *anyopaque, req_id: u64, bytes: []const u8, status: clinks.TileStatus) void {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        self.ct.respondTile(req_id, bytes, switch (status) {
            .ok => .ok,
            .empty => .empty,
            .failed => .failed,
        });
    }

    /// What the renderer wants, on its way to the core's templating.
    fn linkAskTile(ctx: *anyopaque, source: []const u8, req_id: u64, z: i32, x: i32, y: i32) void {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        self.links.askTile(source, req_id, z, x, y);
    }

    pub const PictureKind = pics.Kind;
    pub const HttpGetFn = clinks.HttpGetFn;
    pub const HttpCancelFn = clinks.HttpCancelFn;

    /// Adopt the shell's url fetcher, and take over tile serving with it. With
    /// none set the older per-shell tile provider path stands.
    pub fn setHttpProvider(self: *Lookout, get: ?clinks.HttpGetFn, cancel: ?clinks.HttpCancelFn, user: ?*anyopaque) void {
        self.ct.setCoreTileSink(if (get != null) linkAskTile else null, self);
        self.links.setProvider(get, cancel, user);
    }

    pub const TileStatus = ctprovided.Status;

    /// Rebuild the style and hand it to charttable, if the mariner moved.
    ///
    /// This is the whole cost of a mariner change on this renderer: the tiles
    /// carry tokens and raw depths and never change, so a scheme flip or a
    /// safety-contour nudge is a style swap and a relayout of the resident
    /// tiles. Nothing is refetched and nothing is re-composed.
    fn ensureStyle(self: *Lookout) void {
        if (self.dayChanged()) self.style_dirty = true;
        if (!self.style_dirty) return;
        self.style_dirty = false;
        // Stamped for BOTH paths, before the alt-style return: it is what stops
        // styleLatMoved re-dirtying the style every frame, and an alt style is
        // pushed through the same flag.
        self.style_lat = self.scaminLat();
        if (self.alt_style) |j| {
            // Already in the renderer: a mariner change and a latitude move
            // are both nothing to a publisher's style, and the parse and the
            // sprite re-fold are what a mariner feels as the window stopping.
            if (self.alt_applied) return;
            self.ct.setStyleJson(j) catch |e| {
                std.debug.print("alt style: {s}\n", .{@errorName(e)});
                return;
            };
            self.alt_applied = true;
            return;
        }
        var m = buildMarinerFrom(self.mariner, self.mariner.scheme);
        // size_scale is the style's physical calibration and ct/style.zig owns
        // it. The mariner's own multiplier goes to the renderer's uniform
        // below, so changing it never rebuilds the style.
        m.date_view = self.viewingDate();
        self.style_date = m.date_view;
        m.north_up = self.northUp();
        self.style_north_up = m.north_up;
        m.device_scale = 1.0; // the camera is in LOGICAL px; density lives in the projection
        // The raster underlay's sets ride the style, and their providers are
        // re-bound after every parse (Host.raster_bindings).
        var rbuf: [craster.MAX_SETS]craster.StyleInfo = undefined;
        const rsets = self.rasters.styleInfos(&rbuf, self.chart_hidden);
        for (rsets, 0..) |s, i| {
            self.raster_bind_buf[i] = .{ .name = s.source_name, .provider = self.rasters.providerAt(i) };
        }
        self.ct.raster_bindings = self.raster_bind_buf[0..rsets.len];
        self.ct.setStyle(.{
            .mariner = m,
            .tile_encoding = self.tileEncoding(),
            .scamin = self.scamin,
            .scamin_lat = self.scaminLat(),
            .rasters = rsets,
        }) catch |e| {
            std.debug.print("style: {s}\n", .{@errorName(e)});
            self.shown_scheme = null;
            return;
        };
        self.setDrawn(m);
        self.style_scheme = self.mariner.scheme;
        self.style_scene = self.ct.m.scene_generation;
        // The engine's own style is what the renderer holds now, so an alt
        // style kept from before has to be set again to come back.
        self.alt_applied = false;
        self.ct.setSizeScale(self.render_size_scale);
    }

    /// What the bound source serves. A composed set hands back raw MLT; a
    /// single archive says so in its own header, which charttable reads.
    fn tileEncoding(self: *Lookout) u8 {
        return if (self.compose != null) cc.TILE57_TILE_TYPE_MLT else cc.TILE57_TILE_TYPE_MVT;
    }

    /// A representative latitude for the SCAMIN denominators, which are
    /// latitude-dependent. The library centre, or the view when there is none.
    fn scaminLat(self: *Lookout) f64 {
        if (self.compose) |c| {
            var m: cc.tile57_compose_meta = std.mem.zeroes(cc.tile57_compose_meta);
            cc.tile57_compose_get_meta(c, &m);
            if (m.north != 0 or m.south != 0) return (m.north + m.south) * 0.5;
        }
        return camera.worldToLonLat(self.cam.center).y;
    }

    /// OS memory warning: drop what can be rebuilt.
    pub fn memoryWarning(self: *Lookout) void {
        self.trim_requested = true;
        if (self.surface_attached) return;
        self.serviceTrim();
    }

    /// Hand back the engine's reclaimable caches, if a warning asked for them.
    fn serviceTrim(self: *Lookout) void {
        if (!self.trim_requested) return;
        self.trim_requested = false;
        self.engine_mu.lock();
        cc.tile57_trim_caches();
        self.engine_mu.unlock();
    }

    /// Build whatever the current view needs, and wait for it. The frame loop
    /// never calls this — charttable rebuilds on its own worker — but a
    /// snapshot has to have the picture before it reads the pixels.
    /// How long `build` will wait for the renderer to go idle, in 2 ms polls.
    /// A ceiling, not a budget: reaching it means something never settled, and
    /// the frame goes out with whatever HAS landed rather than hanging.
    const BUILD_SPIN_MAX: u32 = 5000;

    pub fn build(self: *Lookout) !void {
        self.hold_ms = 0;
        self.ensureAtlases();
        self.ensureStyle();
        self.flushSheets();
        self.ct.update();
        const t0 = clock.ticksMs();
        var spins: u32 = 0;
        while (!self.ct.idle() and spins < BUILD_SPIN_MAX) : (spins += 1) {
            self.ct.update();
            @import("lock.zig").sleepMs(2);
        }
        // $LOOKOUT_TIMING=1: say how long that took and, crucially, WHICH WAY
        // it ended. Hitting the ceiling is a stall, not slow work, and the two
        // are indistinguishable from the outside — both just show the mariner
        // a spinner.
        if (std.c.getenv("LOOKOUT_TIMING") != null) {
            std.debug.print("timing: build {d} ms, {d} spins{s}\n", .{
                clock.ticksMs() - t0,
                spins,
                if (spins >= BUILD_SPIN_MAX) " — HIT THE CEILING, never went idle" else "",
            });
            // WHICH condition held it open. "Not idle" is six different bugs
            // and they are not distinguishable from the outside.
            if (spins >= BUILD_SPIN_MAX) {
                const m = &self.ct.m;
                std.debug.print(
                    "timing:   building={} dirty={} partial={} animating={} needsRebuild={} pendingWanted={d} tilesBusy={}\n",
                    .{
                        m.building,           m.dirty,
                        m.partial,            m.cam.animating(),
                        m.needsRebuild(),     m.pendingWanted(),
                        self.ct.tiles.busy(),
                    },
                );
                std.debug.print("timing:   camZoom={d:.3} buildZoom={d:.3} covZoom={d:.3}\n", .{
                    m.cam.zoom, m.buildZoom(), m.cov_zoom,
                });
            }
        }
    }

    /// The pulse drawn while a chart library is opening; true means still loading.
    fn loadingPulse(self: *Lookout) bool {
        // Adopt a finished compose from the frame loop, whether it came
        // from the initial open or from a background add. chartsAdd returns
        // before its worker finishes, and without this poll a finished
        // recompose would not be adopted until the next blocking API call:
        // the building indicator would spin forever and switching back to
        // the ENC would draw a blank chart.
        if (self.loading or self.recomposing) self.pollCompose(false);
        return self.loading;
    }

    /// Per-frame setup before the draw: follow the drawable, refresh the zoom
    /// clamps, and make sure the style and atlases the scene needs are current.
    fn prepareFrame(self: *Lookout) void {
        // FIRST: answers the shell's fetch threads enqueued while the last
        // frame ran. A resolve that completes here sets its style before
        // ensureStyle below, so the chart it assembled draws in THIS frame.
        self.links.adopt();
        // charttable adopts the real drawable size at acquire (a wrapped native
        // view can be laid out or rescaled behind our back) — follow it here so
        // the camera's logical viewport always matches what is on screen.
        const lw, const lh = self.logicalSize();
        if (self.cam.vw != lw or self.cam.vh != lh) {
            self.ct.m.setViewport(lw, lh);
            self.markDirty();
        }
        // Refresh the zoom clamps for the current view centre each frame (cheap):
        // panning into a coarser area lowers the per-view max and eases the zoom in.
        self.updateZoomLimits();
        self.ensureAtlases();
        if (self.styleLatMoved() or self.turnChanged()) self.style_dirty = true;
        const ts = if (self.frame_prof != null) clock.ticksUs() else 0;
        self.ensureStyle();
        self.prof_style_us = if (self.frame_prof != null) clock.ticksUs() - ts else 0;
        // AFTER the style: the cells belong to the style that named them, and
        // a fold waits for the build worker that the style just started.
        self.pumpSheets();
    }

    /// How far the SCAMIN latitude may drift before the style is stale.
    ///
    /// SCAMIN cutoffs are latitude-dependent, so the built style is only right
    /// for the latitude it was built at. Over a COMPOSED library that is the
    /// library centre and never moves; with a single chart open it follows the
    /// view, which is why this exists at all. A degree changes cos(lat) by well
    /// under a percent at any working latitude — far less than the gap between
    /// adjacent SCAMIN denominators — so this fires when a mariner has genuinely
    /// travelled, not while they pan around a harbor.
    ///
    /// With no chart open, as on the map of the world at the first start, nothing in the
    /// style needs the latitude. A flick there goes over many degrees, and each picture
    /// built the whole style again. A chart with no SCAMIN needs it too: the lines over a
    /// chart that is enlarged too much begin at a scale.
    const STYLE_LAT_DRIFT = 1.0;

    fn styleLatMoved(self: *Lookout) bool {
        if (self.charts.items.len == 0) return false;
        return @abs(self.scaminLat() - self.style_lat) > STYLE_LAT_DRIFT;
    }

    /// The viewing date for the engine. An empty one in the settings is the day
    /// of now, in the time zone of the computer.
    ///
    /// The engine gets the day and not its word "today": it reads that word
    /// once for a style, and in UTC, so a boat that sails over midnight kept the
    /// buoys of the day before.
    fn viewingDate(self: *Lookout) [9]u8 {
        var date = self.mariner.date_view;
        if (date[0] != 0) return date;
        // With no clock each object stays, which is the safer fault.
        const now = self.today() orelse return date;
        @memcpy(date[0..now.len], &now);
        return date;
    }

    /// The sign of an area stays upright, so in a turned view it needs more
    /// room and shows later. The style must know which of the two it is.
    fn northUp(self: *Lookout) bool {
        return @abs(@sin(self.cam.rotation / 2)) < 1e-6;
    }

    /// True when the view began to turn, or has north up again. One style for
    /// each way, and none for each step of a turn.
    fn turnChanged(self: *Lookout) bool {
        return self.alt_style == null and self.northUp() != self.style_north_up;
    }

    /// True when the style in the renderer is for another day. A publisher's
    /// style has no dates.
    fn dayChanged(self: *Lookout) bool {
        if (self.alt_style != null or !self.mariner.date_dependent) return false;
        return !std.mem.eql(u8, &self.viewingDate(), &self.style_date);
    }

    pub fn render(self: *Lookout) !bool {
        return try self.renderInto(.window) == .drawn;
    }

    /// What a render did.
    pub const Drew = enum(c_int) {
        nothing = 0,
        drawn = 1,
        /// The picture would be the last one again, and the host still shows that
        /// (`keeps_picture`). Nothing was written.
        same = 2,
    };

    /// All that a picture comes from. Two equal ones give the same pixels.
    const Drawing = struct {
        sent: u64,
        uniforms: cthost.Uniforms,
        above: u64,
        above_uniforms: cthost.Uniforms,

        fn eql(a: Drawing, b: Drawing) bool {
            return a.sent == b.sent and a.above == b.above and
                std.mem.eql(u8, std.mem.asBytes(&a.uniforms), std.mem.asBytes(&b.uniforms)) and
                std.mem.eql(u8, std.mem.asBytes(&a.above_uniforms), std.mem.asBytes(&b.above_uniforms));
        }
    };

    /// `render` for a host that shows the chart as a picture in a scene of its
    /// own: the frame goes to `dst` as RGBA rows from the top, not to a surface.
    /// It never waits for a build, as `snapshotRgba` does, so it can run once
    /// for each frame of the display.
    pub fn renderRgba(self: *Lookout, dst: []u8) !Drew {
        if (dst.len < @as(usize, self.ct.width()) * self.ct.height() * 4) return error.BufferTooSmall;
        return self.renderInto(.{ .pixels = dst });
    }

    /// `renderRgba` without the copy: the frame goes into a texture that the
    /// renderer of the host samples. It returns when the GPU has drawn it.
    pub fn renderTexture(self: *Lookout, t: *SharedTexture) !Drew {
        if (!self.ct.fitsShared(t)) return error.OtherSize;
        return self.renderInto(.{ .texture = t });
    }

    const Target = union(enum) { window, pixels: []u8, texture: *SharedTexture };

    fn renderInto(self: *Lookout, target: Target) !Drew {
        if (self.loadingPulse()) return .nothing;
        // $LOOKOUT_PHASE_PROF splits the frame into its four phases. The
        // offscreen harnesses measure a settled camera and report 5.68 ms; the
        // app under a moving camera measures 18 ms median, and this says which
        // phase the difference is in. Read once, here, because a host creates
        // the handle through several entry points and this is the one they all
        // reach.
        if (!self.prof_checked) {
            self.prof_checked = true;
            if (std.c.getenv("LOOKOUT_PHASE_PROF")) |p| {
                if (std.heap.c_allocator.create(FrameProf)) |fp| {
                    fp.* = .{ .path = std.mem.span(p) };
                    self.frame_prof = fp;
                } else |_| {}
            }
        }
        const prof = self.frame_prof != null;
        const t0 = if (prof) clock.ticksUs() else 0;
        self.prepareFrame();
        // The pose, on its own cadence and only when it moved. A crash or a
        // force-quit never reaches close, so it cannot only be written there.
        self.saveView(false);
        const t1 = if (prof) clock.ticksUs() else 0;
        self.serviceTrim();
        const t2 = if (prof) clock.ticksUs() else 0;
        self.updateOverlay();
        self.pushViewBox();
        const t3 = if (prof) clock.ticksUs() else 0;
        // The frame in two halves, with the api lock DROPPED around the second.
        // The present blocks on the swapchain's drawable — 0.2 ms typical, and
        // ~400 ms was measured on a wedged GPU — and every gesture and per-tick
        // query the host makes takes this lock, so holding it across the block
        // froze the input thread for exactly that long. The
        // prepared half is all the map work; the present touches only the
        // surface, under the host's gpu lock.
        var ok = false;
        var same = false;
        if (self.ct.renderPrepare()) |uniforms| {
            if (self.holds()) return .nothing;
            self.uploadOverlay();
            // Captured while the lock is held: what this frame actually shows.
            // A gesture landing mid-present moves the camera, and marking THAT
            // view drawn would swallow its frame.
            const shows = self.ct.m.drawnView();
            const was_dirty = self.view_dirty;
            self.view_dirty = false;
            const drawing: Drawing = .{ .sent = self.ct.sent, .uniforms = uniforms, .above = self.above_gen, .above_uniforms = self.above_uniforms };
            same = target != .window and self.keeps_picture and if (self.picture) |p| p.eql(drawing) else false;
            if (same) {
                ok = true;
                self.ct.prof_present_us = 0;
            } else {
                self.picture = null;
                self.apiUnlock();
                ok = switch (target) {
                    .window => self.ct.renderPresent(uniforms),
                    .pixels => |d| self.ct.renderPixels(uniforms, d),
                    .texture => |t| self.ct.renderShared(uniforms, t),
                };
                self.apiLock();
                if (ok) self.picture = drawing;
            }
            if (ok) {
                self.ct.m.markDrawnAs(shows);
                if (shows.scene_generation != self.style_scene and self.shown_scheme != self.style_scheme) {
                    self.shown_scheme = self.style_scheme;
                    self.markDirty(); // for the overlay
                }
                // Own ship is drawn in EVERY frame, whatever raised it, so any
                // frame that lands restarts the ship clock (see SHIP_FRAME_MS).
                // Stamping only the ship's own frames would let a panning
                // gesture and the boat interleave into double the frames.
                self.last_ship_frame_ms = clock.ticksMs();
                self.last_ship_world = self.shipWorld();
            } else if (was_dirty) {
                // A SKIPPED frame (swapchain saturated) must not clear the
                // flag: the pending content still needs a successful present.
                self.view_dirty = true;
            }
        }
        if (self.frame_prof) |p| p.record(.{
            .prepare_us = t1 - t0,
            .style_us = self.prof_style_us,
            .trim_us = t2 - t1,
            .overlay_us = t3 - t2,
            .ct_us = clock.ticksUs() - t3,
            .ct_update_us = self.ct.prof_update_us,
            .ct_upload_us = self.ct.prof_upload_us,
            .ct_present_us = self.ct.prof_present_us,
            .ct_finish_us = self.ct.tick.finish_us,
            .ct_cache_us = self.ct.tick.cache_us,
            .ct_want_us = self.ct.tick.want_us,
            .ct_refill_us = self.ct.tick.refill_us,
            .ct_start_us = self.ct.tick.start_us,
            .ct_pump_us = self.ct.prof_pump_us,
            .ct_serve_us = self.ct.prof_serve_us,
            .ct_atlas_us = self.ct.prof_atlas_us,
        });
        return if (same) .same else if (ok) .drawn else .nothing;
    }

    /// Hand the chart camera's ground footprint to the plugin broker, which
    /// fans it out as VIEW_CHANGED to plugins holding `view.read`. Every camera
    /// mutation converges on render(), so one call here covers pan, zoom,
    /// fling, follow and resize. The broker throttles and deduplicates; an
    /// unmoved camera does not even take its lock.
    fn pushViewBox(self: *Lookout) void {
        if (!plugins_on) return;
        const ps = self.plugins orelse return;
        // The rotated viewport's world AABB, analytically rather than from
        // folded corners: wrapDx folds at half a world, so a view wider than
        // 180° of longitude would report a box narrower than the screen.
        // Longitude stays a CONTINUOUS span (possibly outside ±180 across the
        // antimeridian; the subscriber splits), clamped at one full world.
        const s = self.cam.worldToPx();
        const c = @abs(std.math.cos(self.cam.rotation));
        const sn = @abs(std.math.sin(self.cam.rotation));
        const vw: f64 = self.cam.vw;
        const vh: f64 = self.cam.vh;
        const half_x = @min((vw * c + vh * sn) / (2.0 * s), 0.5);
        const half_y = (vw * sn + vh * c) / (2.0 * s);
        // World y clamps to [0,1] (the mercator poles); latitude comes out of
        // the same projection the chart uses. Smaller y is farther north.
        const max_lat = camera.worldToLonLat(.{ .x = 0, .y = std.math.clamp(self.cam.center.y - half_y, 0.0, 1.0) }).y;
        const min_lat = camera.worldToLonLat(.{ .x = 0, .y = std.math.clamp(self.cam.center.y + half_y, 0.0, 1.0) }).y;
        // Rounded the way the broker rounds, and for the same reason: under
        // follow-ship the camera's arithmetic wobbles in the last bits every
        // frame, which is not the view moving. Comparing the raw floats would
        // miss on that wobble and hand the broker a new box each frame.
        const q = phost.broker.quantizeDeg;
        const box = [4]f64{
            q(min_lat),
            q((self.cam.center.x - half_x) * 360.0 - 180.0),
            q(max_lat),
            q((self.cam.center.x + half_x) * 360.0 - 180.0),
        };
        if (self.last_view_box) |last| if (std.meta.eql(last, box)) return;
        self.last_view_box = box;
        ps.br.setView(.{ .min_lat = box[0], .min_lon = box[1], .max_lat = box[2], .max_lon = box[3] });
    }

    /// How often own ship's own motion is allowed to raise a frame. 10 Hz is
    /// what a chartplotter shows and is far more than the mariner can see: at
    /// 6 knots the boat covers 0.3 m in 100 ms, which is under a pixel at any
    /// harbor scale. Drawing it at display rate instead cost 11% of a core
    /// for motion nobody could perceive.
    ///
    /// The same measure says when 100 ms is too long: once the boat has gone a
    /// half a pixel, it gets its frame at once. A fast boat on a harbor chart
    /// would otherwise go in visible steps.
    ///
    /// This gates the BOAT only. A gesture, a landing tile, a style change and
    /// a resize are all still immediate — those are the mariner's own actions
    /// and any delay in them is felt at once.
    const SHIP_FRAME_MS: i64 = 100;

    /// True while the view needs another frame (state changed, building, loading).
    pub fn needsRedraw(self: *Lookout) bool {
        // The camera lagging the (just-adopted) drawable size counts as dirty:
        // the adopt lands mid-render, AFTER that frame's camera sync, and the
        // host loop may go idle before the next one — without this the resync
        // (and the rebuild it forces) would never run.
        const lw, const lh = self.logicalSize();
        if (self.cam.vw != lw or self.cam.vh != lh) return true;
        // Everything the mariner did, and everything the renderer owes: no gate.
        if (self.loading or self.recomposing or self.view_dirty or self.style_dirty) return true;
        // A chart-link answer waiting to be adopted. Without this a shell that
        // draws on demand would never tick, and a resolve would stall on its
        // first answer.
        if (self.links.pending()) return true;
        // A sheet still decoding, or decoded and waiting for the build worker
        // to let go of the atlas. A shell that draws on demand has to come
        // back for it, or the icons never land.
        if (self.sheets.items.len != 0) return true;
        if (self.ct.needsRedraw()) return true;
        // What the BOAT did. Own ship's display position walks between fixes,
        // a plugin can post geometry from its own thread, and under follow the
        // chart slides beneath the boat — none of it with a gesture behind it,
        // and all of it paced rather than drawn as fast as the display allows.
        self.tickShip();
        if (self.overlayWantsFrame() or self.followWantsFrame()) {
            return clock.ticksMs() - self.last_ship_frame_ms >= SHIP_FRAME_MS or self.shipSteps();
        }
        return false;
    }

    /// The way of own ship on the screen that is worth a frame, in pixels.
    const SHIP_STEP_PX: f64 = 0.5;

    fn shipPixels(self: *Lookout, from: camera.Vec2, to: camera.Vec2) f64 {
        return pixelsApart(self.cam.*, from, to) * @max(1.0, self.pixelDensity());
    }

    fn shipSteps(self: *Lookout) bool {
        const from = self.last_ship_world orelse return false;
        const to = self.shipWorld() orelse return false;
        return self.shipPixels(from, to) >= SHIP_STEP_PX;
    }

    /// The milliseconds in which own ship goes one step, or null when it stands
    /// or is so slow that the next fix comes first.
    fn shipStepMs(self: *Lookout) ?c_int {
        if (!plugins_on) return null;
        const now = phost.broker.wallMs();
        const a = self.ship.at(now) orelse return null;
        const b = self.ship.at(now + 100) orelse return null;
        const px = self.shipPixels(camera.lonLatToWorld(a[0], a[1]), camera.lonLatToWorld(b[0], b[1]));
        const ms = SHIP_STEP_PX * 100.0 / @max(px, 1e-6);
        return if (ms > 1000) null else @intFromFloat(@max(ms, 1));
    }

    pub fn isBuilding(self: *Lookout) bool {
        if (self.loading) return true;
        // An alt style's tiles stream from the host and never fully stop over
        // a web map — an overscan edge is always in flight — so the ENC's
        // "not idle" test would leave the indicator up for as long as the
        // chart is looked at. What the pill means here is narrower: is there
        // a picture yet, or is one being tessellated. `buildingScene` answers
        // that and ignores tiles in flight.
        if (self.alt_style != null) return self.ct.buildingScene();
        // `recomposing` counts only while the ENC is what is on screen:
        // switching back from a chart link while the library is still
        // composing behind it (the link-first startup) showed a blank chart
        // with nothing saying why. Over a live link the same recompose is
        // background work nobody is waiting on, and the pill would just be
        // noise on a complete picture.
        return self.recomposing or !self.ct.idle();
    }

    /// Render offscreen and write a PNG.
    pub fn snapshotPng(self: *Lookout, path: []const u8) !void {
        self.pollCompose(true);
        try self.build();
        self.updateOverlay();
        self.uploadOverlay();
        const px = try self.ct.snapshotRgba();
        defer self.alloc.free(px);
        try png.write(self.alloc, path, px, self.ct.width(), self.ct.height());
    }

    /// build() without the wait: one update, and back.
    pub fn buildStep(self: *Lookout) void {
        self.ensureAtlases();
        self.ensureStyle();
        self.flushSheets();
        self.ct.update();
    }

    /// Render what is built now, offscreen, into a caller RGBA8 buffer (len
    /// must be width*height*4). snapshotRgba waits for the build first, for
    /// up to BUILD_SPIN_MAX spins, and this is called from the frame step.
    pub fn snapshotNow(self: *Lookout, dst: []u8) !void {
        self.buildStep();
        self.updateOverlay();
        self.uploadOverlay();
        const px = try self.ct.snapshotRgba();
        defer self.alloc.free(px);
        if (dst.len < px.len) return error.BufferTooSmall;
        @memcpy(dst[0..px.len], px);
    }

    /// Render offscreen into a caller RGBA8 buffer (len must be width*height*4).
    pub fn snapshotRgba(self: *Lookout, dst: []u8) !void {
        self.pollCompose(true);
        try self.build();
        self.updateOverlay();
        self.uploadOverlay();
        const px = try self.ct.snapshotRgba();
        defer self.alloc.free(px);
        if (dst.len < px.len) return error.BufferTooSmall;
        @memcpy(dst[0..px.len], px);
    }

    // ---- pick (tap-to-identify) --------------------------------------------
    /// S-52 §10.8 cursor pick at a geographic point: `cb.feature` fires once per
    /// feature under it (class acronym + full S-57 attribute JSON + source cell).
    /// How much larger than its survey the chart is drawn, 1 for not at all. With
    /// charts of more scales in view it is the number of the one that is enlarged
    /// the most (S-52 PresLib e4.0.0 Part I 10.1.10.1): a harbor chart in the
    /// middle says nothing about the coast chart beside it.
    pub fn overscale(self: *Lookout) f64 {
        const scale = self.surveys().scale;
        if (scale > 0) return @max(1.0, @as(f64, @floatFromInt(scale)) / self.scaleDenominator());
        // A map by link, or a library with nothing here: only its zooms are known.
        const over = self.cam.zoom - self.viewMaxZoom();
        return if (over <= 0) 1.0 else std.math.exp2(over);
    }

    /// The zoom, in that of lookout.h, from which on a more detailed chart of this view is on
    /// the screen, or 0 when none waits. Between the scales of two charts the wider one
    /// stays, larger than its survey, and it can lack a danger that the finer one has.
    pub fn finerZoom(self: *Lookout) f64 {
        return self.surveys().finer;
    }

    /// The step of the scale of the view (tile57_compose_step): it decides which charts show.
    fn stepNow(self: *Lookout) u4 {
        return self.ct.tiles.stepAt(camera.worldToLonLat(self.cam.center).y, self.cam.zoom);
    }

    /// The step of the tiles on the screen, which can be the one before that of the view.
    fn shownStep(self: *Lookout) u4 {
        return self.ct.tileStep() orelse self.stepNow();
    }

    const Surveys = struct { scale: i32 = 0, finer: f64 = 0 };

    /// The denominator of the coarsest survey in view, or 0 when no chart says it, and
    /// `finerZoom`.
    /// Asked again only after the view has moved by 32 points or a tenth of a zoom.
    /// On a turned chart it looks at the box around the view, so a chart that is
    /// just outside of a corner counts too.
    fn surveys(self: *Lookout) Surveys {
        if (self.alt_style != null) return .{};
        const cam = self.cam.*;
        const c = self.compose orelse {
            if (self.charts.items.len != 1) return .{};
            var info: cc.tile57_info = undefined;
            cc.tile57_chart_get_info(self.charts.items[0], &info);
            return .{ .scale = info.native_scale };
        };
        const step = self.shownStep();
        if (self.coarsest) |had| {
            const near = 32.0 / (std.math.exp2(cam.zoom) * 512.0);
            if (@abs(cam.center.x - had.cam.center.x) <= near and @abs(cam.center.y - had.cam.center.y) <= near and
                @abs(cam.zoom - had.cam.zoom) <= 0.1 and step == had.step and
                cam.vw == had.cam.vw and cam.vh == had.cam.vh and @abs(cam.rotation - had.cam.rotation) <= 0.1) return .{ .scale = had.scale, .finer = had.finer };
        }
        const box = craster.visibleBox(cam);
        const nw = camera.worldToLonLat(.{ .x = box.x0, .y = box.y0 });
        const se = camera.worldToLonLat(.{ .x = box.x1, .y = box.y1 });
        const scale = if (box.x1 - box.x0 >= 1) cc.tile57_compose_coarsest_scale_at_step(c, -180, se.y, 180, nw.y, step) else cc.tile57_compose_coarsest_scale_at_step(c, nw.x, se.y, se.x, nw.y, step);
        // A view of the whole world has all charts, and none of them waits near by.
        var held: cc.tile57_held = undefined;
        const waits = box.x1 - box.x0 < 1 and cc.tile57_compose_held(c, nw.x, se.y, se.x, nw.y, cthost.fromCt(cam.zoom), cc.TILE57_LEVEL_OF_STEP, &held);
        // The tiles of a new step come some frames after the view. Until then the wider chart
        // is still there, and the finer one of before still waits.
        const kept = if (step != self.stepNow()) (if (self.coarsest) |had| had.finer else 0) else 0;
        const finer = if (waits) held.zoom else kept;
        self.coarsest = .{ .cam = cam, .step = step, .scale = scale, .finer = finer };
        return .{ .scale = scale, .finer = finer };
    }

    /// A place on the chart and what the view says about it: all that a question
    /// needs from the state of the chart. Made under api_mu. The question then
    /// needs no api_mu, so a frame never waits for it.
    pub const Spot = extern struct {
        lon: f64 = 0,
        lat: f64 = 0,
        zoom: f64 = 0,
        /// The direction that is straight up on the screen, in degrees.
        up_deg: f64 = 0,
        /// The depths of the report are in feet.
        feet: c_int = 0,
        /// The ENC is not on the screen, so nothing is here.
        hidden: c_int = 0,
        /// The step of the tiles on the screen (Host.tileStep). It decides which chart shows.
        step: c_int = 0,
        /// The level of the tile that the screen shows here, or -1 for the one of the zoom.
        level: c_int = -1,

        /// A host gives the spot back, so any number can be in it.
        fn tileStep(self: Spot) u8 {
            return @intCast(std.math.clamp(self.step, 0, 15));
        }
        fn tileLevel(self: Spot) u8 {
            return if (self.level >= 0 and self.level <= 26) @intCast(self.level) else cc.TILE57_LEVEL_OF_STEP;
        }
    };

    pub fn spotAt(self: *Lookout, lon: f64, lat: f64) Spot {
        const at = camera.lonLatToWorld(lon, lat);
        // Between two levels the screen can still have the tile of the one before, and each
        // level has the objects of its own scales.
        const tile = self.ct.tileAt(at.x, at.y);
        return .{
            .lon = lon,
            .lat = lat,
            .zoom = cthost.fromCt(self.cam.zoom),
            .up_deg = -std.math.radiansToDegrees(self.cam.rotation),
            .feet = @intFromBool(self.mariner.depth_unit == cc.TILE57_DEPTH_FEET),
            .hidden = @intFromBool(self.alt_style != null),
            .step = if (tile) |t| t.variant else self.shownStep(),
            .level = if (tile) |t| t.z else -1,
        };
    }

    pub fn spotAtLogical(self: *Lookout, x_pt: f32, y_pt: f32) Spot {
        const at = self.screenToGeo(x_pt, y_pt);
        return self.spotAt(at.lon, at.lat);
    }

    fn setDrawn(self: *Lookout, m: Mariner) void {
        self.drawn_mu.lock();
        defer self.drawn_mu.unlock();
        self.drawn = m;
    }

    /// Null before the first picture. A pick then reports each object.
    fn getDrawn(self: *Lookout) ?Mariner {
        self.drawn_mu.lock();
        defer self.drawn_mu.unlock();
        return self.drawn;
    }

    /// From any thread, with or without api_mu. False when the engine could not
    /// look: then an empty answer does not mean that nothing is there.
    pub fn pick(self: *Lookout, spot: Spot, cb: *const cc.tile57_query_cb) bool {
        // An alt chart is a WHOLE chart, not an overlay: while one is up the
        // ENC is not what the mariner is looking at, and answering a tap
        // from it reports objects that are not on screen. No alt-chart
        // feature pick exists yet, so the honest answer is nothing.
        if (spot.hidden != 0) return true;
        self.pick_mu.lock();
        defer self.pick_mu.unlock();
        // Shared, as for a tile: a pick only reads the charts.
        self.engine_mu.lockShared();
        defer self.engine_mu.unlockShared();
        var err: cc.tile57_error = undefined;
        // The query hides what the chart does not show: at this zoom, which it
        // counts in tiles of 256 px, and with these settings (S-52 10.8).
        const drawn = self.getDrawn();
        const m: ?*const Mariner = if (drawn) |*d| d else null;
        if (self.compose) |c| {
            return cc.tile57_compose_query_at_tiles(c, spot.tileStep(), spot.tileLevel(), spot.lon, spot.lat, spot.zoom, m, cb, &err) == cc.TILE57_OK;
        }
        if (self.charts.items.len == 0) return true;
        return cc.tile57_chart_query(self.charts.items[0], spot.lon, spot.lat, spot.zoom, m, cb, &err) == cc.TILE57_OK;
    }

    /// The largest distance of `water`, in logical points.
    pub const max_water_pt = 64;

    /// How far the charted water goes from a place, at most `most` logical
    /// points, for an effect that must stay on the water. The first direction is
    /// straight up on the screen, and the others follow clockwise. 0 is land, or
    /// no chart. From any thread, with or without api_mu.
    pub fn water(self: *Lookout, spot: Spot, most: f32, out: []f32) void {
        @memset(out, 0);
        // As for a pick: the depths of the ENC are not on the screen now.
        if (spot.hidden != 0) return;
        self.engine_mu.lockShared();
        defer self.engine_mu.unlockShared();
        var err: cc.tile57_error = undefined;
        const st = if (self.compose) |c|
            cc.tile57_compose_water_at_level(c, spot.lon, spot.lat, spot.zoom, cc.TILE57_LEVEL_OF_STEP, most, spot.up_deg, out.ptr, out.len, &err)
        else if (self.charts.items.len > 0)
            cc.tile57_chart_water(self.charts.items[0], spot.lon, spot.lat, spot.zoom, most, spot.up_deg, out.ptr, out.len, &err)
        else
            return;
        if (st != cc.TILE57_OK) @memset(out, 0);
    }

    /// The pick a shell should show: the objects worth reporting, best first,
    /// with their depths in the mariner's unit (see pick.zig). Collected,
    /// ranked, converted, then replayed through `cb` in order, so a host reads
    /// the same callback it already has.
    pub fn pickRanked(self: *Lookout, spot: Spot, cb: *const cc.tile57_query_cb) void {
        var arena = std.heap.ArenaAllocator.init(self.alloc);
        defer arena.deinit();
        const a = arena.allocator();
        const kept = self.rankedFeatures(a, spot) catch return;

        // The engine composes each feature's page. The page and the raw
        // payload travel together as {"report":...,"s57":...}: the report
        // for the shell to render, the raw payload for the source fold and
        // the clipboard. Depths convert before the compose, so the report
        // reads in the mariner's unit and the source keeps the cell's
        // metres. When the compose fails, the core emits the raw payload
        // alone and the shell still shows the fold.
        const feet = spot.feet != 0;
        if (cb.feature) |emit| {
            for (kept) |f| {
                const converted = pick_rules.depthsInUnit(a, f.s57, feet);
                const raw: []const u8 = if (f.s57.len > 0) f.s57 else "{}";
                var rep: ?[*]u8 = null;
                var rep_len: usize = 0;
                var terr: cc.tile57_error = undefined;
                const payload: []const u8 = blk: {
                    if (cc.tile57_s57_report(f.cls.ptr, f.cls.len, f.chart.ptr, f.chart.len, converted.ptr, converted.len, &rep, &rep_len, &terr) == cc.TILE57_OK and rep != null and rep_len > 0) {
                        defer cc.tile57_free(rep);
                        break :blk std.fmt.allocPrint(a, "{{\"report\":{s},\"s57\":{s}}}", .{ rep.?[0..rep_len], raw }) catch f.s57;
                    }
                    break :blk f.s57;
                };
                emit(cb.ctx, f.cls.ptr, f.cls.len, payload.ptr, payload.len, f.chart.ptr, f.chart.len);
            }
        }
    }

    /// The features under a point that a pick should report, without the ones
    /// it reports twice, best first. Allocated in `a`. Both `pickRanked` and
    /// `pickRead` start here, so the two answer with the same objects in the
    /// same order. An error when the engine could not look: an answer with less
    /// in it reads as a chart with less in it.
    fn rankedFeatures(self: *Lookout, a: std.mem.Allocator, spot: Spot) ![]pick_rules.Feature {
        var collected = std.ArrayList(pick_rules.Feature).empty;
        const Collect = struct {
            list: *std.ArrayList(pick_rules.Feature),
            alloc: std.mem.Allocator,
            /// An object did not fit, so the answer is not whole.
            short: bool = false,

            fn feature(ctx: ?*anyopaque, cls: [*c]const u8, cls_len: usize, s57: [*c]const u8, s57_len: usize, chart: [*c]const u8, chart_len: usize) callconv(.c) void {
                const self_: *@This() = @ptrCast(@alignCast(ctx orelse return));
                const dup = struct {
                    fn go(al: std.mem.Allocator, p: [*c]const u8, n: usize) []const u8 {
                        if (p == null or n == 0) return "";
                        return al.dupe(u8, p[0..n]) catch "";
                    }
                }.go;
                self_.list.append(self_.alloc, .{
                    .cls = dup(self_.alloc, cls, cls_len),
                    .s57 = dup(self_.alloc, s57, s57_len),
                    .chart = dup(self_.alloc, chart, chart_len),
                }) catch {
                    self_.short = true;
                };
            }
        };
        var collector = Collect{ .list = &collected, .alloc = a };
        var collect_cb = cc.tile57_query_cb{ .ctx = &collector, .feature = Collect.feature };
        if (!self.pick(spot, &collect_cb) or collector.short) return error.CannotLook;

        // Drop what a pick should not report and what it reports twice, then
        // order what is left.
        var kept = std.ArrayList(pick_rules.Feature).empty;
        for (collected.items) |f| {
            if (!pick_rules.keep(f)) continue;
            var seen = false;
            for (kept.items) |k| {
                if (pick_rules.same(k, f)) seen = true;
            }
            if (!seen) try kept.append(a, f);
        }
        pick_rules.order(kept.items);
        return kept.items;
    }

    /// The same pick, as structs: the composed page beside the payload the
    /// cell states. The read holds one arena and the caller frees it.
    /// From any thread, with or without api_mu.
    pub fn pickRead(self: *Lookout, spot: Spot) !*pick_rules.Read {
        const out = try pick_rules.Read.init(self.alloc);
        errdefer out.free();
        const a = out.alloc();

        var scratch = std.heap.ArenaAllocator.init(self.alloc);
        defer scratch.deinit();
        const sa = scratch.allocator();
        const kept = try self.rankedFeatures(sa, spot);

        const feet = spot.feet != 0;
        const recs = try a.alloc(pick_rules.ReportRec, kept.len);
        for (kept, recs) |f, *rec| {
            // Depths convert before the compose, so the page reads in the
            // mariner's unit and the fold keeps the cell's metres.
            const converted = pick_rules.depthsInUnit(sa, f.s57, feet);
            const raw: []const u8 = if (f.s57.len > 0) f.s57 else "{}";
            var rep: ?[*]u8 = null;
            var rep_len: usize = 0;
            var terr: cc.tile57_error = undefined;
            const page: []const u8 = blk: {
                if (cc.tile57_s57_report(f.cls.ptr, f.cls.len, f.chart.ptr, f.chart.len, converted.ptr, converted.len, &rep, &rep_len, &terr) == cc.TILE57_OK and rep != null and rep_len > 0) {
                    break :blk sa.dupe(u8, rep.?[0..rep_len]) catch "{}";
                }
                break :blk "{}";
            };
            if (rep) |p| cc.tile57_free(p);
            pick_rules.fill(pick_rules.ReportRec, rec, try pick_rules.record(a, sa, f, raw, page));
        }
        out.rows = try pick_rules.published(pick_rules.ReportRec, "report", a, recs);
        return out;
    }

    // ---- the raster underlay --------------------------------------------------
    //
    // The mariner's picture charts, held by ct/raster.zig as SETS and served
    // to charttable as raster sources: one source and one raster layer per
    // set, spliced into the style above the area fills and below every line,
    // symbol and label (ct/style.zig). Set state changes (shown, enabled)
    // reach the screen as layer-visibility diffs; adding a chart is a style
    // rebuild, because the style has to grow a source.

    /// The renderer's per-update hook (Host.raster_pump): drain charttable's
    /// raster asks onto the serving pool, on the map-driving thread.
    fn rasterPump(ctx: *anyopaque) void {
        const self: *Lookout = @ptrCast(@alignCast(ctx));
        self.rasters.pump();
    }

    /// Push every set's current visibility to the renderer — a diff, not a
    /// restyle. The style rebuild carries the same state, so the two agree.
    fn syncRasterVisibility(self: *Lookout) void {
        var buf: [craster.MAX_SETS]craster.StyleInfo = undefined;
        for (self.rasters.styleInfos(&buf, self.chart_hidden)) |s| {
            self.ct.setRasterLayerVisible(s.source_name, "-underlay", s.visible);
            self.ct.setRasterLayerVisible(s.source_name, "-overlay", s.visible_over);
        }
        self.view_dirty = true;
    }

    /// Open a raster chart the mariner supplied and add it to its set. The
    /// style must grow a source and a layer for a NEW set, so the style is
    /// rebuilt rather than diffed.
    pub fn addRaster(self: *Lookout, path: [:0]const u8) bool {
        if (!self.rasters.add(path)) return false;
        self.noteUnread();
        self.style_dirty = true;
        self.view_dirty = true;
        return true;
    }

    pub fn cycleRaster(self: *Lookout) void {
        self.rasters.cycle(self.cam.*);
        self.syncRasterVisibility();
    }

    /// The name of the set drawn over this view, or "" for no picture.
    pub fn rasterName(self: *Lookout) [:0]const u8 {
        return self.rasters.activeNameFor(self.cam.*);
    }

    /// Is a picture drawn beneath THIS view? Keys the host's "the chart is
    /// reduced" reporting, so it engages only where imagery actually covers.
    pub fn rasterOverChart(self: *Lookout) bool {
        return self.rasters.shownIndex(self.cam.*) != null;
    }

    /// Hide the vector chart where a picture covers it, or show it again.
    /// Not a chart-layer sweep: each drawn set swaps its underlay for its
    /// overlay, so the picture covers the ENC exactly where its tiles exist
    /// and the chart stands wherever they do not. With no picture drawn this
    /// changes nothing on screen, which is the mode's contract — it engages
    /// only where imagery actually covers.
    pub fn setChartHidden(self: *Lookout, hidden: bool) void {
        if (self.chart_hidden == hidden) return;
        self.chart_hidden = hidden;
        self.syncRasterVisibility();
    }

    pub fn toggleChart(self: *Lookout) void {
        self.setChartHidden(!self.chart_hidden);
    }

    pub fn chartHidden(self: *Lookout) bool {
        return self.chart_hidden;
    }

    /// The set that covers this view, drawn or not.
    pub fn rasterAvailableName(self: *Lookout) [:0]const u8 {
        return self.rasters.availableName(self.cam.*);
    }

    /// Turn one chart on or off by path, without removing it. A change moves
    /// which picture a tile answers with, so the style is rebuilt and the
    /// source refetches.
    pub fn setRasterEnabled(self: *Lookout, path: []const u8, on: bool) bool {
        if (!self.rasters.setEnabled(path, on)) return false;
        self.style_dirty = true;
        self.view_dirty = true;
        return true;
    }

    pub fn rasterEnabled(self: *Lookout, path: []const u8) bool {
        return self.rasters.isEnabled(path);
    }

    pub fn rasterSetName(self: *Lookout, i: usize) [:0]const u8 {
        return self.rasters.setNameAt(i);
    }

    pub fn rasterSetInView(self: *Lookout, i: usize) bool {
        return self.rasters.setInView(i, self.cam.*);
    }

    pub fn rasterActiveIndex(self: *Lookout) ?usize {
        return self.rasters.shownIndex(self.cam.*);
    }

    pub fn rasterSelect(self: *Lookout, i: ?usize) void {
        self.rasters.selectSet(self.cam.*, i);
        self.syncRasterVisibility();
    }

    pub fn rasterShown(self: *Lookout, i: usize) bool {
        return self.rasters.isShown(i);
    }

    pub fn rasterSetShown(self: *Lookout, i: usize, on: bool) void {
        self.rasters.setShown(i, on);
        self.syncRasterVisibility();
    }

    pub fn rasterSetCount(self: *Lookout) usize {
        return self.rasters.setCount();
    }

    pub fn cycleScheme(self: *Lookout) void {
        const order = [_]Scheme{ cc.TILE57_SCHEME_DAY, cc.TILE57_SCHEME_DUSK, cc.TILE57_SCHEME_NIGHT };
        var idx: usize = 0;
        for (order, 0..) |s, i| if (s == self.mariner.scheme) {
            idx = i;
        };
        self.mariner.scheme = order[(idx + 1) % order.len];
        // The symbol artwork carries its own colours, so a palette change is a
        // different sheet as well as a different style.
        self.sprite_scheme = null;
        self.deriveLive();
    }
    pub fn toggleText(self: *Lookout) void {
        const on = self.mariner.text_names or self.mariner.show_light_descriptions or self.mariner.text_other;
        self.mariner.text_names = !on;
        self.mariner.show_light_descriptions = !on;
        self.mariner.text_other = !on;
        self.deriveLive();
    }
    pub fn toggleSoundings(self: *Lookout) void {
        // 1 = always shown, 2 = never; 0 follows the OTHER category. Anything
        // that is currently drawing soundings turns them off.
        const on = self.mariner.soundings == 1 or
            (self.mariner.soundings == 0 and self.mariner.display_other);
        self.mariner.soundings = if (on) 2 else 1;
        self.deriveLive();
    }
    pub fn toggleOtherCategory(self: *Lookout) void {
        self.mariner.display_other = !self.mariner.display_other;
        self.deriveLive();
    }
    /// Flip depth labels/soundings between metres and feet. Portrayal-affecting
    /// (the engine swaps the sounding glyph + SAFCON01 unit), so it re-portrays.
    pub fn toggleDepthUnit(self: *Lookout) void {
        self.mariner.depth_unit = if (self.mariner.depth_unit == cc.TILE57_DEPTH_FEET)
            cc.TILE57_DEPTH_METERS
        else
            cc.TILE57_DEPTH_FEET;
        self.deriveLive();
    }
    pub fn nudgeSafetyContour(self: *Lookout, delta: f64) void {
        self.mariner.safety_contour = std.math.clamp(self.mariner.safety_contour + delta, 0, 200);
        self.deriveLive();
    }
    pub fn adjustSize(self: *Lookout, factor: f32) void {
        self.render_size_scale *= factor;
        // Symbol placement is measured in DRAWN px, so a size change decides
        // which labels win a collision: charttable lays out again for it.
        self.ct.setSizeScale(self.render_size_scale);
        self.markDirty();
    }
};

/// True if changing from `a` to `b` alters what the engine emits (needs a
/// rebuild). Visibility-only fields (scheme, categories, text, soundings, size)
/// are excluded — those apply live.
fn marinerNeedsRebuild(a: Mariner, b: Mariner) bool {
    return a.shallow_contour != b.shallow_contour or a.safety_contour != b.safety_contour or
        a.deep_contour != b.deep_contour or a.safety_depth != b.safety_depth or
        a.four_shade_water != b.four_shade_water or a.depth_unit != b.depth_unit or
        a.data_quality != b.data_quality or a.show_inform_callouts != b.show_inform_callouts or
        a.show_meta_bounds != b.show_meta_bounds or a.show_isolated_dangers_shallow != b.show_isolated_dangers_shallow or
        a.boundary_style != b.boundary_style or a.simplified_points != b.simplified_points or
        a.show_full_sector_lines != b.show_full_sector_lines or a.date_dependent != b.date_dependent or
        a.highlight_date_dependent != b.highlight_date_dependent or
        !std.mem.eql(u8, &a.date_view, &b.date_view) or a.ignore_scamin != b.ignore_scamin or
        a.viewing_groups_off != b.viewing_groups_off or a.viewing_groups_off_len != b.viewing_groups_off_len or
        a.scamin_filter_gate != b.scamin_filter_gate or a.show_overscale != b.show_overscale or
        a.text_size_scale != b.text_size_scale or a.sounding_size_scale != b.sounding_size_scale;
}

// ---- the chart library ------------------------------------------------------

/// tile57's verdict on one baked archive. A picture archive and a foreign
/// archive both open, so the answer needs the archive's own metadata.
fn verifyArchive(_: ?*anyopaque, path: [:0]const u8, out: *library.Facts) library.Verdict {
    var chart: ?*cc.tile57_chart = null;
    var err: cc.tile57_error = undefined;
    if (cc.tile57_chart_open(path.ptr, &chart, &err) != cc.TILE57_OK) return .no;
    defer cc.tile57_chart_close(chart);
    var info: cc.tile57_info = undefined;
    cc.tile57_chart_get_info(chart, &info);
    if (info.is_raster) return .raster;
    // A bake embeds the compilation scale and the bands it wrote. An archive
    // with neither is not one of ours.
    if (info.bands == 0 and info.native_scale == 0) return .no;
    out.* = .{
        .scale = info.native_scale,
        .bounds = if (info.has_bounds)
            .{ info.west, info.south, info.east, info.north }
        else
            null,
    };
    return .chart;
}

/// One DSID field as a number. 0 for an empty or unparseable string. tile57
/// reports an empty string for a file with no dataset identity.
fn tagNumber(p: [*c]const u8) u32 {
    if (p == null) return 0;
    const text = std.mem.span(p);
    return std.fmt.parseInt(u32, std.mem.trim(u8, text, " "), 10) catch 0;
}

/// What a path holds. The charts of a folder that did not change since the last
/// look come from the cache, and the engine reads the rest.
fn takeInventory(
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    path: []const u8,
    out: *std.ArrayList(library.InventoryRow),
) bool {
    const memory = atlasCacheDir(alloc) orelse return askEngine(ctx, alloc, path, out);
    defer alloc.free(memory);
    return sourcelist.take(std.Io.Threaded.global_single_threaded.io(), memory, askEngine, ctx, alloc, path, out);
}

/// tile57's answer for one path: what each file that looks like a chart
/// actually is. This is the whole of the shell's knowledge about chart file
/// formats now, and it amounts to passing the path along.
fn askEngine(
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    path: []const u8,
    out: *std.ArrayList(library.InventoryRow),
) bool {
    const zpath = alloc.dupeSentinel(u8, path, 0) catch return false;
    defer alloc.free(zpath);
    var inv: ?*cc.tile57_inventory = null;
    var err: cc.tile57_error = undefined;
    if (bake_rules.isArchive(path)) {
        const look: *const library.Look = if (ctx) |p| @ptrCast(@alignCast(p)) else &.{};
        if (!look.into_zip) return takeZip(alloc, path, out) catch broken(alloc, path, out);
        var zip: ?*cc.tile57_zip = null;
        if (cc.tile57_zip_open(zpath.ptr, &zip, &err) != cc.TILE57_OK) return broken(alloc, path, out);
        defer cc.tile57_zip_close(zip);
        if (cc.tile57_zip_inventory(zip, &inv, &err) != cc.TILE57_OK) return broken(alloc, path, out);
    } else if (cc.tile57_inventory_open(zpath.ptr, &inv, &err) != cc.TILE57_OK) return false;
    defer cc.tile57_inventory_close(inv);
    var n: usize = 0;
    const rows = cc.tile57_inventory_rows(inv, &n) orelse return true;
    for (rows[0..n]) |r| {
        // A picture is unpacked under the name of its entry.
        if (bake_rules.isArchive(path) and library.climbs(std.mem.span(r.path))) continue;
        // The engine's row strings are valid until tile57_inventory_close,
        // and the defer above runs it before the scan reads a row. Copy them
        // into the scan's allocator; scanWith frees them with the row list.
        const row_path = alloc.dupe(u8, std.mem.span(r.path)) catch return false;
        const row_name = alloc.dupe(u8, std.mem.span(r.name)) catch {
            alloc.free(row_path);
            return false;
        };
        out.append(alloc, .{
            .path = row_path,
            .name = row_name,
            .kind = switch (r.kind) {
                cc.TILE57_FILE_SOURCE => .source,
                cc.TILE57_FILE_UPDATE => .update,
                cc.TILE57_FILE_BAKED => .baked,
                cc.TILE57_FILE_RASTER => .raster,
                else => .other,
            },
            .bytes = r.bytes,
            .scale = r.scale,
            .bounds = if (r.has_bounds) .{ r.west, r.south, r.east, r.north } else null,
            // tile57 states EDTN and UPDN as the text DSID holds. A dataset
            // that states neither reports an empty string, and so does every
            // baked archive and picture.
            .edition = tagNumber(r.edition),
            .update = tagNumber(r.update),
            .outdated = r.outdated,
            .incomplete = r.incomplete,
        }) catch {
            alloc.free(row_path);
            alloc.free(row_name);
            return false;
        };
    }
    return true;
}

/// The one row of a .zip that cannot be listed: it is cut off, empty, or no archive.
/// `library.scanWith` counts it as refused.
fn broken(alloc: std.mem.Allocator, path: []const u8, out: *std.ArrayList(library.InventoryRow)) bool {
    const row_path = alloc.dupe(u8, path) catch return false;
    const row_name = alloc.dupe(u8, std.fs.path.basename(path)) catch {
        alloc.free(row_path);
        return false;
    };
    out.append(alloc, .{ .path = row_path, .name = row_name, .kind = .other }) catch {
        alloc.free(row_path);
        alloc.free(row_name);
        return false;
    };
    return true;
}

/// The charts of a .zip, each under its entry name. An error when it cannot be listed.
fn takeZip(alloc: std.mem.Allocator, path: []const u8, out: *std.ArrayList(library.InventoryRow)) !bool {
    var scan = try scanZip(alloc, path);
    defer scan.deinit();
    for ([_][]const library.Cell{ scan.cells, scan.raster }) |list| {
        for (list) |c| {
            const row_path = try alloc.dupe(u8, c.path);
            errdefer alloc.free(row_path);
            const row_name = try alloc.dupe(u8, c.name);
            errdefer alloc.free(row_name);
            try out.append(alloc, .{
                .path = row_path,
                .name = row_name,
                .kind = switch (c.kind) {
                    .source => .source,
                    .baked => .baked,
                    .raster, .raster_source => .raster,
                    .update => .update,
                    .other => .other,
                },
                .bytes = c.bytes,
            });
        }
    }
    return true;
}

/// What the models that scan a folder pass to library.scanWith.
pub const inventory: library.TakeInventory = takeInventory;

/// Look through `path` for charts this build draws. The caller owns the Scan.
pub fn scanCharts(alloc: std.mem.Allocator, io: std.Io, path: []const u8) !library.Scan {
    return library.scanWith(alloc, io, path, verifyArchive, null, inventory, null);
}

/// The same, for a chart set that arrives as one .zip. The archive is listed
/// (its central directory, nothing inflated) and the names are classified by
/// the same rules a folder's files are, so a host sees one kind of answer
/// whichever the mariner picked.
///
/// Each chart's `path` is its ENTRY NAME. That is what the engine's zip bake
/// takes back, and it is deliberately not a filesystem path: there is no file
/// to open until something asks for one.
pub fn scanZip(alloc: std.mem.Allocator, path: []const u8) !library.Scan {
    const pz = try alloc.dupeSentinel(u8, path, 0);
    defer alloc.free(pz);

    var out: ?[*]u8 = null;
    var len: usize = 0;
    var err: cc.tile57_error = undefined;
    if (cc.tile57_zip_list(pz, &out, &len, &err) != cc.TILE57_OK) return error.NotAnArchive;
    const listing = out orelse return error.NotAnArchive;
    defer cc.tile57_free(listing);

    const parsed = std.json.parseFromSlice(std.json.Value, alloc, listing[0..len], .{}) catch
        return error.NotAnArchive;
    defer parsed.deinit();

    var entries: std.ArrayList(library.Entry) = .empty;
    defer entries.deinit(alloc);
    for (parsed.value.array.items) |item| {
        const o = item.object;
        const name = (o.get("name") orelse continue).string;
        const bytes: u64 = switch (o.get("size") orelse std.json.Value{ .integer = 0 }) {
            .integer => |i| if (i > 0) @intCast(i) else 0,
            else => 0,
        };
        try entries.append(alloc, .{ .name = name, .bytes = bytes });
    }
    return library.scanEntries(alloc, path, entries.items);
}

test {
    // Collect the pick rules' own tests. Only pickRanked reaches pick.zig, and a
    // test build never analyzes it, so without this the file's tests never run.
    _ = pick_rules;
    // The renderer's own layers, so a test build analyses them: the style
    // builder and the composed-tile provider carry their tests.
    _ = cstyle;
    _ = @import("ct/tiles.zig");
    _ = @import("ct/signs.zig");
    _ = @import("ct/symbol.zig");
    _ = ctprovided;
    _ = cthost;
    _ = craster;
    // The baked license manifest, whose tests check what the shells decode.
    _ = @import("licenses.zig");
    _ = @import("sourcelist.zig");
    // The bake job, which needs the engine's headers and so cannot be a test
    // root of its own.
    _ = bakejob;
    // Pictures of charts, which open a handle and so cannot be a root either.
    _ = pics;
    // The way to a new view, on the camera of charttable.
    _ = @import("shell/glide.zig");
    _ = @import("shell/ahead.zig");
    if (plugins_on) _ = @import("lookahead.zig");
}

test "an S-52 colour reads the same on every call, and an unknown token reads none" {
    const first = s52Color("DEPDW", cc.TILE57_SCHEME_DAY) orelse return error.TestUnexpectedResult;
    const again = s52Color("DEPDW", cc.TILE57_SCHEME_DAY) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(first, again);
    try std.testing.expectEqual(@as(f32, 1), first[3]);
    const night = s52Color("DEPDW", cc.TILE57_SCHEME_NIGHT) orelse return error.TestUnexpectedResult;
    try std.testing.expect(!std.meta.eql(first, night));
    try std.testing.expectEqual(@as(?[4]f32, null), s52Color("NOSUCHTOKEN", cc.TILE57_SCHEME_DAY));
}

test "a zip that is cut off, empty, or no zip counts as refused, and one of photos does not" {
    const t = std.testing;
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    // One stored entry, `a.jpg` with one byte.
    const whole = "PK\x03\x04\x14\x00\x00\x00\x00\x00\x00\x00\x21\x00\x83\x16\xdc\x8c\x01\x00\x00\x00\x01\x00\x00\x00\x05\x00\x00\x00a.jpgx" ++
        "PK\x01\x02\x14\x00\x14\x00\x00\x00\x00\x00\x00\x00\x21\x00\x83\x16\xdc\x8c\x01\x00\x00\x00\x01\x00\x00\x00\x05\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00a.jpg" ++
        "PK\x05\x06\x00\x00\x00\x00\x01\x00\x01\x00\x33\x00\x00\x00\x24\x00\x00\x00\x00\x00";
    for ([_]struct { []const u8, usize }{ .{ whole, 0 }, .{ whole[0..60], 1 }, .{ "", 1 }, .{ "<html>not found</html>", 1 } }) |case| {
        try tmp.dir.writeFile(io, .{ .sub_path = "x.zip", .data = case[0] });
        const path = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}/x.zip", .{tmp.sub_path});
        defer t.allocator.free(path);
        var scan = try library.scanWith(t.allocator, io, path, null, null, askEngine, null);
        defer scan.deinit();
        try t.expectEqual(@as(usize, 0), scan.cells.len);
        try t.expectEqual(case[1], scan.refused);
    }
}

test "a scan of a zip lists its charts by entry name, and none that leads out of it" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const zip = try encunpack.testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "cell" },
        .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.TXT", .data = "text" },
        .{ .name = "US4TE3W0.pmtiles", .data = "baked" },
        .{ .name = "../../US5XX1XX.000", .data = "cell" },
        .{ .name = "a\\..\\..\\US5YY1YY.000", .data = "cell" },
    });
    defer alloc.free(zip);
    try tmp.dir.writeFile(io, .{ .sub_path = "Set.zip", .data = zip });
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Set.zip", .{tmp.sub_path});
    defer alloc.free(path);

    var scan = try library.scanWith(alloc, io, path, null, null, inventory, null);
    defer scan.deinit();
    try std.testing.expectEqual(@as(usize, 2), scan.cells.len);
    try std.testing.expectEqualStrings("ENC_ROOT/US5MD1MC/US5MD1MC.000", scan.cells[0].path);
    try std.testing.expect(scan.cells[0].kind == .source);
    try std.testing.expectEqual(@as(u8, 5), scan.cells[0].band);
    try std.testing.expectEqualStrings("US4TE3W0.pmtiles", scan.cells[1].path);
}

test "camera roundtrip" {
    const w = camera.lonLatToWorld(-76.48, 38.98);
    const ll = camera.worldToLonLat(w);
    try std.testing.expectApproxEqAbs(@as(f64, -76.48), ll.x, 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 38.98), ll.y, 1e-9);
}

// ---- follow mode ------------------------------------------------------------
// The camera a follow test starts from: an Annapolis view the size of the Mac
// window the mode was measured in.
fn followTestCamera() camera.Camera {
    const origin = camera.lonLatToWorld(-76.4767, 38.9763);
    return .{
        .origin = origin,
        .center = origin,
        .zoom = 15,
        .target_zoom = 15,
        .vw = 1264,
        .vh = 730,
        .min_zoom = 4,
        .max_zoom = 22,
    };
}

test "follow puts the fix at the centre, three quarters down" {
    const t = std.testing;
    var cam = followTestCamera();
    var f = Follow{ .on = true };
    const fix = camera.lonLatToWorld(-76.4720, 38.9800); // north-east of the centre
    try t.expect(f.apply(&cam, fix));
    const s = cam.worldToScreen(fix);
    try t.expectApproxEqAbs(@as(f64, 1264.0 * 0.5), s.x, 1e-6);
    try t.expectApproxEqAbs(@as(f64, 730.0 * 0.75), s.y, 1e-6);
    // The same fix on the same pose is already anchored: no move, no frame.
    try t.expect(!f.pending(cam, fix));
    try t.expect(!f.apply(&cam, fix));
}

test "a covered foot puts the fix above it, and a zoom keeps it there" {
    const t = std.testing;
    var cam = followTestCamera();
    const fix = camera.lonLatToWorld(-76.4720, 38.9800);
    for ([_][2]f64{ .{ 0, 730.0 * 0.75 }, .{ 130, 600.0 * 0.75 }, .{ 700, 365.0 * 0.75 } }) |c| {
        var f = Follow{ .on = true, .foot = @floatCast(c[0]) };
        try t.expect(f.apply(&cam, fix));
        try t.expectApproxEqAbs(c[1], cam.worldToScreen(fix).y, 1e-3);
        f.zoomAbout(&cam, 1.0, 30, 30);
        try t.expectApproxEqAbs(c[1], cam.worldToScreen(fix).y, 1e-3);
    }
}

test "a pan turns follow off and still pans" {
    const t = std.testing;
    var cam = followTestCamera();
    var f = Follow{ .on = true };
    _ = f.apply(&cam, camera.lonLatToWorld(-76.4720, 38.9800));
    const before = cam.center;
    f.pan(&cam, 120, -40);
    try t.expect(!f.on);
    try t.expect(f.applied == null);
    try t.expect(cam.center.x != before.x and cam.center.y != before.y);
    // Own ship walks across the screen from here: a new fix moves nothing.
    const held = cam.center;
    try t.expect(!f.apply(&cam, camera.lonLatToWorld(-76.4700, 38.9820)));
    try t.expectEqual(held.x, cam.center.x);
    try t.expectEqual(held.y, cam.center.y);
}

test "a zoom while following pivots on the anchor" {
    const t = std.testing;
    const ax: f32 = 1264.0 * 0.5;
    const ay: f32 = 730.0 * 0.75;
    var cam = followTestCamera();
    var f = Follow{ .on = true };
    const fix = camera.lonLatToWorld(-76.4720, 38.9800);
    _ = f.apply(&cam, fix);
    // The caller passes a corner; own ship must stay where it is anyway.
    f.zoomAbout(&cam, 2.0, 30, 30);
    try t.expectApproxEqAbs(@as(f64, 17), cam.zoom, 1e-12);
    const s = cam.worldToScreen(fix);
    try t.expectApproxEqAbs(@as(f64, ax), s.x, 1e-6);
    try t.expectApproxEqAbs(@as(f64, ay), s.y, 1e-6);
    // With follow off the same call honours the point it was given.
    var cam2 = followTestCamera();
    const off = Follow{};
    const under = cam2.screenToWorld(30, 30);
    off.zoomAbout(&cam2, 2.0, 30, 30);
    const after = cam2.screenToWorld(30, 30);
    try t.expectApproxEqAbs(under.x, after.x, 1e-9);
    try t.expectApproxEqAbs(under.y, after.y, 1e-9);
}

test "a pinch step moves the camera now, a wheel step eases toward it" {
    const t = std.testing;
    const off = Follow{};

    // What a pinch does: the zoom the fingers state is the zoom on screen,
    // and the point under them does not move.
    var pinched = followTestCamera();
    const start = pinched.zoom;
    const under = pinched.screenToWorld(300, 200);
    off.zoomAbout(&pinched, 0.4, 300, 200);
    try t.expectApproxEqAbs(start + 0.4, pinched.zoom, 1e-12);
    const held = pinched.screenToWorld(300, 200);
    try t.expectApproxEqAbs(under.x, held.x, 1e-9);
    try t.expectApproxEqAbs(under.y, held.y, 1e-9);
    // Nothing is left running, so the chart can go idle.
    try t.expect(!pinched.animating());

    // What a wheel click does: the camera is where it was, and the ease
    // moves it over the next few frames.
    var wheeled = followTestCamera();
    off.zoomToward(&wheeled, 0.4, 300, 200);
    try t.expectApproxEqAbs(start, wheeled.zoom, 1e-12);
    try t.expect(wheeled.animating());
    var ticks: usize = 0;
    while (wheeled.animating() and ticks < 60) : (ticks += 1) wheeled.tick(1.0 / 60.0);
    try t.expectApproxEqAbs(start + 0.4, wheeled.zoom, 1e-4);
    // The ease spans several frames. That is the lag a pinch had.
    try t.expect(ticks > 3);
}

test "a fix older than the staleness window leaves the camera alone" {
    if (plugins_on) {
        const t = std.testing;
        var vessels = try phost.store.Store.init(t.allocator);
        defer vessels.deinit();
        try vessels.set("navigation.position", "{\"lat\":38.98,\"lon\":-76.472}", 1_000, 1);

        // 4 s after the fix: inside the 5 s window, so follow moves the chart.
        var ship = ShipDisplay{};
        ship.observe(PluginSystem.readShip(&vessels, 5_000));
        const fresh = ship.at(5_000);
        try t.expect(fresh != null);
        var cam = followTestCamera();
        var f = Follow{ .on = true };
        try t.expect(f.apply(&cam, camera.lonLatToWorld(fresh.?[0], fresh.?[1])));

        // 9 s after it: past the window. Follow stays on, armed and waiting.
        var stale_cam = followTestCamera();
        var g = Follow{ .on = true };
        ship.observe(PluginSystem.readShip(&vessels, 10_000));
        const stale = ship.at(10_000);
        try t.expect(stale == null);
        try t.expect(!g.pending(stale_cam, null));
        try t.expect(!g.apply(&stale_cam, null));
        try t.expect(g.on);
        try t.expectEqual(followTestCamera().center.x, stale_cam.center.x);
        try t.expectEqual(followTestCamera().center.y, stale_cam.center.y);
    }
}

// Rule 8: the ship must not step once a second. The display position carries
// the newest fix forward along COG at SOG, and stops at the window.
test "the display position carries own ship between fixes" {
    const t = std.testing;
    var ship = ShipDisplay{};
    ship.observe(.{
        .fix = .{ .lon = -76.4767, .lat = 38.9763, .ts_ms = 1_000 },
        .cog_deg = 90.0, // due east
        .sog_ms = 10.0,
        .heading_deg = 95.0,
    });
    const at0 = ship.at(1_000).?;
    try t.expectApproxEqAbs(@as(f64, -76.4767), at0[0], 1e-12);
    // Half a second east at 10 m/s is 5 m of longitude and no latitude.
    const at1 = ship.at(1_500).?;
    const east_m = (at1[0] - at0[0]) * M_PER_DEG * @cos(38.9763 * std.math.pi / 180.0);
    try t.expectApproxEqAbs(@as(f64, 5.0), east_m, 0.01);
    try t.expectApproxEqAbs(at0[1], at1[1], 1e-12);
    // The carry is monotonic up to the window and gone after it.
    try t.expect(ship.at(5_900) != null);
    try t.expect(ship.at(6_100) == null);
}

// A boat that goes faster than its instruments say, as in a demo that plays
// quicker, gets its fixes well ahead of the carry. It goes there evenly.
test "a new fix moves the display position evenly and not at once" {
    const t = std.testing;
    var ship = ShipDisplay{};
    // Ten meters east with each fix, three fixes a second, and no speed.
    const step = 10.0 / (M_PER_DEG * @cos(38.9763 * std.math.pi / 180.0));
    var now: i64 = 1_000;
    var n: f64 = 0;
    var last: ?f64 = null;
    var most: f64 = 0;
    var least: f64 = 1;
    while (now < 5_000) : (now += 16) {
        n = @floatFromInt(@divTrunc(now - 1_000, 333));
        const ts: i64 = 1_000 + 333 * @as(i64, @intFromFloat(n));
        ship.observe(.{ .fix = .{ .lon = -76.5 + step * n, .lat = 38.9763, .ts_ms = ts }, .cog_deg = 90, .sog_ms = 0 });
        const p = ship.at(now).?;
        // Never ahead of the last true position.
        try t.expect(p[0] <= -76.5 + step * n + 1e-12);
        if (last) |l| if (now > 2_000) {
            most = @max(most, (p[0] - l) / step);
            least = @min(least, (p[0] - l) / step);
        };
        last = p[0];
    }
    // 16 of 333 ms are 0.048 of the way between two fixes, in each frame.
    try t.expect(most < 0.07 and least > 0.03);

    // It ends on the fix, and a fix in another place shows at once.
    try t.expectApproxEqAbs(-76.5 + step * n, ship.at(1_000 + 333 * @as(i64, @intFromFloat(n)) + 400).?[0], 1e-12);
    ship.observe(.{ .fix = .{ .lon = -76.0, .lat = 38.9763, .ts_ms = 5_100 }, .cog_deg = 90, .sog_ms = 0 });
    try t.expectEqual(@as(f64, -76.0), ship.at(5_100).?[0]);
}

test "own ship has gone a pixel at a harbor scale and not at an ocean scale" {
    const t = std.testing;
    var cam = followTestCamera();
    const a = camera.lonLatToWorld(-76.4700, 38.98);
    const b = camera.lonLatToWorld(-76.4699, 38.98); // about 9 m
    cam.zoom = 15;
    try t.expect(pixelsApart(cam, a, b) > 1.0);
    cam.zoom = 5;
    try t.expect(pixelsApart(cam, a, b) < 1.0);
}

// A fix with no instruments behind it still carries, on the run between the
// last two fixes.
test "the display position falls back to the run between fixes" {
    const t = std.testing;
    var ship = ShipDisplay{};
    ship.observe(.{ .fix = .{ .lon = -76.5000, .lat = 38.9763, .ts_ms = 1_000 } });
    ship.observe(.{ .fix = .{ .lon = -76.4990, .lat = 38.9763, .ts_ms = 2_000 } });
    // The way to the second fix is over after one gap. By then the boat has gone
    // the last second's run again: 0.001 degrees of longitude.
    try t.expectApproxEqAbs(@as(f64, -76.4990), ship.at(2_500).?[0], 1e-6);
    try t.expectApproxEqAbs(@as(f64, -76.4980), ship.at(3_000).?[0], 1e-6);
}

// Rule 5: course up turns to the SMOOTHED display course, and a boat that is
// stopped keeps the course it had rather than spinning the chart on GPS noise.
test "the display course is smoothed and freezes when the boat stops" {
    const t = std.testing;
    var ship = ShipDisplay{};
    var ts: i64 = 1_000;
    while (ts <= 5_000) : (ts += 1_000) {
        ship.observe(.{ .fix = .{ .lon = -76.5, .lat = 38.9, .ts_ms = ts }, .cog_deg = 90, .sog_ms = 5 });
    }
    try t.expectApproxEqAbs(@as(f64, 90.0), ship.upDeg().?, 1e-9);

    // A turn to 120 moves the chart part of the way, not all at once.
    ship.observe(.{ .fix = .{ .lon = -76.5, .lat = 38.9, .ts_ms = 6_000 }, .cog_deg = 120, .sog_ms = 5 });
    const turning = ship.upDeg().?;
    try t.expect(turning > 90.0 and turning < 120.0);

    // Under the speed floor the course holds, whatever the GPS says.
    ship.observe(.{ .fix = .{ .lon = -76.5, .lat = 38.9, .ts_ms = 7_000 }, .cog_deg = 300, .sog_ms = 0.1 });
    try t.expectEqual(turning, ship.upDeg().?);

    // A lost fix leaves nothing to turn to.
    ship.observe(.{});
    try t.expect(ship.upDeg() == null);
}

// Course-up turns the chart so the heading points up the screen, and holds
// still inside the deadband.
test "course up turns the chart to own ship's heading" {
    const t = std.testing;
    var cam = followTestCamera();
    var f = Follow{ .course_up = true };
    try t.expect(f.rotate(&cam, 75.0));
    try t.expectApproxEqAbs(-75.0 * std.math.pi / 180.0, cam.rotation, 1e-12);
    // A world bearing of 75 degrees now draws straight up the screen.
    const c = camera.worldToLonLat(cam.center);
    const north = camera.lonLatToWorld(c.x, c.y + 0.01);
    const p0 = cam.worldToScreen(cam.center);
    const pn = cam.worldToScreen(north);
    const screen_bearing = std.math.atan2(pn.x - p0.x, p0.y - pn.y) * 180.0 / std.math.pi;
    try t.expectApproxEqAbs(@as(f64, -75.0), screen_bearing, 0.05); // north is 75 to the left
    // Inside the deadband nothing turns; outside it does.
    try t.expect(!f.rotate(&cam, 75.1));
    try t.expect(f.rotate(&cam, 78.0));
    // No heading: the chart stays where it is.
    try t.expect(!f.rotate(&cam, null));
    // Off: nothing turns at all.
    const off = Follow{};
    try t.expect(!off.rotate(&cam, 10.0));
}

// Rule: a marker draws itself. The batch the core posts is the only thing
// between a dropped mark and pixels, and a canvas the store refuses draws
// nothing while saying so only in a log line, so assert the store takes it.
test "a marker posts a canvas the overlay store draws" {
    const t = std.testing;
    const a = t.allocator;
    var one = "Mark 1".*;
    var two = "the \"rock\"".*;
    const list = [_]marks.Marker{
        .{ .id = 1, .lon = -76.4767, .lat = 38.9763, .name = &one, .dropped_ms = 1 },
        .{ .id = 2, .lon = -76.4700, .lat = 38.9800, .name = &two, .dropped_ms = 2 },
    };

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try markerBatch(a, &json, &list, Lookout.markerRgba(.day), Lookout.markerEdge(.day));

    var store = ov.Store.init(a);
    defer store.deinit();
    try store.applyBatch("lookout.markers", json.items);
    try t.expectEqual(@as(usize, 2), store.count());

    // Geometry, in the magenta asked for, near where the mark was dropped.
    const fr = try store.buildIfNeeded(15.0, 0, .day, null);
    try t.expect(fr.verts.len > 0);
    const c = Lookout.markerRgba(.day);
    var magenta = false;
    for (fr.verts) |v| {
        if (@abs(v.r - @as(f32, @floatCast(c[0]))) < 1e-6 and
            @abs(v.b - @as(f32, @floatCast(c[2]))) < 1e-6) magenta = true;
    }
    try t.expect(magenta);

    // A name with a quote in it is escaped, not a broken batch.
    try t.expect(std.mem.indexOf(u8, json.items, "\\\"rock\\\"") != null);
}

test "a way comes to its end when the app gives an order before each frame" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();

    l.setView(.{ .lon = -76.25, .lat = 38.5, .zoom = 9.5, .rotation_deg = 0 });
    const from = l.view();
    // The chart stood for a while, and that time is no part of the way.
    _ = l.frameStep();
    @import("lock.zig").sleepMs(60);
    l.setView(.{ .lon = -76.5, .lat = 38.25, .zoom = 10.5, .rotation_deg = 0 });
    l.glideFrom(from, 0.1);
    l.hold_ms = 0;
    l.frameKick();
    _ = l.frameStep();
    try t.expectApproxEqAbs(@as(f64, 0), l.glide.at, 1e-9);
    for (0..100) |_| {
        @import("lock.zig").sleepMs(5);
        l.frameKick();
        _ = l.frameStep();
        if (!l.animating()) break;
    }
    try t.expectApproxEqAbs(@as(f64, 10.5), l.view().zoom, 1e-6);
    try t.expectApproxEqAbs(@as(f64, -76.5), l.view().lon, 1e-6);
}

test "a turn to north goes to its end when a script moves the chart on the way" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();

    for ([_]bool{ false, true }) |following| {
        l.setView(.{ .lon = -76.4767, .lat = 38.9763, .zoom = 14, .rotation_deg = 40 });
        const from = l.view();
        l.follow.on = following;
        l.resetRotation();
        l.glideFrom(from, 60);
        try t.expectApproxEqAbs(@as(f64, 40), l.view().rotation_deg, 1);
        // What `chart go` does: no follow, then the view with a new place.
        l.setFollow(false);
        var v = l.view();
        v.lon += 0.01;
        l.setView(v);
        // With follow on the boat said how the chart lies, so the turn ends.
        try t.expectApproxEqAbs(@as(f64, if (following) 40 else 0), l.view().rotation_deg, 1);
    }
}

test "the style and a pick know the settings, and when the view has turned" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();

    for ([_]f64{ 0, 40, 41, 360, 0 }, [_]bool{ true, false, false, true, true }) |deg, north| {
        l.setView(.{ .lon = -76.4767, .lat = 38.9763, .zoom = 14, .rotation_deg = deg });
        if (l.turnChanged()) l.style_dirty = true;
        l.ensureStyle();
        try t.expect(!l.turnChanged());
        try t.expectEqual(north, l.getDrawn().?.north_up);
    }
    // A degree more in a turned view needs no new style.
    l.setView(.{ .lon = -76.4767, .lat = 38.9763, .zoom = 14, .rotation_deg = 40 });
    l.style_dirty = true;
    l.ensureStyle();
    l.setView(.{ .lon = -76.4767, .lat = 38.9763, .zoom = 14, .rotation_deg = 41 });
    try t.expect(!l.turnChanged());

    // A setting reaches the pick with the style that shows it.
    var m = l.getMariner();
    m.display_other = !m.display_other;
    l.setMariner(m);
    try t.expect(l.getDrawn().?.display_other != m.display_other);
    l.ensureStyle();
    try t.expectEqual(m.display_other, l.getDrawn().?.display_other);
}

test "a flick over the map of the world with no chart builds no style again" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();

    l.setView(.{ .lon = 0, .lat = 0, .zoom = 3, .rotation_deg = 0 });
    l.ensureStyle();
    l.setView(.{ .lon = 0, .lat = 40, .zoom = 3, .rotation_deg = 0 });
    try t.expect(!l.styleLatMoved());

    // A chart that is open needs the latitude of the view, with a SCAMIN and without
    // one. Only the count of the charts is read here, so a stand-in is enough.
    try l.charts.append(l.alloc, @ptrFromInt(0x1000));
    defer l.charts.clearRetainingCapacity();
    try t.expectEqual(@as(usize, 0), l.scamin.len);
    try t.expect(l.styleLatMoved());
    l.scamin = try l.alloc.dupe(i32, &.{89_999});
    try t.expect(l.styleLatMoved());
    l.style_dirty = true;
    l.ensureStyle();
    try t.expect(!l.styleLatMoved());
    l.setView(.{ .lon = 0, .lat = 40.5, .zoom = 3, .rotation_deg = 0 });
    try t.expect(!l.styleLatMoved());
}

test "the name of a marker shows on the chart, and is twice as wide on a sharp screen" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);

    var width: [2]usize = .{ 0, 0 };
    for (&width, [_]u32{ 1, 2 }) |*w, density| {
        const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 300 * density, .height = 100 * density }) catch |e| switch (e) {
            error.SurfaceFailed => return error.SkipZigTest,
            else => return e,
        };
        defer l.close();
        l.setPixelDensity(@floatFromInt(density));
        l.host_pt_w = 300;
        l.host_pt_h = 100;
        l.ct.m.setViewport(300, 100);
        l.setView(.{ .lon = -76.4767, .lat = 38.9763, .zoom = 15 });
        const px = try t.allocator.alloc(u8, 300 * 100 * 4 * density * density);
        defer t.allocator.free(px);
        // This one waits for the first scene: the sheet of letters goes to the
        // GPU together with it, and a worker builds it.
        try l.snapshotRgba(px);
        try t.expectEqual(@as(usize, 0), letterColumns(px, 300 * density));
        const id = l.markerAdd(-76.4767, 38.9763);
        defer _ = l.markerRemove(id); // the next handle reads the same store
        try t.expect(l.markerRename(id, "HHHH"));
        try l.snapshotNow(px);
        w.* = letterColumns(px, 300 * density);
    }
    try t.expect(width[0] > 20 and width[0] < 60);
    try t.expectApproxEqAbs(@as(f64, 2), @as(f64, @floatFromInt(width[1])) / @as(f64, @floatFromInt(width[0])), 0.1);
}

/// From the first to the last column with the magenta of a marker, right of
/// the ring of a marker in the middle.
fn letterColumns(px: []const u8, w: usize) usize {
    var first: usize = w;
    var last: usize = 0;
    const from = w / 2 + 10 * w / 300;
    for (0..px.len / 4) |i| {
        const p = px[i * 4 ..][0..4];
        if (i % w < from or @as(i32, p[0]) - p[1] < 60) continue;
        first = @min(first, i % w);
        last = @max(last, i % w);
    }
    return if (last < first) 0 else last + 1 - first;
}

// The night palette rule the overlay's own tokens keep: a mark must not undo a
// night-adapted eye.
test "the marker magenta is dim at night and differs by scheme" {
    const t = std.testing;
    const day = Lookout.markerRgba(.day);
    const night = Lookout.markerRgba(.night);
    try t.expect(!std.mem.eql(u8, std.mem.asBytes(&day), std.mem.asBytes(&night)));
    const lum = 0.2126 * night[0] + 0.7152 * night[1] + 0.0722 * night[2];
    try t.expect(lum < 0.35);
    for (day) |ch| try t.expect(ch >= 0 and ch <= 1);
    for (night) |ch| try t.expect(ch >= 0 and ch <= 1);
    // The halo of a mark covers more than the mark, so it has to be dark too.
    try t.expectEqual(@as(f64, 0), Lookout.markerEdge(.night));
}

// The settings pane is only honest if the style is built from what the mariner
// actually chose. Forcing a switch on here is invisible in the UI: the toggle
// reads off, the chart keeps drawing it. That is what put the data-quality
// overlay on screen after it was disabled — it lives in the OTHER display
// category, and display_other was forced on for every style build.
test "the style mariner keeps the mariner's own switches" {
    const t = std.testing;
    var base: cc.tile57_mariner = undefined;
    cc.tile57_mariner_defaults(&base);
    base.display_base = true;
    base.display_standard = false;
    base.display_other = false;
    base.text_names = false;
    base.show_light_descriptions = false;
    base.text_other = false;
    base.soundings = 0;

    const m = buildMarinerFrom(base, base.scheme);
    try t.expect(!m.display_other);
    try t.expect(!m.display_standard);
    try t.expect(!m.text_names);
    try t.expect(!m.show_light_descriptions);
    try t.expect(!m.text_other);
    try t.expectEqual(@as(u8, 0), m.soundings);
    // And the two the style build does own are still stamped.
    try t.expectEqual(base.scheme, m.scheme);
    try t.expectEqual(@as(f64, 1.0), m.size_scale);
}

// ---- what the engine persists -------------------------------------------------

/// A store in a temp directory of its own, for the tests below.
const StoreFixture = struct {
    tmp: std.testing.TmpDir,
    dir: []u8,
    store: *settings.Store,

    fn init() !StoreFixture {
        const a = std.testing.allocator;
        const tmp = std.testing.tmpDir(.{});
        const dir = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        const io = std.Io.Threaded.global_single_threaded.io();
        return .{ .tmp = tmp, .dir = dir, .store = try settings.Store.open(a, io, dir) };
    }

    fn deinit(self: *StoreFixture) void {
        self.store.close();
        std.testing.allocator.free(self.dir);
        self.tmp.cleanup();
    }
};

test "the pose goes into the store and comes back" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    try t.expect(Lookout.readView(f.store) == null);
    Lookout.writeView(f.store, .{ .lon = -76.482, .lat = 38.9763, .zoom = 14.5, .rotation_deg = 37 });
    const v = Lookout.readView(f.store).?;
    try t.expectEqual(@as(f64, -76.482), v.lon);
    try t.expectEqual(@as(f64, 38.9763), v.lat);
    try t.expectEqual(@as(f64, 14.5), v.zoom);
    try t.expectEqual(@as(f64, 37), v.rotation_deg);
}

test "half a pose is no pose, and one with no rotation opens north up" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();
    const g = settings.group_view;

    f.store.setNumber(g, "lon", -76.0);
    f.store.setNumber(g, "lat", 38.0);
    try t.expect(Lookout.readView(f.store) == null);

    // With the zoom there, it is a pose, and the rotation defaults to north up.
    f.store.setNumber(g, "zoom", 12.0);
    const v = Lookout.readView(f.store).?;
    try t.expectEqual(@as(f64, 0), v.rotation_deg);
}

test "a camera that has not moved is not written down again" {
    const t = std.testing;
    const v = View{ .lon = -76.482, .lat = 38.9763, .zoom = 14.5, .rotation_deg = 37 };
    try t.expect(Lookout.viewMoved(null, v));
    try t.expect(!Lookout.viewMoved(v, v));

    // Every field counts as a move.
    var moved = v;
    moved.lon += 0.000001;
    try t.expect(Lookout.viewMoved(v, moved));
    moved = v;
    moved.lat += 0.000001;
    try t.expect(Lookout.viewMoved(v, moved));
    moved = v;
    moved.zoom += 0.000001;
    try t.expect(Lookout.viewMoved(v, moved));
    moved = v;
    moved.rotation_deg += 0.000001;
    try t.expect(Lookout.viewMoved(v, moved));
}

test "the mariner settings go into the store field for field" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    // Every field the engine persists, each set away from its default, so a
    // field left out of writeMariner or restoreMariner fails here.
    var m: Mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    m.scheme = cc.TILE57_SCHEME_NIGHT;
    m.depth_unit = cc.TILE57_DEPTH_FEET;
    m.shallow_contour = 3;
    m.safety_contour = 7;
    m.deep_contour = 22;
    m.safety_depth = 6;
    m.four_shade_water = false;
    m.display_base = true;
    m.display_standard = true;
    m.display_other = true;
    m.ignore_scamin = true;
    m.soundings = 2;
    m.text_names = false;
    m.show_light_descriptions = false;
    m.text_other = false;
    m.simplified_points = true;
    m.boundary_style = cc.TILE57_BOUNDARY_PLAIN;
    m.show_full_sector_lines = true;
    m.data_quality = true;
    m.show_isolated_dangers_shallow = true;
    m.show_inform_callouts = true;
    m.show_meta_bounds = true;
    m.show_overscale = false;
    m.size_scale = 1.25;
    m.text_size_scale = 0.75;
    m.sounding_size_scale = 1.5;
    m.date_dependent = false;
    m.highlight_date_dependent = true;
    _ = std.fmt.bufPrintSentinel(&m.date_view, "20260401", .{}, 0) catch unreachable;
    _ = std.fmt.bufPrintSentinel(&m.preferred_language, "zho", .{}, 0) catch unreachable;
    Lookout.writeMariner(f.store, m);

    var got: Mariner = undefined;
    cc.tile57_mariner_defaults(&got);
    Lookout.restoreMariner(f.store, &got);
    try t.expectEqual(m.scheme, got.scheme);
    try t.expectEqual(m.depth_unit, got.depth_unit);
    try t.expectEqual(@as(f64, 3), got.shallow_contour);
    try t.expectEqual(@as(f64, 7), got.safety_contour);
    try t.expectEqual(@as(f64, 22), got.deep_contour);
    try t.expectEqual(@as(f64, 6), got.safety_depth);
    try t.expect(!got.four_shade_water);
    try t.expect(got.display_base);
    try t.expect(got.display_standard);
    try t.expect(got.display_other);
    try t.expect(got.ignore_scamin);
    try t.expectEqual(@as(u8, 2), got.soundings);
    try t.expect(!got.text_names);
    try t.expect(!got.show_light_descriptions);
    try t.expect(!got.text_other);
    try t.expect(got.simplified_points);
    try t.expectEqual(m.boundary_style, got.boundary_style);
    try t.expect(got.show_full_sector_lines);
    try t.expect(got.data_quality);
    try t.expect(got.show_isolated_dangers_shallow);
    try t.expect(got.show_inform_callouts);
    try t.expect(got.show_meta_bounds);
    try t.expect(!got.show_overscale);
    try t.expectEqual(@as(f64, 1.25), got.size_scale);
    try t.expectEqual(@as(f64, 0.75), got.text_size_scale);
    try t.expectEqual(@as(f64, 1.5), got.sounding_size_scale);
    try t.expect(!got.date_dependent);
    try t.expect(got.highlight_date_dependent);
    try t.expectEqualStrings("20260401", std.mem.sliceTo(&got.date_view, 0));
    try t.expectEqualStrings("zho", std.mem.sliceTo(&got.preferred_language, 0));
}

test "an empty date reads as today, whatever was saved before" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    var m: Mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    _ = std.fmt.bufPrintSentinel(&m.date_view, "20260401", .{}, 0) catch unreachable;
    Lookout.writeMariner(f.store, m);
    @memset(&m.date_view, 0);
    Lookout.writeMariner(f.store, m);

    var got: Mariner = undefined;
    cc.tile57_mariner_defaults(&got);
    _ = std.fmt.bufPrintSentinel(&got.date_view, "20251231", .{}, 0) catch unreachable;
    Lookout.restoreMariner(f.store, &got);
    try t.expectEqualStrings("", std.mem.sliceTo(&got.date_view, 0));
}

test "a key the store does not hold leaves the field alone" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    var m: Mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    m.safety_contour = 7.5;
    m.text_names = false;
    // Nothing was ever written, so nothing is overlaid.
    Lookout.restoreMariner(f.store, &m);
    try t.expectEqual(@as(f64, 7.5), m.safety_contour);
    try t.expect(!m.text_names);

    // One key, and only that field moves.
    f.store.setNumber(settings.group_mariner, "safety_contour", 3.0);
    Lookout.restoreMariner(f.store, &m);
    try t.expectEqual(@as(f64, 3.0), m.safety_contour);
    try t.expect(!m.text_names);
}

test "the overscale lines are on at the start, also with an old settings file" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    f.store.setFlag(settings.group_mariner, "show_overscale", false);
    var m = marinerDefaults();
    Lookout.restoreMariner(f.store, &m);
    try t.expect(m.show_overscale);

    // A person who turns them off after that keeps them off.
    m.show_overscale = false;
    Lookout.writeMariner(f.store, m);
    m = marinerDefaults();
    Lookout.restoreMariner(f.store, &m);
    try t.expect(!m.show_overscale);
}

test "a zero scale never lands on the mariner" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();
    const g = settings.group_mariner;

    var m: Mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    m.size_scale = 2;
    m.text_size_scale = 2;
    m.sounding_size_scale = 2;
    // A zero is an unset field, which the engine reads as 1.0. Overlaying it
    // would turn every symbol on the chart into nothing.
    f.store.setNumber(g, "size_scale", 0);
    f.store.setNumber(g, "text_size_scale", 0);
    f.store.setNumber(g, "sounding_size_scale", 0);
    Lookout.restoreMariner(f.store, &m);
    try t.expectEqual(@as(f64, 2), m.size_scale);
    try t.expectEqual(@as(f64, 2), m.text_size_scale);
    try t.expectEqual(@as(f64, 2), m.sounding_size_scale);
}

test "what the engine does not persist stays out of the store" {
    const t = std.testing;
    var f = try StoreFixture.init();
    defer f.deinit();

    var m: Mariner = undefined;
    cc.tile57_mariner_defaults(&m);
    m.device_scale = 2;
    m.scamin_filter_gate = true;
    Lookout.writeMariner(f.store, m);

    // The device scale and the debug toggle belong to the run.
    const g = settings.group_mariner;
    try t.expect(!f.store.has(g, "device_scale"));
    try t.expect(!f.store.has(g, "scamin_filter_gate"));
    try t.expect(!f.store.has(g, "viewing_groups_off"));
}

test "a NOAA download on its own handle runs through two chart handles closing" {
    const alloc = std.testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-chart-reopen";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    // A chart handle reads the mariner's chart links from the support
    // directory, and writes its cache under the cache root. Point both at an
    // empty directory.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);

    const Fetch = struct {
        ids: std.ArrayList(u64) = .empty,
        fn get(user: ?*anyopaque, req_id: u64, url: [*:0]const u8, allow_file: c_int) callconv(.c) void {
            _ = url;
            _ = allow_file;
            const self: *@This() = @ptrCast(@alignCast(user orelse return));
            self.ids.append(std.testing.allocator, req_id) catch {};
        }
    };
    var f = Fetch{};
    defer f.ids.deinit(alloc);

    const n = try alloc.create(noaajob.Handle);
    n.* = noaajob.Handle.init(alloc);
    defer {
        n.deinit();
        alloc.destroy(n);
    }
    n.svc.cat = try noaajob.oneDistrict(alloc, 5, 1);
    n.svc.phase = .ready;
    n.setProvider(Fetch.get, null, null, &f);
    n.download(&.{5}, dest, false);
    try std.testing.expectEqual(@as(usize, 1), f.ids.items.len);

    // The C allocator, as lookout_open uses. close frees the handle. A
    // machine with no GPU device cannot open one, and the test skips there.
    for (0..2) |_| {
        const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
            error.SurfaceFailed => return error.SkipZigTest,
            else => return e,
        };
        l.close();
    }
    try std.testing.expectEqual(noaajob.Outcome.running, n.svc.outcome);

    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" }});
    defer alloc.free(zip);
    n.respondChunk(f.ids.items[0], zip, 200, true);
    var tries: usize = 0;
    while (n.poll().outcome == @backingInt(noaajob.Outcome.running) and tries < 2000) : (tries += 1) {
        _ = n.changed();
        sleepMs(1);
    }
    const st = n.poll();
    try std.testing.expectEqual(@as(u8, @backingInt(noaajob.Outcome.finished)), st.outcome);
    try std.testing.expectEqual(@as(u32, 1), st.done);
}

test "a frame with the phase profile on stays within the limit of the stack" {
    // A shell's UI thread has 1 MB on Windows. The profile's rows are 512 KB,
    // and prepareFrame and render test for a profile on every frame. The
    // thread is larger, and the probe measures how deep the frames went (see
    // stackprobe.zig).
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(std.testing.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer std.testing.allocator.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    const path = try std.fmt.allocPrint(std.testing.allocator, "{s}/prof.csv", .{home});
    defer std.testing.allocator.free(path);
    l.frame_prof = try std.heap.c_allocator.create(FrameProf);
    l.frame_prof.?.* = .{ .path = path };
    l.prof_checked = true;

    const painted = 2 * 1024 * 1024;
    const Run = struct {
        fn run(h: *Lookout, used: *usize) void {
            const lo = stackprobe.paint(painted);
            defer used.* = stackprobe.depth(lo, painted);
            for (0..3) |_| {
                h.apiLock();
                _ = h.render() catch {};
                h.apiUnlock();
            }
        }
    };
    var used: usize = 0;
    const th = try std.Thread.spawn(.{ .stack_size = 4 * painted }, Run.run, .{ l, &used });
    th.join();
    try std.testing.expect(l.frame_prof.?.n > 0);
    std.debug.print("frame stack: {d} KB\n", .{used / 1024});
    try std.testing.expect(used < stackprobe.limit);
}

test "a chart added to one that the compositor refuses shows, and the first alone does too" {
    // tile57 composes no chart that says nothing about its coverage, so the
    // renderer reads the file of that one. The composition of the next chart
    // must take the place of the file.
    try expectAddedChart(true);
}

test "a chart added to a good one shows where a person looked before, and the first does not blink" {
    try expectAddedChart(false);
}

test "the look for the charts of NOAA has the zooms at which the engine draws a chart" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    // A coastal, an approach, and a harbor chart. Each one takes over at the last
    // zoom of the one before.
    var last: ?u8 = null;
    inline for (.{ "US3CU1EF", "US4TE3W0", "US5OR2XF" }) |cell| {
        try tmp.dir.writeFile(io, .{ .sub_path = cell ++ ".000", .data = @embedFile("cell_" ++ cell) });
        const from = try std.fmt.allocPrintSentinel(alloc, ".zig-cache/tmp/{s}/" ++ cell ++ ".000", .{tmp.sub_path}, 0);
        defer alloc.free(from);
        var bytes: [*c]u8 = null;
        var len: usize = 0;
        var err: cc.tile57_error = undefined;
        try std.testing.expect(cc.tile57_bake_chart_bytes(from.ptr, &bytes, &len, &err) == cc.TILE57_OK);
        defer cc.tile57_free(bytes);
        var chart: ?*cc.tile57_chart = null;
        try std.testing.expect(cc.tile57_chart_open_bytes(bytes, len, &chart, &err) == cc.TILE57_OK);
        defer cc.tile57_chart_close(chart);
        var info: cc.tile57_info = undefined;
        cc.tile57_chart_get_info(chart, &info);
        try std.testing.expect(info.native_scale > 0);
        if (last) |z| try std.testing.expectEqual(@as(f64, @floatFromInt(z)), noaa.shownFrom(@intCast(info.native_scale)));
        last = info.max_zoom;
    }
}

fn askThere(l: *Lookout) lookahead.Answer {
    const quiet = struct {
        fn find(_: ?*anyopaque, _: [*c]const cc.tile57_way_find) callconv(.c) void {}
    }.find;
    const way = [_]cc.tile57_way_point{ .{ .lon = -123.8625, .lat = 45.6375, .port_m = 10, .starboard_m = 10 }, .{ .lon = -123.86, .lat = 45.6375, .port_m = 10, .starboard_m = 10 } };
    return Lookout.askWay(l, &way, &.{ .safety_contour_m = 2 }, &.{ .ctx = null, .find = quiet });
}

test "a file that does not open is named with its reason, until it opens" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const home = buf[0..try tmp.dir.realPath(io, &buf)];
    var names: [2][:0]u8 = undefined;
    for ([_][]const u8{ "US5AA.000", "US5BB.pmtiles" }, &names) |name, *path| {
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "no chart" });
        path.* = try std.fmt.allocPrintSentinel(std.testing.allocator, "{s}/{s}", .{ home, name }, 0);
    }
    defer for (names) |n| std.testing.allocator.free(n);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{ names[0], names[1] }, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    for (names, 0..) |n, i| {
        const f = l.chartRefused(i).?;
        try std.testing.expectEqualStrings(n, f.path);
        try std.testing.expect(f.reason.len > 0);
    }
    // A second try that fails does not list it twice.
    l.addChartPath(names[1]);
    try std.testing.expect(l.chartRefused(2) == null);
    l.noteOpened(names[0]);
    try std.testing.expectEqualStrings(names[1], l.chartRefused(0).?.path);
    try std.testing.expect(l.chartRefused(1) == null);
}

test "an open chart whose update is damaged is named, until its files are whole" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const home = buf[0..try tmp.dir.realPath(io, &buf)];
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, "test/cells/US5OR2XF.000", alloc, .unlimited);
    defer alloc.free(bytes);
    var names: [2][:0]u8 = undefined;
    for ([_][]const u8{ "whole", "gap" }, &names) |folder, *path| {
        try tmp.dir.createDirPath(io, folder);
        path.* = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}/US5OR2XF.000", .{ home, folder }, 0);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path.*, .data = bytes });
    }
    defer for (names) |n| alloc.free(n);
    try tmp.dir.writeFile(io, .{ .sub_path = "gap/US5OR2XF.001", .data = "This is a letter." });
    const l = Lookout.openCharts(std.heap.c_allocator, &.{ names[0], names[1] }, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    try std.testing.expectEqual(@as(usize, 2), l.charts.items.len);
    try std.testing.expectEqualStrings(names[1], l.chartLacking(0).?);
    try std.testing.expect(l.chartLacking(1) == null);

    // One file for another: as many as before, and still a change.
    const before = l.chartFaults();
    l.noteLacking(names[1], false);
    l.noteLacking(names[0], true);
    try std.testing.expect(l.chartFaults() != before);
    const now = l.chartFaults();
    l.noteLacking(names[0], true);
    try std.testing.expectEqual(now, l.chartFaults());
}

test "a chart that fails while it is drawn has its reason, and the others draw on" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const home = buf[0..try tmp.dir.realPath(io, &buf)];
    var names: [2][:0]u8 = undefined;
    for ([_][]const u8{ "US5OR2XF.000", "US4TE3W0.000" }, &names) |name, *path| {
        var from: [64]u8 = undefined;
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, try std.fmt.bufPrint(&from, "test/cells/{s}", .{name}), alloc, .unlimited);
        defer alloc.free(bytes);
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = bytes });
        path.* = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}", .{ home, name }, 0);
    }
    defer for (names) |n| alloc.free(n);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{ names[0], names[1] }, .{ .width = 128, .height = 128 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    try std.testing.expectEqual(@as(usize, 2), l.charts.items.len);
    try std.testing.expect(l.chartRefused(0) == null);
    // The rules read the file with the first tile, and by then it is another one.
    try tmp.dir.writeFile(io, .{ .sub_path = "US5OR2XF.000", .data = "a stick that came out" });
    const out = try alloc.alloc(u8, 128 * 128 * 4);
    defer alloc.free(out);
    l.apiLock();
    l.setView(.{ .lon = -123.8625, .lat = 45.6375, .zoom = 12 });
    l.apiUnlock();
    for (0..4000) |_| {
        l.apiLock();
        _ = l.frameStep();
        _ = l.renderRgba(out) catch .nothing;
        const done = l.charts.items.len == 1 and !l.recomposing;
        l.apiUnlock();
        if (done) break;
        sleepMs(2);
    } else return error.StillThere;
    const f = l.chartRefused(0).?;
    try std.testing.expectEqualStrings(names[0], f.path);
    try std.testing.expect(f.reason.len > 0);
    try std.testing.expectEqualStrings(names[1], l.chartPath(0).?);
    try std.testing.expect(l.compose != null);
    try std.testing.expectEqual(@as(usize, 0), l.dropped.items.len);

    // Another good chart in the place of this file is the chart from then on.
    const old = l.charts.items[0];
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, "test/cells/US5OR2XF.000", alloc, .unlimited);
    defer alloc.free(bytes);
    try tmp.dir.writeFile(io, .{ .sub_path = "US4TE3W0.000", .data = bytes });
    l.apiLock();
    l.setView(.{ .lon = 161.0212, .lat = 9.8235, .zoom = 12 });
    l.apiUnlock();
    for (0..4000) |_| {
        l.apiLock();
        _ = l.frameStep();
        _ = l.renderRgba(out) catch .nothing;
        const done = l.charts.items[0] != old and !l.recomposing;
        l.apiUnlock();
        if (done) break;
        sleepMs(2);
    } else return error.StillTheOldOne;
    try std.testing.expect(l.chartRefused(1) == null);
    try std.testing.expectEqual(@as(usize, 1), l.charts.items.len);
    try std.testing.expectEqual(@as(usize, 0), l.dropped.items.len);
}

test "a render that would repeat the picture draws nothing, and a drawn one would be equal" {
    const l = Lookout.openCharts(std.heap.c_allocator, &.{"test/cells/US5OR2XF.000"}, .{ .width = 128, .height = 128 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    const Shot = [128 * 128 * 4]u8;
    // What the host shows, and what a render gives in place of each `same`.
    var shown: Shot = @splat(0);
    var again: Shot = undefined;
    var same: usize = 0;
    var drawn: usize = 0;
    for (0..7) |step| {
        l.apiLock();
        switch (step) {
            0 => l.setView(.{ .lon = -123.8625, .lat = 45.6375, .zoom = 12 }),
            1 => l.panLogical(20, 7),
            2 => {
                var m = l.mariner;
                m.scheme = 2;
                l.setMariner(m);
            },
            3 => l.setView(.{ .lon = -123.8625, .lat = 45.6375, .zoom = 13, .rotation_deg = 30 }),
            // No chart here: the gray ground lies above the picture.
            4 => l.setView(.{ .lon = -123.9, .lat = 45.6375, .zoom = 12 }),
            5 => _ = l.markerAdd(-123.9, 45.6375),
            else => l.frameKick(),
        }
        l.apiUnlock();
        const before = drawn;
        var idle: usize = 0;
        for (0..4000) |_| {
            l.apiLock();
            _ = l.frameStep();
            l.keeps_picture = true;
            const was = l.picture;
            const drew = l.renderRgba(&shown) catch .nothing;
            if (drew == .same) {
                same += 1;
                // The same state, but drawn.
                const u = l.ct.m.uniforms();
                try std.testing.expect(l.ct.renderPixels(u, &again));
                try std.testing.expect(std.mem.eql(u8, &shown, &again));
                try std.testing.expect(was != null);
            } else if (drew == .drawn) drawn += 1;
            idle = if (drew != .nothing and l.ct.idle()) idle + 1 else 0;
            l.apiUnlock();
            if (idle == 5) break;
            sleepMs(2);
        } else return error.NeverStill;
        // A kick changes nothing, and the other steps change the picture.
        if (step < 6) try std.testing.expect(drawn > before);
        if (step == 6) try std.testing.expectEqual(before, drawn);
    }
    try std.testing.expect(same > 10);
    // A host that lost its picture gets it.
    l.apiLock();
    defer l.apiUnlock();
    l.keeps_picture = false;
    try std.testing.expectEqual(Lookout.Drew.drawn, try l.renderRgba(&again));
    try std.testing.expect(std.mem.eql(u8, &shown, &again));
}

test "charts that open behind the picture join it, and a close does not wait for a frame" {
    const names = [_][:0]const u8{ "test/cells/US5OR2XF.000", "test/cells/US4TE3W0.000" };
    const l = Lookout.openCharts(std.heap.c_allocator, names[0..1], .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    {
        defer l.close();
        l.apiLock();
        l.pollCompose(true);
        try l.chartsBehind(&.{ names[1].ptr, "test/cells/gone.000" });
        try std.testing.expectEqual(@as(usize, 2), l.chartsWaiting());
        try std.testing.expectEqual(@as(usize, 1), l.charts.items.len);
        // The picture is whole without them, but the frames go on until they are there.
        try std.testing.expect(!l.recomposing);
        try std.testing.expect(l.frameStep().verdict != .idle);
        l.apiUnlock();
        for (0..4000) |_| {
            l.apiLock();
            _ = l.frameStep();
            // A frame that is drawn does this.
            l.pollCompose(false);
            const done = l.behind.items.len == 0 and !l.recomposing;
            l.apiUnlock();
            if (done) break;
            sleepMs(2);
        } else return error.NeverThere;
        try std.testing.expectEqual(@as(usize, 0), l.chartsWaiting());
        try std.testing.expectEqual(@as(usize, 2), l.charts.items.len);
        try std.testing.expectEqualStrings(names[1], l.chartPath(1).?);
        try std.testing.expectEqualStrings("test/cells/gone.000", l.chartRefused(0).?.path);
        try l.chartsBehind(&.{names[0].ptr});
    }
}

test "charts at a new place leave the line and come before the others" {
    const l = Lookout.openCharts(std.heap.c_allocator, &.{"test/cells/US5OR2XF.000"}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    const near: [*:0]const u8 = "test/cells/US5OR2XF.000";
    const others = [_][*:0]const u8{ "test/cells/US4TE3W0.000", near, "test/cells/gone.000" };
    l.apiLock();
    // The line of the others stands still at each step of a file.
    for ([_]Lookout.Behind.Step{ .waits, .opens, .here }) |step| {
        const before = l.charts.items.len;
        const b = (try l.newBehind(&others)).?;
        if (step == .here) b.slots[1] = .open(b.paths[1]);
        b.steps[1].raw = step;
        l.behind.appendAssumeCapacity(b);
        try l.chartsSooner(&.{ near, "test/cells/nobody.000" });
        try std.testing.expectEqual(@as(usize, 2), l.behind.items.len);
        try std.testing.expectEqual(@as(usize, 3), l.chartsWaiting());
        try std.testing.expect(l.chartsLoading());
        for (0..4000) |_| {
            l.landBehind();
            if (l.behind.items.len == 1) break;
            l.pollCompose(false);
            l.apiUnlock();
            sleepMs(2);
            l.apiLock();
        }
        // Only the one that was asked for is here, and the line has the others.
        try std.testing.expectEqual(before + 1, l.charts.items.len);
        try std.testing.expectEqualStrings(std.mem.span(near), l.chartPath(before).?);
        try std.testing.expectEqual(@as(usize, 2), l.chartsWaiting());
        // It left the line, so nothing happens now.
        try l.chartsSooner(&.{near});
        try std.testing.expectEqual(@as(usize, 1), l.behind.items.len);
        l.pollCompose(true);
        // The others still open, and nobody waits for them.
        try std.testing.expect(!l.chartsLoading());
        b.work();
        b.done.raw = true;
        l.landBehind();
        l.pollCompose(true);
        try std.testing.expectEqual(before + 2, l.charts.items.len);
        try std.testing.expectEqual(@as(usize, 0), l.chartsWaiting());
    }
    l.apiUnlock();
}

test "the memory of the charts that draw from their files is a quarter of the device" {
    const gb: u64 = 1 << 30;
    try std.testing.expectEqual(@as(usize, 128 << 20), Lookout.liveMemory(gb / 2));
    try std.testing.expectEqual(@as(usize, 256 << 20), Lookout.liveMemory(gb));
    try std.testing.expectEqual(@as(usize, 512 << 20), Lookout.liveMemory(2 * gb));
    try std.testing.expectEqual(@as(usize, 768 << 20), Lookout.liveMemory(16 * gb));
}

test "a chart from the network or a picture alone has nobody who looks ahead" {
    if (!plugins_on) return error.SkipZigTest;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const home = buf[0..try tmp.dir.realPath(std.testing.io, &buf)];
    // A sheet of one color, 64 by 64: runs of eight points.
    const sheet = "BSB/NA=TEST SHEET,NU=1,RA=64,64,DU=254\nKNP/SC=50000,GD=WGS84,PR=MERCATOR\n" ++
        "CED/SE=01,RE=02,ED=07/04/1999\nDTM/0,0\nIFM/4\nRGB/1,255,0,0\n" ++
        "REF/1,0,0,41.1,-70.0\nREF/2,63,0,41.1,-69.9\nREF/3,0,63,41.0,-70.0\nREF/4,63,63,41.0,-69.9\n" ++
        "PLY/1,41.1,-70.0\nPLY/2,41.1,-69.9\nPLY/3,41.0,-69.9\nPLY/4,41.0,-70.0\n\x1a\x00\x04";
    var file: std.ArrayListUnmanaged(u8) = .empty;
    defer file.deinit(alloc);
    try file.appendSlice(alloc, sheet);
    for (0..64) |y| try file.appendSlice(alloc, &([_]u8{@intCast(y)} ++ @as([8]u8, @splat(1 << 3 | 7)) ++ [_]u8{0}));
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "sheet.kap", .data = file.items });
    const kap = try std.fmt.allocPrintSentinel(alloc, "{s}/sheet.kap", .{home}, 0);
    defer alloc.free(kap);
    const picture = try std.fmt.allocPrintSentinel(alloc, "{s}/sheet.pmtiles", .{home}, 0);
    defer alloc.free(picture);
    var baked: u32 = 0;
    var err: cc.tile57_error = undefined;
    const in = [_][*c]const u8{kap.ptr};
    const out = [_][*c]const u8{picture.ptr};
    try std.testing.expect(cc.tile57_bake_rasters(&in, &out, 1, 1, null, null, null, &baked, &err) == cc.TILE57_OK);
    try std.testing.expectEqual(@as(u32, 1), baked);

    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    l.apiLock();
    defer l.apiUnlock();
    try std.testing.expectEqual(.closed, askThere(l));
    try l.setAltStyle("{\"version\":8,\"sources\":{},\"layers\":[]}");
    try std.testing.expectEqual(.unread, askThere(l));
    try l.setAltStyle(null);
    try std.testing.expectEqual(.closed, askThere(l));
    try std.testing.expect(l.addRaster(picture));
    try std.testing.expectEqual(.unread, askThere(l));
}

fn expectAddedChart(refused: bool) !void {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(home);
    marks.test_support_dir = home;
    defer marks.test_support_dir = null;
    cachedir.setRoot(home);

    var paths: [2][:0]u8 = undefined;
    inline for (.{ "US5OR2XF", "US4TE3W0" }, &paths) |cell, *path| {
        try tmp.dir.writeFile(io, .{ .sub_path = cell ++ ".000", .data = @embedFile("cell_" ++ cell) });
        const from = try std.fmt.allocPrintSentinel(alloc, "{s}/" ++ cell ++ ".000", .{home}, 0);
        defer alloc.free(from);
        path.* = try std.fmt.allocPrintSentinel(alloc, "{s}/" ++ cell ++ ".pmtiles", .{home}, 0);
        var baked: u32 = 0;
        var err: cc.tile57_error = undefined;
        const in = [_][*c]const u8{from.ptr};
        const out = [_][*c]const u8{path.*.ptr};
        try std.testing.expect(cc.tile57_bake_files(&in, &out, 1, 1, null, null, null, &baked, &err) == cc.TILE57_OK);
        try std.testing.expectEqual(@as(u32, 1), baked);
    }
    defer for (paths) |p| alloc.free(p);
    if (refused) {
        const bytes = try tmp.dir.readFileAlloc(io, "US5OR2XF.pmtiles", alloc, .unlimited);
        defer alloc.free(bytes);
        const at = std.mem.indexOf(u8, bytes, "\"coverage\":") orelse return error.NoCoverage;
        @memcpy(bytes[at..][0..11], "\"coverXXX\":"[0..11]);
        try tmp.dir.writeFile(io, .{ .sub_path = "US5OR2XF.pmtiles", .data = bytes });
    }

    const side = 128;
    const Shot = [side * side * 4]u8;
    // The middle of each chart. The bounds of an archive are those of its tiles.
    const places = [2][2]f64{ .{ -123.8625, 45.6375 }, .{ 161.0212, 9.8235 } };
    // The zooms at which these charts fill a good part of a view.
    const from = 11;
    const Look = struct {
        /// The view at a place, when no tile and no build is left to wait for.
        fn still(l: *Lookout, at: [2]f64, z: usize, out: *Shot) !void {
            l.apiLock();
            l.pollCompose(true);
            l.setView(.{ .lon = at[0], .lat = at[1], .zoom = @floatFromInt(from + z) });
            l.apiUnlock();
            var idle: usize = 0;
            for (0..4000) |_| {
                l.apiLock();
                _ = l.frameStep();
                const drawn = (l.renderRgba(out) catch .nothing) == .drawn;
                idle = if (drawn and l.ct.idle()) idle + 1 else 0;
                l.apiUnlock();
                if (idle == 5) return;
                sleepMs(2);
            }
            return error.NeverStill;
        }

        /// How many pixels are clearly another color.
        fn unlike(a: *const Shot, b: *const Shot) usize {
            var n: usize = 0;
            var i: usize = 0;
            while (i < a.len) : (i += 4) {
                for (a[i..][0..3], b[i..][0..3]) |x, y| if (@max(x, y) - @min(x, y) > 32) {
                    n += 1;
                    break;
                };
            }
            return n;
        }
    };
    const l = Lookout.openCharts(std.heap.c_allocator, &.{paths[0]}, .{ .width = side, .height = side }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    const empty = try alloc.create([5]Shot);
    defer alloc.destroy(empty);
    const first = try alloc.create(Shot);
    defer alloc.destroy(first);
    const now = try alloc.create(Shot);
    defer alloc.destroy(now);

    // A person looks at the place of the next chart, and then at the first one.
    for (empty, 0..) |*shot, z| {
        try Look.still(l, places[1], z, shot);
        try Look.still(l, places[0], z, first);
        const drawn = Look.unlike(shot, first);
        if (drawn < side * side / 2) {
            std.debug.print("the first chart at zoom {d}: only {d} pixels\n", .{ from + z, drawn });
            return error.FirstChartDoesNotShow;
        }
    }
    // From Tess: the chart is on the screen, and nobody can look ahead in it.
    // From Cole: a chart that is hidden under a picture is still open, so the look goes on.
    if (plugins_on) {
        l.apiLock();
        l.setChartHidden(true);
        l.apiUnlock();
        try std.testing.expectEqual(if (refused) lookahead.Answer.unread else .given, askThere(l));
        l.apiLock();
        l.setChartHidden(false);
        l.apiUnlock();
    }
    l.apiLock();
    const added = l.chartsAdd(&.{paths[1]});
    l.apiUnlock();
    try std.testing.expectEqual(@as(usize, 1), added);

    // The compositor leaves a refused chart out, so that one goes now.
    if (!refused) {
        var worst: usize = 0;
        for (0..200) |_| {
            l.apiLock();
            _ = l.frameStep();
            const drawn = (l.renderRgba(now) catch .nothing) == .drawn;
            l.apiUnlock();
            sleepMs(5);
            if (drawn) worst = @max(worst, Look.unlike(first, now));
        }
        try std.testing.expect(worst < side * side / 50);
    }
    for (empty, 0..) |*shot, z| {
        try Look.still(l, places[1], z, now);
        const drawn = Look.unlike(shot, now);
        if (drawn < side * side / 4) {
            std.debug.print("the next chart at zoom {d}: only {d} pixels\n", .{ from + z, drawn });
            return error.NextChartDoesNotShow;
        }
    }
}

test "the plugins of LOOKOUT_PLUGINS load with no chart open" {
    if (!plugins_on) return error.SkipZigTest;
    const environ = @import("environ");
    // An empty folder is enough: the plugin layer is there once it was read.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path[0..]}, 0);
    environ.set("LOOKOUT_PLUGINS", dir.ptr);
    defer environ.unset("LOOKOUT_PLUGINS");
    marks.test_support_dir = dir;
    defer marks.test_support_dir = null;
    cachedir.setRoot(dir);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    try std.testing.expect(l.plugins != null);
}

test "the alarm for a save that fails comes again while it lasts" {
    if (!plugins_on) return error.SkipZigTest;
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path[0..]}, 0);
    marks.test_support_dir = dir;
    defer marks.test_support_dir = null;
    cachedir.setRoot(dir);
    const l = Lookout.openCharts(std.heap.c_allocator, &.{}, .{ .width = 64, .height = 64 }) catch |e| switch (e) {
        error.SurfaceFailed => return error.SkipZigTest,
        else => return e,
    };
    defer l.close();
    try l.loadPlugins(dir);
    const br = &l.plugins.?.br;
    l.markers.failed = true;
    defer l.markers.failed = false;
    l.watchSaves();
    try t.expectEqual(@as(usize, 1), br.alerts.items.len);
    try t.expect(br.ackAlert(br.alerts.items[0].id));
    l.watchSaves();
    try t.expect(br.alerts.items[0].acknowledged);
    l.save_told_ms -= Lookout.save_again_ms;
    l.watchSaves();
    try t.expectEqual(@as(usize, 1), br.alerts.items.len);
    try t.expect(!br.alerts.items[0].acknowledged);
}

test "a thread with the plugin broker's 512 KB stack starts" {
    // glibc places static TLS inside each thread's stack, and pthread_create
    // returns EINVAL when the stack cannot hold it. The broker's resolver,
    // HTTP and WebSocket threads have 512 KB. This test binary has tile57's
    // TLS, as the app does, and the test runner's own 256 KB signal stack.
    const Run = struct {
        fn run() void {}
    };
    const th = try std.Thread.spawn(.{ .stack_size = 512 * 1024 }, Run.run, .{});
    th.join();
}

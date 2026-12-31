//! The chart thread, the answers, and `lookout::chart`, with a stand-in for the
//! core. No GPU and no library of the core.

const std = @import("std");
const ztcl = @import("ztcl");
const c = @import("c.zig");
const answer = @import("answer.zig");
const chart = @import("chart.zig");
const command = @import("command.zig");
const way = @import("way.zig");
const testing = std.testing;

/// The list of sets and the work on them. A set is read at the second look,
/// and a chart of the work is ready at each look. `new` says what is in it.
/// A stand-in for the service of NOAA with two waters.
const Service = struct {
    held: bool = false,
    changes: bool = false,
    state: c.NoaaState = .{},
    get: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void = null,
    cancelled: ?*const fn (?*anyopaque, u64) callconv(.c) void = null,
    user: ?*anyopaque = null,
    order: [256]u8 = undefined,
    order_len: usize = 0,
    order_mu: std.Io.Mutex = .init,
    body: [16]u8 = undefined,
    body_len: usize = 0,
    ends: std.atomic.Value(u32) = .init(0),
    status: c_int = 0,
    check: c_int = 2,
    looks: c_int = 0,
    lacks: []const c.NoaaMissing = &.{},
    dues: u32 = 0,
    closed: u32 = 0,
    /// How often the loader asked for the rest of an old download.
    resumed: u32 = 0,

    /// Larger than a signed number of 64 bits.
    const id: u64 = 0xF000_0000_0000_0001;
    const waters = [2]c.NoaaRegion{
        .{ .id = "d5", .name = "Mid-Atlantic", .west = -78.5, .south = 33.8, .east = -73.4, .north = 40.6 },
        .{ .id = "d17", .name = "Alaska", .west = -169, .south = 51.5, .east = -130.5, .north = 71.4, .panel = 1 },
    };
    const api: c.NoaaApi = .{
        .open = open,
        .close = close,
        .set_http_provider = provider,
        .http_respond_chunk = respond,
        .http_respond_mark = marked,
        .changed = changed,
        .poll = poll,
        .refresh = refresh,
        .regions = regions,
        .cost = cost,
        .region_state = regionState,
        .apply = apply,
        .gives_back = givesBack,
        .origin_of = originOf,
        .outdated = outdated,
        .update_size = updateSize,
        .names = names,
        .withdrawn = withdrawn,
        .update = update,
        .@"resume" = goOn,
        .update_check = checkOf,
        .set_update_check = setCheck,
        .look = lookAt,
        .look_missing = lookMissing,
        .looks = looksOf,
        .set_looks = setLooks,
        .update_due = due,
        .cancel = stop,
    };
    var working: ?*Service = null;

    fn of(n: *c.Noaa) *Service {
        return @ptrCast(@alignCast(n));
    }
    fn open(_: ?*c.Store, _: ?*c.Sets) callconv(.c) ?*c.Noaa {
        return @ptrCast(working);
    }
    fn close(n: *c.Noaa) callconv(.c) void {
        of(n).closed += 1;
    }
    fn provider(n: *c.Noaa, get: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, cancelled: ?*const fn (?*anyopaque, u64) callconv(.c) void, _: ?*const fn (?*anyopaque) callconv(.c) void, user: ?*anyopaque) callconv(.c) void {
        const x = of(n);
        x.get = get;
        x.cancelled = cancelled;
        x.user = user;
    }
    fn respond(n: *c.Noaa, got: u64, bytes: ?[*]const u8, len: usize, status: c_int, done: c_int) callconv(.c) void {
        const x = of(n);
        if (got != id) return;
        if (len > 0) @memcpy(x.body[x.body_len..][0..len], bytes.?[0..len]);
        x.body_len += len;
        x.status = status;
        if (done != 0) _ = x.ends.fetchAdd(1, .release);
    }
    fn goOn(n: *c.Noaa, folder: [*:0]const u8) callconv(.c) void {
        if (of(n).get != null and std.mem.eql(u8, std.mem.span(folder), "/d/NOAA")) of(n).resumed += 1;
    }
    fn changed(n: *c.Noaa) callconv(.c) c_int {
        defer of(n).changes = false;
        return @intFromBool(of(n).changes);
    }
    fn poll(n: *c.Noaa, out: *c.NoaaState) callconv(.c) void {
        out.* = of(n).state;
    }
    fn refresh(n: *c.Noaa) callconv(.c) void {
        const x = of(n);
        x.state.phase = .reading;
        x.get.?(x.user, id, "https://charts.example/list.xml", 0);
    }
    fn regions(out: *?[*]const c.NoaaRegion) callconv(.c) usize {
        out.* = &waters;
        return waters.len;
    }
    fn cost(n: *c.Noaa, _: [*:0]const u8, charts: *u32, size: *u64, here: *u32, again: *u64) callconv(.c) c_int {
        if (of(n).state.have_catalog == 0) return 0;
        charts.* = 118;
        size.* = 96_000_000;
        here.* = 2;
        again.* = 7;
        return 1;
    }
    fn regionState(n: *c.Noaa, region: [*:0]const u8, out: *c.NoaaHeld) callconv(.c) c_int {
        const mine = std.mem.eql(u8, std.mem.span(region), "d5") and of(n).held;
        out.* = .{ .cells = 118, .held = if (mine) 118 else 0, .recorded = @intFromBool(mine), .newer = if (mine) 3 else 0, .same_at = if (mine) 0 else 1_700_000_000 };
        return 1;
    }
    fn did(n: *c.Noaa, comptime fmt: []const u8, args: anytype) void {
        const x = of(n);
        x.order_mu.lockUncancelable(testing.io);
        defer x.order_mu.unlock(testing.io);
        x.order_len = (std.fmt.bufPrint(&x.order, fmt, args) catch unreachable).len;
    }
    /// For a test that waits: the service writes the order on its own thread.
    fn ordered(x: *@This(), want: []const u8) bool {
        x.order_mu.lockUncancelable(testing.io);
        defer x.order_mu.unlock(testing.io);
        return std.mem.eql(u8, want, x.order[0..x.order_len]);
    }
    fn ended(x: *@This(), want: []const u8) bool {
        x.order_mu.lockUncancelable(testing.io);
        defer x.order_mu.unlock(testing.io);
        return std.mem.endsWith(u8, x.order[0..x.order_len], want);
    }
    fn apply(n: *c.Noaa, ids: [*:0]const u8, folder: [*:0]const u8, again: c_int) callconv(.c) u32 {
        did(n, "apply {s} {s} {d}", .{ ids, folder, again });
        of(n).state.outcome = .running;
        return 0;
    }
    fn givesBack(_: *c.Noaa, _: [*:0]const u8, out: ?[*]c.Text, _: usize) callconv(.c) usize {
        out.?[0] = "d17";
        return 1;
    }
    /// One chart of the signed list, one that the app loaded without it, one of a person,
    /// and nothing at each other path.
    fn originOf(_: *c.Noaa, path: [*:0]const u8, out: *c.NoaaOrigin) callconv(.c) c_int {
        const p = std.mem.span(path);
        const kind = std.mem.findScalar(u8, "lap", p[p.len - 1]) orelse return 0;
        out.* = .{ .edition = 28, .update = 4, .managed = @intFromBool(kind < 2) };
        @memcpy(out.name[0..8], "US5MD1MC");
        if (kind == 0) out.* = .{ .name = out.name, .edition = 28, .update = 4, .managed = 1, .checked = 1, .checked_at = 1767000000, .hash = @splat(0xab), .newer = 3, .scale = 12000, .loaded_at = 1767000000 };
        if (kind == 0) {
            @memcpy(out.title[0..16], "Annapolis Harbor");
            @memcpy(out.issued[0..8], "20251114");
        }
        return 1;
    }
    fn updateSize(_: *c.Noaa) callconv(.c) u64 {
        return 2_000_000;
    }
    fn names(_: *c.Noaa, of_what: c.NoaaNames, region: [*:0]const u8, out: ?[*]c.NoaaName, cap: usize) callconv(.c) usize {
        const name = switch (of_what) {
            .behind => "US5MD1MC",
            .absent => if (std.mem.eql(u8, std.mem.span(region), "d5")) "US5MD1ND" else return 0,
            .unloaded, .cancelled => return 0,
        };
        if (cap > 0) @memcpy(out.?[0].text[0..name.len], name);
        return 1;
    }
    fn outdated(_: *c.Noaa) callconv(.c) u32 {
        return 3;
    }
    fn withdrawn(_: *c.Noaa) callconv(.c) u32 {
        return 2;
    }
    fn update(n: *c.Noaa, folder: [*:0]const u8) callconv(.c) void {
        did(n, "update {s}", .{folder});
    }
    fn checkOf(n: *c.Noaa) callconv(.c) c_int {
        return of(n).check;
    }
    fn setCheck(n: *c.Noaa, cadence: c_int) callconv(.c) void {
        of(n).check = cadence;
    }
    fn lookAt(n: *c.Noaa, box: ?*const c.NoaaBox, zoom: f64, _: [*:0]const u8) callconv(.c) void {
        const b = box orelse return did(n, "look off", .{});
        did(n, "look {d:.2} {d:.2} {d:.2} {d:.2} at {d:.1}", .{ b.west, b.south, b.east, b.north, zoom });
    }
    fn lookMissing(n: *c.Noaa, out: ?[*]c.NoaaMissing, cap: usize) callconv(.c) usize {
        const k = @min(of(n).lacks.len, cap);
        @memcpy(out.?[0..k], of(n).lacks[0..k]);
        return of(n).lacks.len;
    }
    fn looksOf(n: *c.Noaa) callconv(.c) c_int {
        return of(n).looks;
    }
    fn setLooks(n: *c.Noaa, on: c_int) callconv(.c) void {
        of(n).looks = on;
    }
    fn marked(n: *c.Noaa, _: u64, mark: [*:0]const u8) callconv(.c) void {
        did(n, "mark {s}", .{mark});
    }
    fn due(n: *c.Noaa) callconv(.c) c_int {
        of(n).dues += 1;
        return 0;
    }
    fn stop(n: *c.Noaa) callconv(.c) void {
        const x = of(n);
        did(n, "stop", .{});
        x.cancelled.?(x.user, id);
        x.state.outcome = .stopped;
    }
};

const Sets = struct {
    set: c.Set = .{ .path = null },
    path: [128:0]u8 = @splat(0),
    list: [1]*const c.Set = undefined,
    here: bool = false,
    reads: u32 = 0,
    file: c.File = .{ .path = "/a/US5.000", .name = "US5.000", .kind = .source },
    files: [1]*const c.File = undefined,
    baking: bool = false,
    cancelled: bool = false,
    from_files: bool = false,
    looks: u32 = 0,
    freed: u32 = 0,
    noted: u32 = 0,
    closed: u32 = 0,
    out: [256:0]u8 = @splat(0),
    orders: [4][160:0]u8 = @splat(@splat(0)),
    order_ptrs: [4]c.Text = @splat(null),
    order_count: usize = 0,
    /// The library that has these sets, and true when it named the folder as read with no
    /// charts beside it
    beside: ?*const @import("library.zig").Library = null,
    early: bool = false,

    fn of(p: anytype) *Sets {
        return @ptrCast(@alignCast(@constCast(p)));
    }

    const api: c.LibraryApi = .{
        .open = open,
        .close = close,
        .changed = changed,
        .all = all,
        .files = allFiles,
        .to_prepare = toPrepare,
        .note_bake = note,
        .add = add,
        .rescan = rescan,
        .remove = remove,
        .set_on = turn,
        .set_from_files = fromFiles,
        .compose = compose,
        .compose_boxes = composeBoxes,
        .bake_start = start,
        .bake_cancel = cancel,
        .bake_poll = poll,
        .bake_free = free,
        .order = order,
        .output_path = outputPath,
        .prepared_name = name,
        .trash_prefix = prefix,
        .sweep = sweep,
        .band_name = band,
        .list = list_,
        .set_list = setList,
        .flush = flush,
    };

    /// The settings file has the one key of the orders.
    fn list_(s: *c.Store, _: [*:0]const u8, _: [*:0]const u8, n: *usize) callconv(.c) ?[*]const c.Text {
        const x = of(s);
        n.* = x.order_count;
        for (0..x.order_count) |i| x.order_ptrs[i] = &x.orders[i];
        return &x.order_ptrs;
    }
    fn setList(s: *c.Store, _: [*:0]const u8, _: [*:0]const u8, items: [*]const [*:0]const u8, n: usize) callconv(.c) void {
        const x = of(s);
        x.order_count = n;
        for (0..n) |i| {
            const p = std.mem.span(items[i]);
            @memcpy(x.orders[i][0 .. p.len + 1], p[0 .. p.len + 1]);
        }
    }
    fn flush(_: *c.Store) callconv(.c) void {}

    fn prefix() callconv(.c) [*:0]const u8 {
        return ".removing-";
    }
    fn sweep(_: [*:0]const u8) callconv(.c) usize {
        return 0;
    }
    fn band(b: c_int) callconv(.c) c.Text {
        return if (b == 5) "Harbor" else "Other";
    }

    fn open(s: *c.Store, _: [*:0]const u8) callconv(.c) ?*c.Sets {
        return @ptrCast(s);
    }
    fn close(s: *c.Sets) callconv(.c) void {
        of(s).closed += 1;
    }
    fn changed(s: *c.Sets) callconv(.c) c_int {
        const x = of(s);
        if (!x.here or x.set.scanned != 0) return 0;
        x.reads += 1;
        if (x.reads % 2 == 1) return 0;
        x.set.scanned = 1;
        if (x.beside != null) x.set.charts = 1;
        return 1;
    }
    fn all(s: *c.Sets, n: *usize) callconv(.c) c.List(c.Set) {
        const x = of(s);
        x.list[0] = &x.set;
        n.* = @intFromBool(x.here);
        return &x.list;
    }
    fn toPrepare(s: *c.Sets, _: [*:0]const u8, n: *usize) callconv(.c) c.List(c.File) {
        const x = of(s);
        x.files[0] = &x.file;
        n.* = x.set.to_prepare;
        return &x.files;
    }
    /// A set with "pictures" in its name has two pictures of one water.
    fn allFiles(s: *c.Sets, _: [*:0]const u8, n: *usize) callconv(.c) c.List(c.File) {
        const files = struct {
            const two = [_]c.File{ .{ .path = "/p/Bing.mbtiles", .name = "Bing", .kind = .raster }, .{ .path = "/p/Esri.mbtiles", .name = "Esri", .kind = .raster } };
            const list = [_]*const c.File{ &two[0], &two[1] };
        };
        const x = of(s);
        n.* = if (std.mem.find(u8, &x.path, "pictures") != null and x.set.scanned != 0) 2 else 0;
        return &files.list;
    }
    fn note(s: *c.Sets, _: [*:0]const u8, _: *const c.Bake) callconv(.c) c_int {
        of(s).noted += 1;
        return 1;
    }
    /// The name of the path says what is in it.
    fn add(s: *c.Sets, path: [*:0]const u8) callconv(.c) c_int {
        const x = of(s);
        const p = std.mem.span(path);
        if (x.here and std.mem.eql(u8, p, std.mem.span(x.set.path.?))) return 0;
        x.path = @splat(0);
        @memcpy(x.path[0 .. p.len + 1], p[0 .. p.len + 1]);
        x.here = true;
        x.set = .{ .path = &x.path, .title = "NOAA", .to_prepare = if (std.mem.find(u8, p, "empty") != null) 0 else 1 };
        x.cancelled = false;
        return 1;
    }
    fn rescan(s: *c.Sets, _: [*:0]const u8) callconv(.c) c_int {
        of(s).set.scanned = 0;
        return @intFromBool(of(s).here);
    }
    fn remove(s: *c.Sets, path: [*:0]const u8) callconv(.c) c_int {
        const x = of(s);
        // The chart thread can have added another set by now, and that one stays.
        if (!x.here or !std.mem.eql(u8, std.mem.span(path), std.mem.span(x.set.path.?))) return 0;
        x.here = false;
        return 1;
    }
    fn turn(s: *c.Sets, _: [*:0]const u8, on: c_int) callconv(.c) c_int {
        of(s).set.on = on;
        return 1;
    }
    fn fromFiles(s: *c.Sets, on: c_int) callconv(.c) void {
        of(s).from_files = on != 0;
    }
    fn compose(s: *c.Sets, n: *usize) callconv(.c) ?[*]const c.Text {
        const one = struct {
            const list = [_]c.Text{"/p/US5.pmtiles"};
        };
        const x = of(s);
        // The list of the sets that the app has now
        if (x.beside) |l| for (l.sets_list.list) |set| for (set.dict) |f| {
            if (std.mem.eql(u8, f[0], "read") and f[1].int == 1 and l.paths_list.list.len == 0) x.early = true;
        };
        n.* = x.set.charts;
        return &one.list;
    }
    fn composeBoxes(s: *c.Sets, n: *usize) callconv(.c) ?[*]const [4]f64 {
        const one = [_][4]f64{.{ -76.5, 38.9, -76.4, 39.0 }};
        n.* = of(s).set.charts;
        return &one;
    }
    var working: ?*Sets = null;
    fn start(_: [*:0]const u8, _: [*]const [*:0]const u8, outs: [*]const [*:0]const u8, cells: usize, sheets: usize, lifts: usize, archive: c_int) callconv(.c) ?*c.Bake {
        const x = working.?;
        if (cells != 1 or sheets != 0 or lifts != 0 or archive != 0) return null;
        const o = std.mem.span(outs[0]);
        @memcpy(x.out[0 .. o.len + 1], o[0 .. o.len + 1]);
        x.looks = 0;
        x.baking = true;
        return @ptrCast(x);
    }
    fn cancel(b: *c.Bake) callconv(.c) void {
        of(b).cancelled = true;
    }
    fn poll(b: *const c.Bake, p: *c.Progress) callconv(.c) void {
        const x = of(b);
        x.looks += 1;
        const long = std.mem.find(u8, &x.path, "long") != null;
        const bad = std.mem.find(u8, &x.path, "bad") != null;
        p.* = .{ .total = 1, .running = @intFromBool(!x.cancelled and (long or x.looks < 3)) };
        if (p.running != 0 or x.cancelled) return;
        p.done = 1;
        if (bad) return;
        p.baked = 1;
        x.set.charts = 1;
        x.set.band_count[4] = 1;
        x.set.to_prepare = 0;
    }
    fn free(b: *c.Bake) callconv(.c) void {
        of(b).baking = false;
        of(b).freed += 1;
    }
    fn order(_: [*]c.BakeItem, _: usize) callconv(.c) void {}
    fn outputPath(dir: [*:0]const u8, _: [*:0]const u8, _: *const c.BakeItem, out: [*]u8, cap: usize) callconv(.c) usize {
        return (std.fmt.bufPrint(out[0..cap], "{s}/US5/US5.pmtiles", .{dir}) catch return 0).len;
    }
    fn name(_: [*:0]const u8, out: [*]u8, _: usize) callconv(.c) usize {
        @memcpy(out[0..3], "set");
        return 3;
    }
};

/// A core with a camera of numbers only. A point is 0.001 degrees.
const Core = struct {
    view: c.View = .{},
    follow: c_int = 0,
    courseup: c_int = 0,
    foot: f32 = -1,
    dirty: bool = true,
    density: f32 = 1,
    /// What the chart says is not ready
    waits: usize = 0,
    better: c.Better = undefined,
    betters: usize = 0,
    wait: c.Area = undefined,
    withdrawn: bool = false,
    refuses: bool = false,
    waiting: u32 = 0,
    later: usize = 0,
    /// The colors of the picture, or -1 for those of the settings
    shown: c_int = -1,
    w: u32 = 0,
    pans: u32 = 0,
    frames: u32 = 0,
    adds: u32 = 0,
    closed: u32 = 0,
    zoom_at: [2]f32 = .{ 0, 0 },
    eased: bool = false,
    on_symbol: bool = false,
    glided: c.View = .{},
    glide: f64 = 0,
    paths: usize = 0,
    charts: u32 = 0,
    wake: ?c.WakeFn = null,
    user: ?*anyopaque = null,
    fix: c_int = 0,
    /// The state of the position: 0 none, 1 lost, 2 live
    own: c_int = 0,
    speed: f64 = 0,
    alerts_seq: u64 = 0,
    /// The events that a connection of a plugin still has
    guest_events: usize = 0,
    ship_seq: u64 = 1,
    drawn_buf: [80]u8 = undefined,
    drawn: usize = 0,
    alert: c.Alert = .{ .id = 3, .plugin = "ais", .title = "CPA", .body = "ANNE: {", .severity = .alarm, .acknowledged = 0, .raised = 5999, .ended = 0 },
    alert_list: [1]*const c.Alert = undefined,
    alert_count: usize = 1,
    plugins: u32 = 0,
    /// How many plugins were there when a saved setting came.
    saved_at: ?u32 = null,
    /// The last JSON that `config_set` got, and how often.
    config: [512:0]u8 = @splat(0),
    configs: u32 = 0,
    /// The last file or id that went to `install`, `uninstall`, or `grant`.
    plugin_word: [64:0]u8 = @splat(0),
    grants: u32 = 0,
    /// The settings file: one key.
    saved: [512:0]u8 = @splat(0),
    bar: [200:0]u8 = @splat(0),
    favorites: [4000:0]u8 = @splat(0),
    kept: bool = false,
    /// The place of the vessel of the alert, when it is not beside the view
    vessel: ?[2]f64 = null,
    /// The place of a live boat, when it does not go with the view
    boat_at: ?[2]f64 = null,
    flushed: u32 = 0,
    /// The boat of `lookout_set_boat`
    needs: [3]f64 = .{ 0, 0, 0 },
    /// The damaged settings file that the store set aside
    aside: c.Text = null,
    by_hand: bool = false,
    /// The text of the boat in the settings file
    boat: [64:0]u8 = @splat(0),
    mariner: c.Mariner = .{ .device_scale = 3, .rest = @splat(7) },
    /// The settings in the file
    stored: ?c.Mariner = null,
    /// The pictures: one file is one layer, and all lie over one water.
    layers: [2]Layer = undefined,
    layer_count: u32 = 0,
    alone: c_int = 0,
    /// The settings of the pictures in the file. They stay when the chart ends.
    hidden: [2][8:0]u8 = undefined,
    hidden_list: [2]c.Text = undefined,
    hidden_count: usize = 0,
    alone_saved: c_int = 0,
    full_saved: c_int = 0,
    mark: c.Marker = .{},
    /// The reads that nobody freed.
    open_reads: i32 = 0,
    /// An open and the draw of a frame wait while it is set.
    hold: std.atomic.Value(bool) = .init(false),
    /// The computer has no driver for its graphics, so nothing opens.
    blind: bool = false,
    drawing: std.atomic.Value(bool) = .init(false),
    /// The question about the water waits while it is set.
    think: std.atomic.Value(bool) = .init(false),
    thinking: std.atomic.Value(bool) = .init(false),
    /// The chart closed while a question read it.
    torn: bool = false,

    const Layer = struct { path: [32:0]u8, on: bool = true, shown: bool };

    fn of(h: *c.Handle) *Core {
        return @ptrCast(@alignCast(h));
    }

    const api: c.Api = .{
        .close = close,
        .resize = resize,
        .set_pixel_density = setDensity,
        .frame_next = frameNext,
        .frame_kick = kick,
        .get_view = getView,
        .set_view = setView,
        .glide_from = glideFrom,
        .default_view = defaultView,
        .fit_chart = fitChart,
        .fit_all = fitAll,
        .scale_denominator = scale,
        .overscale = one,
        .finer_zoom = finerZoom,
        .withdrawn = isWithdrawn,
        .scheme_shown = schemeShown,
        .atlas_cache_ready = symbolsReady,
        .online_cache_dir = onlineFolder,
        .s52_color = s52Color,
        .zoom_delta_for_scale = delta,
        .pan_logical = pan,
        .fling_start = fling,
        .zoom_at_logical = zoomAt,
        .zoom_about_logical = zoomAbout,
        .zoom_on_symbol = zoomOn,
        .rotate_drag_logical = rotate,
        .reset_rotation = northup,
        .screen_to_geo = toGeo,
        .spot_at = spotAt,
        .spot_at_logical = spotAtPoint,
        .water_at_spot = waterAt,
        .geo_to_screen = toScreen,
        .follow_set = followSet,
        .follow_active = followActive,
        .follow_foot = followFoot,
        .course_up_set = courseupSet,
        .course_up_active = courseupActive,
        .own_ship = ownShip,
        .fmt_position = fmtFull,
        .fmt_position_compact = fmtShort,
        .fmt_scale = fmtScale,
        .band_name = bandName,
        .parse_position = parsePosition,
        .parse_scale = parseScale,
        .get_mariner = getMariner,
        .set_mariner = setMariner,
        .set_boat = setBoat,
        .mariner_defaults = marinerDefaults,
        .depth_plan = depthPlan,
        .depth_preview = depthPreview,
        .set_fallback_font = setFont,
        .font_covers = fontCovers,
        .label_font_covers = labelCovers,
        .chart_languages = chartLanguages,
        .memory_warning = kick,
        .set_wake = setWake,
        .charts_count = count,
        .charts_add = addCharts,
        .charts_add_behind = addBehind,
        .chart_outdated = isOutdated,
        .charts_refused = refusals,
        .charts_sooner = sooner,
        .charts_loading = loading,
        .charts_waiting = stillOpen,
        .chart_refused = refusal,
        .chart_lacking = lacks,
        .chart_faults = faults,
        .boat_value = boatValue,
        .picks_at_spot = picksAt,
        .picks_free = picksFree,
        .picks_all = picksAll,
        .pick_notes = pickNotes,
        .pick_rows = pickRows,
        .pick_source = pickRows,
        .aux_file = auxFile,
        .marker_add = markerAdd,
        .marker_count = markerCount,
        .marker_get = markerGet,
        .marker_by_id = markerById,
        .marker_at = markerAt,
        .marker_rename = markerRename,
        .marker_remove = markerRemove,
        .set_waiting = setWaiting,
        .set_better = setBetter,
        .overlay_hit = overlayHit,
        .overlay_info = overlayInfo,
        .overlay_draw = overlayDraw,
        .guest_open = guestOpen,
        .guest_close = guestClose,
        .guest_call = guestCall,
        .guest_next = guestNext,
        .ships = ships,
        .overlay_clear = overlayClear,
        .alerts_read = alertsRead,
        .alerts_free = alertsFree,
        .alerts_seq = alertsSeq,
        .alerts_all = alertsAll,
        .set_http_provider = Net.provider,
        .http_respond_chunk = Net.respond,
        .chart_link_add = Net.add,
        .chart_link_select = Net.select,
        .chart_link_refresh = Net.refresh,
        .chart_link_remove = Net.remove,
        .chart_link_picture = Net.picture,
        .chart_link_pictures_cancel = Net.rest,
        .chart_links_changed = Net.changed,
        .links_read = Net.read,
        .links_free = Net.free,
        .links_state = Net.state,
        .links_all = Net.all,
        .alert_ack = alertAck,
        .alert_place = alertPlace,
        .plugins_load = pluginsLoad,
        .plugins_load_installed = pluginsInstalled,
        .plugin_inspect = pluginInspect,
        .plugin_install = pluginInstall,
        .plugin_uninstall = pluginUninstall,
        .open_file = openFile,
        .plugin_grant = pluginGrant,
        .plugin_rights = pluginRights,
        .right_allows = rightAllows,
        .setting_services = settingServices,
        .service_values = serviceValues,
        .plugins_read = pluginsRead,
        .plugins_free = pluginsFree,
        .plugins_all = pluginsAll,
        .plugins_find = pluginsFind,
        .plugin_settings = pluginSettings,
        .setting_fields = settingFields,
        .setting_items = settingItems,
        .item_values = itemValues,
        .config_get = configGet,
        .config_set = configSet,
        .config_saved = configSaved,
        .store_keys = storeKeys,
        .store_text = storeText,
        .store_list = storeList,
        .store_set_list = storeSetList,
        .store_flag = storeFlag,
        .store_set_flag = storeSetFlag,
        .raster_add = layerAdd,
        .raster_set_count = layerCount,
        .raster_set_name = layerName,
        .raster_set_name_for = nameOf,
        .raster_set_in_view = layerHere,
        .raster_active_index = layerActive,
        .raster_select = layerSelect,
        .raster_cycle = layerNext,
        .raster_shown = layerShown,
        .raster_set_shown = layerShow,
        .raster_set_enabled = layerOn,
        .chart_hidden = isAlone,
        .set_chart_hidden = setAlone,
        .set_store = setStore,
        .store_set_text = storeSetText,
        .store_flush = storeFlush,
        .store_aside = storeAside,
        .store_read_mariner = readMariner,
        .store_write_mariner = writeMariner,
    };

    // One plugin with a number, a toggle, and a list of servers.
    const signalk: c.Plugin = .{ .id = "signalk", .name = "Signal K", .version = "1.0", .status = "{\"state\":\"running\",\"detail\":\"1 of 1 [exit]\",\"items\":[{\"id\":\"a\",\"state\":\"connected\",\"detail\":\"\"}]}", .origin = 0, .live = 1 };
    const plugin_list = [_]*const c.Plugin{&signalk};
    const limit: c.Setting = .{ .key = "limit", .label = "Limit", .kind = .number, .section = 5, .unit = "m", .min = 10, .max = 900, .default_number = 50, .value = 92.5 };
    const alarm: c.Setting = .{ .key = "alarm", .label = "Alarm", .kind = .toggle, .section = 99, .default_number = 1, .value = 0 };
    const servers: c.Setting = .{ .key = "servers", .label = "Servers", .kind = .list, .section = 6, .max_items = 2, .add_label = "Add", .switch_key = "on" };
    const setting_list = [_]*const c.Setting{ &limit, &alarm, &servers };
    const host: c.Setting = .{ .key = "host", .label = "Address", .kind = .text, .max_text = 20 };
    const port: c.Setting = .{ .key = "port", .label = "Port", .kind = .number, .min = 1, .max = 65535, .default_number = 8375 };
    const enabled: c.Setting = .{ .key = "on", .label = "On", .kind = .toggle, .default_number = 1 };
    const field_list = [_]*const c.Setting{ &host, &port, &enabled };
    const server: c.Item = .{ .id = "a" };
    const item_list = [_]*const c.Item{&server};
    const value_list = [_]*const c.ItemValue{
        &.{ .key = "host", .kind = .text, .number = 0, .text = "my {boat" },
        &.{ .key = "port", .kind = .number, .number = 3000, .text = null },
        &.{ .key = "on", .kind = .toggle, .number = 1, .text = null },
    };

    const right_list = [_]*const c.Right{
        &.{ .name = "ais.read", .sentence = "Read AIS traffic.", .granted = 1 },
        &.{ .name = "net.http", .sentence = "Read from noaa.gov.", .granted = 0 },
    };
    const servers_of = [_]c.Text{"noaa.gov"};
    const service_list = [_]*const c.Service{&.{ .type = "_boat._tcp" }};

    fn pluginsInstalled(h: *c.Handle) callconv(.c) c_int {
        of(h).plugins += 10;
        return 0;
    }
    fn pluginInspect(_: *c.Handle, path: [*:0]const u8, n: *usize) callconv(.c) ?[*]const u8 {
        const p = std.mem.span(path);
        const json = if (std.mem.eql(u8, p, "bad")) "{\"error\":\"The file has no manifest.\"}" else if (std.mem.eql(u8, p, "new"))
            "{\"id\":\"wind\",\"name\":\"Wind [exit]\",\"version\":\"1.0\",\"sentences\":[\"Draw on the chart.\"]}"
        else
            "{\"id\":\"signalk\",\"name\":\"Signal K\",\"version\":\"0.9\",\"sentences\":[],\"installed\":{\"version\":\"1.0\",\"origin\":\"installed\",\"adds\":[\"Read AIS traffic.\"],\"off\":[\"Draw on the chart.\"],\"drops\":[],\"downgrade\":true}}";
        n.* = json.len;
        return json.ptr;
    }
    fn say(h: *c.Handle, word: [*:0]const u8) void {
        const t = std.mem.span(word);
        @memcpy(of(h).plugin_word[0 .. t.len + 1], t[0 .. t.len + 1]);
    }
    fn pluginInstall(h: *c.Handle, path: [*:0]const u8) callconv(.c) c.Text {
        if (std.mem.eql(u8, std.mem.span(path), "old")) return "No room on the disk.";
        say(h, path);
        return null;
    }
    fn pluginUninstall(h: *c.Handle, id: [*:0]const u8) callconv(.c) c_int {
        if (std.mem.eql(u8, std.mem.span(id), "signalk")) return -1;
        say(h, id);
        return 0;
    }
    fn openFile(_: *c.Handle, path: [*:0]const u8) callconv(.c) c_int {
        const p = std.mem.span(path);
        return if (std.mem.endsWith(u8, p, ".grib2")) 1 else if (std.mem.endsWith(u8, p, ".two")) -1 else 0;
    }
    fn pluginGrant(h: *c.Handle, id: [*:0]const u8, right: [*:0]const u8, on: c_int) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(id), "signalk")) return -1;
        say(h, right);
        of(h).grants += if (on == 1) 1 else 100;
        return 0;
    }
    fn pluginRights(_: *const c.Plugin, n: *usize) callconv(.c) c.List(c.Right) {
        n.* = right_list.len;
        return &right_list;
    }
    fn rightAllows(r: *const c.Right, n: *usize) callconv(.c) ?[*]const c.Text {
        n.* = if (r.granted == 1) 0 else 1;
        return if (r.granted == 1) null else &servers_of;
    }
    fn settingServices(_: *const c.Setting, n: *usize) callconv(.c) c.List(c.Service) {
        n.* = 1;
        return &service_list;
    }
    fn serviceValues(_: *const c.Service, n: *usize) callconv(.c) c.List(c.ItemValue) {
        n.* = 1;
        return value_list[1..].ptr;
    }

    fn pluginsRead(h: *c.Handle) callconv(.c) ?*c.Plugins {
        of(h).open_reads += 1;
        return @ptrCast(h);
    }
    fn pluginsFree(p: *c.Plugins) callconv(.c) void {
        of(@ptrCast(p)).open_reads -= 1;
    }
    fn pluginsAll(_: *const c.Plugins, n: *usize) callconv(.c) c.List(c.Plugin) {
        n.* = plugin_list.len;
        return &plugin_list;
    }
    fn pluginsFind(_: *const c.Plugins, id: [*:0]const u8) callconv(.c) ?*const c.Plugin {
        return if (std.mem.eql(u8, std.mem.span(id), "signalk")) &signalk else null;
    }
    fn pluginSettings(_: *const c.Plugin, n: *usize) callconv(.c) c.List(c.Setting) {
        n.* = setting_list.len;
        return &setting_list;
    }
    fn settingFields(_: *const c.Setting, n: *usize) callconv(.c) c.List(c.Setting) {
        n.* = field_list.len;
        return &field_list;
    }
    fn settingItems(_: *const c.Setting, n: *usize) callconv(.c) c.List(c.Item) {
        n.* = item_list.len;
        return &item_list;
    }
    fn itemValues(_: *const c.Item, n: *usize) callconv(.c) c.List(c.ItemValue) {
        n.* = value_list.len;
        return &value_list;
    }
    fn configGet(h: *c.Handle, _: [*:0]const u8, n: *usize) callconv(.c) ?[*]const u8 {
        n.* = std.mem.span(@as([*:0]const u8, &of(h).config)).len;
        return &of(h).config;
    }
    fn configSet(h: *c.Handle, id: [*:0]const u8, json: [*:0]const u8) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(id), "signalk")) return -1;
        const text = std.mem.span(json);
        @memcpy(of(h).config[0..text.len], text);
        of(h).config[text.len] = 0;
        of(h).configs += 1;
        return 0;
    }
    fn configSaved(h: *c.Handle, id: [*:0]const u8, json: [*:0]const u8) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(id), "signalk")) return 0;
        const text = std.mem.span(json);
        @memcpy(of(h).config[0 .. text.len + 1], text[0 .. text.len + 1]);
        of(h).saved_at = @intCast(of(h).plugins);
        return 0;
    }
    fn storeKeys(s: *c.Store, _: [*:0]const u8, n: *usize) callconv(.c) ?[*]const c.Text {
        const keys = struct {
            const all = [_]c.Text{ "signalk", "gone" };
        };
        n.* = if (of(@ptrCast(s)).saved[0] == 0) 0 else keys.all.len;
        return &keys.all;
    }
    fn storeText(s: *c.Store, group: [*:0]const u8, key: [*:0]const u8) callconv(.c) c.Text {
        if (std.mem.eql(u8, std.mem.span(key), "bar")) return &of(@ptrCast(s)).bar;
        if (std.mem.eql(u8, std.mem.span(key), "favorites")) return &of(@ptrCast(s)).favorites;
        if (std.mem.eql(u8, std.mem.span(key), "by")) return if (of(@ptrCast(s)).by_hand) "hand" else "boat";
        if (std.mem.eql(u8, std.mem.span(group), "depths")) return if (of(@ptrCast(s)).boat[0] == 0) null else &of(@ptrCast(s)).boat;
        return &of(@ptrCast(s)).saved;
    }
    fn storeSetText(s: *c.Store, group: [*:0]const u8, key: [*:0]const u8, text: [*:0]const u8) callconv(.c) void {
        const t = std.mem.span(text);
        if (std.mem.eql(u8, std.mem.span(key), "bar")) {
            @memcpy(of(@ptrCast(s)).bar[0 .. t.len + 1], t[0 .. t.len + 1]);
            return;
        }
        if (std.mem.eql(u8, std.mem.span(key), "favorites")) {
            @memcpy(of(@ptrCast(s)).favorites[0 .. t.len + 1], t[0 .. t.len + 1]);
            return;
        }
        if (std.mem.eql(u8, std.mem.span(key), "by")) {
            of(@ptrCast(s)).by_hand = std.mem.eql(u8, t, "hand");
            return;
        }
        if (std.mem.eql(u8, std.mem.span(group), "depths")) @memcpy(of(@ptrCast(s)).boat[0 .. t.len + 1], t[0 .. t.len + 1]);
        if (!std.mem.eql(u8, std.mem.span(group), "plugins.v1")) return;
        @memcpy(of(@ptrCast(s)).saved[0 .. t.len + 1], t[0 .. t.len + 1]);
    }
    fn setStore(h: *c.Handle, s: ?*c.Store) callconv(.c) void {
        of(h).kept = s != null;
    }
    fn storeFlush(s: *c.Store) callconv(.c) void {
        of(@ptrCast(s)).flushed += 1;
    }
    fn storeAside(s: *const c.Store) callconv(.c) c.Text {
        return of(@ptrCast(@constCast(s))).aside;
    }

    fn storeList(s: *c.Store, _: [*:0]const u8, _: [*:0]const u8, n: *usize) callconv(.c) ?[*]const c.Text {
        const x = of(@ptrCast(s));
        for (&x.hidden, &x.hidden_list) |*t, *o| o.* = t;
        n.* = x.hidden_count;
        return &x.hidden_list;
    }
    fn storeSetList(s: *c.Store, _: [*:0]const u8, _: [*:0]const u8, items: [*]const [*:0]const u8, n: usize) callconv(.c) void {
        const x = of(@ptrCast(s));
        x.hidden_count = n;
        for (items[0..n], x.hidden[0..n]) |t, *o| {
            const text = std.mem.span(t);
            @memcpy(o[0 .. text.len + 1], text[0 .. text.len + 1]);
        }
    }
    fn storeFlag(s: *c.Store, _: [*:0]const u8, key: [*:0]const u8, _: c_int) callconv(.c) c_int {
        const x = of(@ptrCast(s));
        return if (std.mem.eql(u8, std.mem.span(key), "full")) x.full_saved else x.alone_saved;
    }
    fn storeSetFlag(s: *c.Store, _: [*:0]const u8, key: [*:0]const u8, on: c_int) callconv(.c) void {
        const x = of(@ptrCast(s));
        if (std.mem.eql(u8, std.mem.span(key), "full")) x.full_saved = on else x.alone_saved = on;
    }

    fn layerAdd(h: *c.Handle, path: [*:0]const u8) callconv(.c) c_int {
        const x = of(h);
        const p = std.mem.span(path);
        const l = &x.layers[x.layer_count];
        l.* = .{ .path = undefined, .shown = layerActive(h) < 0 };
        @memcpy(l.path[0 .. p.len + 1], p[0 .. p.len + 1]);
        x.layer_count += 1;
        return 1;
    }
    fn layerCount(h: *c.Handle) callconv(.c) u32 {
        return of(h).layer_count;
    }
    fn layerName(h: *c.Handle, i: u32, n: *usize) callconv(.c) ?[*]const u8 {
        return nameOf(&of(h).layers[i].path, n);
    }
    fn nameOf(path: [*:0]const u8, n: *usize) callconv(.c) ?[*]const u8 {
        const name = std.fs.path.stem(std.mem.span(path));
        n.* = name.len;
        return name.ptr;
    }
    fn layerHere(h: *c.Handle, i: u32) callconv(.c) c_int {
        return @intFromBool(of(h).layers[i].on);
    }
    fn layerActive(h: *c.Handle) callconv(.c) i32 {
        for (of(h).layers[0..of(h).layer_count], 0..) |l, i| if (l.shown) return @intCast(i);
        return -1;
    }
    fn layerSelect(h: *c.Handle, i: i32) callconv(.c) void {
        for (of(h).layers[0..of(h).layer_count], 0..) |*l, k| l.shown = k == i;
    }
    fn layerNext(h: *c.Handle) callconv(.c) void {
        const i = layerActive(h) + 1;
        layerSelect(h, if (i < of(h).layer_count) i else -1);
    }
    fn layerShown(h: *c.Handle, i: u32) callconv(.c) c_int {
        return @intFromBool(of(h).layers[i].shown);
    }
    fn layerShow(h: *c.Handle, i: u32, on: c_int) callconv(.c) void {
        if (on != 0) layerSelect(h, @intCast(i)) else of(h).layers[i].shown = false;
    }
    fn layerOn(h: *c.Handle, path: [*:0]const u8, on: c_int) callconv(.c) c_int {
        for (of(h).layers[0..of(h).layer_count]) |*l| if (std.mem.orderZ(u8, &l.path, path) == .eq) {
            l.on = on != 0;
            if (on == 0) l.shown = false;
        };
        return 1;
    }
    fn isAlone(h: *c.Handle) callconv(.c) c_int {
        return of(h).alone;
    }
    fn setAlone(h: *c.Handle, on: c_int) callconv(.c) void {
        of(h).alone = on;
    }

    fn boatValue(h: *c.Handle, path: [*:0]const u8, v: ?*f64, age: ?*f64) callconv(.c) c_int {
        const nan = std.math.nan(f64);
        // A place is no number: the core gives its age alone.
        const place = std.mem.eql(u8, std.mem.span(path), "place");
        const known = place or std.mem.eql(u8, std.mem.span(path), "speed");
        v.?.* = if (known and !place) of(h).speed else nan;
        age.?.* = if (known) 1.5 else nan;
        return if (known) of(h).fix else 0;
    }

    // Two rows, one of them a file. The second feature has nothing.
    const row_a: c.Row = .{ .label = "Color", .value = "red [exit]", .depth = 0, .file = 0, .picture = 0 };
    const row_b: c.Row = .{ .label = "Picture", .value = "A.TIF", .depth = 1, .file = 1, .picture = 1 };
    const rows = [_]*const c.Row{ &row_a, &row_b };
    const notes = [_]c.Text{"Caution {"};
    const light: c.Feature = .{ .cls = "LIGHTS", .chart = "US5", .title = "Light", .subtitle = "Crabi\xe8re Est", .chip = null, .footnote = "US5 1:10 000", .empty = 0, .raw = "{}" };
    const area: c.Feature = .{ .cls = "LNDARE", .chart = "US5", .title = "Land", .subtitle = "", .chip = "", .footnote = "", .empty = 1, .raw = "" };
    const features = [_]*const c.Feature{ &light, &area };

    fn picksAt(h: *c.Handle, spot: *const c.Spot) callconv(.c) ?*c.Picks {
        if (spot.lon == 9) return null;
        of(h).open_reads += 1;
        return @ptrCast(h);
    }
    fn picksFree(p: *c.Picks) callconv(.c) void {
        of(@ptrCast(p)).open_reads -= 1;
    }
    fn picksAll(_: *const c.Picks, n: *usize) callconv(.c) c.List(c.Feature) {
        n.* = features.len;
        return &features;
    }
    fn pickNotes(f: *const c.Feature, n: *usize) callconv(.c) ?[*]const c.Text {
        n.* = if (f == &light) 1 else 0;
        return if (f == &light) &notes else null;
    }
    fn pickRows(f: *const c.Feature, n: *usize) callconv(.c) c.List(c.Row) {
        n.* = if (f == &light) rows.len else 0;
        return if (f == &light) &rows else null;
    }
    fn auxFile(_: *c.Handle, _: [*:0]const u8, name: [*:0]const u8, bytes: *?[*]const u8, len: *usize, mime: *c.Text) callconv(.c) void {
        if (!std.mem.eql(u8, std.mem.span(name), "A.TIF")) return;
        bytes.* = "\x00\xff\x80";
        len.* = 3;
        mime.* = "image/tiff";
    }
    // Room for one mark, with the id 7.
    fn markerAdd(h: *c.Handle, lon: f64, lat: f64) callconv(.c) u64 {
        if (of(h).mark.id != 0) return 0;
        of(h).mark = .{ .id = 7, .lon = lon, .lat = lat, .name = "Mark [exit]" };
        return 7;
    }
    fn markerCount(h: *c.Handle) callconv(.c) u32 {
        return @intFromBool(of(h).mark.id != 0);
    }
    fn markerGet(h: *c.Handle, i: u32, o: *c.Marker) callconv(.c) c_int {
        return if (i == 0) markerById(h, 7, o) else 0;
    }
    fn markerById(h: *c.Handle, id: u64, o: *c.Marker) callconv(.c) c_int {
        if (id == 0 or of(h).mark.id != id) return 0;
        o.* = of(h).mark;
        return 1;
    }
    fn markerAt(h: *c.Handle, x: f32, y: f32, o: *c.Marker) callconv(.c) c_int {
        return if (x == 7 and y == 8) markerById(h, 7, o) else 0;
    }
    fn markerRename(h: *c.Handle, id: u64, name: [*:0]const u8) callconv(.c) c_int {
        if (id == 0 or of(h).mark.id != id) return -1;
        of(h).mark.name = if (std.mem.eql(u8, std.mem.span(name), "Anchor {")) "Anchor {" else "?";
        return 0;
    }
    fn setWaiting(h: *c.Handle, areas: [*]const c.Area, n: usize) callconv(.c) void {
        of(h).waits = n;
        if (n > 0) of(h).wait = areas[0];
    }
    fn setBetter(h: *c.Handle, places: [*]const c.Better, n: usize) callconv(.c) void {
        if (n > 0) of(h).better = places[0];
        @atomicStore(usize, &of(h).betters, n, .release);
    }
    fn markerRemove(h: *c.Handle, id: u64) callconv(.c) c_int {
        if (id == 0 or of(h).mark.id != id) return -1;
        of(h).mark = .{};
        return 0;
    }
    fn overlayHit(_: *c.Handle, x: f32, _: f32, o: *c.Overlay) callconv(.c) c_int {
        if (x != 7) return 0;
        const info = "{\"title\":\"ANNE [exit]\",\"rows\":[[\"Speed\",\"6 kn\"]],\"more\":1}";
        o.* = .{ .id = "ais.1", .id_len = 5, .info = info, .info_len = info.len, .lon = 1, .lat = 2 };
        return 1;
    }
    fn overlayInfo(h: *c.Handle, id: [*:0]const u8, o: *c.Overlay) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(id), "ais.1")) return 0;
        _ = overlayHit(h, 7, 0, o);
        // A text that is no JSON.
        o.info_len = 5;
        return 1;
    }
    /// The text of the last batch, with the plugin that sent it
    fn overlayDraw(h: *c.Handle, source: [*:0]const u8, json: [*]const u8, n: usize) callconv(.c) c_int {
        const s = of(h);
        s.drawn = if (std.fmt.bufPrint(&s.drawn_buf, "{s} {s}", .{ source, json[0..n] })) |x| x.len else |_| 0;
        return 1;
    }
    /// Each call to a guest writes its words where the test reads them.
    fn guestOpen(h: *c.Handle, id: [*:0]const u8, grants: [*]const u8, n: usize) callconv(.c) c_int {
        return overlayDraw(h, id, grants, n);
    }
    fn guestClose(h: *c.Handle, id: [*:0]const u8, fault: c_int) callconv(.c) void {
        _ = overlayDraw(h, id, if (fault != 0) "fault" else "close", 5);
    }
    fn guestCall(h: *c.Handle, id: [*:0]const u8, what: c.GuestCall, handle: i64, given: [*]const u8, n: usize, more: [*]const u8, m: usize, out: ?[*]u8, cap: usize) callconv(.c) i64 {
        const s = of(h);
        if (what == .load) {
            if (!std.mem.eql(u8, given[0..n], "k")) return -1;
            const value = "\x00\xff\x01";
            if (cap >= value.len) @memcpy(out.?[0..value.len], value);
            return value.len;
        }
        s.drawn = if (std.fmt.bufPrint(&s.drawn_buf, "{s} {s} {d} {s} {s}", .{ id, @tagName(what), handle, given[0..n], more[0..m] })) |x| x.len else |_| 0;
        return if (what == .udp) -1 else 7;
    }
    fn guestNext(h: *c.Handle, out: *c.GuestEvent) callconv(.c) c_int {
        const s = of(h);
        if (s.guest_events == 0) return 0;
        s.guest_events -= 1;
        out.* = .{ .id = "org.a", .id_len = 5, .handle = 7, .kind = .data, .status = 0, .data = "\xffA", .len = 2 };
        return 1;
    }
    fn ships(h: *c.Handle, out: ?[*]c.Ship, cap: usize, seq: ?*u64) callconv(.c) usize {
        if (seq) |x| x.* = of(h).ship_seq;
        const nan = std.math.nan(f64);
        if (cap > 0) out.?[0] = .{
            .mmsi = 5,
            .kind = -1,
            .aid = 0,
            .virtual_aid = 0,
            .off_place = 0,
            .distress = 1,
            .@"test" = 0,
            .name_len = 4,
            .name = "ANNE".* ++ @as([30]u8, @splat(0)),
            .lat = 1,
            .lon = 2,
            .speed = nan,
            .course = 90,
            .heading = nan,
            .age = 3,
        };
        return 1;
    }
    fn overlayClear(h: *c.Handle, source: [*:0]const u8) callconv(.c) void {
        _ = overlayDraw(h, source, "none", 4);
    }

    fn alertsRead(h: *c.Handle) callconv(.c) ?*c.Alerts {
        if (of(h).alerts_seq == 0) return null;
        of(h).open_reads += 1;
        return @ptrCast(h);
    }
    fn alertsFree(a: *c.Alerts) callconv(.c) void {
        of(@ptrCast(a)).open_reads -= 1;
    }
    fn alertsSeq(a: *const c.Alerts) callconv(.c) u64 {
        return of(@ptrCast(@constCast(a))).alerts_seq;
    }
    fn alertsAll(a: *const c.Alerts, n: *usize) callconv(.c) c.List(c.Alert) {
        const x = of(@ptrCast(@constCast(a)));
        x.alert_list = .{&x.alert};
        n.* = x.alert_count;
        return &x.alert_list;
    }
    fn alertPlace(h: *c.Handle, id: u64, lon: *f64, lat: *f64, age: *f64) callconv(.c) c_int {
        if (id != of(h).alert.id) return 0;
        lon.* = of(h).view.lon + 5;
        lat.* = of(h).view.lat - 7;
        if (of(h).vessel) |at| {
            lon.* = at[0];
            lat.* = at[1];
        }
        age.* = 2.5;
        return 1;
    }
    fn alertAck(h: *c.Handle, id: u64) callconv(.c) c_int {
        if (id != of(h).alert.id) return -1;
        of(h).alert.acknowledged = 1;
        of(h).alerts_seq += 1;
        return 0;
    }
    fn pluginsLoad(h: *c.Handle, _: [*:0]const u8) callconv(.c) c_int {
        of(h).plugins += 1;
        return 0;
    }

    fn setWake(h: *c.Handle, f: ?c.WakeFn, user: ?*anyopaque) callconv(.c) void {
        of(h).wake = f;
        of(h).user = user;
    }
    fn count(h: *c.Handle) callconv(.c) u32 {
        return of(h).charts;
    }
    /// The second chart is an old one.
    fn refusals(h: *c.Handle) callconv(.c) u32 {
        return @intFromBool(of(h).refuses);
    }
    fn stillOpen(h: *c.Handle) callconv(.c) u32 {
        return of(h).waiting;
    }
    fn refusal(h: *c.Handle, i: u32, reason: *[*:0]const u8) callconv(.c) ?[*:0]const u8 {
        if (!of(h).refuses or i > 0) return null;
        reason.* = "it is no chart";
        return "/c/b.000";
    }
    fn lacks(h: *c.Handle, i: u32) callconv(.c) ?[*:0]const u8 {
        return if (of(h).refuses and i == 0) "/c/a.000" else null;
    }
    fn faults(h: *c.Handle) callconv(.c) u32 {
        return @intFromBool(of(h).refuses);
    }
    fn isOutdated(_: *c.Handle, i: u32) callconv(.c) ?[*:0]const u8 {
        return if (i == 1) "/c/b.pmtiles" else null;
    }
    fn close(h: *c.Handle) callconv(.c) void {
        of(h).closed += 1;
        if (of(h).thinking.load(.acquire)) of(h).torn = true;
    }
    fn resize(h: *c.Handle, w: u32, _: u32) callconv(.c) c_int {
        of(h).w = w;
        return 0;
    }
    fn setDensity(h: *c.Handle, d: f32) callconv(.c) void {
        of(h).density = d;
    }
    fn frameNext(h: *c.Handle, f: *c.Frame) callconv(.c) void {
        f.* = .{ .verdict = if (of(h).dirty) .render else .idle, .wait_ms = 0, .building = 0 };
    }
    fn kick(h: *c.Handle) callconv(.c) void {
        of(h).dirty = true;
    }
    fn getView(h: *c.Handle, v: *c.View) callconv(.c) void {
        v.* = of(h).view;
    }
    fn setView(h: *c.Handle, v: *const c.View) callconv(.c) void {
        of(h).view = v.*;
    }
    fn glideFrom(h: *c.Handle, from: *const c.View, seconds: f64) callconv(.c) void {
        of(h).glided = from.*;
        of(h).glide = seconds;
    }
    fn defaultView(_: *c.Handle, v: *c.View) callconv(.c) void {
        v.* = .{ .lon = -76, .lat = 39, .zoom = 10 };
    }
    fn fitChart(_: *c.Handle, v: *c.View) callconv(.c) void {
        v.* = .{ .lon = 4, .lat = 5, .zoom = 6 };
    }
    fn fitAll(_: *c.Handle, v: *c.View) callconv(.c) void {
        v.* = .{ .lon = 1, .lat = 2, .zoom = 3 };
    }
    fn scale(h: *c.Handle) callconv(.c) f64 {
        const v = of(h).view;
        return @cos(std.math.degreesToRadians(v.lat)) * 1e8 / @exp2(v.zoom);
    }
    /// The symbols are on the disk. A test of the first start sets it to 0.
    var symbols: c_int = 1;
    fn symbolsReady() callconv(.c) c_int {
        return symbols;
    }
    fn onlineFolder(out: [*]u8, cap: usize) callconv(.c) usize {
        const dir = "/cache/lookout/online";
        if (cap <= dir.len) return 0;
        @memcpy(out[0..dir.len], dir);
        return dir.len;
    }
    fn isWithdrawn(h: *c.Handle) callconv(.c) c_int {
        return @intFromBool(of(h).withdrawn);
    }
    fn schemeShown(h: *c.Handle) callconv(.c) c_int {
        const now = @atomicLoad(c_int, &of(h).shown, .acquire);
        return if (now < 0) @intCast(of(h).mariner.scheme) else now;
    }
    fn finerZoom(_: *c.Handle) callconv(.c) f64 {
        return 0;
    }
    fn one(_: *c.Handle) callconv(.c) f64 {
        return 1;
    }
    fn delta(now: f64, wanted: f64) callconv(.c) f64 {
        return @log2(now / wanted);
    }
    fn pan(h: *c.Handle, dx: f32, dy: f32) callconv(.c) void {
        const x = of(h);
        x.pans += 1;
        x.follow = 0;
        x.view.lon -= dx * 0.001;
        x.view.lat += dy * 0.001;
    }
    fn fling(_: *c.Handle, _: f64, _: f64) callconv(.c) void {}
    fn zoomAt(h: *c.Handle, n: f64, x: f32, y: f32) callconv(.c) void {
        zoomAbout(h, n, x, y);
        of(h).eased = true;
    }
    fn zoomOn(h: *c.Handle, n: f64, x: f32, y: f32, eases: c_int) callconv(.c) void {
        zoomAbout(h, n, x, y);
        of(h).eased = eases != 0;
        of(h).on_symbol = true;
    }
    fn zoomAbout(h: *c.Handle, n: f64, x: f32, y: f32) callconv(.c) void {
        of(h).view.zoom += n;
        of(h).zoom_at = .{ x, y };
        of(h).eased = false;
    }
    fn rotate(h: *c.Handle, _: f32, _: f32, _: f32, _: f32) callconv(.c) void {
        of(h).view.rotation_deg = 90;
    }
    fn northup(h: *c.Handle) callconv(.c) void {
        of(h).view.rotation_deg = 0;
    }
    fn toGeo(h: *c.Handle, x: f32, y: f32, lon: *f64, lat: *f64) callconv(.c) void {
        const k = of(h);
        lon.* = k.view.lon + x * 0.5;
        lat.* = k.view.lat - y * 0.5;
    }
    fn spotAt(h: *c.Handle, lon: f64, lat: f64, out: *c.Spot) callconv(.c) void {
        out.* = .{ .lon = lon, .lat = lat, .zoom = of(h).view.zoom };
    }
    fn spotAtPoint(h: *c.Handle, x: f32, y: f32, out: *c.Spot) callconv(.c) void {
        out.* = .{ .zoom = of(h).view.zoom };
        toGeo(h, x, y, &out.lon, &out.lat);
    }
    /// Water to the right of the point only. The first length is the longitude
    /// of the place when it is east of 0.
    fn waterAt(h: *c.Handle, spot: *const c.Spot, most: f32, out: [*]f32, n: usize) callconv(.c) void {
        const x = of(h);
        x.thinking.store(true, .release);
        while (x.think.load(.acquire)) std.Thread.yield() catch {};
        for (out[0..n], 0..) |*o, i| o.* = if (i > 0 and i < n / 2) most else 0;
        out[0] = @floatCast(@max(spot.lon, 0));
        x.thinking.store(false, .release);
    }
    fn toScreen(h: *c.Handle, lon: f64, lat: f64, x: *f32, y: *f32) callconv(.c) void {
        const k = of(h);
        // On the turn of the world that is nearest to the view, as the core does it
        const east = lon - k.view.lon;
        x.* = @floatCast((east - 360 * @round(east / 360)) * 2);
        y.* = @floatCast((k.view.lat - lat) * 2);
    }
    fn followSet(h: *c.Handle, on: c_int) callconv(.c) void {
        of(h).follow = if (on != 0) 2 else 0;
    }
    fn followActive(h: *c.Handle) callconv(.c) c_int {
        return of(h).follow;
    }
    /// With a boat to follow, the view moves by the points.
    fn followFoot(h: *c.Handle, points: f32) callconv(.c) void {
        of(h).foot = points;
        if (of(h).follow != 0) of(h).view.lat += points;
    }
    fn courseupSet(h: *c.Handle, on: c_int) callconv(.c) void {
        of(h).courseup = on;
    }
    fn courseupActive(h: *c.Handle) callconv(.c) c_int {
        return of(h).courseup;
    }
    fn fmtFull(lat: f64, lon: f64, out: ?[*]u8, cap: usize) callconv(.c) usize {
        return (std.fmt.bufPrint(out.?[0..cap], "lat {d} lon {d}", .{ lat, lon }) catch return 0).len;
    }
    fn fmtShort(lat: f64, lon: f64, out: ?[*]u8, cap: usize) callconv(.c) usize {
        return (std.fmt.bufPrint(out.?[0..cap], "short {d} {d}", .{ lat, lon }) catch return 0).len;
    }
    fn fmtScale(n: f64, out: ?[*]u8, cap: usize) callconv(.c) usize {
        return (std.fmt.bufPrint(out.?[0..cap], "1:{d}", .{n}) catch return 0).len;
    }
    /// test/core/names.sh tests the font with the real core.
    fn setFont(_: *c.Handle, _: ?[*]const u8, _: usize) callconv(.c) void {}
    fn fontCovers(_: [*]const u8, _: usize, _: u32) callconv(.c) c_int {
        return 0;
    }
    fn labelCovers(letter: u32) callconv(.c) c_int {
        return @intFromBool(letter < 0x500);
    }
    /// Only DEPDW: white by day, black in the other schemes
    fn s52Color(token: [*:0]const u8, scheme: u32, out: *[4]f32) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(token), "DEPDW")) return 0;
        out.* = if (scheme == 0) .{ 1, 0.5, 1, 1 } else .{ 0, 0, 0, 1 };
        return 1;
    }
    /// Only "39 -76.5"
    fn parsePosition(text: [*:0]const u8, lat: *f64, lon: *f64) callconv(.c) c_int {
        if (!std.mem.eql(u8, std.mem.span(text), "39 -76.5")) return 0;
        lat.* = 39;
        lon.* = -76.5;
        return 1;
    }
    fn parseScale(text: [*:0]const u8, out: *f64) callconv(.c) c_int {
        out.* = std.fmt.parseFloat(f64, std.mem.span(text)) catch return 0;
        return 1;
    }
    fn bandName(n: f64) callconv(.c) c.Text {
        return if (n < 5000) "Berthing" else "Harbor";
    }
    fn getMariner(h: *c.Handle, out: *c.Mariner) callconv(.c) void {
        out.* = of(h).mariner;
    }
    fn setBoat(h: *c.Handle, draft: f64, clearance: f64, known: c_int) callconv(.c) void {
        of(h).needs = .{ draft, clearance, @floatFromInt(known) };
    }
    fn setMariner(h: *c.Handle, m: *const c.Mariner) callconv(.c) void {
        of(h).mariner = m.*;
    }
    const defaults: c.Mariner = .{
        .shallow_contour = 2,
        .safety_contour = 5,
        .deep_contour = 30,
        .safety_depth = 5,
        .four_shade_water = true,
        .display_base = true,
        .display_standard = true,
        .display_other = true,
        .text_names = true,
        .size_scale = 1,
        .text_size_scale = 1,
        .sounding_size_scale = 1,
    };
    /// A file that somebody changed by hand
    const broken: c.Mariner = blk: {
        var m = defaults;
        m.safety_contour = 12;
        m.scheme = 9;
        m.deep_contour = -4;
        m.size_scale = 1000;
        // The old apps could make it smaller than S-52 allows.
        m.text_size_scale = 0.5;
        m.date_view = "20269999".* ++ .{0};
        break :blk m;
    };
    fn marinerDefaults(out: *c.Mariner) callconv(.c) void {
        out.* = defaults;
    }
    /// The rules are in the core. This one only shows what comes in and goes out.
    fn depthPlan(draft: f64, clearance: f64, feet: c_int, out: *c.DepthPlan) callconv(.c) void {
        out.* = .{ .draft_m = draft, .clearance_m = clearance, .safety_depth_m = 3, .shallow_contour_m = 3, .safety_contour_m = 5, .deep_contour_m = 10, .clearances = .{ 1, 2, 3, 5, 0 }, .metres_per_unit = if (feet != 0) 0.5 else 1, .draft_max = 30 };
    }
    fn depthPreview(plan: *const c.DepthPlan, out: *c.DepthPreview) callconv(.c) void {
        out.y[3][48] = 0.25;
        out.spot_x[1] = 0.5;
        out.spot_sounding[1] = @intFromFloat(plan.safety_contour_m);
        out.spot_bold[1] = 1;
    }
    fn readMariner(s: *c.Store, out: *c.Mariner) callconv(.c) void {
        if (of(@ptrCast(s)).stored) |m| out.* = m;
    }
    fn writeMariner(s: *c.Store, m: *const c.Mariner) callconv(.c) void {
        of(@ptrCast(s)).stored = m.*;
    }
    fn addBehind(h: *c.Handle, _: [*]const [*:0]const u8, n: usize) callconv(.c) c_int {
        of(h).later += n;
        return 0;
    }
    fn sooner(h: *c.Handle, paths: [*]const [*:0]const u8, n: usize) callconv(.c) c_int {
        for (paths[0..n]) |p| {
            if (std.mem.eql(u8, std.mem.span(p), "/c/away.000")) of(h).later += 100;
        }
        return 0;
    }
    fn loading(h: *c.Handle) callconv(.c) c_int {
        return @intFromBool(of(h).later > 100);
    }
    fn addCharts(h: *c.Handle, paths: [*]const [*:0]const u8, n: usize) callconv(.c) c_int {
        const x = of(h);
        x.adds += 1;
        const before = x.charts;
        for (paths[0..n]) |p| if (!std.mem.eql(u8, std.mem.span(p), "gone")) {
            x.charts += 1;
        };
        x.paths += n;
        return @intCast(x.charts - before);
    }
    /// The first chart has none.
    fn chartLanguages(h: *c.Handle, n: *usize) callconv(.c) ?[*]const c.Text {
        const codes = struct {
            const all = [_]c.Text{ "und", "zho" };
        };
        n.* = if (of(h).charts > 1) codes.all.len else 0;
        return &codes.all;
    }
    fn ownShip(h: *c.Handle, lon: ?*f64, lat: ?*f64) callconv(.c) c_int {
        if (of(h).own == 2) {
            lon.?.* = of(h).view.lon + 1;
            lat.?.* = of(h).view.lat - 2;
        }
        if (of(h).own == 2) if (of(h).boat_at) |at| {
            lon.?.* = at[0];
            lat.?.* = at[1];
        };
        return of(h).own;
    }

    fn open(ctx: ?*anyopaque, paths: []const [*:0]const u8, _: chart.Size) ?*c.Handle {
        const x: *Core = @ptrCast(@alignCast(ctx.?));
        while (x.hold.load(.acquire)) std.Thread.yield() catch {};
        if (x.blind) return null;
        x.charts = 0;
        for (paths) |p| {
            const name = std.mem.span(p);
            if (std.mem.eql(u8, name, "bad")) return null;
            if (!std.mem.eql(u8, name, "gone")) x.charts += 1;
        }
        x.paths = paths.len;
        return @ptrCast(x);
    }
    fn draw(ctx: ?*anyopaque, h: *c.Handle, _: chart.Size) chart.Surface.Drawn {
        const x: *Core = @ptrCast(@alignCast(ctx.?));
        x.drawing.store(true, .release);
        while (x.hold.load(.acquire)) std.Thread.yield() catch {};
        x.drawing.store(false, .release);
        of(h).dirty = false;
        x.frames += 1;
        return .drawn;
    }
};

const Rig = struct {
    it: ztcl.Interp,
    core: Core,
    answers: answer.Answers,
    ch: chart.Chart,
    library: struct { root: ?[:0]const u8 = null, store: ?*c.Store = null, settings: ?c.Mariner = null },

    fn init(r: *Rig) !void {
        r.library = .{};
        try r.start();
    }

    fn start(r: *Rig) !void {
        const gpa = testing.allocator;
        try r.it.init(gpa);
        r.core = .{};
        r.answers = .{ .gpa = gpa, .io = testing.io, .wake = wake, .send = send, .run = run, .ctx = r };
        r.ch = .{
            .gpa = gpa,
            .io = testing.io,
            .api = &Core.api,
            .surface = .{ .ctx = &r.core, .open = Core.open, .draw = Core.draw, .frame_ms = 0 },
            .answers = &r.answers,
            .shared = .{ .io = testing.io },
            .alerts = .{ .gpa = gpa, .io = testing.io },
            .guests = .{ .gpa = gpa, .io = testing.io },
            .library = .{
                .gpa = gpa,
                .io = testing.io,
                .answers = &r.answers,
                .root = r.library.root,
                .store = r.library.store,
                .api = &Sets.api,
                .sets_list = .{ .gpa = gpa, .io = testing.io },
                .paths_list = .{ .gpa = gpa, .io = testing.io },
                .boxes_list = .{ .gpa = gpa, .io = testing.io },
                .progress = .{ .gpa = gpa, .io = testing.io },
            },
            .noaa = .{ .api = &Service.api, .folder = "/d/NOAA", .state = .{ .gpa = gpa, .io = testing.io } },
            .online = .{ .state = .{ .gpa = gpa, .io = testing.io } },
        };
        @import("areas/boat.zig").forget();
        @import("areas/mariner.zig").forget();
        command.app = .{ .chart = &r.ch, .answers = &r.answers };
        try r.it.register("lookout::chart", @import("areas/chart.zig").run);
        try r.it.register("lookout::boat", @import("areas/boat.zig").run);
        try r.it.register("lookout::pick", @import("areas/pick.zig").run);
        try r.it.register("lookout::marker", @import("areas/marker.zig").run);
        try r.it.register("lookout::alert", @import("areas/alert.zig").run);
        try r.it.register("lookout::guest", @import("areas/guest.zig").run);
        try r.it.register("lookout::library", @import("areas/library.zig").run);
        try r.it.register("lookout::noaa", @import("areas/noaa.zig").run);
        try r.it.register("lookout::online", @import("areas/online.zig").run);
        try r.it.register("lookout::raster", @import("areas/raster.zig").run);
        try r.it.register("lookout::plugin", @import("areas/plugin.zig").run);
        try r.it.register("lookout::mariner", @import("areas/mariner.zig").run);
        try r.it.register("lookout::setup", @import("areas/setup.zig").run);
        try r.it.register("lookout::font", @import("areas/font.zig").run);
        try r.it.register("lookout::format", @import("areas/format.zig").run);
        try r.it.register("lookout::parse", @import("areas/format.zig").read);
        _ = try r.it.eval("set events {}; set got {}; proc answer {args} {lappend ::got $args}");
        if (r.library.settings) |m| {
            r.core.stored = m;
            r.ch.store = @ptrCast(&r.core);
        }
        try r.ch.start();
    }

    fn waits(r: *Rig, n: usize) !void {
        for (0..400) |_| {
            if (@atomicLoad(usize, &r.core.waits, .acquire) == n) return;
            try testing.io.sleep(.fromMilliseconds(10), .awake);
        }
        return error.Late;
    }

    fn deinit(r: *Rig) void {
        r.ch.stop();
        _ = r.answers.drain(&r.it);
        r.answers.deinit();
        r.it.deinit();
    }

    fn wake(_: ?*anyopaque) void {}
    fn send(ctx: ?*anyopaque, name: [:0]const u8) void {
        const r: *Rig = @ptrCast(@alignCast(ctx.?));
        _ = r.it.eval(std.fmt.allocPrint(r.it.alloc(), "lappend ::events {s}", .{name}) catch return) catch {};
    }
    fn run(ctx: ?*anyopaque, script: []const u8) void {
        const r: *Rig = @ptrCast(@alignCast(ctx.?));
        _ = r.it.eval(script) catch {
            _ = r.it.eval("lappend ::events failed") catch {};
        };
    }

    fn expect(r: *Rig, script: []const u8, want: []const u8) !void {
        try testing.expectEqualStrings(want, try r.it.str(try r.it.eval(script)));
    }

    /// Waits until `script` gives `want`, 10 s at most.
    fn until(r: *Rig, script: []const u8, want: []const u8) !void {
        for (0..10_000) |_| {
            _ = r.answers.drain(&r.it);
            const got = r.it.eval(script) catch |e| {
                std.debug.print("{s}: {s}\n", .{ script, try r.it.str(r.it.result) });
                return e;
            };
            if (std.mem.eql(u8, want, try r.it.str(got))) return;
            testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
        }
        return r.expect(script, want);
    }
};

fn rig(r: *Rig) !void {
    try r.init();
    errdefer r.deinit();
    _ = try r.it.eval("lookout::chart open {a b}");
    try r.until("lookout::chart state", "open");
    try r.until("lookout::chart view", "-76.0 39.0 10.0 0.0");
}

test "the state is the one after the last frame, and an action changes it later" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try testing.expectEqual(2, r.core.paths);
    try r.expect("lookout::chart zoom 1", "");
    try r.until("lindex [lookout::chart view] 2", "11.0");
    // The middle of the chart, eased.
    try testing.expectEqual([2]f32{ 512, 384 }, r.core.zoom_at);
    try testing.expect(r.core.eased);
    try r.expect("lookout::chart zoom -1 -at {10 20} -ease no", "");
    try r.until("lindex [lookout::chart view] 2", "10.0");
    try testing.expectEqual([2]f32{ 10, 20 }, r.core.zoom_at);
    try testing.expect(!r.core.eased);
    try testing.expect(!r.core.on_symbol);
    try r.expect("lookout::chart zoom 1 -at {30 40} -symbol 1", "");
    try r.until("lindex [lookout::chart view] 2", "11.0");
    try testing.expect(r.core.on_symbol and r.core.eased);
    try testing.expectEqual([2]f32{ 30, 40 }, r.core.zoom_at);
    try r.expect("lookout::chart rotate 0 0 1 1; lookout::chart courseup on", "");
    try r.until("list [lindex [lookout::chart view] 3] [lookout::chart courseup]", "90.0 on");
    try r.expect("lookout::chart northup; lookout::chart fit", "");
    try r.until("lookout::chart view", "1.0 2.0 3.0 0.0");
    try r.expect("lookout::chart fit -detail 1", "");
    try r.until("lookout::chart view", "4.0 5.0 6.0 0.0");
}

test "go takes the chart away from the boat, and a scale is right at the new latitude" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart follow on");
    try r.until("lookout::chart follow", "waiting");
    _ = try r.it.eval("lookout::chart go 10 60 -scale 25000 -rotation 5");
    try r.until("lookout::chart follow", "off");
    try r.until("expr {round([lookout::chart scale])}", "25000");
    try r.expect("lreplace [lookout::chart view] 2 2", "10.0 60.0 5.0");
    _ = try r.it.eval("lookout::chart go 1 2 -zoom 7");
    try r.until("lookout::chart view", "1.0 2.0 7.0 5.0");
}

test "a move glides from the view of before, and with no time for it each move is a jump" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart go 1 2 -zoom 7");
    try r.until("lookout::chart view", "1.0 2.0 7.0 0.0");
    try testing.expectEqual(0, r.core.glide);
    _ = try r.it.eval("lookout::chart glide 0.4; lookout::chart go 10 60 -scale 25000");
    try r.until("lindex [lookout::chart view] 0", "10.0");
    try testing.expectEqual(0.4, r.core.glide);
    try testing.expectEqual(c.View{ .lon = 1, .lat = 2, .zoom = 7 }, r.core.glided);
    _ = try r.it.eval("lookout::chart fit -ease 0; lookout::chart follow 1");
    try r.until("lookout::chart follow", "waiting");
    try testing.expectEqual(1, r.core.glided.lon);
    _ = try r.it.eval("lookout::chart glide 0; lookout::chart go 5 5; lookout::chart zoom 1");
    try r.until("lookout::chart view", "5.0 5.0 4.0 0.0");
    try testing.expectEqual(1, r.core.glided.lon);
    try testing.expect(!r.core.eased);
}

test "a covered foot moves only a chart that follows, in a glide, and a new chart keeps it" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try testing.expectEqual(0, r.core.foot);
    _ = try r.it.eval("lookout::chart glide 0.4; lookout::chart go 1 2 -zoom 7 -ease 0; lookout::chart foot 120");
    try r.until("lookout::chart view", "1.0 2.0 7.0 0.0");
    try testing.expectEqual(120, r.core.foot);
    try testing.expectEqual(0, r.core.glide);
    _ = try r.it.eval("lookout::chart follow 1; lookout::chart foot 80");
    try r.until("lindex [lookout::chart view] 1", "82.0");
    try testing.expectEqual(80, r.core.foot);
    try testing.expectEqual(0.4, r.core.glide);
    try testing.expectEqual(2, r.core.glided.lat);
    try r.expect("catch {lookout::chart foot -1} e; set e", "expected a number of points from 0 up but got \"-1\"");
}

test "a long way goes to the widget, with the place of the old view in the new one" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    const Got = struct {
        var last: ?way.Way = null;
        fn leap(_: ?*anyopaque, w: way.Way) void {
            last = w;
        }
    };
    Got.last = null;
    r.ch.surface.leap = Got.leap;
    _ = try r.it.eval("lookout::chart glide 0.4; lookout::chart go 1 2 -zoom 7 -ease 0");
    try r.until("lookout::chart view", "1.0 2.0 7.0 0.0");
    // Two levels and a small step: a glide of the core
    _ = try r.it.eval("lookout::chart go 2 2 -zoom 9");
    try r.until("lookout::chart view", "2.0 2.0 9.0 0.0");
    try testing.expectEqual(0.4, r.core.glide);
    try testing.expectEqual(null, Got.last);
    r.core.glide = 0;
    _ = try r.it.eval("lookout::chart go 12 2 -zoom 12");
    try r.until("lookout::chart view", "12.0 2.0 12.0 0.0");
    try testing.expectEqual(0, r.core.glide);
    const w = Got.last.?;
    try testing.expectEqual(0.4, w.seconds);
    try testing.expectApproxEqAbs(8, w.map.scale, 1e-9);
    // The stand-in draws a degree with two points, from its middle.
    const mid = w.map.of(.{ @as(f64, @floatFromInt(r.ch.size.w)) / 2, @as(f64, @floatFromInt(r.ch.size.h)) / 2 });
    try testing.expectApproxEqAbs(-20, mid[0], 1e-6);
    try testing.expectApproxEqAbs(0, mid[1], 1e-6);
    // With less motion the widget still fades.
    _ = try r.it.eval("lookout::chart glide 0; lookout::chart go 1 2 -zoom 2");
    try r.until("lookout::chart view", "1.0 2.0 2.0 0.0");
    try testing.expectEqual(0, Got.last.?.seconds);
}

test "the chart is away from the order to go until the thread has done it" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try r.expect("lookout::chart trip", "0");
    r.core.hold.store(true, .release);
    _ = try r.it.eval("lookout::chart pan 1 0");
    while (!r.core.drawing.load(.acquire)) std.Thread.yield() catch {};
    // The frame stands, so the thread cannot take the order.
    _ = try r.it.eval("lookout::chart go 12 2 -zoom 12");
    try r.expect("lookout::chart trip", "away");
    r.core.hold.store(false, .release);
    try r.until("lookout::chart view", "12.0 2.0 12.0 0.0");
    try r.until("lookout::chart trip", "0");
}

test "a slow frame does not hold the main thread, and the moves that wait become one" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    const before = r.core.pans;
    r.core.hold.store(true, .release);
    _ = try r.it.eval("lookout::chart pan 1 0");
    while (!r.core.drawing.load(.acquire)) std.Thread.yield() catch {};
    // The frame stands. These calls return, and so does the state.
    _ = try r.it.eval("for {set i 0} {$i < 100} {incr i} {lookout::chart pan 10 -10}");
    try r.expect("lookout::chart state", "open");
    r.core.hold.store(false, .release);
    try r.until("format %.3f [lindex [lookout::chart view] 0]", "-77.001");
    try r.expect("format %.3f [lindex [lookout::chart view] 1]", "38.000");
    try testing.expectEqual(before + 2, r.core.pans);
}

test "a chart at rest draws no frame" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    testing.io.sleep(.fromMilliseconds(20), .awake) catch {};
    const n = r.core.frames;
    testing.io.sleep(.fromMilliseconds(50), .awake) catch {};
    try testing.expectEqual(n, r.core.frames);
    // A plugin has something new, for example the boat has moved.
    r.core.view.lon = 5;
    r.core.wake.?(r.core.user);
    try r.until("lindex [lookout::chart view] 0", "5.0");
}

test "the charts far from the view open behind those near it" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart open {/c/near.000} -behind {/c/far.000 /c/away.000}");
    try laterIs(&r, 2);
    // The next list has the same charts and one more.
    _ = try r.it.eval("lookout::chart open {/c/near.000 /c/far.000 /c/away.000} -behind /c/new.000");
    try laterIs(&r, 3);
    _ = try r.it.eval("lookout::chart sooner {/c/far.000 /c/away.000}");
    try laterIs(&r, 103);
    _ = try r.it.eval("proc told {state value args} { set ::told [list $state $value] }; set told {}; lookout::chart loading -command told");
    try r.until("set told", "ok 1");
}

/// The chart before this one was open too, so the state says nothing about the new one.
fn laterIs(r: *Rig, n: usize) !void {
    for (0..2000) |_| {
        if (r.core.later == n) return;
        testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    }
    try testing.expectEqual(n, r.core.later);
}

test "the app hears which file did not open, and why" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try r.until("lookout::chart refused", "0");
    try r.until("lookout::chart waiting", "0");
    r.core.waiting = 7;
    r.core.refuses = true;
    _ = try r.it.eval("lookout::chart northup");
    try r.until("lookout::chart refused", "1");
    try r.until("lookout::chart waiting", "7");
    _ = try r.it.eval("proc told {state value args} { set ::told [list $state $value] }; set told {}; lookout::chart refused -command told");
    try r.until("set told", "ok {/c/b.000 {it is no chart}}");
    try r.until("lookout::chart faults", "1");
    _ = try r.it.eval("lookout::chart lacking -command told");
    try r.until("set told", "ok /c/a.000");
}

test "the app hears that the producer withdrew the chart" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try r.until("lookout::chart withdrawn", "0");
    r.core.withdrawn = true;
    _ = try r.it.eval("lookout::chart northup");
    try r.until("lookout::chart withdrawn", "1");
}

test "a place and a pin are in points, also on a screen with two pixels for each" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try r.ch.act(chart.Chart.resize, chart.Size{ .w = 300, .h = 200, .density = 2 });
    _ = try r.it.eval("lookout::chart place 2 4 -command {answer {a b}}");
    try r.until("set got", "{{a b} ok {-75.0 37.0}}");
    _ = try r.it.eval("lookout::chart pin here -75 37");
    try r.until("lookout::chart pins", "here {2.0 4.0}");
    _ = try r.it.eval("lookout::chart unpin here");
    try testing.expectEqual(300, r.core.w);
}

test "the open charts of an older engine give their paths" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.core.charts = 3;
    _ = try r.it.eval("lookout::chart outdated -command answer");
    try r.until("set got", "{ok /c/b.pmtiles}");
}

test "the water around a point is one length for each of 48 directions" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart water 2 4 52 -command answer");
    try r.until("list [lindex $got 0 0] [expr {[lindex $got 0 1] eq [list 0.0 {*}[lrepeat 23 52.0] {*}[lrepeat 24 0.0]]}]", "ok 1");
    try r.expect("catch {lookout::chart water 2 4 65 -command answer} m; set m", "expected a distance from 0 to 64 but got \"65\"");
}

test "a question that takes long holds up no frame, and its answer is for the view of its moment" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart go 10 60 -zoom 7");
    r.core.think.store(true, .release);
    _ = try r.it.eval("lookout::chart water 0 0 52 -command {answer water}; lookout::chart go 20 60 -zoom 7; lookout::chart place 0 0 -command {answer place}");
    // The question stands. The chart moves and draws, and another one has its answer.
    try r.until("lindex [lookout::chart view] 0", "20.0");
    try r.until("lindex $got 0 0", "place");
    // Its thread can come to it later than the chart to the other one.
    while (!r.core.thinking.load(.acquire)) std.Thread.yield() catch {};
    r.core.think.store(false, .release);
    try r.until("list [lindex $got 1 0] [lindex $got 1 1] [lindex $got 1 2 0]", "water ok 10.0");
}

test "a chart never closes while a question reads it" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.core.think.store(true, .release);
    _ = try r.it.eval("lookout::chart water 0 0 52 -command {answer 1}; lookout::chart water 0 0 52 -command {answer 2}; lookout::chart open next");
    while (!r.core.thinking.load(.acquire)) std.Thread.yield() catch {};
    testing.io.sleep(.fromMilliseconds(20), .awake) catch {};
    r.core.think.store(false, .release);
    try r.until("lookout::chart state", "open");
    try r.until("list [lindex $got 0 0] [lindex $got 1 0] [lindex $got 1 1]", "1 2 ok");
    // The app ends with one at work, and with one that did not begin.
    r.core.think.store(true, .release);
    _ = try r.it.eval("set got {}; lookout::chart water 0 0 52 -command {answer 3}; lookout::chart water 0 0 52 -command {answer 4}");
    while (!r.core.thinking.load(.acquire)) std.Thread.yield() catch {};
    const t = try std.Thread.spawn(.{}, chart.Chart.stop, .{&r.ch});
    testing.io.sleep(.fromMilliseconds(20), .awake) catch {};
    r.core.think.store(false, .release);
    t.join();
    _ = r.answers.drain(&r.it);
    try r.expect("lsort [lmap x $got {lrange $x 0 1}]", "{3 ok} {4 error}");
    try testing.expect(!r.core.torn);
}

test "a question gets its answer when no chart is open, and when the chart ends first" {
    var r: Rig = undefined;
    try r.init();
    _ = try r.it.eval("lookout::chart place 1 1 -command answer");
    try r.until("set got", "{error {no chart is open}}");
    // No plugin runs either, so none reads a file, and the app takes it as a chart.
    _ = try r.it.eval("set got {}; lookout::plugin open /d/gfs.grib2 -command answer");
    try r.until("set got", "{ok 0}");
    r.ch.stop();
    _ = try r.it.eval("set got {}; lookout::chart place 1 1 -command answer");
    r.ch.stop();
    _ = r.answers.drain(&r.it);
    try r.expect("set got", "{error {the chart is closed}}");
    r.deinit();
}

test "text from outside is a value and never a script" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const q = try r.answers.ask("answer");
    r.answers.ok(q, .{ .dict = &.{ .{ "name", .{ .text = "[error x] $y {" } }, .{ "n", .{ .int = 3 } } } });
    try r.until("dict get [lindex $got 0 1] name", "[error x] $y {");
    try r.expect("lindex $got 0 0", "ok");
}

test "an error in the command of a question is reported, and the next answer still comes" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.answers.ok(try r.answers.ask("nosuch"), .none);
    r.answers.ok(try r.answers.ask("answer"), .{ .number = 0.5 });
    try r.until("set got", "{ok 0.5}");
    // The other threads can send their own events at any time.
    try r.expect("lsearch -all -inline -not $events Lookout*", "failed");
}

test "a computer that cannot draw says so, and one bad file does not say it" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    _ = try r.it.eval("lookout::chart open bad");
    try r.until("lookout::chart state", "failed {the chart did not open}");
    r.core.blind = true;
    _ = try r.it.eval("lookout::chart open good");
    try r.until("lookout::chart state", "failed {no graphics}");
    _ = try r.it.eval("lookout::chart open {}");
    try r.until("lookout::chart state", "failed {no graphics}");
}

test "events with one name that wait become one" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    // Two that no other thread sends here.
    r.answers.changed(.{ .LookoutMariner = true });
    r.answers.changed(.{ .LookoutMariner = true, .LookoutAlerts = true });
    _ = r.answers.drain(&r.it);
    _ = r.answers.drain(&r.it);
    try r.expect("list [llength [lsearch -all $events LookoutMariner]] [llength [lsearch -all $events LookoutAlerts]]", "1 1");
}

test "an open that fails says so, and the old chart stays" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("set events {}; lookout::chart open bad");
    try r.until("lookout::chart state", "failed {the chart did not open}");
    try r.until("expr {{LookoutChart} in $events}", "1");
    try testing.expectEqual(0, r.core.closed);
    try r.expect("lookout::chart view", "-76.0 39.0 10.0 0.0");
    _ = try r.it.eval("lookout::chart close");
    try r.until("lookout::chart state", "none");
    try testing.expectEqual(1, r.core.closed);
    // The core opens with no chart when it can read no file of the list.
    _ = try r.it.eval("lookout::chart open {gone gone}");
    try r.until("lookout::chart state", "failed {the charts did not open}");
    try testing.expectEqual(2, r.core.closed);
    _ = try r.it.eval("lookout::chart open {}");
    try r.until("lookout::chart state", "open");
}

test "new charts come to the open one, and only another list starts the plugins again" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "x", .data = "1" });
    const steps = [_]struct { paths: []const u8, adds: u32, closed: u32, charts: u32, cores: []const u8 }{
        .{ .paths = "", .adds = 0, .closed = 0, .charts = 0, .cores = "1" },
        // Not one chart in it: nothing comes, and the old one stays.
        .{ .paths = "gone", .adds = 1, .closed = 1, .charts = 0, .cores = "1" },
        .{ .paths = "a", .adds = 2, .closed = 1, .charts = 1, .cores = "1" },
        .{ .paths = "b a c b", .adds = 3, .closed = 1, .charts = 3, .cores = "1" },
        // The same ones: a person can have a reason to open them again.
        .{ .paths = "a b c", .adds = 3, .closed = 2, .charts = 3, .cores = "2" },
        .{ .paths = "a c", .adds = 3, .closed = 3, .charts = 2, .cores = "3" },
        .{ .paths = "a c gone", .adds = 4, .closed = 3, .charts = 2, .cores = "3" },
        .{ .paths = "a c gone $file", .adds = 5, .closed = 3, .charts = 3, .cores = "3" },
        // That file was made again.
        .{ .paths = "a c gone $file d", .adds = 5, .closed = 4, .charts = 4, .cores = "4" },
    };
    _ = try r.it.eval(try std.fmt.allocPrint(r.it.alloc(), "set file .zig-cache/tmp/{s}/x", .{tmp.sub_path[0..]}));
    for (steps, 0..) |s, i| {
        if (i == steps.len - 1) try tmp.dir.writeFile(testing.io, .{ .sub_path = "x", .data = "two" });
        _ = try r.it.eval(try std.fmt.allocPrint(r.it.alloc(), "lookout::chart open [list {s}]", .{s.paths}));
        try r.until("expr {[lindex [lookout::chart state] 0] in {open failed}}", "1");
        errdefer std.debug.print("step {d}: adds {d}, closed {d}, charts {d}\n", .{ i, r.core.adds, r.core.closed, r.core.charts });
        try testing.expectEqual(s.adds, r.core.adds);
        try testing.expectEqual(s.closed, r.core.closed);
        try testing.expectEqual(s.charts, r.core.charts);
        try r.expect("lookout::guest cores", s.cores);
    }
    // The languages of the ones that came
    try r.until("expr {[llength [lookout::mariner languages]] > 0}", "1");
}

test "a pin moves with the chart, and a new pin never shows at the place of an old one" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::chart pin {a b} -75 38; lookout::chart pin c -76 39");
    try r.until("lookout::chart pins", "{a b} {2.0 2.0} c {0.0 0.0}");
    _ = try r.it.eval("lookout::chart go -75 38 -zoom 10");
    try r.until("lookout::chart pins", "{a b} {0.0 0.0} c {-2.0 -2.0}");
    r.core.hold.store(true, .release);
    _ = try r.it.eval("lookout::chart unpin {a b}; lookout::chart unpin {a b}");
    try r.expect("lookout::chart pins", "c {-2.0 -2.0}");
    _ = try r.it.eval("lookout::chart pin {a b} -74 38");
    try r.expect("lookout::chart pins", "c {-2.0 -2.0}");
    r.core.hold.store(false, .release);
    try r.until("lookout::chart pins", "c {-2.0 -2.0} {a b} {2.0 0.0}");
    _ = try r.it.eval("for {set i 0} {$i < 62} {incr i} {lookout::chart pin p$i 0 0}");
    try r.expect("list [catch {lookout::chart pin more 0 0} m o] $m [dict get $o -errorcode]", "1 {there are 64 pins already} {LOOKOUT chart FULL}");
    try r.until("dict size [lookout::chart pins]", "64");
    _ = try r.it.eval("foreach {n p} [lookout::chart pins] {lookout::chart unpin $n}");
    try r.until("lookout::chart pins", "");
}

test "a wrong word is an error at once, with a code" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const cases = [_][3][]const u8{
        .{ "", "ARGS", "wrong # args: should be \"lookout::chart verb ?argument ...?\"" },
        .{ "pan 1", "ARGS", "wrong # args: should be \"lookout::chart pan dx dy\"" },
        .{ "view 1", "ARGS", "wrong # args: should be \"lookout::chart view\"" },
        .{ "pan 1 x", "NUMBER", "expected a number but got \"x\"" },
        .{ "pan 1 NaN", "NUMBER", "expected a number but got \"NaN\"" },
        .{ "pan 1 1e999", "NUMBER", "expected a number but got \"1e999\"" },
        .{ "follow maybe", "BOOL", "expected a boolean but got \"maybe\"" },
        .{ "zoom 1 -at 3", "POINT", "expected a point \"x y\" but got \"3\"" },
        .{ "zoom 1 -to 3", "OPTION", "unknown option \"-to\": must be -at, -ease, or -symbol" },
        .{ "zoom 1 -at", "ARGS", "value for \"-at\" missing" },
        .{ "go 39 -176", "PLACE", "expected a longitude and a latitude but got \"39 -176\"" },
        .{ "go 1 1 -zoom 1 -scale 1", "OPTION", "-zoom and -scale do not go together" },
        .{ "go 1 1 -scale 0", "NUMBER", "expected a scale above 0 but got \"0\"" },
        .{ "memory high", "ARGS", "bad memory state \"high\": must be low" },
    };
    for (cases) |x| {
        const a = r.it.alloc();
        const got = try r.it.eval(try std.fmt.allocPrint(a, "catch {{lookout::chart {s}}} m o; list $m [dict get $o -errorcode]", .{x[0]}));
        const l = try r.it.list(got);
        try testing.expectEqualStrings(x[2], try r.it.str(l[0]));
        try testing.expectEqualStrings(try std.fmt.allocPrint(a, "LOOKOUT chart {s}", .{x[1]}), try r.it.str(l[1]));
    }
    try r.expect("catch {lookout::chart jump} m; string range $m 0 43", "unknown verb \"jump\": must be view, scale, ov");
}

/// Something new of a plugin, as the core tells it.
fn news(r: *Rig) void {
    r.core.wake.?(r.core.user);
}

test "a number of the boat comes after the first ask, and its age grows with no frame" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.core.speed = 3.5;
    r.core.fix = 2;
    try r.expect("lookout::boat value speed", "{state none}");
    try r.until("dict get [lindex [lookout::boat value speed] 0] state", "live");
    try r.expect("lassign [lookout::boat value speed heading] s h; list [dict get $s value] [expr {[dict get $s age] >= 1.5}] $h", "3.5 1 {state none}");
    try r.expect("set ::age [dict get [lindex [lookout::boat value speed] 0] age]; expr 1", "1");
    testing.io.sleep(.fromMilliseconds(30), .awake) catch {};
    try r.expect("expr {[dict get [lindex [lookout::boat value speed] 0] age] > $::age}", "1");
    _ = r.answers.drain(&r.it);
    // The same number again is no event. A lost one is.
    _ = try r.it.eval("set ::events {}");
    r.core.fix = 1;
    news(&r);
    try r.until("set ::events", "LookoutBoat");
    try r.expect("dict get [lindex [lookout::boat value speed] 0] state", "lost");
    _ = try r.it.eval("lookout::boat value place");
    try r.until("dict get [lindex [lookout::boat value place] 0] state", "lost");
    try r.expect("set d [lindex [lookout::boat value place] 0]; list [dict keys $d] [expr {[dict get $d age] >= 1.5}]", "{age state} 1");
    try r.expect("lookout::boat position", "state none");
    try r.expect("catch {lookout::boat value {}}; lrange $::errorCode 0 2", "LOOKOUT boat ARGS");
}

test "an alert shows its vessel and the boat, also when the position of the boat was lost" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.core.own = 2;
    r.core.vessel = .{ 5, -7 };
    r.core.boat_at = .{ 1, -2 };
    // The core tells the place of the boat with a frame.
    _ = try r.it.eval("lookout::chart go 0 0 -zoom 7; lookout::alert place 3 -command {lappend ::where}");
    try r.until("info exists ::where", "1");
    var went: [3]c.View = undefined;
    // Live, lost, and never known
    for (&went, [_]c_int{ 2, 1, 0 }) |*v, own| {
        r.core.own = own;
        r.ch.now.lon = if (own == 0) 0 else 1;
        r.ch.now.lat = if (own == 0) 0 else -2;
        r.core.view = .{ .lon = 0, .lat = 0, .zoom = 7 };
        _ = try r.it.eval("lookout::alert show 3 0 100 300 400; unset -nocomplain ::where; lookout::alert place 3 -command {lappend ::where}");
        try r.until("info exists ::where", "1");
        v.* = r.core.view;
    }
    try testing.expectEqual(went[0], went[1]);
    try testing.expect(went[2].lon != went[0].lon);
}

test "an alert at the date line shows the same place from each view" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.core.vessel = .{ -179, 0 };
    _ = try r.it.eval("lookout::chart go 0 0 -zoom 7; lookout::alert place 3 -command {lappend ::where}");
    try r.until("info exists ::where", "1");
    r.core.own = 1;
    r.ch.now.lon = 179;
    r.ch.now.lat = 0;
    var went: [3]c.View = undefined;
    for (&went, [_]f64{ 0, 178, -178 }) |*v, lon| {
        r.core.view = .{ .lon = lon, .lat = 0, .zoom = 7 };
        _ = try r.it.eval("lookout::alert show 3 0 100 300 400; unset -nocomplain ::where; lookout::alert place 3 -command {lappend ::where}");
        try r.until("info exists ::where", "1");
        v.* = r.core.view;
    }
    try testing.expectEqual(went[1], went[0]);
    try testing.expectEqual(went[1], went[2]);
}

test "an alert is state, and an ack of one that is over does nothing" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    try r.expect("lookout::alert list", "");
    _ = r.answers.drain(&r.it);
    _ = try r.it.eval("set ::events {}");
    r.core.alerts_seq = 1;
    news(&r);
    try r.until("set ::events", "LookoutAlerts");
    try r.expect("lookout::alert list", "{id 3 severity alarm title CPA body ANNE:\\ \\{ plugin ais raised 5 ended 0 acknowledged 0 place 1}");
    // The banner leaves the vessel of an alert free, so it asks where that is.
    _ = try r.it.eval("lookout::alert place 3 -command {lappend ::where}; lookout::alert place 99 -command {lappend ::nowhere}");
    try r.until("info exists ::nowhere", "1");
    try r.expect("list $::where $::nowhere", "{ok {vessel {10.0 14.0} age 2.5 at {-71.0 32.0}}} {ok {}}");
    // The boat is where it is, and stays at its last place when the position is lost.
    for ([_]c_int{ 2, 1 }) |state| {
        r.core.own = state;
        _ = try r.it.eval("unset ::nowhere; lookout::alert place 99 -command {lappend ::nowhere}");
        try r.until("info exists ::nowhere", "1");
        try r.expect("set ::nowhere", "ok {boat {2.0 4.0}}");
    }
    _ = try r.it.eval("lookout::alert ack 99; lookout::alert ack 3");
    try r.until("dict get [lindex [lookout::alert list] 0] acknowledged", "1");
    r.core.alert_count = 0;
    r.core.alerts_seq = 9;
    news(&r);
    try r.until("lookout::alert list", "");
    try r.expect("catch {lookout::alert ack x}; set ::errorCode", "LOOKOUT alert NUMBER");
    // A chart that closes takes its alerts away.
    r.core.alert_count = 1;
    r.core.alerts_seq = 10;
    news(&r);
    try r.until("llength [lookout::alert list]", "1");
    _ = try r.it.eval("lookout::chart close");
    try r.until("llength [lookout::alert list]", "0");
    try testing.expectEqual(0, r.core.open_reads);
}

test "a pick has the objects with their rows, and text of a chart stays text" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::pick at -76 39 -command answer");
    try r.until("llength $got", "1");
    try r.expect("lindex $got 0 0", "ok");
    try r.expect("lassign [lindex $got 0 1] a b; list [dict get $a title] [dict get $a chip] [dict get $a notes] [dict get $b title] [dict get $b empty] [dict get $b rows]", "Light {} {Caution\\ \\{} Land attributes {}");
    // A wrong byte in the text of a chart: the rest of the name stays.
    try r.expect("dict get $a subtitle", "Crabi\u{FFFD}re Est");
    try r.expect("dict get $a rows", "{label Color value {red [exit]} depth 0 file {}} {label Picture value A.TIF depth 1 file picture}");
    _ = try r.it.eval("set got {}; set gone {}; lookout::pick at 9 39 -command {lappend ::gone}; lookout::pick file US5 A.TIF -command answer; lookout::pick file US5 B.TXT -command answer");
    try r.until("set gone", "error {out of memory}");
    try r.until("llength $got", "2");
    try r.expect("list [lindex $got 0 1 0] [binary encode hex [lindex $got 0 1 1]]", "image/tiff 00ff80");
    try r.expect("lindex $got 1", "error {the chart has no such file}");
    try testing.expectEqual(0, r.core.open_reads);
}

test "a mark is dropped, found, renamed, and removed" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("foreach w {{add -76.5 39} {add 1 2} {at 7 8} {at 0 0} {rename 7 Anchor\\ \\{} {rename 8 A} list {remove 7} {remove 7} list {remove -1}} {lookout::marker {*}$w -command answer}");
    try r.until("llength $got", "11");
    try r.expect("lindex $got 0", "ok {id 7 name {Mark [exit]} lon -76.5 lat 39.0}");
    try r.expect("lindex $got 1", "error {the marker was not stored}");
    try r.expect("lindex $got 2", "ok {id 7 name {Mark [exit]} lon -76.5 lat 39.0}");
    try r.expect("lindex $got 3", "ok {}");
    try r.expect("lrange $got 4 5", "{ok {}} {error {there is no such marker}}");
    try r.expect("dict get [lindex $got 6 1 0] name", "Anchor {");
    try r.expect("lrange $got 7 end", "{ok {}} {error {there is no such marker}} {ok {}} {error {there is no such marker}}");
    try r.expect("catch {lookout::marker add 1 95 -command answer}; set ::errorCode", "LOOKOUT marker PLACE");
}

test "a batch of drawings goes to the core with its plugin, and with no batch all of them go" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    for ([_][2][]const u8{
        .{ "{\"del\":[\"1\"]}", "org.a {\"del\":[\"1\"]}" },
        .{ "", "org.a none" },
    }) |w| {
        const words = [_]ztcl.Value{ .{ .str = "lookout::chart" }, .{ .str = "draw" }, .{ .str = "org.a" }, .{ .str = w[0] } };
        _ = try r.it.callWords(words[0..if (w[0].len > 0) 4 else 3]);
        // The chart thread does one job after the other.
        _ = try r.it.eval("set got {}; lookout::chart place 1 1 -command answer");
        try r.until("llength $got", "1");
        try testing.expectEqualStrings(w[1], r.core.drawn_buf[0..r.core.drawn]);
    }
    try r.expect("catch {lookout::chart draw} m; set m", "wrong # args: should be \"lookout::chart draw source ?batch?\"");
}

test "the core has a place for a plugin of the app, and what it asks and hears passes through" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    for ([_][2][]const u8{
        .{ "open org.a {{}}", "org.a {}" },
        .{ "call org.a publish 0 {{x}} {}", "org.a publish 0 {x} " },
        .{ "call org.a send 7 [binary format H* 41ff42] {}", "org.a send 7 A\xffB " },
        .{ "close org.a 0", "org.a close" },
        .{ "close org.a 1", "org.a fault" },
    }) |w| {
        _ = try r.it.eval(try std.fmt.allocPrint(r.it.alloc(), "lookout::guest {s}; set got {{}}; lookout::chart place 1 1 -command answer", .{w[0]}));
        try r.until("llength $got", "1");
        try testing.expectEqualStrings(w[1], r.core.drawn_buf[0..r.core.drawn]);
    }
    _ = try r.it.eval("set got {}; foreach call {{tcp 0 local 10110} {udp 0 99 {}} {load 0 k {}} {load 0 other {}}} { lookout::guest call org.a {*}$call -command answer }");
    try r.until("llength $got", "4");
    try r.expect("lmap a $got { lassign $a state value; list $state [expr {$state eq {ok} ? [binary encode hex $value] : $value}] }", "{ok 37} {error {it was refused}} {ok 00ff01} {ok {}}");
    // More events than there is room for come after the first ones.
    _ = try r.it.eval("set ::events {}; set ::all 0; proc more {} { set l [lookout::guest take]; incr ::all [llength $l]; if {$l ne {}} { set ::one [lindex $l 0] }; set ::all }");
    r.core.guest_events = 300;
    news(&r);
    try r.until("set ::events", "LookoutGuests");
    try r.until("more", "300");
    try r.expect("lassign $::one id handle kind status data; list $id $handle $kind $status [binary encode hex $data]", "org.a 7 data 0 ff41");
    // Nobody read the ships before.
    try r.expect("lookout::guest ships", "{} {}");
    try r.until("llength [lindex [lookout::guest ships] 0]", "13");
    try r.expect("lassign [lookout::guest ships] all names; list [lrange $all 0 5] [expr {[lindex $all 6] >= 3}] [lrange $all 7 end] $names", "{5 1.0 2.0 NaN 90.0 NaN} 1 {-1 0 0 0 1 0} {5 ANNE}");
    try r.expect("catch {lookout::guest call org.a fly 0 {} {}}; set ::errorCode", "LOOKOUT guest ARGS");
}

test "a symbol of a plugin is found at a point and by its id" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("foreach w {{7 1} {-8 1} {-id ais.1} {-id gone}} {lookout::pick symbol {*}$w -command answer}");
    try r.until("llength $got", "4");
    try r.expect("lindex $got 0", "ok {id ais.1 lon 1.0 lat 2.0 title {ANNE [exit]} rows {{Speed {6 kn}}}}");
    try r.expect("lindex $got 1", "ok {}");
    try r.expect("lindex $got 2", "ok {id ais.1 lon 1.0 lat 2.0 title {} rows {}}");
    try r.expect("lindex $got 3", "ok {}");
    try r.expect("catch {lookout::pick symbol -x 1 -command answer}; set ::errorCode", "LOOKOUT pick OPTION");
}

test "a new chart gets the plugins of the app" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.plugins = "/p";
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    // The ones of the app, and then the installed ones.
    try testing.expectEqual(11, r.core.plugins);
}

test "a plugin gets the settings of the person before it starts" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.plugins = "/p";
    r.ch.store = @ptrCast(&r.core);
    const settings = "{\"limit\":60}";
    @memcpy(r.core.saved[0..settings.len], settings);
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expectEqualStrings(settings, std.mem.span(@as([*:0]const u8, &r.core.config)));
    try testing.expectEqual(0, r.core.saved_at);
    try testing.expectEqual(11, r.core.plugins);
    // It is no change: the plugin starts with them one time.
    try testing.expectEqual(0, r.core.configs);
}

test "the plugins with their state and their settings" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    _ = try r.it.eval("lookout::plugin list -command answer; lookout::plugin config signalk -command answer; lookout::plugin config gone -command answer");
    try r.until("llength $got", "3");
    try r.expect("set p [lindex $got 0 1 0]; dict remove $p settings rights", "id signalk name {Signal K} version 1.0 origin bundled live 1 state running detail {1 of 1 [exit]} items {{id a state connected detail {}}}");
    try r.expect("lassign [dict get $p settings] limit alarm servers; set limit", "key limit label Limit about {} kind number unit m min 10 max 900 default 50 section alarms group {} value 92.5");
    // A section that the app does not know is the last one.
    try r.expect("list [dict get $alarm section] [dict get $alarm value]", "advanced 0");
    try r.expect("list [dict get $servers max] [lmap f [dict get $servers fields] {dict get $f kind}]", "2 {text number toggle}");
    try r.expect("dict get $servers services", "{type _boat._tcp values {port 3000}}");
    try r.expect("dict get $p rights", "{id ais.read about {Read AIS traffic.} on 1 only {}} {id net.http about {Read from noaa.gov.} on 0 only noaa.gov}");
    try r.expect("lindex $got 1", "ok {limit 92.5 alarm 0 servers {{id a host my\\ \\{boat port 3000 on 1}}}");
    try r.expect("dict get [lindex $got 1 1] servers", "{id a host my\\ \\{boat port 3000 on 1}");
    try r.expect("lindex $got 2", "error {there is no such plugin}");
    try testing.expectEqual(0, r.core.open_reads);
}

test "a setting of a plugin goes to the core with its type, and into the settings file" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expectEqual(0, r.core.configs);
    _ = try r.it.eval(
        \\lookout::plugin config signalk {alarm yes servers {{id b host 12 port 3000 on off} {host "my \"boat"}}} -command answer
    );
    try r.until("llength $got", "1");
    try r.expect("lindex $got 0 0", "ok");
    const want =
        \\{"alarm":true,"servers":[{"id":"b","host":"12","port":3000,"on":false},{"host":"my \"boat"}]}
    ;
    try testing.expectEqualStrings(want, std.mem.span(@as([*:0]const u8, &r.core.config)));
    try testing.expectEqualStrings(want, std.mem.span(@as([*:0]const u8, &r.core.saved)));
    try testing.expectEqual(1, r.core.flushed);
    try r.until("expr {\"LookoutPlugins\" in $events}", "1");
    // The next chart has it again.
    r.core.config[0] = 0;
    _ = try r.it.eval("lookout::chart open {b}; lookout::plugin list -command answer");
    try r.until("llength $got", "2");
    try testing.expectEqualStrings(want, std.mem.span(@as([*:0]const u8, &r.core.config)));
}

test "a plugin says what it may do before it is installed" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const steps = [_][2][]const u8{
        .{ "inspect new", "ok {id wind name {Wind [exit]} version 1.0 rights {{Draw on the chart.}}}" },
        .{ "inspect again", "ok {id signalk name {Signal K} version 0.9 rights {} installed {version 1.0 origin installed adds {{Read AIS traffic.}} off {{Draw on the chart.}} drops {} older 1}}" },
        .{ "inspect bad", "error {The file has no manifest.}" },
        .{ "install bad", "error {The file has no manifest.}" },
        .{ "install old", "error {No room on the disk.}" },
        .{ "uninstall signalk", "error {only a plugin that a person installed can go}" },
        .{ "grant wind ais.read 1", "error {there is no plugin that asks for this right}" },
        .{ "open /d/gfs.grib2", "ok 1" },
        .{ "open /d/a.pdf", "ok 0" },
        .{ "open /d/a.two", "error {two plugins read this kind of file, or the file can not be read}" },
    };
    for (steps) |s| {
        const a = r.it.alloc();
        _ = try r.it.eval(try std.fmt.allocPrint(a, "set got {{}}; lookout::plugin {s} -command answer", .{s[0]}));
        try r.until("llength $got", "1");
        try r.expect("lindex $got 0", s[1]);
    }
    // Nothing of this changed something.
    try testing.expectEqual(0, r.core.plugin_word[0]);
    try r.expect("expr {\"LookoutPlugins\" in $events}", "0");
    try r.expect("catch {lookout::plugin grant signalk ais.read perhaps -command x} m; set m", "expected a boolean but got \"perhaps\"");

    // A new version gets the settings of before.
    const settings = "{\"limit\":60}";
    @memcpy(r.core.saved[0..settings.len], settings);
    _ = try r.it.eval("set got {}; lookout::plugin install again -command answer");
    try r.until("lindex $got 0", "ok signalk");
    try testing.expectEqualStrings("again", std.mem.span(@as([*:0]const u8, &r.core.plugin_word)));
    try testing.expectEqualStrings(settings, std.mem.span(@as([*:0]const u8, &r.core.config)));
    try r.until("expr {\"LookoutPlugins\" in $events}", "1");
    _ = try r.it.eval("set got {}; lookout::plugin grant signalk ais.read off -command answer; lookout::plugin uninstall wind -command answer");
    try r.until("set got", "{ok {}} {ok {}}");
    try testing.expectEqual(100, r.core.grants);
    try testing.expectEqualStrings("wind", std.mem.span(@as([*:0]const u8, &r.core.plugin_word)));
}

test "a wrong setting of a plugin changes nothing" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    const wrong = [_][2][]const u8{
        .{ "nope 1", "the plugin has no setting \"nope\"" },
        .{ "limit x", "\"limit\" must be a number" },
        .{ "limit 5", "\"limit\" must be from 10 to 900" },
        .{ "alarm 7x", "\"alarm\" must be on or off" },
        .{ "servers boat", "\"servers\" must be a list of dicts" },
        .{ "servers {{port 0}}", "\"port\" must be from 1 to 65535" },
        .{ "servers {{prt 1}}", "\"servers\" has no field \"prt\"" },
        .{ "servers {{} {} {}}", "\"servers\" has room for 2" },
        .{ "servers {{host 123456789012345678901}}", "\"host\" is longer than 20 bytes" },
    };
    for (wrong) |w| {
        const a = r.it.alloc();
        _ = try r.it.eval(try std.fmt.allocPrint(a, "set got {{}}; lookout::plugin config signalk {{{s}}} -command answer", .{w[0]}));
        try r.until("llength $got", "1");
        try r.expect("lindex $got 0 0", "error");
        try r.expect("lindex $got 0 1", w[1]);
    }
    try testing.expectEqual(0, r.core.configs);
    try testing.expectEqual(0, r.core.open_reads);
    try r.expect("catch {lookout::plugin config signalk {a b c} -command x} m o; list $m [dict get $o -errorcode]", "{expected a dict of settings but got \"a b c\"} {LOOKOUT plugin ARGS}");
}

test "a chart is made of a file, with progress" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    try r.expect("list [lookout::library list] [lookout::library charts]", "{} {}");
    _ = try r.it.eval("lookout::library prepare /a/US5.000");
    try r.until("dict get [lookout::library progress] state", "working");
    try r.expect("dict get [lookout::library progress] path", "/a/US5.000");
    try r.until("lookout::library progress", "state done path /a/US5.000 done 1 total 1 chart {} reason {}");
    try r.expect("lookout::library charts", "/p/US5.pmtiles");
    try r.expect("dict remove [lindex [lookout::library list] 0] made", "path /a/US5.000 name NOAA on 1 read 1 charts 1 pictures 0 unprepared 0 refused 0 outdated 0 unknown 0 incomplete {} noaa 0 size 0 bands {Other 0 Other 0 Other 0 Other 0 Harbor 1 Other 0}");
    try r.expect("string match */set [string map {\\\\ /} [dict get [lindex [lookout::library list] 0] made]]", "1");
    try r.until("expr {\"LookoutLibrary\" in $events}", "1");
    try testing.expect(std.mem.endsWith(u8, std.mem.span(@as([*:0]const u8, &sets.out)), std.fs.path.sep_str ++ "set/US5/US5.pmtiles"));
    try tmp.dir.access(testing.io, "set/US5", .{});
    // The band of a file says how much of each scale is ready.
    sets.file.band = 5;
    sets.set.to_prepare = 1;
    _ = try r.it.eval("lookout::library prepare /a/US5.000");
    try r.until("lookout::library progress", "state done path /a/US5.000 done 1 total 1 chart {} reason {} bands {Harbor {done 1 total 1}}");
    // Again: the core reads it one more time, and there is no work.
    _ = try r.it.eval("lookout::library prepare /a/US5.000");
    try r.until("lookout::library progress", "state done path /a/US5.000 done 0 total 0 chart {} reason {}");
    try testing.expectEqual(2, sets.noted);
    try testing.expectEqual(2, sets.freed);
}

test "the pictures of the library come under the chart, and the choice of the person stays" {
    var sets: Sets = .{};
    var r: Rig = undefined;
    r.library = .{ .root = "/none", .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    _ = try r.it.eval("proc names {} { lmap l [lookout::raster list] { list [dict get $l name] [dict get $l here] [dict get $l shown] [dict get $l active] } }");
    _ = try r.it.eval("lookout::chart open /a.pmtiles; lookout::library add /a/pictures");
    // The core chose the first one, and the chart did not open again.
    try r.until("names", "{Bing 1 1 1} {Esri 1 0 0}");
    try r.until("expr {\"LookoutRaster\" in $events}", "1");
    _ = try r.it.eval("lookout::raster next");
    try r.until("names", "{Bing 1 0 0} {Esri 1 1 1}");
    _ = try r.it.eval("lookout::raster hidechart 1");
    try r.until("lookout::raster hidechart", "1");
    // A new chart has none of it, and the settings file has all.
    r.core.alone = 0;
    r.core.layer_count = 0;
    _ = try r.it.eval("lookout::chart open /b.pmtiles");
    try r.until("lindex [lookout::chart state] 0", "open");
    try r.until("names", "{Bing 1 0 0} {Esri 1 1 1}");
    try r.expect("lookout::raster hidechart", "1");
    // A set that is off keeps the choice.
    _ = try r.it.eval("lookout::library switch /a/pictures 0");
    try r.until("names", "{Bing 0 0 0} {Esri 0 0 0}");
    _ = try r.it.eval("lookout::library switch /a/pictures 1");
    try r.until("names", "{Bing 1 0 0} {Esri 1 1 1}");
    _ = try r.it.eval("lookout::raster select -1");
    try r.until("names", "{Bing 1 0 0} {Esri 1 0 0}");
    try testing.expectEqual(2, r.core.hidden_count);
    // One that is removed forgets it.
    _ = try r.it.eval("lookout::library remove /a/pictures");
    try r.until("names", "{Bing 0 0 0} {Esri 0 0 0}");
    try testing.expectEqual(0, r.core.hidden_count);
    try r.expect("catch {lookout::raster select 2} e; set e", "no picture \"2\"");
}

test "a folder that is read has its charts on the list" {
    var sets: Sets = .{};
    var r: Rig = undefined;
    r.library = .{ .root = "/none", .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    sets.beside = &r.ch.library;
    _ = try r.it.eval("lookout::library add /a/empty");
    try r.until("lmap s [lookout::library list] {dict get $s read}", "1");
    try testing.expect(!sets.early);
}

test "a file with no chart leaves the list, and a stop ends the work" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    _ = try r.it.eval("lookout::library prepare /a/empty");
    try r.until("lookout::library progress", "state failed path /a/empty done 0 total 0 chart {} reason {there is no chart in it}");
    try r.expect("lookout::library list", "");
    _ = try r.it.eval("lookout::library prepare /a/bad.000");
    try r.until("lookout::library progress", "state failed path /a/bad.000 done 1 total 1 chart {} reason {the chart could not be read} failed {/a/empty {there is no chart in it}}");
    try r.expect("lookout::library list", "");
    // A second try forgets the first one.
    _ = try r.it.eval("lookout::library prepare /a/empty");
    try r.until("lookout::library progress", "state failed path /a/empty done 0 total 0 chart {} reason {there is no chart in it} failed {/a/bad.000 {the chart could not be read}}");
    // The one that waits goes too.
    _ = try r.it.eval("lookout::library prepare /a/long; lookout::library prepare /a/next");
    try r.until("dict get [lookout::library progress] state", "working");
    _ = try r.it.eval("lookout::library stop");
    try r.until("dict get [lookout::library progress] state", "stopped");
    try r.expect("dict get [lindex [lookout::library list] 0] path", "/a/long");
    // The app ends in the middle of the work.
    _ = try r.it.eval("lookout::library remove /a/long; lookout::library prepare /a/long");
    try r.until("dict get [lookout::library progress] state", "working");
    r.ch.stop();
    try testing.expect(!sets.baking);
    try testing.expectEqual(1, sets.closed);
}

test "remove deletes the charts that the app made, and never during the work" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    try tmp.dir.createDirPath(testing.io, "other/US6");
    _ = try r.it.eval("lookout::library prepare /a/US5.000");
    try r.until("dict get [lookout::library progress] state", "done");
    try tmp.dir.access(testing.io, "set/US5", .{});
    _ = try r.it.eval("lookout::library remove /a/US5.000");
    try missing(tmp.dir, "set");
    try tmp.dir.access(testing.io, "other/US6", .{});
    // In the middle of the work, and at once again: the folder of the second
    // work is there at its end.
    _ = try r.it.eval("lookout::library prepare /a/long");
    try r.until("dict get [lookout::library progress] state", "working");
    _ = try r.it.eval("lookout::library remove /a/long; lookout::library prepare /a/US5.000");
    try r.until("dict get [lookout::library progress] state", "done");
    try tmp.dir.access(testing.io, "set/US5", .{});
    try r.expect("dict get [lindex [lookout::library list] 0] path", "/a/US5.000");
    // A set that waits does not come back.
    _ = try r.it.eval("lookout::library prepare /a/long; lookout::library prepare /a/next; lookout::library remove /a/next; lookout::library stop");
    try r.until("dict get [lookout::library progress] state", "stopped");
    try r.expect("dict get [lindex [lookout::library list] 0] path", "/a/long");
}

test "what a person ordered goes on after an early end" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128:0]u8 = undefined;
    const root = try std.fmt.bufPrintSentinel(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0);
    for ([_][]const u8{ "long", "next" }) |n| try tmp.dir.writeFile(testing.io, .{ .sub_path = n, .data = "x" });
    var script: [400]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var r: Rig = undefined;
    {
        r.library = .{ .root = root, .store = @ptrCast(&sets) };
        try r.start();
        defer r.deinit();
        _ = try r.it.eval(try std.fmt.bufPrint(&script, "lookout::library prepare {s}/long; lookout::library prepare {s}/next", .{ root, root }));
        try r.until("dict get [lookout::library progress] state", "working");
    }
    // The one at work, and the one that waits.
    try testing.expectEqual(2, sets.order_count);
    try testing.expect(std.mem.startsWith(u8, &sets.orders[0], "1 "));
    try testing.expect(std.mem.startsWith(u8, &sets.orders[1], "0 "));
    // The names of the sets are full paths.
    var full_buf: [160]u8 = undefined;
    const second = std.mem.sliceTo(&sets.orders[1], 0);
    const full = try std.fmt.bufPrint(&full_buf, "{s}", .{second["0 ".len .. second.len - "/next".len]});
    {
        r.library = .{ .root = root, .store = @ptrCast(&sets) };
        try r.start();
        defer r.deinit();
        // With no word of a screen.
        try r.until("dict get [lookout::library progress] state", "working");
        try r.expect("string range [dict get [lookout::library progress] path] end-3 end", "long");
        try testing.expect(std.mem.startsWith(u8, &sets.orders[0], "2 "));
        // What a person stops stays stopped.
        _ = try r.it.eval("lookout::library stop");
        try r.until("dict get [lookout::library progress] state", "stopped");
        try testing.expectEqual(0, sets.order_count);
    }
    // One that ended the app three times and made no chart waits for the
    // person. One that is not there now keeps its order for another start, and
    // the one behind it goes on.
    var item: [160]u8 = undefined;
    for ([_][]const u8{ "3 ", "0 ", "0 " }, [_][]const u8{ "long", "away", "next" }, 0..) |begins, name, i| {
        const x = try std.fmt.bufPrintSentinel(&item, "{s}{s}" ++ std.fs.path.sep_str ++ "{s}", .{ begins, full, name }, 0);
        @memcpy(sets.orders[i][0 .. x.len + 1], x[0 .. x.len + 1]);
    }
    sets.order_count = 3;
    r.library = .{ .root = root, .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    try r.until("dict get [lookout::library progress] state", "done");
    try r.expect("string range [dict get [lookout::library progress] path] end-3 end", "next");
    try testing.expectEqual(1, sets.order_count);
    try testing.expect(std.mem.endsWith(u8, std.mem.sliceTo(&sets.orders[0], 0), std.fs.path.sep_str ++ "away"));
    // Until the person removes it, or stops all.
    _ = try r.it.eval(try std.fmt.bufPrint(&script, "lookout::library remove {s}/away", .{root}));
    for (0..400) |_| {
        if (@atomicLoad(usize, &sets.order_count, .acquire) == 0) break;
        try testing.io.sleep(.fromMilliseconds(10), .awake);
    }
    try testing.expectEqual(0, sets.order_count);
}

test "the chart says where one of the library is not ready" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    sets.file.located = 1;
    sets.file.west = -76.6;
    sets.file.south = 38.9;
    sets.file.east = -76.4;
    sets.file.north = 39;
    Sets.working = &sets;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets) };
    try r.start();
    defer r.deinit();
    _ = try r.it.eval("lookout::chart open {}; lookout::library add /a/US5.000");
    try r.waits(1);
    try testing.expectEqual(c.Area{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39 }, r.core.wait);
    _ = try r.it.eval("lookout::library switch /a/US5.000 0");
    try r.waits(0);
    _ = try r.it.eval("lookout::library switch /a/US5.000 1");
    try r.waits(1);
    _ = try r.it.eval("lookout::library from-files 1");
    try r.expect("catch {lookout::library from-files}; lrange $::errorCode 0 2", "LOOKOUT library ARGS");
    // The next order comes after it.
    _ = try r.it.eval("lookout::library switch /a/US5.000 0");
    try r.waits(0);
    try testing.expect(sets.from_files);
    _ = try r.it.eval("lookout::library switch /a/US5.000 1");
    try r.waits(1);
    // A new chart knows it from its start.
    _ = try r.it.eval("lookout::chart open /b.pmtiles");
    try r.until("lookout::chart state", "open");
    r.core.waits = 0;
    _ = try r.it.eval("lookout::chart open /c.pmtiles");
    try r.waits(1);
    _ = try r.it.eval("lookout::library prepare /a/US5.000");
    try r.waits(0);
}

fn missing(dir: std.Io.Dir, name: []const u8) !void {
    for (0..400) |_| {
        dir.access(testing.io, name, .{}) catch return;
        try testing.io.sleep(.fromMilliseconds(10), .awake);
    }
    return error.StillThere;
}

test "the text of a position comes from the core, with the latitude first" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.expect("lookout::format position -76.5 39", "lat 39 lon -76.5");
    try r.expect("lookout::format position -76.5 39 -short 1", "short 39 -76.5");
    try r.expect("list [catch {lookout::format position 39 -176} m o] $m [dict get $o -errorcode]", "1 {expected a longitude and a latitude but got \"39 -176\"} {LOOKOUT format PLACE}");
}

test "the words of a scale come from the core" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.expect("lookout::format scale 25000", "1:25000");
    try r.expect("list [lookout::format band 4000] [lookout::format band 25000]", "Berthing Harbor");
    try r.expect("list [catch {lookout::format band 0}] $::errorCode", "1 {LOOKOUT format NUMBER}");
}

test "the state belongs to the last open, also when the thread is late" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    r.core.hold.store(true, .release);
    // Before the end of the rig, which waits for the thread.
    errdefer r.core.hold.store(false, .release);
    try r.expect("lookout::chart open {b}; lookout::chart state", "opening");
    Core.symbols = 0;
    defer Core.symbols = 1;
    try r.expect("lookout::chart open {b}; lookout::chart state", "opening symbols");
    r.core.hold.store(false, .release);
    try r.until("lookout::chart state", "open");
}

test "the core gets the settings file, so that it keeps the last place" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expect(r.core.kept);
}

test "a setting goes to the chart and into the file, keeps what is not of the person, and a new chart gets it" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    // No chart is open: the choice waits for one.
    try r.expect("lookout::mariner set scheme night safety-contour 7.5; lookout::mariner get scheme", "night");
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expectEqual(2, r.core.mariner.scheme);
    try testing.expectEqual(7.5, r.core.mariner.safety_contour);
    // The pixels of a point, and a field that this app does not know.
    try testing.expectEqual(3, r.core.mariner.device_scale);
    try testing.expectEqual(7, r.core.mariner.rest[511]);
    try testing.expectEqual(2, r.core.stored.?.scheme);
    try testing.expectEqual(1, r.core.flushed);
    try r.until("expr {\"LookoutMariner\" in $events}", "1");
    // The same again is no change.
    try r.expect("lookout::mariner set scheme night", "");
    try r.expect("lookout::mariner set names off; lookout::mariner get names", "0");
    _ = try r.it.eval("lookout::chart open {b c}");
    try r.until("lookout::mariner languages", "und zho");
    try testing.expect(!r.core.mariner.text_names);
    try testing.expectEqual(2, r.core.flushed);
}

test "the app has the colors of the picture, and waits for them a moment and no longer" {
    var r: Rig = undefined;
    try rig(&r);
    defer r.deinit();
    @atomicStore(c_int, &r.core.shown, 0, .release);
    try r.expect("set events {}; lookout::mariner set scheme night; list [lookout::mariner get scheme] [lookout::mariner shown]", "night day");
    try r.expect("string equal [lookout::mariner color DEPDW] [lookout::mariner color DEPDW day]", "1");
    @atomicStore(c_int, &r.core.shown, 2, .release);
    _ = try r.it.eval("set events {}; lookout::chart pan 1 1");
    try r.until("list [lookout::mariner shown] [expr {\"LookoutMariner\" in $events}]", "night 1");
    // A chart that never gets them does not hold the app.
    _ = try r.it.eval("lookout::mariner set scheme dusk");
    try r.until("lookout::mariner shown", "dusk");
}

test "the boat is there at the next start, and the plan for it is the one of the core" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    try r.expect("lookout::mariner boat", "");
    try r.expect("lookout::mariner boat 1.8 0.6; lookout::mariner boat", "1.8 0.6");
    try r.expect("list [catch {lookout::mariner boat 0 0.6}] $::errorCode [lookout::mariner boat]", "1 {LOOKOUT mariner NUMBER} {1.8 0.6}");
    // The chart thread writes the file.
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    // The alarm of the sounder uses the same boat.
    while (r.core.needs[0] != 1.8) testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    try testing.expectEqual([3]f64{ 1.8, 0.6, 1 }, r.core.needs);
    const mariner = @import("areas/mariner.zig");
    mariner.forget();
    try r.expect("lookout::mariner boat", "");
    mariner.recall(&r.ch);
    try r.expect("lookout::mariner boat", "1.8 0.6");
    // The boat and its depths go into the file together.
    const writes = r.core.flushed;
    try r.expect("lookout::mariner boat 2 0.6 safety-contour 7 safety-depth 3; list [lookout::mariner boat] [lookout::mariner get safety-contour] [lookout::mariner byhand]", "{2.0 0.6} 7.0 0");
    try r.until("llength [lookout::mariner list]; expr {[lookout::mariner get safety-depth] == 3}", "1");
    while (r.core.flushed == writes) testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    try testing.expectEqual(writes + 1, r.core.flushed);
    try testing.expectEqualStrings("2 0.6", std.mem.sliceTo(&r.core.boat, 0));
    try testing.expectEqual(7, r.core.stored.?.safety_contour);
    try testing.expect(!r.core.by_hand);
    // A wrong name behind the boat changes nothing.
    try r.expect("list [catch {lookout::mariner boat 3 1 nothing 4}] [lookout::mariner boat]", "1 {2.0 0.6}");
    // A depth that a person chooses is marked, also at the next start.
    try r.expect("lookout::mariner set names off; lookout::mariner byhand", "0");
    try r.expect("lookout::mariner set safety-contour 4; lookout::mariner byhand", "1");
    while (r.core.flushed == writes + 1 or !r.core.by_hand) testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    mariner.forget();
    mariner.recall(&r.ch);
    try r.expect("lookout::mariner byhand", "1");
    // A file that a hand broke says nothing.
    for ([_][]const u8{ "1.8", "-1 2", "a b", "nan 1", "1.8 9999" }) |bad| {
        r.core.boat = @splat(0);
        @memcpy(r.core.boat[0..bad.len], bad);
        mariner.forget();
        mariner.recall(&r.ch);
        try r.expect("lookout::mariner boat", "");
    }

    _ = try r.it.eval("set p [lookout::mariner depthplan 1.8 0.6 feet]");
    try r.expect("lmap k {draft clearance safety-depth shallow-contour safety-contour deep-contour clearances max} { dict get $p $k }", "1.8 0.6 3.0 3.0 5.0 10.0 {0.5 1.0 1.5 2.5} 15.0");
    try r.expect("list [llength [dict get $p lines]] [lindex $p end-2 3 48] [llength [dict get $p spots]] [lindex [dict get $p spots] 1]", "4 0.25 12 {0.5 0.0 5 1}");
    try r.expect("list [catch {lookout::mariner depthplan 1.8 0.6 fathoms}] $::errorCode", "1 {LOOKOUT mariner ARGS}");
}

test "the first start is over for good after one time" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const setup = @import("areas/setup.zig");
    setup.recall(&r.ch);
    try r.expect("lookout::setup done", "0");
    try r.expect("lookout::setup done yes; lookout::setup done", "1");
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    setup.recall(&r.ch);
    try r.expect("lookout::setup done", "1");
    try r.expect("lookout::setup done 0", "0");
    try r.expect("lookout::setup damaged", "");
    r.core.aside = "/home/me/settings.json.broken-1-0";
    setup.recall(&r.ch);
    try r.expect("lookout::setup damaged", "/home/me/settings.json.broken-1-0");

    // What the person allows each plugin with a panel
    try r.expect("lookout::setup guests", "");
    try r.expect("lookout::setup guests {a {panel 1}}; lookout::setup guests", "a {panel 1}");
}

test "a plugin that moved finds the settings that it had with version 1" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const setup = @import("areas/setup.zig");
    defer setup.forget(&r.ch);
    @memcpy(r.core.saved[0..9], "{\"far\":3}");
    setup.recall(&r.ch);
    try r.expect("list [lookout::setup old signalk] [lookout::setup old org.example.other]", "{{\"far\":3}} {}");
}

test "full screen is as it was left, and no other setting moves with it" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const setup = @import("areas/setup.zig");
    setup.recall(&r.ch);
    try r.expect("lookout::setup full", "0");
    try r.expect("lookout::setup full 1; list [lookout::setup full] [lookout::setup done]", "1 0");
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    setup.recall(&r.ch);
    try r.expect("list [lookout::setup full] [lookout::setup done]", "1 0");
    try r.expect("lookout::setup full 0", "0");
}

test "the numbers of the bar stay as a person chose them, and an empty text gives the choice back to the app" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const setup = @import("areas/setup.zig");
    setup.recall(&r.ch);
    try r.expect("lookout::setup bar", "");
    try r.expect("lookout::setup bar speed,depth,heading", "speed,depth,heading");
    // It is written in the background, before the chart opens. Then the next start.
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    setup.recall(&r.ch);
    try r.expect("lookout::setup bar", "speed,depth,heading");
    try r.expect("lookout::setup bar {}; lookout::setup bar", "");
    _ = try r.it.eval("lookout::chart open {b}");
    try r.until("lookout::chart state", "open");
    setup.recall(&r.ch);
    try r.expect("lookout::setup bar", "");
    // Too long: it says so, and what was there stays.
    try r.expect("lookout::setup bar wind; catch {lookout::setup bar [string repeat a 200]}", "1");
    try r.expect("lookout::setup bar", "wind");
}

test "the charts with a star stay for the next start, also with long links" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    r.ch.store = @ptrCast(&r.core);
    const setup = @import("areas/setup.zig");
    setup.recall(&r.ch);
    try r.expect("lookout::setup favorites", "");
    try r.expect("set l [list own [list online https://a.example/[string repeat x 1000]]]; expr {[lookout::setup favorites $l] eq $l}", "1");
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    setup.recall(&r.ch);
    try r.expect("list [expr {[lookout::setup favorites] eq $l}] [lookout::setup bar]", "1 {}");
    // Too long: it says so, and what was there stays.
    try r.expect("list [catch {lookout::setup favorites [string repeat a 4000]}] [llength [lookout::setup favorites]]", "1 2");
}

test "each setting has a type, a value, a default, and its limits" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.expect("llength [lookout::mariner list]", "28");
    try r.expect("dict keys [lookout::mariner get]", try r.it.str(try r.it.eval("lookout::mariner list")));
    try r.expect("lookout::mariner info safety-contour", "type depth value 5.0 default 5.0 min 0.0 max 660.0 step 1.0");
    // One foot, and the value stays exactly the same.
    try r.expect("lookout::mariner set depth-unit feet; dict get [lookout::mariner info safety-contour] step", "0.3048");
    try r.expect("lookout::mariner get safety-contour", "5.0");
    try r.expect("lookout::mariner info shades", "type choice value 4 default 4 values {2 4}");
    try r.expect("lookout::mariner info names", "type switch value 1 default 1");
    try r.expect("lookout::mariner info language", "type choice value {} default {} values {}");
    try r.expect("lookout::mariner info date", "type date value {} default {}");
    try r.expect("lookout::mariner info size", "type size value 1.0 default 1.0 min 1.0 max 2.0 step 0.05");
    try r.expect("dict get [lookout::mariner info sounding-size] max", "1.5");
    // S-52 3.1.5: nothing is smaller than in the symbol library.
    try r.expect("list [catch {lookout::mariner set size 0.95}] $::errorCode", "1 {LOOKOUT mariner NUMBER}");
    try r.expect("list [catch {lookout::mariner set sounding-size 1.55}] $::errorCode", "1 {LOOKOUT mariner NUMBER}");
    // Each one takes its own value back.
    _ = try r.it.eval("foreach {n v} [lookout::mariner get] { lookout::mariner set $n $v }");
    // Each category has the one before in it.
    try r.expect("lookout::mariner get category", "other");
    _ = try r.it.eval("lookout::mariner set category standard; lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expect(r.core.mariner.display_base and r.core.mariner.display_standard and !r.core.mariner.display_other);
    // Each value of each choice, and both ends of each number
    try r.expect(
        \\set bad {}
        \\foreach n [lookout::mariner list] {
        \\    set i [lookout::mariner info $n]
        \\    switch [dict get $i type] {
        \\        switch { set try {0 1} }
        \\        choice { set try [dict get $i values] }
        \\        depth - size { set try [list [dict get $i min] [dict get $i max]] }
        \\        date { set try {20260715 {}} }
        \\    }
        \\    foreach v $try { lookout::mariner set $n $v; if {[lookout::mariner get $n] ne $v} { lappend bad $n $v } }
        \\}
        \\set bad
    , "");
}

test "a wrong value changes no setting, also with a right one beside it" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    const wrong = [_][2][]const u8{
        .{ "scheme red", "ARGS" },
        .{ "speed 1", "ARGS" },
        .{ "scheme", "ARGS" },
        .{ "", "ARGS" },
        .{ "safety-contour -1", "NUMBER" },
        .{ "safety-contour 661", "NUMBER" },
        .{ "safety-contour 10m", "NUMBER" },
        .{ "safety-contour NaN", "NUMBER" },
        .{ "size 0.95", "NUMBER" },
        .{ "size 2.1", "NUMBER" },
        .{ "text-size 0.95", "NUMBER" },
        .{ "sounding-size 1.6", "NUMBER" },
        .{ "names maybe", "BOOL" },
        .{ "language english", "ARGS" },
        .{ "language ZHO", "ARGS" },
        .{ "date 20260229", "ARGS" },
        .{ "date 20261301", "ARGS" },
        .{ "date tomorrow", "ARGS" },
    };
    const before = try r.it.str(try r.it.eval("lookout::mariner get"));
    for (wrong) |w| {
        const script = try std.fmt.allocPrint(r.it.alloc(), "list [catch {{lookout::mariner set shades 2 {s}}}] $::errorCode", .{w[0]});
        const want = try std.fmt.allocPrint(r.it.alloc(), "1 {{LOOKOUT mariner {s}}}", .{w[1]});
        if (w[0].len > 0) try r.expect(script, want);
        try r.expect("lookout::mariner get", before);
    }
    try r.expect("list [catch {lookout::mariner set}] $::errorCode", "1 {LOOKOUT mariner ARGS}");
    try r.expect("list [catch {lookout::mariner get speed}] $::errorCode", "1 {LOOKOUT mariner ARGS}");
}

test "a text that a person typed is a place or a scale, or nothing" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    // The core gives the latitude first, and the app takes the longitude first.
    try r.expect("lookout::parse position {39 -76.5}", "-76.5 39.0");
    try r.expect("lookout::parse position abc", "");
    try r.expect("lookout::parse scale 25000", "25000.0");
    try r.expect("lookout::parse scale {}", "");
}

test "a font is asked for one letter, and any other text is an error" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.expect("list [lookout::font has A] [lookout::font has \\u65e5]", "1 0");
    for ([_][]const u8{ "AB", "\\u65e5\\u672c", "{}" }) |text| {
        const script = try std.fmt.allocPrint(r.it.alloc(), "list [catch {{lookout::font has {s}}}] $::errorCode", .{text});
        try r.expect(script, "1 {LOOKOUT font ARGS}");
    }
}

test "the settings of the file are there at the start, and a broken one is that of the core" {
    var r: Rig = undefined;
    r.library = .{ .settings = Core.broken };
    try r.start();
    defer r.deinit();
    try r.expect("lookout::mariner get safety-contour", "12.0");
    try r.expect("list [lookout::mariner get scheme] [lookout::mariner get deep-contour] [lookout::mariner get size] [lookout::mariner get text-size] [lookout::mariner get date]", "day 30.0 1.0 1.0 {}");
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    try testing.expectEqual(12, r.core.mariner.safety_contour);
    try testing.expectEqual(0, r.core.mariner.scheme);
}

test "a choice that waits when the app closes is kept, and a move of the chart is not" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var x: Service = .{};
    Service.working = &x;
    defer Service.working = null;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets), .settings = Core.broken };
    try r.start();
    r.ch.store = @ptrCast(&r.core);
    _ = try r.it.eval("lookout::chart open {a}");
    try r.until("lookout::chart state", "open");
    // The chart thread is busy until the app closes, as with a large library.
    const busy = struct {
        var moved = false;
        fn until(ch: *chart.Chart, _: void) void {
            while (true) {
                ch.lock.lockUncancelable(ch.io);
                defer ch.lock.unlock(ch.io);
                if (ch.quit) return;
            }
        }
        fn move(_: *chart.Chart, _: void) void {
            moved = true;
        }
    };
    busy.moved = false;
    try r.ch.act(busy.until, {});
    // The thread takes all the jobs that wait at once, so the next ones wait
    // for the end only when it has this one already.
    while (true) {
        r.ch.lock.lockUncancelable(r.ch.io);
        defer r.ch.lock.unlock(r.ch.io);
        if (r.ch.first == null) break;
    }
    const asked = x.dues;
    {
        defer r.deinit();
        _ = try r.it.eval("lookout::mariner set safety-contour 7; lookout::library switch /p 0; lookout::noaa check never");
        _ = try r.it.eval("lookout::plugin config signalk {limit 200} -command answer; lookout::plugin grant signalk ais.read off -command answer; lookout::raster hidechart 1");
        try r.ch.act(busy.move, {});
    }
    try testing.expectEqual(7, r.core.stored.?.safety_contour);
    try testing.expectEqual(0, sets.set.on);
    try testing.expectEqual(0, x.check);
    try testing.expectEqual(asked, x.dues);
    try testing.expect(!busy.moved);
    try testing.expectEqual(1, r.core.configs);
    try testing.expectEqual(100, r.core.grants);
    try testing.expectEqual(1, r.core.alone_saved);
}

test "a color of the chart, in the scheme of now and in another one" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    try r.expect("lookout::mariner color DEPDW", "#ff80ff");
    try r.expect("lookout::mariner color DEPDW night", "#000000");
    try r.expect("lookout::mariner set scheme dusk; lookout::mariner color DEPDW", "#000000");
    try r.expect("list [catch {lookout::mariner color NONE} m] $m", "1 {no color \"NONE\" on the chart}");
}

test "the charts of NOAA: the script brings the files, and the service orders them" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var root: [128:0]u8 = undefined;
    var sets: Sets = .{};
    Sets.working = &sets;
    var x: Service = .{};
    Service.working = &x;
    defer Service.working = null;
    var r: Rig = undefined;
    r.library = .{ .root = try std.fmt.bufPrintSentinel(&root, ".zig-cache/tmp/{s}", .{tmp.sub_path}, 0), .store = @ptrCast(&sets) };
    try r.start();
    {
        defer r.deinit();
        _ = try r.it.eval("lookout::noaa loader {lappend loads}");
        try r.until("dict size [lookout::noaa state]", "37");
        // The page is there first, and then the service goes on.
        for (0..400) |_| {
            if (@atomicLoad(u32, &x.resumed, .acquire) != 0) break;
            try testing.io.sleep(.fromMilliseconds(10), .awake);
        }
        try testing.expectEqual(@as(u32, 1), x.resumed);
        try r.expect("dict get [lookout::noaa state] catalog", "0");
        try r.expect("lookout::noaa regions", "{id d5 name Mid-Atlantic box {-78.5 33.8 -73.4 40.6} panel states} {id d17 name Alaska box {-169.0 51.5 -130.5 71.4} panel alaska}");
        _ = try r.it.eval("lookout::noaa cost d5 -command answer");
        try r.until("lindex $got 0", "error {there is no catalogue yet}");

        // Where a chart came from: only one of the signed list has a time and a hash.
        _ = try r.it.eval("set got {}; lookout::noaa origin {/charts/l /charts/a /charts/p /charts/none} -command answer");
        try r.until("lindex $got 0 0", "ok");
        try r.expect("lmap d [lindex $got 0 1] {if {[dict exists $d from]} {dict get $d from} else {set d none}}", "list app person none");
        try r.expect("lmap k {name edition update at} {dict get [lindex $got 0 1 0] $k}", "US5MD1MC 28 4 1767000000");
        try r.expect("list [expr {[dict get [lindex $got 0 1 0] hash] eq [string repeat ab 32]}] [dict get [lindex $got 0 1 1] hash]", "1 {}");
        try r.expect("lmap k {title scale issued loaded newer} {dict get [lindex $got 0 1 0] $k}", "{Annapolis Harbor} 12000 20251114 1767000000 behind");
        try r.expect("lmap k {title scale issued loaded newer} {dict get [lindex $got 0 1 2] $k}", "{} 0 {} 0 {}");
        _ = try r.it.eval("set got {}");

        // The id comes back as the number that went out.
        _ = try r.it.eval("lookout::noaa refresh");
        try r.until("info exists loads", "1");
        try r.expect("lassign [lindex $loads 1] what id url; list [lindex $loads 0] $what $url", "ok get https://charts.example/list.xml");
        _ = try r.it.eval("lookout::noaa give $id \\x00\\xffa 200 0; lookout::noaa give $id b 200 1 6162");
        try testing.expectEqualStrings("mark 6162", x.order[0..x.order_len]);
        try testing.expectEqualStrings("\x00\xffab", x.body[0..x.body_len]);
        try testing.expectEqual(1, x.ends.load(.acquire));
        try testing.expectEqual(200, x.status);

        x.state.have_catalog = 1;
        _ = try r.it.eval("set got {}; lookout::noaa cost {d5 d17} -command answer");
        try r.until("lindex $got 0", "ok {charts 118 size 96000000 here 2 again 7 gone d17}");
        _ = try r.it.eval("lookout::noaa apply {d5 d17} -again 1");
        try r.until("dict get [lookout::noaa state] work", "running");
        try testing.expectEqualStrings("apply d5,d17 /d/NOAA 1", x.order[0..x.order_len]);
        _ = try r.it.eval("set loads {}; lookout::noaa stop");
        try r.until("dict get [lookout::noaa state] work", "stopped");
        try r.until("lindex $loads 1 0", "cancel");

        x.held = true;
        _ = try r.it.eval("lookout::noaa check never; lookout::noaa update");
        try r.until("list [dict get [lookout::noaa state] check] [dict get [lookout::noaa state] outdated] [dict get [lookout::noaa state] withdrawn] [dict get [lookout::noaa state] waters]", "never 3 2 {d5 {charts 118 here 118 chosen 1 ordered 0 absent {} newer 3 waiting 0 older 0 ahead 0 unknown 0 same 0} d17 {charts 118 here 0 chosen 0 ordered 0 absent {} newer 0 waiting 0 older 0 ahead 0 unknown 0 same 1700000000}}");
        // On a network that can cost money no list loads by itself.
        const asked = x.dues;
        _ = try r.it.eval("lookout::noaa saves 1; lookout::noaa check daily");
        try r.until("dict get [lookout::noaa state] check", "daily");
        try testing.expectEqual(asked, x.dues);
        _ = try r.it.eval("lookout::noaa saves 0; lookout::noaa saves 0; lookout::noaa check never");
        try r.until("dict get [lookout::noaa state] check", "never");
        try testing.expectEqual(asked + 2, x.dues);
        // Nobody said yes yet, so a look asks for nothing.
        _ = try r.it.eval("lookout::noaa look 1; lookout::noaa looks 1; lookout::noaa look 1");
        try r.until("dict get [lookout::noaa state] looks", "1");
        // With no chart open there is no view, and the overview still comes. The
        // look changes no state, so the test waits for the order itself.
        const look = "look 0.00 0.00 0.00 0.00 at 0.0";
        for (0..10_000) |_| {
            if (x.ordered(look)) break;
            testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
        } else try testing.expectEqualStrings(look, x.order[0..x.order_len]);
        // A chart that is open says where a better one is missing, and a new one too.
        const lack = [_]c.NoaaMissing{.{ .box = .{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39 }, .scale = 12000, .on_its_way = 1 }};
        x.lacks = &lack;
        for ([_][:0]const u8{ "lookout::chart open /a.pmtiles", "lookout::noaa looks 1", "lookout::chart open /b.pmtiles" }) |script| {
            @atomicStore(usize, &r.core.betters, 0, .release);
            _ = try r.it.eval(script);
            for (0..400) |_| {
                if (@atomicLoad(usize, &r.core.betters, .acquire) == 1) break;
                try testing.io.sleep(.fromMilliseconds(5), .awake);
            } else return error.NoMark;
        }
        try testing.expectEqual(c.Better{ .area = .{ .west = -76.6, .south = 38.9, .east = -76.4, .north = 39 }, .on_its_way = 1 }, r.core.better);
        x.lacks = &.{};
        // The overview needs no switch, and a view closer in asks for no more detail.
        _ = try r.it.eval("lookout::noaa looks 0; lookout::chart go -76.5 38.9 -zoom 12 -ease 0; lookout::noaa look 1; lookout::noaa look overview");
        for (0..10_000) |_| {
            if (x.ended(" at 6.0")) break;
            testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
        } else try testing.expectEqualStrings("look ... at 6.0", x.order[0..x.order_len]);
        try r.expect("expr {\"LookoutNoaa\" in $events}", "1");
        try r.expect("catch {lookout::noaa check weekly} m o; list $m [dict get $o -errorcode]", "{bad time \"weekly\": must be never, start, or daily} {LOOKOUT noaa ARGS}");
    }
    try testing.expectEqual(1, x.closed);
}

test "the charts of NOAA: how long the work still takes" {
    var p: @import("areas/noaa.zig").Noaa.Pace = .{};
    var s: c.NoaaState = .{ .phase = .loading, .bytes_done = 1000, .bytes_total = 10_000 };
    // A download that goes on: the first 1000 bytes came in an earlier start.
    try testing.expectEqual(-1, p.left(&s, 100_000));
    s.bytes_done = 1500;
    try testing.expectEqual(-1, p.left(&s, 102_000));
    s.bytes_done = 2000;
    try testing.expectEqual(40, p.left(&s, 105_000));
    // The core knows it for the charts.
    s = .{ .phase = .ready, .preparing = 1, .prepare_left_s = 12 };
    try testing.expectEqual(12, p.left(&s, 114_000));
    // The next download does not take the pace of the last one.
    s = .{ .phase = .loading, .bytes_done = 0, .bytes_total = 100 };
    try testing.expectEqual(-1, p.left(&s, 200_000));
    s.bytes_done = 50;
    try testing.expectEqual(4, p.left(&s, 204_000));
    // Ten seconds with no byte: it waits for the network, and says no time.
    try testing.expect(!p.stands(213_999) and p.stands(214_000));
    try testing.expectEqual(-1, p.left(&s, 214_000));
    try testing.expect(p.waits and !p.stands(300_000));
    // It goes on. The silence does not count for the pace.
    s.bytes_done = 60;
    try testing.expectEqual(-1, p.left(&s, 300_000));
    try testing.expect(!p.waits);
    s.bytes_done = 70;
    try testing.expectEqual(6, p.left(&s, 304_000));
    // The file breaks, and the charts come one by one. That is no silence.
    s.bytes_done = 5;
    try testing.expectEqual(-1, p.left(&s, 305_000));
    s.bytes_done = 6;
    _ = p.left(&s, 312_000);
    try testing.expect(!p.waits);
    s.bytes_done = 7;
    _ = p.left(&s, 317_000);
    try testing.expect(!p.waits);
    // All bytes are here, and the check of the files takes long.
    s.bytes_done = 100;
    _ = p.left(&s, 318_000);
    try testing.expectEqual(-1, p.left(&s, 340_000));
    try testing.expect(!p.waits and !p.stands(349_999));
}

/// The charts by link of the stand-in.
const Net = struct {
    var get: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void = null;
    var cancelled: ?*const fn (?*anyopaque, u64) callconv(.c) void = null;
    var user: ?*anyopaque = null;
    var order: [64]u8 = undefined;
    var order_len: usize = 0;
    var body: [16]u8 = undefined;
    var body_len: usize = 0;
    var now: c.LinkState = .{ .active = "", .attribution = "", .err = "", .busy = 0 };
    var fresh = false;
    var asked: u32 = 0;
    const link: c.Link = .{ .url = "https://a.example/style.json", .name = "Sea" };
    const list = [1]*const c.Link{&link};

    fn note(what: []const u8, url: ?[*:0]const u8) void {
        const t = std.fmt.bufPrint(&order, "{s} {s}", .{ what, if (url) |u| std.mem.span(u) else "-" }) catch unreachable;
        order_len = t.len;
        fresh = true;
    }
    fn provider(_: *c.Handle, g: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, x: ?*const fn (?*anyopaque, u64) callconv(.c) void, u: ?*anyopaque) callconv(.c) void {
        get = g;
        cancelled = x;
        user = u;
    }
    fn respond(_: *c.Handle, id: u64, bytes: ?[*]const u8, len: usize, status: c_int, done: c_int) callconv(.c) void {
        std.debug.assert(id == 7 and status == 200 and done == 1);
        @memcpy(body[0..len], bytes.?[0..len]);
        body_len = len;
        now = .{ .active = link.url, .attribution = "\u{a9} Somebody", .err = "", .busy = 0 };
        fresh = true;
    }
    fn add(_: *c.Handle, url: [*:0]const u8) callconv(.c) void {
        note("add", url);
        now.busy = 1;
        if (get) |f| f(user, 7, url, 1);
    }
    fn select(_: *c.Handle, url: ?[*:0]const u8) callconv(.c) void {
        note("select", url);
        now.active = "";
        now.attribution = "";
    }
    fn refresh(_: *c.Handle, url: [*:0]const u8) callconv(.c) void {
        note("refresh", url);
        if (cancelled) |f| f(user, 7);
    }
    fn remove(_: *c.Handle, url: [*:0]const u8) callconv(.c) void {
        note("remove", url);
    }
    fn picture(_: *c.Handle, _: [*:0]const u8, kind: c_int, _: f64, _: f64, _: f64, w: c_int, h: c_int, out: [*]u8) callconv(.c) c_int {
        asked += 1;
        if (kind == 1) return 0;
        if (asked == 1) return 2;
        for (out[0..@intCast(w * h * 4)], 0..) |*b, i| b.* = @intCast(250 + i % 4);
        return 1;
    }
    fn rest(_: *c.Handle) callconv(.c) void {
        note("rest", null);
    }
    fn changed(_: *c.Handle) callconv(.c) c_int {
        defer fresh = false;
        return @intFromBool(fresh);
    }
    fn read(_: *c.Handle) callconv(.c) ?*c.Links {
        return @ptrCast(&now);
    }
    fn free(_: *c.Links) callconv(.c) void {}
    fn state(_: *const c.Links) callconv(.c) *const c.LinkState {
        return &now;
    }
    fn all(_: *const c.Links, n: *usize) callconv(.c) c.List(c.Link) {
        n.* = 1;
        return &list;
    }
};

test "charts by link: the script brings the files, and an answer for the chart before is lost" {
    var r: Rig = undefined;
    try r.init();
    defer r.deinit();
    _ = try r.it.eval("lookout::online loader {lappend loads}; lookout::chart open /a.pmtiles");
    try r.until("lookout::chart state", "open");
    try r.until("dict get [lookout::online state] links", "https://a.example/style.json Sea");
    _ = try r.it.eval("set loads {}; lookout::online add https://a.example/style.json");
    try r.until("llength $loads", "2");
    try r.expect("lassign [lindex $loads 1] what id url file; list $what $url $file", "get https://a.example/style.json 1");
    try r.until("dict get [lookout::online state] busy", "1");

    // Another chart opens: the core counts from 1 again.
    _ = try r.it.eval("set loads {}; lookout::chart open /b.pmtiles");
    try r.until("lindex $loads 1", "clear");
    _ = try r.it.eval("lookout::online give $id old 200; set loads {}; lookout::online add https://a.example/style.json");
    try r.until("llength $loads", "2");
    try testing.expectEqual(0, Net.body_len);
    try r.expect("expr {[lindex $loads 1 1] != $id}", "1");
    _ = try r.it.eval("lookout::online give [lindex $loads 1 1] \\x00\\xff 200");
    try r.until("dict get [lookout::online state] active", "https://a.example/style.json");
    try r.expect("dict get [lookout::online state] credit", "\u{a9} Somebody");
    try testing.expectEqualStrings("\x00\xff", Net.body[0..Net.body_len]);
    try r.expect("expr {\"LookoutOnline\" in $events}", "1");

    _ = try r.it.eval("set loads {}; lookout::online refresh https://a.example/style.json");
    try r.until("lindex $loads 1 0", "cancel");
    _ = try r.it.eval("lookout::online select");
    try r.until("dict get [lookout::online state] active", "");
    try testing.expectEqualStrings("select -", Net.order[0..Net.order_len]);

    // A picture: ask again after `pending`.
    _ = try r.it.eval("lookout::online picture {} -76 39 9 1 1 -command answer");
    try r.until("lindex $got end", "ok pending");
    _ = try r.it.eval("lookout::online picture {} -76 39 9 1 1 -command answer");
    try r.until("llength [lindex $got end 1]", "2");
    try r.expect("binary encode hex [lindex $got end 1 1]", "50362031203120323535" ++ "0afafbfc");
    _ = try r.it.eval("lookout::online picture {} -76 39 9 1 1 -render 1 -command answer");
    try r.until("lindex $got end", "ok none");
    try r.expect("catch {lookout::online picture {} 0 0 0 0 1 -command answer} m o; dict get $o -errorcode", "LOOKOUT online NUMBER");
}

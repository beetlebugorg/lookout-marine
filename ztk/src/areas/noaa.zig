//! `lookout::noaa`: the charts of NOAA. The core has the service: it reads the
//! catalogue, says what the waters cost, orders the files, unpacks them, and
//! makes the charts. This file passes the calls on and has no rule of its own.
//!
//! The core opens no connection. `loader CMD` gives it the one of the script
//! (`app/net.tcl`): `CMD ok {get ID URL}` asks for a file, `CMD ok
//! {cancel ID}` says that nobody needs it any more, and `give ID BYTES STATUS
//! DONE` answers, in as many pieces as the script likes.
//!
//! The service borrows the chart sets, so it runs on the chart thread as they do.

const std = @import("std");
const ztcl = @import("ztcl");
const chart = @import("../chart.zig");
const command = @import("../command.zig");
const core = @import("../c.zig");
const state = @import("../state.zig");
const Loader = @import("../loader.zig").Loader;
const Chart = chart.Chart;
const Data = chart.Data;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;
const Allocator = std.mem.Allocator;

pub const run = command.area("noaa", .{
    .state = now,
    .regions = regions,
    .loader = loader,
    .give = give,
    .refresh = refresh,
    .cost = cost,
    .origin = origin,
    .apply = apply,
    .update = update,
    .check = check,
    .look = look,
    .looks = looks,
    .saves = saves,
    .stop = stop,
});

/// The service, on the chart thread. The main thread reads `state`, and gives
/// the pieces of a file to `n`.
pub const Noaa = struct {
    api: *const core.NoaaApi,
    /// Where the files go, or null: then nothing loads.
    folder: ?[:0]const u8 = null,
    n: std.atomic.Value(?*core.Noaa) = .init(null),
    state: state.List,
    loader: Loader = .{},
    /// `Library.changes` at the last look.
    seen: u32 = 0,
    /// When the core gets the next chance to look for new editions. An app on a
    /// panel runs for weeks, and a boat finds its network again after days.
    due_at: i64 = std.math.maxInt(i64),
    /// True on a network that can cost money. The list of NOAA has 10 MB, and the
    /// look for new editions waits then.
    saves: bool = false,
    pace: Pace = .{},
    /// When a look tries again after a fault. The core wakes nobody for it.
    again_at: i64 = std.math.maxInt(i64),
    const hour = 60 * 60 * 1000;

    pub fn open(x: *Noaa, ch: *Chart) void {
        x.n.store(x.api.open(ch.store, ch.library.sets orelse return), .release);
        x.due_at = ch.clock() + hour;
        if (x.n.load(.acquire)) |n| {
            var s: core.NoaaState = .{};
            x.api.poll(n, &s);
            // Everybody has the key of a test, so a release must not take a list with it.
            if (s.store == .tests and !std.mem.startsWith(u8, @embedFile("build.txt"), "Build of ")) {
                std.debug.print("lookout: this release has a store of charts with a key for tests\n", .{});
                std.process.exit(1);
            }
        }
        x.publish(ch);
    }

    /// Before the end of the sets. No script runs any more.
    pub fn close(x: *Noaa, ch: *Chart) void {
        if (x.n.swap(null, .acq_rel)) |n| x.api.close(n);
        x.loader.deinit(ch.gpa);
    }

    pub fn step(x: *Noaa, ch: *Chart) void {
        const n = x.n.load(.acquire) orelse return;
        var changed = x.api.changed(n) != 0;
        if (x.seen != ch.library.changes or ch.clock() >= x.due_at) {
            x.seen = ch.library.changes;
            x.due_at = ch.clock() + hour;
            x.due(n);
            changed = true;
        }
        if (ch.clock() >= x.again_at) {
            x.again_at = std.math.maxInt(i64);
            changed = true;
        }
        if (changed or x.pace.stands(ch.clock())) x.publish(ch);
    }

    /// The look for new editions, when it is time for one.
    fn due(x: *Noaa, n: *core.Noaa) void {
        if (!x.saves) _ = x.api.update_due(n);
    }

    /// When `step` has the next work with no call of the core.
    pub fn wake(x: *const Noaa) i64 {
        return @min(x.due_at, x.pace.silentAt(), x.again_at);
    }

    /// How fast this download goes. One that goes on after a start has bytes
    /// that this run did not load.
    pub const Pace = struct {
        loads: bool = false,
        began: i64 = 0,
        from: u64 = 0,
        /// The bytes of the last look, and when the last ones came.
        got: u64 = 0,
        got_at: i64 = 0,
        /// The state says that the download waits for the network.
        waits: bool = false,
        /// A download with no byte for this long waits for the network.
        const silence = 10_000;

        /// When the download has no byte for too long, or never.
        fn silentAt(p: *const Pace) i64 {
            return if (p.loads and !p.waits) p.got_at + silence else std.math.maxInt(i64);
        }

        /// True when the state has to say that nothing comes any more.
        pub fn stands(p: *const Pace, now_ms: i64) bool {
            return now_ms >= p.silentAt();
        }

        /// The seconds that are left of the work of S at NOW, or -1 as long as
        /// nobody can tell. The core knows it for the charts.
        pub fn left(p: *Pace, s: *const core.NoaaState, now_ms: i64) i64 {
            if (s.phase != .loading) {
                p.* = .{};
                return s.prepare_left_s;
            }
            // The count goes back when a file breaks and comes again in parts.
            if (!p.loads or s.bytes_done < p.got) p.* = .{ .loads = true, .began = now_ms, .from = s.bytes_done, .got = s.bytes_done, .got_at = now_ms };
            if (s.bytes_done > p.got) {
                // The time of the silence says nothing about the network of now.
                if (p.waits) p.* = .{ .loads = true, .began = now_ms, .from = p.got };
                p.got = s.bytes_done;
                p.got_at = now_ms;
            }
            // With all bytes here, the core checks the files, and nothing waits.
            if (s.bytes_done >= s.bytes_total) p.got_at = now_ms;
            p.waits = now_ms - p.got_at >= silence;
            if (p.waits) return -1;
            const own = s.bytes_done - p.from;
            const ms = now_ms - p.began;
            if (ms < 3000 or own == 0 or s.bytes_done >= s.bytes_total) return -1;
            const per = @as(f64, @floatFromInt(ms)) / 1000 / @as(f64, @floatFromInt(own));
            return @trunc(@min(per * @as(f64, @floatFromInt(s.bytes_total - s.bytes_done)), 1e9));
        }
    };

    fn publish(x: *Noaa, ch: *Chart) void {
        if (x.n.load(.acquire) == null) return;
        if (ch.h) |h| x.mark(ch, h);
        x.copyState(ch) catch return;
        ch.answers.changed(.{ .LookoutNoaa = true });
    }

    /// The chart says where a better one exists and does not draw.
    pub fn mark(x: *Noaa, ch: *Chart, h: *core.Handle) void {
        const n = x.n.load(.acquire) orelse return;
        var list: [200]core.NoaaMissing = undefined;
        var places: [list.len]core.Better = undefined;
        const count = @min(x.api.look_missing(n, &list, list.len), list.len);
        for (list[0..count], places[0..count]) |l, *p| {
            p.* = .{ .area = .{ .west = l.box.west, .south = l.box.south, .east = l.box.east, .north = l.box.north }, .on_its_way = l.on_its_way };
        }
        ch.api.set_better(h, &places, count);
    }

    fn copyState(x: *Noaa, ch: *Chart) Allocator.Error!void {
        const n = x.n.load(.acquire) orelse return;
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        var s: core.NoaaState = .{};
        x.api.poll(n, &s);
        x.again_at = if (s.look_wait_s > 0) ch.clock() + @as(i64, s.look_wait_s) * 1000 else std.math.maxInt(i64);
        // A store allows so many files in a minute, and the core asks for the next ones only
        // when somebody calls it.
        if (s.store != .noaa and s.phase == .loading) x.again_at = ch.clock() + 500;
        var all: ?[*]const core.NoaaRegion = null;
        const count = x.api.regions(&all);
        const waters = try a.alloc(Data.Field, count);
        for (waters, 0..) |*w, i| {
            const id = all.?[i].id.?;
            var h: core.NoaaHeld = .{};
            _ = x.api.region_state(n, id, &h);
            w.* = .{
                std.mem.span(id),
                .{
                    .dict = try a.dupe(Data.Field, &.{
                        .{ "charts", .{ .int = h.cells } },
                        .{ "here", .{ .int = h.held } },
                        // A water that is still on its way is chosen too.
                        .{ "chosen", .{ .int = h.recorded | h.on_its_way } },
                        .{ "ordered", .{ .int = h.ordered } },
                        // The names of the charts that the store has no file of
                        .{ "absent", if (s.store == .noaa) .{ .list = &.{} } else try x.names(a, n, .absent, id) },
                        .{ "newer", .{ .int = h.newer } },
                        .{ "waiting", .{ .int = h.waiting } },
                        .{ "older", .{ .int = h.older_engine } },
                        .{ "ahead", .{ .int = h.ahead } },
                        .{ "unknown", .{ .int = h.unknown } },
                        .{ "same", .{ .int = h.same_at } },
                    }),
                },
            };
        }
        const list = try a.dupe(Data, &.{.{
            .dict = try a.dupe(Data.Field, &.{
                .{ "catalog", .{ .int = s.have_catalog } },
                .{ "reading", .{ .int = @intFromBool(s.phase == .reading) } },
                .{ "problem", .{ .text = try a.dupe(u8, std.mem.sliceTo(&s.catalog_error, 0)) } },
                .{ "work", .{ .text = @tagName(s.outcome) } },
                .{ "loading", .{ .int = @intFromBool(s.phase == .loading) } },
                .{ "done", .{ .int = s.done } },
                .{ "total", .{ .int = s.total } },
                .{ "failed", .{ .int = s.failed } },
                .{ "bytes", .{ .int = @intCast(s.bytes_done) } },
                .{ "size", .{ .int = @intCast(s.bytes_total) } },
                .{ "preparing", .{ .int = s.preparing } },
                .{ "prepared", .{ .int = s.prepared } },
                .{ "toprepare", .{ .int = s.to_prepare } },
                .{ "left", .{ .int = x.pace.left(&s, ch.clock()) } },
                .{ "waits", .{ .int = @intFromBool(x.pace.waits) } },
                .{ "bands", try ch.library.bandData(a, &s.band_done, &s.band_total) },
                .{ "reason", .{ .text = try a.dupe(u8, std.mem.sliceTo(&s.err, 0)) } },
                .{ "run", .{ .int = s.run } },
                .{ "removing", .{ .int = s.removing } },
                .{ "check", .{ .text = cadences[@intCast(std.math.clamp(x.api.update_check(n), 0, 2))] } },
                .{ "checking", .{ .int = s.update_checking } },
                .{ "checked", .{ .int = s.update_checked_at } },
                .{ "outdated", .{ .int = x.api.outdated(n) } },
                .{ "updatesize", .{ .int = std.math.lossyCast(i64, x.api.update_size(n)) } },
                // The names of the charts that are older than NOAA's, and of those that a
                // person ordered and that did not come
                .{ "behind", try x.names(a, n, .behind, "") },
                .{ "unloaded", try x.names(a, n, .unloaded, "") },
                .{ "cancelled", try x.names(a, n, .cancelled, "") },
                .{ "withdrawn", .{ .int = x.api.withdrawn(n) } },
                .{ "looks", .{ .int = x.api.looks(n) } },
                .{ "look", .{ .text = @tagName(s.look) } },
                // When the list of charts came, in seconds
                .{ "listed", .{ .int = s.checked_at } },
                .{ "lacks", .{ .int = s.look_missing } },
                .{ "again", .{ .int = s.look_wait_s } },
                // The work started by itself, and nobody ordered it.
                .{ "own", .{ .int = s.look_run } },
                // `noaa`, or `store` for copies with a signed list, or `tests`
                .{ "from", .{ .text = @tagName(s.store) } },
                .{ "seen", .{ .int = s.store_looked_at } },
                // The one chart of the download, or nothing for more
                .{ "chart", .{ .text = try a.dupe(u8, std.mem.sliceTo(&s.chart, 0)) } },
                .{ "waters", .{ .dict = waters } },
            }),
        }});
        x.state.put(&arena, list);
    }

    fn names(x: *Noaa, a: Allocator, n: *core.Noaa, of: core.NoaaNames, region: [*:0]const u8) Allocator.Error!Data {
        const all = try a.alloc(core.NoaaName, x.api.names(n, of, region, null, 0));
        @memset(all, .{});
        const count = @min(x.api.names(n, of, region, all.ptr, all.len), all.len);
        const out = try a.alloc(Data, count);
        for (all[0..count], out) |*c, *o| o.* = .{ .text = std.mem.sliceTo(&c.text, 0) };
        return .{ .list = out };
    }

    // The core calls these two with its lock held, so they only leave a word for
    // the main thread.
    fn get(user: ?*anyopaque, id: u64, url: [*:0]const u8, _: c_int) callconv(.c) void {
        const ch: *Chart = @ptrCast(@alignCast(user.?));
        ch.noaa.loader.tell(ch.answers, &.{ .{ .text = "get" }, word(id), .{ .text = std.mem.span(url) } }) catch if (ch.noaa.n.load(.acquire)) |n| ch.noaa.api.http_respond_chunk(n, id, null, 0, 0, 1);
    }
    fn cancel(user: ?*anyopaque, id: u64) callconv(.c) void {
        const ch: *Chart = @ptrCast(@alignCast(user.?));
        ch.noaa.loader.tell(ch.answers, &.{ .{ .text = "cancel" }, word(id) }) catch {};
    }
    /// The id has 64 bits with no sign.
    fn word(id: u64) Data {
        return .{ .int = @bitCast(id) };
    }
};

const cadences = [_][]const u8{ "never", "start", "daily" };
const Command = struct { command: []const u8 = "" };

// ---- Commands ------------------------------------------------------------------

fn now(c: Call) Result {
    try c.count(0, 0, "");
    const one = try c.it.list(try command.app.chart.noaa.state.value(c.it));
    return if (one.len > 0) one[0] else .empty;
}

/// They never change.
fn regions(c: Call) Result {
    try c.count(0, 0, "");
    var all: ?[*]const core.NoaaRegion = null;
    const n = command.app.chart.noaa.api.regions(&all);
    const out = try c.it.alloc().alloc(ztcl.Value, n);
    for (out, 0..) |*o, i| {
        const r = all.?[i];
        o.* = try c.list(.{
            "id",  std.mem.span(r.id orelse ""),                      "name",  std.mem.span(r.name orelse ""),
            "box", try c.list(.{ r.west, r.south, r.east, r.north }), "panel",
            @as([]const u8, switch (r.panel) {
                1 => "alaska",
                2 => "hawaii",
                else => "states",
            }),
        });
    }
    return ztcl.value.newList(c.it.alloc(), out);
}

fn loader(c: Call) Result {
    try c.count(1, 1, "command");
    try command.app.chart.act(loaderJob, try c.text(0));
    return .empty;
}

fn give(c: Call) Result {
    try c.count(4, 5, "id bytes status done ?mark?");
    const x = &command.app.chart.noaa;
    const id: u64 = @bitCast(try c.whole(0));
    const bytes = try ztcl.more.toBytes(c.it, try c.text(1));
    const status = std.math.cast(c_int, try c.whole(2)) orelse 0;
    const done = try c.boolean(3);
    const mark = if (c.args.len > 4) try c.it.alloc().dupeSentinel(u8, try c.text(4), 0) else null;
    // The core copies the bytes, and takes no lock.
    const n = x.n.load(.acquire) orelse return .empty;
    if (mark) |m| x.api.http_respond_mark(n, id, m);
    x.api.http_respond_chunk(n, id, bytes.ptr, bytes.len, status, @intFromBool(done));
    return .empty;
}

fn refresh(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.act(refreshJob, {});
    return .empty;
}

fn cost(c: Call) Result {
    try c.count(3, 3, "ids -command cmd");
    try command.app.chart.ask((try c.options(1, Command)).command, costJob, try ids(c));
    return .empty;
}

/// A dict for each path of `library charts`, for the few that a page shows. `from` is
/// `list` for a chart that was on the signed list, `app` for another one that the app
/// loaded, and `person` for one that a person added. Empty for a path with no chart.
fn origin(c: Call) Result {
    try c.count(3, 3, "paths -command cmd");
    const a = c.it.alloc();
    const words = try c.it.list(c.args[0]);
    const paths = try a.alloc([:0]const u8, words.len);
    for (words, paths) |w, *p| p.* = try a.dupeSentinel(u8, try c.it.str(w), 0);
    try command.app.chart.ask((try c.options(1, Command)).command, originJob, paths);
    return .empty;
}

fn apply(c: Call) Result {
    try c.count(1, 3, "ids ?-again bool?");
    const o = try c.options(1, struct { again: bool = false });
    try command.app.chart.act(applyJob, Order{ .ids = try ids(c), .again = o.again });
    return .empty;
}

fn update(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.act(updateJob, {});
    return .empty;
}

fn check(c: Call) Result {
    try c.count(1, 1, "never|start|daily");
    const word = try c.text(0);
    for (cadences, 0..) |x, i| if (std.mem.eql(u8, x, word)) {
        try command.app.chart.keep(checkJob, @as(c_int, @intCast(i)));
        return .empty;
    };
    return c.fail("ARGS", "bad time \"{s}\": must be never, start, or daily", .{word});
}

fn looks(c: Call) Result {
    try c.count(1, 1, "bool");
    try command.app.chart.keep(looksJob, try c.boolean(0));
    return .empty;
}

/// 1 on a network that can cost money: no look for new editions by itself.
fn saves(c: Call) Result {
    try c.count(1, 1, "bool");
    try command.app.chart.act(savesJob, try c.boolean(0));
    return .empty;
}

fn look(c: Call) Result {
    try c.count(1, 1, "bool|overview");
    const overview = std.mem.eql(u8, try c.text(0), "overview");
    try command.app.chart.act(lookJob, @as(Look, if (overview) .overview else if (try c.boolean(0)) .all else .none));
    return .empty;
}

fn stop(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.act(stopJob, {});
    return .empty;
}

/// A list of ids, as the core reads it: with commas.
fn ids(c: Call) ztcl.Error![:0]const u8 {
    const a = c.it.alloc();
    const words = try c.it.list(c.args[0]);
    const texts = try a.alloc([]const u8, words.len);
    for (words, texts) |w, *t| t.* = try c.it.str(w);
    return std.mem.joinZ(a, ",", texts);
}

// ---- Jobs, on the chart thread --------------------------------------------------

const Order = struct { ids: [:0]const u8, again: bool };

fn loaderJob(ch: *Chart, words: []const u8) void {
    const x = &ch.noaa;
    const n = x.n.load(.acquire) orelse return;
    x.loader.set(ch.gpa, words) catch return;
    x.api.set_http_provider(n, Noaa.get, Noaa.cancel, Chart.wake, ch);
    // A download that the last run of the app did not finish goes on.
    if (x.folder) |folder| x.api.@"resume"(n, folder);
    x.due(n);
    x.publish(ch);
}
fn refreshJob(ch: *Chart, _: void) void {
    if (ch.noaa.n.load(.acquire)) |n| ch.noaa.api.refresh(n);
    ch.noaa.publish(ch);
}
fn applyJob(ch: *Chart, o: Order) void {
    const x = &ch.noaa;
    if (x.n.load(.acquire)) |n| _ = x.api.apply(n, o.ids, x.folder orelse return, @intFromBool(o.again));
    x.publish(ch);
}
fn updateJob(ch: *Chart, _: void) void {
    const x = &ch.noaa;
    if (x.n.load(.acquire)) |n| x.api.update(n, x.folder orelse return);
    x.publish(ch);
}
fn checkJob(ch: *Chart, cadence: c_int) void {
    const x = &ch.noaa;
    if (x.n.load(.acquire)) |n| {
        x.api.set_update_check(n, cadence);
        if (!ch.closes) x.due(n);
    }
    x.publish(ch);
}
fn looksJob(ch: *Chart, on: bool) void {
    if (ch.noaa.n.load(.acquire)) |n| ch.noaa.api.set_looks(n, @intFromBool(on));
    ch.noaa.publish(ch);
}
fn savesJob(ch: *Chart, on: bool) void {
    const x = &ch.noaa;
    if (x.saves == on) return;
    x.saves = on;
    if (x.n.load(.acquire)) |n| x.due(n);
    x.publish(ch);
}
/// What may load by itself. `all` needs the switch of the person. `overview` needs
/// none: the app asks for it when the person accepts NOAA's agreement.
const Look = enum { none, overview, all };

/// The charts of what the screen shows, or no more of them.
fn lookJob(ch: *Chart, what: Look) void {
    const x = &ch.noaa;
    const on = what != .none;
    const n = x.n.load(.acquire) orelse return;
    const folder = x.folder orelse return;
    if (!on and ch.h == null) x.api.look(n, null, 0, folder) else if (what != .all or x.api.looks(n) != 0) {
        var v: core.View = .{};
        // With no chart open there is no view, and only the overview comes.
        const box: core.NoaaBox = if (ch.h) |h| box: {
            ch.api.get_view(h, &v);
            break :box seen(ch, h, v);
        } else .{ .west = 0, .south = 0, .east = 0, .north = 0 };
        // Closer in than this the view needs charts with more detail (`shownFrom` in
        // src/noaa.zig).
        const zoom = if (what == .overview) @min(v.zoom, 6) else v.zoom;
        // With no folder it only says what is missing here.
        x.api.look(n, &box, if (ch.h == null) 0 else zoom, if (on) folder else "");
    } else return;
    x.publish(ch);
}

/// The box around the four corners of the screen, which can be turned.
fn seen(ch: *Chart, h: *core.Handle, v: core.View) core.NoaaBox {
    const w: f32 = @floatFromInt(ch.size.w);
    const high: f32 = @floatFromInt(ch.size.h);
    var b: core.NoaaBox = .{ .west = v.lon, .south = v.lat, .east = v.lon, .north = v.lat };
    for ([_][2]f32{ .{ 0, 0 }, .{ w, 0 }, .{ 0, high }, .{ w, high } }) |p| {
        var lon: f64 = 0;
        var lat: f64 = 0;
        ch.api.screen_to_geo(h, p[0], p[1], &lon, &lat);
        // From the middle, so the 180th meridian is no edge.
        const x = v.lon + @mod(lon - v.lon + 540, 360) - 180;
        b.west = @min(b.west, x);
        b.east = @max(b.east, x);
        b.south = @min(b.south, lat);
        b.north = @max(b.north, lat);
    }
    // The world is 512 points wide at zoom 0. A corner far out is on its other side.
    if (@max(w, high) > 512 * std.math.exp2(v.zoom) / 3) {
        b.west = -180;
        b.east = 180;
    }
    return b;
}
fn stopJob(ch: *Chart, _: void) void {
    if (ch.noaa.n.load(.acquire)) |n| ch.noaa.api.cancel(n);
    ch.noaa.publish(ch);
}

fn originJob(ch: *Chart, a: Allocator, paths: [][:0]const u8) chart.Failure!Data {
    const x = &ch.noaa;
    const n = x.n.load(.acquire) orelse return ch.fail("the app has no folder for its charts");
    const out = try a.alloc(Data, paths.len);
    for (paths, out) |p, *d| {
        var o: core.NoaaOrigin = .{};
        d.* = .{ .dict = &.{} };
        if (x.api.origin_of(n, p, &o) == 0) continue;
        d.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "name", .{ .text = try a.dupe(u8, std.mem.sliceTo(&o.name, 0)) } },
            .{ "edition", .{ .int = o.edition } },
            .{ "update", .{ .int = o.update } },
            .{ "from", .{ .text = if (o.checked != 0) "list" else if (o.managed != 0) "app" else "person" } },
            .{ "at", .{ .int = o.checked_at } },
            .{ "title", .{ .text = try a.dupe(u8, std.mem.sliceTo(&o.title, 0)) } },
            .{ "scale", .{ .int = o.scale } },
            .{ "issued", .{ .text = try a.dupe(u8, std.mem.sliceTo(&o.issued, 0)) } },
            .{ "loaded", .{ .int = o.loaded_at } },
            .{ "newer", .{ .text = switch (o.newer) {
                1 => "none",
                2 => "here",
                3 => "behind",
                else => "",
            } } },
            .{ "hash", .{ .text = if (o.checked == 0) "" else try std.fmt.allocPrint(a, "{x}", .{&o.hash}) } },
        }) };
    }
    return .{ .list = out };
}

fn costJob(ch: *Chart, a: Allocator, picked: [:0]const u8) chart.Failure!Data {
    const x = &ch.noaa;
    const n = x.n.load(.acquire) orelse return ch.fail("the app has no folder for its charts");
    var charts: u32 = 0;
    var size: u64 = 0;
    var here: u32 = 0;
    var again: u64 = 0;
    if (x.api.cost(n, picked, &charts, &size, &here, &again) == 0) return ch.fail("there is no catalogue yet");
    var gone: [32]core.Text = undefined;
    const count = @min(x.api.gives_back(n, picked, &gone, gone.len), gone.len);
    const back = try a.alloc(Data, count);
    for (gone[0..count], back) |g, *b| b.* = .{ .text = std.mem.span(g orelse "") };
    return .{ .dict = try a.dupe(Data.Field, &.{
        .{ "charts", .{ .int = charts } },
        .{ "size", .{ .int = @intCast(size) } },
        .{ "here", .{ .int = here } },
        .{ "again", .{ .int = @intCast(again) } },
        .{ "gone", .{ .list = back } },
    }) };
}

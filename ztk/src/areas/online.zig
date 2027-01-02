//! `lookout::online`: charts by link. The core reads the link, asks for the
//! tiles, and keeps the list. This file passes the calls on.
//!
//! The core opens no connection. `loader CMD` gives it the one of the script
//! (`app/net.tcl`): `CMD ok {get ID URL FILE}` asks for a file, where FILE is 1
//! when it can be one of this device. `CMD ok {cancel ID}` says that nobody
//! needs it any more, and `CMD ok clear` says it for all of them. `give ID BYTES
//! STATUS` answers.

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
const Failure = chart.Failure;
const Result = ztcl.Error!ztcl.Value;
const Allocator = std.mem.Allocator;

pub const run = command.area("online", .{
    .state = now,
    .tiles = tiles,
    .loader = loader,
    .give = give,
    .add = add,
    .select = select,
    .refresh = refresh,
    .remove = remove,
    .picture = picture,
    .rest = rest,
    .folder = folder,
});

/// The charts by link of the open chart, on the chart thread.
pub const Online = struct {
    state: state.List,
    loader: Loader = .{},
    /// Each chart that opens counts its requests from 1, so an answer has the
    /// number of its chart in the bits from `shift` on.
    turn: u15 = 0,
    /// The links that `add` gave to the core. The script knows by it whether a
    /// state is older than its link.
    added: i64 = 0,
    /// The tiles on their way in the upper half, and the missing ones in the
    /// lower. In one word, so the main thread reads both of the same moment.
    tiles: std.atomic.Value(u64) = .init(0),

    const shift = 48;

    /// After the settings file, which has the list. The core then reads the
    /// chart that was on the screen the last time.
    pub fn opened(x: *Online, ch: *Chart, h: *core.Handle) void {
        x.turn +%= 1;
        if (x.loader.command.len > 0) {
            x.loader.tell(ch.answers, &.{.{ .text = "clear" }}) catch {};
            ch.api.set_http_provider(h, get, cancel, ch);
        }
        x.publish(ch, h);
    }

    pub fn close(x: *Online, ch: *Chart) void {
        x.loader.deinit(ch.gpa);
    }

    pub fn step(x: *Online, ch: *Chart) void {
        const h = ch.h orelse return;
        if (ch.api.chart_links_changed(h) != 0) x.publish(ch, h);
        var open: u32 = 0;
        var missing: u32 = 0;
        ch.api.chart_link_tiles(h, &open, &missing);
        const both = @as(u64, open) << 32 | missing;
        if (x.tiles.swap(both, .monotonic) != both) ch.answers.changed(.{ .LookoutTiles = true });
    }

    fn publish(x: *Online, ch: *Chart, h: *core.Handle) void {
        x.copyState(ch, h) catch return;
        ch.answers.changed(.{ .LookoutOnline = true });
    }

    fn copyState(x: *Online, ch: *Chart, h: *core.Handle) Allocator.Error!void {
        const r = ch.api.links_read(h) orelse return;
        defer ch.api.links_free(r);
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        errdefer arena.deinit();
        const a = arena.allocator();
        var n: usize = 0;
        const all: []const *const core.Link = if (ch.api.links_all(r, &n)) |p| p[0..n] else &.{};
        const links = try a.alloc(Data.Field, all.len);
        for (all, links) |l, *o| o.* = .{ try a.dupe(u8, std.mem.span(l.url orelse "")), try Chart.text(a, l.name) };
        const s = ch.api.links_state(r);
        const list = try a.dupe(Data, &.{.{ .dict = try a.dupe(Data.Field, &.{
            .{ "active", try Chart.text(a, s.active) },
            .{ "credit", try Chart.text(a, s.attribution) },
            .{ "problem", try Chart.text(a, s.err) },
            .{ "busy", .{ .int = s.busy } },
            .{ "missing", .{ .int = s.missing } },
            .{ "lacks", try Chart.text(a, s.lacks) },
            .{ "added", .{ .int = x.added } },
            .{ "links", .{ .dict = links } },
        }) }});
        x.state.put(&arena, list);
    }

    // The core calls these two with its lock held, so they only leave a word for
    // the main thread.
    fn get(user: ?*anyopaque, id: u64, url: [*:0]const u8, file: c_int) callconv(.c) void {
        const ch: *Chart = @ptrCast(@alignCast(user.?));
        ch.online.loader.tell(ch.answers, &.{ .{ .text = "get" }, ch.online.word(id), .{ .text = std.mem.span(url) }, .{ .int = file } }) catch {};
    }
    fn cancel(user: ?*anyopaque, id: u64) callconv(.c) void {
        const ch: *Chart = @ptrCast(@alignCast(user.?));
        ch.online.loader.tell(ch.answers, &.{ .{ .text = "cancel" }, ch.online.word(id) }) catch {};
    }
    fn word(x: *const Online, id: u64) Data {
        return .{ .int = @as(i64, x.turn) << shift | @as(i64, @intCast(id)) };
    }
};

// ---- Commands ------------------------------------------------------------------

fn now(c: Call) Result {
    try c.count(0, 0, "");
    const one = try c.it.list(try command.app.chart.online.state.value(c.it));
    return if (one.len > 0) one[0] else .empty;
}

/// Answers `OPEN MISSING`. It is apart from `state`, as it changes with each tile.
fn tiles(c: Call) Result {
    try c.count(0, 0, "");
    const both = command.app.chart.online.tiles.load(.monotonic);
    const a = try c.it.alloc().alloc(ztcl.Value, 2);
    a[0] = .{ .int = @intCast(both >> 32) };
    a[1] = .{ .int = @intCast(both & 0xffff_ffff) };
    return ztcl.value.newList(c.it.alloc(), a);
}

fn loader(c: Call) Result {
    try c.count(1, 1, "command");
    try command.app.chart.act(loaderJob, try c.text(0));
    return .empty;
}

fn give(c: Call) Result {
    try c.count(3, 3, "id bytes status");
    try command.app.chart.act(giveJob, Answer{
        .id = try c.whole(0),
        .bytes = try ztcl.more.toBytes(c.it, try c.text(1)),
        .status = std.math.cast(c_int, try c.whole(2)) orelse 0,
    });
    return .empty;
}

fn add(c: Call) Result {
    return act(c, "link", addJob);
}
fn refresh(c: Call) Result {
    return act(c, "url", refreshJob);
}
fn remove(c: Call) Result {
    return act(c, "url", removeJob);
}
fn act(c: Call, comptime what: []const u8, comptime f: anytype) Result {
    try c.count(1, 1, what);
    try command.app.chart.act(f, try c.it.alloc().dupeSentinel(u8, try c.text(0), 0));
    return .empty;
}

/// With no url, the chart of Lookout.
fn select(c: Call) Result {
    try c.count(0, 1, "?url?");
    try command.app.chart.keep(selectJob, if (c.args.len > 0) try c.it.alloc().dupeSentinel(u8, try c.text(0), 0) else null);
    return .empty;
}

/// Answers `ready PPM`, `pending`, or `none`. After `pending`, ask again at the
/// next `<<LookoutOnline>>`.
fn picture(c: Call) Result {
    try c.count(8, 10, "url lon lat zoom width height ?-render bool? -command cmd");
    const o = try c.options(6, struct { command: []const u8 = "", render: bool = false });
    const w = try c.whole(4);
    const h = try c.whole(5);
    if (w < 1 or h < 1 or w > 2048 or h > 2048) return c.fail("NUMBER", "bad size {d} x {d}: must be from 1 to 2048", .{ w, h });
    try command.app.chart.ask(o.command, pictureJob, Wanted{
        .url = try c.it.alloc().dupeSentinel(u8, try c.text(0), 0),
        .lon = try c.number(1),
        .lat = try c.number(2),
        .zoom = try c.number(3),
        .w = @intCast(w),
        .h = @intCast(h),
        .kind = @intFromBool(o.render),
    });
    return .empty;
}

/// The list leaves the screen: the work on pictures stops.
fn rest(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.act(restJob, {});
    return .empty;
}

/// Where the script keeps the files of online charts (`app/online/kept.tcl`), or nothing.
fn folder(c: Call) Result {
    try c.count(0, 0, "");
    var room: [4096]u8 = undefined;
    const n = command.app.chart.api.online_cache_dir(&room, room.len);
    return .{ .str = try c.it.alloc().dupe(u8, room[0..n]) };
}

// ---- Jobs, on the chart thread ---------------------------------------------------

const Answer = struct { id: i64, bytes: []const u8, status: c_int };
const Wanted = struct { url: [:0]const u8, lon: f64, lat: f64, zoom: f64, w: c_int, h: c_int, kind: c_int };

fn loaderJob(ch: *Chart, cmd: []const u8) void {
    ch.online.loader.set(ch.gpa, cmd) catch return;
    if (ch.h) |h| ch.api.set_http_provider(h, if (cmd.len > 0) Online.get else null, if (cmd.len > 0) Online.cancel else null, ch);
}
fn giveJob(ch: *Chart, x: Answer) void {
    const h = ch.h orelse return;
    if (x.id >> Online.shift != ch.online.turn) return;
    const id: u64 = @intCast(x.id & ((1 << Online.shift) - 1));
    ch.api.http_respond_chunk(h, id, x.bytes.ptr, x.bytes.len, x.status, 1);
}
fn addJob(ch: *Chart, link: [:0]const u8) void {
    const h = ch.h orelse return;
    ch.online.added += 1;
    ch.api.chart_link_add(h, link.ptr);
}
fn selectJob(ch: *Chart, url: ?[:0]const u8) void {
    if (ch.h) |h| ch.api.chart_link_select(h, if (url) |u| u.ptr else null);
}
fn refreshJob(ch: *Chart, url: [:0]const u8) void {
    if (ch.h) |h| ch.api.chart_link_refresh(h, url.ptr);
}
fn removeJob(ch: *Chart, url: [:0]const u8) void {
    if (ch.h) |h| ch.api.chart_link_remove(h, url.ptr);
}
fn restJob(ch: *Chart, _: void) void {
    if (ch.h) |h| ch.api.chart_link_pictures_cancel(h);
}

fn pictureJob(ch: *Chart, a: Allocator, x: Wanted) Failure!Data {
    const h = try ch.handle();
    const n: usize = @intCast(x.w * x.h);
    const pixels = try a.alloc([4]u8, n);
    return switch (ch.api.chart_link_picture(h, x.url.ptr, x.kind, x.lon, x.lat, x.zoom, x.w, x.h, @ptrCast(pixels.ptr))) {
        1 => blk: {
            const head = try std.fmt.allocPrint(a, "P6 {d} {d} 255\n", .{ x.w, x.h });
            const out = try a.alloc(u8, head.len + 3 * n);
            @memcpy(out[0..head.len], head);
            for (pixels, 0..) |p, i| out[head.len + 3 * i ..][0..3].* = p[0..3].*;
            break :blk .{ .list = try a.dupe(Data, &.{ .{ .text = "ready" }, .{ .bytes = out } }) };
        },
        2 => .{ .text = "pending" },
        else => .{ .text = "none" },
    };
}

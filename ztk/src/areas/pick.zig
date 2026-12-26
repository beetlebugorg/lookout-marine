//! `lookout::pick`: what is at a place. All verbs are questions.

const std = @import("std");
const ztcl = @import("ztcl");
const chart = @import("../chart.zig");
const command = @import("../command.zig");
const core = @import("../c.zig");
const Chart = chart.Chart;
const Data = chart.Data;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;
const Allocator = std.mem.Allocator;

pub const run = command.area("pick", .{ .at = at, .file = file, .symbol = symbol });

const Command = struct { command: []const u8 = "" };

fn at(c: Call) Result {
    try c.count(4, 4, "lon lat -command cmd");
    const p = try c.place(0);
    const o = try c.options(2, Command);
    try command.app.chart.askAside(o.command, atSpot, p, atJob);
    return .empty;
}

const File = struct { cell: [:0]const u8, name: [:0]const u8 };

fn file(c: Call) Result {
    try c.count(4, 4, "cell name -command cmd");
    const f: File = .{ .cell = try word(c, 0), .name = try word(c, 1) };
    const o = try c.options(2, Command);
    try command.app.chart.ask(o.command, fileJob, f);
    return .empty;
}

fn symbol(c: Call) Result {
    try c.count(4, 4, "x y -command cmd | -id id -command cmd");
    const ch = command.app.chart;
    if (std.mem.startsWith(u8, try c.text(0), "-") and (ztcl.expr.numberOf(c.it, c.args[0]) catch null) == null) {
        const o = try c.options(0, struct { id: ?[]const u8 = null, command: []const u8 = "" });
        const id = o.id orelse return c.fail("OPTION", "-id is missing", .{});
        try ch.ask(o.command, infoJob, @as([:0]const u8, try c.it.alloc().dupeSentinel(u8, id, 0)));
        return .empty;
    }
    const p: [2]f64 = .{ try c.number(0), try c.number(1) };
    const o = try c.options(2, Command);
    try ch.ask(o.command, hitJob, p);
    return .empty;
}

fn word(c: Call, i: usize) ztcl.Error![:0]const u8 {
    return c.it.alloc().dupeSentinel(u8, try c.text(i), 0);
}

// ---- Jobs, on the chart thread -------------------------------------------------

const Seen = struct { h: *core.Handle, spot: core.Spot };

fn atSpot(x: *Chart, p: [2]f64) chart.Failure!Seen {
    var s: Seen = .{ .h = try x.handle(), .spot = .{} };
    x.api.spot_at(s.h, p[0], p[1], &s.spot);
    return s;
}

/// On the thread of the questions
fn atJob(x: *Chart, a: Allocator, s: Seen) Allocator.Error!Data {
    const api = x.api;
    const picks = api.picks_at_spot(s.h, &s.spot) orelse return error.OutOfMemory;
    defer api.picks_free(picks);
    var n: usize = 0;
    const all = slice(core.Feature, api.picks_all(picks, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |f, *o| {
        var count: usize = 0;
        const notes = api.pick_notes(f, &count);
        const texts = try a.alloc(Data, if (notes == null) 0 else count);
        for (texts, 0..) |*t, i| t.* = try words(a, notes.?[i]);
        const page = api.pick_rows(f, &count);
        const details = try rows(a, slice(core.Row, page, count));
        const raw = api.pick_source(f, &count);
        o.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "title", try words(a, f.title) },
            .{ "subtitle", try words(a, f.subtitle) },
            .{ "chip", try words(a, f.chip) },
            .{ "class", try words(a, f.cls) },
            .{ "cell", try Chart.text(a, f.chart) },
            .{ "empty", .{ .text = switch (f.empty) {
                0 => "",
                1 => "attributes",
                else => "source",
            } } },
            .{ "notes", .{ .list = texts } },
            .{ "rows", details },
            .{ "source", try rows(a, slice(core.Row, raw, count)) },
            .{ "footnote", try words(a, f.footnote) },
            .{ "raw", try words(a, f.raw) },
        }) };
    }
    return .{ .list = out };
}

/// The words of a chart for a person. A chart with a wrong byte still has a
/// report, and "\u{FFFD}" stands in the place of the byte.
fn words(a: Allocator, t: core.Text) Allocator.Error!Data {
    const d = try Chart.text(a, t);
    if (std.unicode.utf8ValidateSlice(d.text)) return d;
    return .{ .text = try std.fmt.allocPrint(a, "{f}", .{std.unicode.fmtUtf8(d.text)}) };
}

fn slice(comptime T: type, p: core.List(T), n: usize) []const *const T {
    return if (p) |x| x[0..n] else &.{};
}

fn rows(a: Allocator, all: []const *const core.Row) Allocator.Error!Data {
    const out = try a.alloc(Data, all.len);
    for (all, out) |r, *o| o.* = .{
        .dict = try a.dupe(Data.Field, &.{
            .{ "label", try words(a, r.label) },
            // The name of a file goes back to the chart, so it stays as it is.
            .{ "value", if (r.file == 0) try words(a, r.value) else try Chart.text(a, r.value) },
            .{ "depth", .{ .int = r.depth } },
            .{ "file", .{ .text = if (r.file == 0) "" else if (r.picture != 0) "picture" else "text" } },
        }),
    };
    return .{ .list = out };
}

fn fileJob(x: *Chart, a: Allocator, f: File) chart.Failure!Data {
    const h = try x.handle();
    var bytes: ?[*]const u8 = null;
    var len: usize = 0;
    var mime: core.Text = null;
    x.api.aux_file(h, f.cell, f.name, &bytes, &len, &mime);
    const b = bytes orelse return x.fail("the chart has no such file");
    return .{ .list = try a.dupe(Data, &.{ try Chart.text(a, mime), .{ .bytes = try a.dupe(u8, b[0..len]) } }) };
}

fn hitJob(x: *Chart, a: Allocator, p: [2]f64) chart.Failure!Data {
    const h = try x.handle();
    var o: core.Overlay = .{};
    if (x.api.overlay_hit(h, @floatCast(p[0]), @floatCast(p[1]), &o) == 0) return .none;
    return card(a, &o, try Chart.text(a, o.id));
}

fn infoJob(x: *Chart, a: Allocator, id: [:0]const u8) chart.Failure!Data {
    const h = try x.handle();
    var o: core.Overlay = .{};
    if (x.api.overlay_info(h, id, &o) == 0) return .none;
    return card(a, &o, .{ .text = try a.dupe(u8, id) });
}

/// `id ID lon LON lat LAT title TITLE rows {{KEY VALUE} ...}`. The text of a
/// plugin is `{"title":"...","rows":[["key","value"],...]}`.
fn card(a: Allocator, o: *const core.Overlay, id: Data) Allocator.Error!Data {
    const Info = struct { title: []const u8 = "", rows: []const []const []const u8 = &.{} };
    const json = if (o.info) |p| p[0..o.info_len] else "{}";
    const info = std.json.parseFromSliceLeaky(Info, a, json, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        // A plugin with a wrong text still has a symbol at a place.
        else => Info{},
    };
    const out = try a.alloc(Data, info.rows.len);
    for (info.rows, out) |r, *x| {
        const cells = try a.alloc(Data, r.len);
        for (r, cells) |t, *y| y.* = .{ .text = t };
        x.* = .{ .list = cells };
    }
    return .{ .dict = try a.dupe(Data.Field, &.{
        .{ "id", id },
        .{ "lon", .{ .number = o.lon } },
        .{ "lat", .{ .number = o.lat } },
        .{ "title", .{ .text = info.title } },
        .{ "rows", .{ .list = out } },
    }) };
}

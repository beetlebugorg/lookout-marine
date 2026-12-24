//! `lookout::marker`: the marks of the person. All verbs are questions. The core
//! keeps the list and its file, gives each mark a name, and draws them.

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

pub const run = command.area("marker", .{ .list = list, .at = at, .add = add, .rename = rename, .remove = remove });

const Command = struct { command: []const u8 = "" };

fn list(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    return ask(c, 0, listJob, {});
}

fn at(c: Call) Result {
    try c.count(4, 4, "x y -command cmd");
    return ask(c, 2, atJob, [2]f64{ try c.number(0), try c.number(1) });
}

fn add(c: Call) Result {
    try c.count(4, 4, "lon lat -command cmd");
    return ask(c, 2, addJob, try c.place(0));
}

const Name = struct { id: u64, name: [:0]const u8 };

fn rename(c: Call) Result {
    try c.count(4, 4, "id name -command cmd");
    const name = try c.it.alloc().dupeSentinel(u8, try c.text(1), 0);
    return ask(c, 2, renameJob, Name{ .id = try mark(c), .name = name });
}

fn remove(c: Call) Result {
    try c.count(3, 3, "id -command cmd");
    return ask(c, 1, removeJob, try mark(c));
}

fn ask(c: Call, first: usize, comptime job: anytype, args: anytype) Result {
    const o = try c.options(first, Command);
    try command.app.chart.ask(o.command, job, args);
    return .empty;
}

/// The core has no mark 0.
fn mark(c: Call) ztcl.Error!u64 {
    return @intCast(@max(0, try c.whole(0)));
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn listJob(x: *Chart, a: Allocator, _: void) chart.Failure!Data {
    const h = try x.handle();
    const out = try a.alloc(Data, x.api.marker_count(h));
    var n: usize = 0;
    var m: core.Marker = .{};
    while (n < out.len and x.api.marker_get(h, @intCast(n), &m) != 0) : (n += 1) out[n] = try row(a, &m);
    return .{ .list = out[0..n] };
}

fn atJob(x: *Chart, a: Allocator, p: [2]f64) chart.Failure!Data {
    const h = try x.handle();
    var m: core.Marker = .{};
    if (x.api.marker_at(h, @floatCast(p[0]), @floatCast(p[1]), &m) == 0) return .none;
    return row(a, &m);
}

fn addJob(x: *Chart, a: Allocator, p: [2]f64) chart.Failure!Data {
    const h = try x.handle();
    var m: core.Marker = .{};
    const id = x.api.marker_add(h, p[0], p[1]);
    if (id == 0 or x.api.marker_by_id(h, id, &m) == 0) return x.fail("the marker was not stored");
    return row(a, &m);
}

fn renameJob(x: *Chart, _: Allocator, n: Name) chart.Failure!Data {
    if (x.api.marker_rename(try x.handle(), n.id, n.name) != 0) return x.fail("there is no such marker");
    return .none;
}

fn removeJob(x: *Chart, _: Allocator, id: u64) chart.Failure!Data {
    if (x.api.marker_remove(try x.handle(), id) != 0) return x.fail("there is no such marker");
    return .none;
}

fn row(a: Allocator, m: *const core.Marker) Allocator.Error!Data {
    return .{ .dict = try a.dupe(Data.Field, &.{
        .{ "id", .{ .int = @intCast(m.id) } },
        .{ "name", try Chart.text(a, m.name) },
        .{ "lon", .{ .number = m.lon } },
        .{ "lat", .{ .number = m.lat } },
    }) };
}

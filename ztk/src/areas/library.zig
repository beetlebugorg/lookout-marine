//! `lookout::library`: the charts on this device. `list`, `charts`, and
//! `progress` are state, the others are actions (`../library.zig`).

const std = @import("std");
const ztcl = @import("ztcl");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("library", .{
    .list = list,
    .charts = charts,
    .boxes = boxes,
    .progress = progress,
    .prepare = prepare,
    .stop = stop,
    .add = add,
    .remove = remove,
    .@"switch" = turn,
    .@"from-files" = fromFiles,
});

fn list(c: Call) Result {
    try c.count(0, 0, "");
    return command.app.chart.library.sets_list.value(c.it);
}

fn charts(c: Call) Result {
    try c.count(0, 0, "");
    return command.app.chart.library.paths_list.value(c.it);
}

/// {WEST SOUTH EAST NORTH} for each of `charts`, in its order. Empty for one
/// whose place is not known.
fn boxes(c: Call) Result {
    try c.count(0, 0, "");
    return command.app.chart.library.boxes_list.value(c.it);
}

fn progress(c: Call) Result {
    try c.count(0, 0, "");
    const one = try c.it.list(try command.app.chart.library.progress.value(c.it));
    return if (one.len > 0) one[0] else c.list(.{ "state", "idle" });
}

fn prepare(c: Call) Result {
    return path(c, prepareJob);
}

fn add(c: Call) Result {
    return path(c, addJob);
}

fn remove(c: Call) Result {
    return path(c, removeJob);
}

fn stop(c: Call) Result {
    try c.count(0, 0, "");
    try command.app.chart.act(stopJob, {});
    return .empty;
}

fn turn(c: Call) Result {
    try c.count(2, 2, "path on");
    try command.app.chart.keep(turnJob, Turn{ .path = try absolute(c), .on = try c.boolean(1) });
    return .empty;
}

fn fromFiles(c: Call) Result {
    try c.count(1, 1, "on");
    try command.app.chart.keep(fromFilesJob, try c.boolean(0));
    return .empty;
}

fn path(c: Call, comptime job: fn (*Chart, [:0]const u8) void) Result {
    try c.count(1, 1, "path");
    try command.app.chart.act(job, try absolute(c));
    return .empty;
}

/// The path is the name of a set, also after the next start from another
/// folder.
fn absolute(c: Call) ztcl.Error![:0]const u8 {
    const p = try c.text(0);
    if (p.len == 0 or std.mem.findScalar(u8, p, 0) != null) return c.fail("ARGS", "bad path \"{s}\"", .{p});
    const a = c.it.alloc();
    if (std.fs.path.isAbsolute(p)) return a.dupeSentinel(u8, std.mem.trimEnd(u8, p, "/"), 0);
    const here = std.process.currentPathAlloc(command.app.chart.io, a) catch return c.fail("ARGS", "bad path \"{s}\"", .{p});
    return a.dupeSentinel(u8, try std.fs.path.resolve(a, &.{ here, p }), 0);
}

// ---- Jobs, on the chart thread -------------------------------------------------

const Turn = struct { path: [:0]const u8, on: bool };

fn prepareJob(x: *Chart, p: [:0]const u8) void {
    x.library.prepare(p);
}
fn addJob(x: *Chart, p: [:0]const u8) void {
    x.library.add(p);
}
fn removeJob(x: *Chart, p: [:0]const u8) void {
    x.pictures.forget(x, p);
    x.library.remove(p);
}
fn stopJob(x: *Chart, _: void) void {
    x.library.stop();
}
fn fromFilesJob(x: *Chart, on: bool) void {
    x.library.fromFiles(on);
}
fn turnJob(x: *Chart, t: Turn) void {
    x.library.turn(t.path, t.on);
}

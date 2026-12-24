//! `lookout::table`: the tables of the plugins, for example the vessels.
//!
//! A plugin declares the columns, and sends rows only while its table is open.
//! The core sorts them, so a vessel with an alarm stays at the top.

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

pub const run = command.area("table", .{ .list = list, .rows = rows, .open = open });

fn list(c: Call) Result {
    try c.count(2, 2, "-command cmd");
    const o = try c.options(0, struct { command: []const u8 = "" });
    try command.app.chart.ask(o.command, listJob, {});
    return .empty;
}

const Which = struct { id: [:0]const u8, key: [:0]const u8, sort: [:0]const u8 = "", up: bool = true };

fn which(c: Call) ztcl.Error!Which {
    const a = c.it.alloc();
    return .{ .id = try a.dupeSentinel(u8, try c.text(0), 0), .key = try a.dupeSentinel(u8, try c.text(1), 0) };
}

fn rows(c: Call) Result {
    try c.count(4, 8, "id key ?-sort column? ?-down bool? -command cmd");
    const o = try c.options(2, struct { command: []const u8 = "", sort: []const u8 = "", down: bool = false });
    var w = try which(c);
    w.sort = try c.it.alloc().dupeSentinel(u8, o.sort, 0);
    w.up = !o.down;
    try command.app.chart.ask(o.command, rowsJob, w);
    return .empty;
}

/// While a table is on the screen, its plugin sends the rows.
fn open(c: Call) Result {
    try c.count(3, 3, "id key bool");
    var w = try which(c);
    w.up = ztcl.expr.truthy(c.it, c.args[2]) catch
        return c.fail("ARGS", "expected a boolean but got \"{s}\"", .{try c.text(2)});
    try command.app.chart.act(openJob, w);
    return .empty;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn slice(comptime T: type, p: core.List(T), n: usize) []const *const T {
    return if (p) |x| x[0..n] else &.{};
}

fn listJob(x: *Chart, a: Allocator, _: void) chart.Failure!Data {
    const read = x.api.tables_read(try x.handle()) orelse return .{ .list = &.{} };
    defer x.api.tables_free(read);
    var n: usize = 0;
    const all = slice(core.Table, x.api.tables_all(read, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |t, *o| {
        var count: usize = 0;
        const columns = slice(core.TableColumn, x.api.table_columns(t, &count), count);
        const parts = try a.alloc(Data, columns.len);
        for (columns, parts) |k, *d| d.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "key", try Chart.text(a, k.key) },
            .{ "label", try Chart.text(a, k.label) },
            .{ "type", .{ .text = std.enums.tagName(core.ColumnType, k.type) orelse "text" } },
        }) };
        o.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "plugin", try Chart.text(a, t.plugin) },
            .{ "key", try Chart.text(a, t.key) },
            .{ "title", try Chart.text(a, t.title) },
            .{ "menu", try Chart.text(a, t.menu) },
            .{ "sort", try Chart.text(a, t.sort_key) },
            .{ "down", .{ .int = @intFromBool(t.sort_ascending == 0) } },
            .{ "columns", .{ .list = parts } },
        }) };
    }
    return .{ .list = out };
}

fn rowsJob(x: *Chart, a: Allocator, w: Which) chart.Failure!Data {
    const read = x.api.table_rows_read(try x.handle(), w.id, w.key, if (w.sort.len == 0) null else w.sort, @intFromBool(w.up)) orelse
        return x.fail("there is no such table");
    defer x.api.table_rows_free(read);
    var n: usize = 0;
    const all = slice(core.TableRow, x.api.table_rows_all(read, &n), n);
    const out = try a.alloc(Data, all.len);
    for (all, out) |r, *o| {
        var count: usize = 0;
        const cells = slice(core.Cell, x.api.table_row_cells(r, &count), count);
        const parts = try a.alloc(Data, cells.len);
        // A number that nobody sent is empty, and never 0.
        for (cells, parts) |v, *d| d.* = switch (v.kind) {
            .number => .{ .number = v.number },
            .text => try Chart.text(a, v.text),
            else => .{ .text = "" },
        };
        const at: []const Data = if (r.located != 0) &.{ .{ .number = r.lon }, .{ .number = r.lat } } else &.{};
        o.* = .{ .dict = try a.dupe(Data.Field, &.{
            .{ "id", try Chart.text(a, r.id) },
            .{ "at", .{ .list = try a.dupe(Data, at) } },
            .{ "cells", .{ .list = parts } },
        }) };
    }
    return .{ .list = out };
}

fn openJob(x: *Chart, w: Which) void {
    // The plugin can be gone by now. Then there is nothing to close.
    if (x.h) |h| _ = x.api.table_open(h, w.id, w.key, @intFromBool(w.up));
}

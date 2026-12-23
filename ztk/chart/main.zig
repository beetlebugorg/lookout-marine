//! The chart of the Lookout core in a ztk window, and its speed (step 2 of
//! ztk/PLAN.md).
//!
//!     lookout-chart bake CELL.000 OUT.pmtiles
//!     lookout-chart CHART.pmtiles
//!     lookout-chart CHART.pmtiles bench FRAMES [SHOT.png]
//!
//! `-renderer canvas` after the chart draws it with items of the canvas of ztk
//! (`surface.zig`) in place of the core.
//!
//! `bench` moves the chart a few points for each frame, waits for the draw of
//! the window, and prints the times. `ZTK_HEADLESS=1` runs it with no display.
//! `LOOKOUT_VIEW=LON,LAT,ZOOM` sets the first view,
//! and `LOOKOUT_SIZE=WIDTHxHEIGHT` the size of the window. The core draws
//! into textures that ztk shows, and `LOOKOUT_COPY=1` copies the pixels
//! instead, to compare the two.

const std = @import("std");
const ztk = @import("ztk");
const c = @import("core.zig");
const chart = @import("chart.zig");
const surface = @import("surface.zig");

pub fn main(init: std.process.Init) !void {
    var args: []const [:0]const u8 = try init.minimal.args.toSlice(init.arena.allocator());
    // The payload of `ztk bundle --runner`: this call gives the program the
    // app slot of ztcl. The scripts of this test program are inside it.
    if (try ztk.appbin.own(init.io, init.arena.allocator())) |bytes| std.debug.print("app payload: {d} bytes\n", .{bytes.len});
    if (args.len == 4 and std.mem.eql(u8, args[1], "bake")) {
        const b = c.lookout_bake_start(null, &.{args[2]}, &.{args[3]}, 1, 0, 0, 0) orelse return error.BakeFailed;
        // The free of a bake waits for its end.
        c.lookout_bake_free(b);
        return;
    }
    if (args.len < 2) {
        std.debug.print("usage: lookout-chart CHART.pmtiles ?check | bench FRAMES ?SHOT.png??\n", .{});
        std.process.exit(2);
    }
    chart.chart_path = args[1];
    if (init.environ_map.get("LOOKOUT_VIEW")) |text| {
        var it = std.mem.splitScalar(u8, text, ',');
        var v: c.View = .{ .lon = 0, .lat = 0, .zoom = 0, .rotation_deg = 0 };
        inline for (.{ "lon", "lat", "zoom" }) |f| @field(v, f) = try std.fmt.parseFloat(f64, it.next() orelse return error.BadView);
        chart.first_view = v;
    }
    if (args.len == 3 and std.mem.eql(u8, args[2], "check")) return @import("check.zig").run(init.gpa, init.io);
    if (init.environ_map.get("LOOKOUT_COPY") != null) chart.share = false;
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    if (args.len > 3 and std.mem.eql(u8, args[2], "-renderer")) {
        if (std.mem.eql(u8, args[3], "canvas")) return onCanvas(&ui, init, args[4..]);
        args = args[2..];
    }
    try chart.register(ui.app);
    ui.app.runScript(@embedFile("app.tcl")) catch {
        std.debug.print("{s}\n", .{ui.lastError()});
        return error.ScriptFailed;
    };
    if (init.environ_map.get("LOOKOUT_SIZE")) |size| {
        _ = try ui.call(&.{ .{ .str = "wm" }, .{ .str = "geometry" }, .{ .str = "." }, .{ .str = size } });
    }
    if (args.len >= 4) return bench(&ui, init.gpa, try std.fmt.parseInt(usize, args[3], 10), if (args.len > 4) args[4] else null);
    try ui.run();
}

/// The chart as items of a canvas. ARGS is `bench FRAMES ?SHOT?` or empty.
fn onCanvas(ui: *ztk.Ui, init: std.process.Init, args: []const [:0]const u8) !void {
    ui.app.runScript(@embedFile("canvas.tcl")) catch {
        std.debug.print("{s}\n", .{ui.lastError()});
        return error.ScriptFailed;
    };
    if (init.environ_map.get("LOOKOUT_SIZE")) |size| {
        _ = try ui.call(&.{ .{ .str = "wm" }, .{ .str = "geometry" }, .{ .str = "." }, .{ .str = size } });
    }
    const t0 = chart.nowUs();
    const n = surface.load(ui, init.gpa, ".c", chart.chart_path, chart.first_view) catch |e| {
        std.debug.print("{s}: {s}\n", .{ @errorName(e), ui.lastError() });
        return e;
    };
    const t1 = chart.nowUs();
    try ui.update();
    _ = try ui.call(&.{ .{ .str = ".c" }, .{ .str = "view" }, .{ .str = "center" }, .{ .str = "0" }, .{ .str = "0" } });
    try ui.update();
    std.debug.print("{d} calls of tile57: {d} areas, {d} lines, {d} signs, {d} texts, {d} points; {d} below their scale\n", .{ n.items(), n.areas, n.lines, n.signs, n.texts, n.points, n.hidden });
    std.debug.print("load {d:.1} ms, first frame {d:.1} ms\n", .{ ms(t1 - t0), ms(chart.nowUs() - t1) });
    if (args.len < 2) return ui.run();
    if (args.len > 2) {
        ui.screenshot = args[2];
        try ui.run();
        ui.screenshot = null;
    }
    const all = try init.gpa.alloc(i64, try std.fmt.parseInt(usize, args[1], 10));
    defer init.gpa.free(all);
    // The same way as the bench of the core: 60 steps there and 60 back.
    var x: f64 = 0;
    for (all, 0..) |*a, i| {
        x += if ((i / 60) % 2 == 1) -4 else 4;
        var bx: [32]u8 = undefined;
        var by: [32]u8 = undefined;
        const f0 = chart.nowUs();
        _ = try ui.call(&.{ .{ .str = ".c" }, .{ .str = "view" }, .{ .str = "center" }, .{ .str = try std.fmt.bufPrint(&bx, "{d}", .{x}) }, .{ .str = try std.fmt.bufPrint(&by, "{d}", .{x / 2}) } });
        try ui.update();
        a.* = chart.nowUs() - f0;
    }
    std.debug.print("one frame of a drag: first {d:.2} ms", .{ms(all[0])});
    std.mem.sort(i64, all, {}, std.sort.asc(i64));
    std.debug.print(", median {d:.2} ms, p95 {d:.2} ms, worst {d:.2} ms\n", .{ ms(all[all.len / 2]), ms(all[all.len * 95 / 100]), ms(all[all.len - 1]) });
}

fn ms(us: i64) f64 {
    return @as(f64, @floatFromInt(us)) / 1000;
}

/// Ticks the chart until it is complete, 20 s at most.
fn settle(ui: *ztk.Ui, w: *ztk.widget.Widget) !void {
    const t0 = chart.nowUs();
    var still: u32 = 0;
    while (still < 5 and chart.nowUs() - t0 < 20_000_000) {
        const next = chart.tick(w);
        still = if (next == null) still + 1 else 0;
        try ui.update();
        ui.io.?.sleep(.fromMilliseconds(4), .awake) catch {};
    }
}

fn bench(ui: *ztk.Ui, gpa: std.mem.Allocator, n: usize, shot: ?[]const u8) !void {
    const w = ui.app.find(".c").?;
    try ui.update();
    try settle(ui, w);
    if (shot) |file| {
        ui.screenshot = file;
        try ui.run();
        ui.screenshot = null;
    }
    const d = chart.data(w);
    const all = try gpa.alloc(i64, n);
    defer gpa.free(all);
    const core = try gpa.alloc(i64, n);
    defer gpa.free(core);
    const rest = try gpa.alloc(i64, n);
    defer gpa.free(rest);
    const frames0 = d.stats.frames;
    const start = chart.nowUs();
    for (all, core, rest, 0..) |*a, *k, *r, i| {
        const back = (i / 60) % 2 == 1;
        c.lookout_pan_logical(d.h.?, if (back) 4 else -4, if (back) 2 else -2);
        const t0 = chart.nowUs();
        const before = d.stats.core_us;
        // A shared texture can still be with ztk: then the next tick draws.
        const have = d.stats.frames;
        while (d.stats.frames == have and chart.nowUs() - t0 < 100_000) {
            const next = chart.tick(w) orelse break;
            if (d.stats.frames != have) break;
            ui.io.?.sleep(.fromMicroseconds(@min(next, 200)), .awake) catch {};
        }
        try ui.update();
        a.* = chart.nowUs() - t0;
        k.* = d.stats.core_us - before;
        r.* = a.* - k.*;
    }
    const total = chart.nowUs() - start;
    std.mem.sort(i64, all, {}, std.sort.asc(i64));
    std.mem.sort(i64, core, {}, std.sort.asc(i64));
    std.mem.sort(i64, rest, {}, std.sort.asc(i64));
    const at = struct {
        fn at(s: []const i64, p: usize) f64 {
            return @as(f64, @floatFromInt(s[@min(s.len - 1, s.len * p / 100)])) / 1000;
        }
    }.at;
    std.debug.print("{s}\n", .{if (chart.share) "shared textures, no copy" else "a copy of the pixels of each frame"});
    std.debug.print("{d}x{d} px, {d} of {d} frames of the core, {d:.1} fps\n", .{ d.w, d.ht, d.stats.frames - frames0, n, @as(f64, @floatFromInt(n)) * 1e6 / @as(f64, @floatFromInt(total)) });
    std.debug.print("one frame median {d:.2} ms, p95 {d:.2} ms\n", .{ at(all, 50), at(all, 95) });
    std.debug.print("  the core median {d:.2} ms, p95 {d:.2} ms\n", .{ at(core, 50), at(core, 95) });
    std.debug.print("  ztk      median {d:.2} ms, p95 {d:.2} ms\n", .{ at(rest, 50), at(rest, 95) });
}

// Zig 0.16's std.json in the core calls roundq, which the compiler_rt of
// Zig 0.17 has no more. Only Windows links the core without its own
// compiler_rt.
comptime {
    if (@import("builtin").os.tag == .windows) @export(&roundq, .{ .name = "roundq" });
}
fn roundq(x: f128) callconv(.c) f128 {
    return @round(x);
}

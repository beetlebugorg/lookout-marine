//! A chart of tile57 as items of the canvas of ztk (ztk/PLAN.md, "The whole
//! chart on the canvas of ztk").
//!
//! `tile57_chart_surface` gives each area, line, sign, and text of the chart
//! one time, in the order of the paint and in world coordinates. `load` makes
//! an item of the canvas of each call. Then a move of the view changes no item.
//!
//! The canvas units are the pixels of the first view: its zoom is the zoom 1
//! of the canvas, and its center is the point 0, 0. The numbers of a chart
//! stay small that way.
//!
//! This is the first form, which draws all of it with the means that the
//! canvas has today. Signs and texts are outlines, so they get larger with the
//! zoom, where the core keeps their size. Areas with a pattern have a clear
//! color. The scale limits hold for the first zoom only.

const std = @import("std");
const ztk = @import("ztk");
const ztcl = @import("ztcl");
const c = @import("core.zig");
const Value = ztcl.Value;

const Chart = opaque {};
const Error = extern struct { status: c_int, message: [256]u8 };
const Point = extern struct { x: f64, y: f64 };
const Local = extern struct { x: f32, y: f32 };
fn Rings(comptime P: type) type {
    return extern struct {
        pts: [*]const P,
        n: u32,
        starts: [*]const u32,
        count: u32,

        fn ring(r: *const @This(), i: usize) []const P {
            const end = if (i + 1 < r.count) r.starts[i + 1] else r.n;
            return r.pts[r.starts[i]..end];
        }
    };
}
const Feature = extern struct {
    cls: [*:0]const u8,
    scamin: i64,
    priority: i32,
    plane: c_int,
    category: c_int,
    paint_key: u32,
};
/// `tile57_mariner`, which only tile57 reads and writes: more than its size.
const Mariner = extern struct { bytes: [512]u8 align(8) };
/// The head of `tile57_info`.
const Info = extern struct {
    min_zoom: u8,
    max_zoom: u8,
    bands: u32,
    has_bounds: bool,
    west: f64,
    south: f64,
    east: f64,
    north: f64,
    rest: [128]u8,
};
const Surface = extern struct {
    ctx: *anyopaque,
    fill_area: *const fn (*anyopaque, *const Feature, *const Rings(Point), u32, c_int) callconv(.c) void,
    stroke_line: *const fn (*anyopaque, *const Feature, *const Rings(Point), f32, f32, f32, u32) callconv(.c) void,
    draw_symbol: *const fn (*anyopaque, *const Feature, Point, *const Rings(Local), u32, c_int, f32, c_int) callconv(.c) void,
    draw_text: *const fn (*anyopaque, *const Feature, Point, *const Rings(Local), u32, u32, f32, c_int, i32) callconv(.c) void,
    // Null: tile57 gives signs and texts as outlines, and patterns as a color.
    draw_sprite: ?*const anyopaque = null,
    draw_pattern: ?*const anyopaque = null,
    draw_text_str: ?*const anyopaque = null,
};
extern fn tile57_chart_open(path: [*:0]const u8, out: *?*Chart, err: *Error) c_int;
extern fn tile57_chart_close(chart: *Chart) void;
extern fn tile57_chart_get_info(chart: *Chart, out: *Info) void;
/// The settings that Lookout starts with, so both renderers show the same.
extern fn lookout_mariner_defaults(m: *Mariner) void;
extern fn tile57_chart_surface(chart: *Chart, lon: f64, lat: f64, zoom: f64, rotation: f64, w: u32, h: u32, m: *const Mariner, surface: *const Surface, err: *Error) c_int;

/// The items by kind, and the points of their paths.
pub const Counts = struct {
    areas: u32 = 0,
    lines: u32 = 0,
    signs: u32 = 0,
    texts: u32 = 0,
    /// Below the scale limit of the first zoom, so no item.
    hidden: u32 = 0,
    points: u64 = 0,

    pub fn items(n: Counts) u32 {
        return n.areas + n.lines + n.signs + n.texts;
    }
};

/// The largest side that tile57 renders.
const max_side = 16384;

fn world(lon: f64, lat: f64) Point {
    const s = @sin(lat * std.math.pi / 180.0);
    return .{ .x = lon / 360 + 0.5, .y = 0.5 - @log((1 + s) / (1 - s)) / (4 * std.math.pi) };
}

/// The scale 1:N of a zoom at a latitude, as the core has it.
fn scaleAt(zoom: f64, lat: f64) f64 {
    return 559082264.029 * @cos(lat * std.math.pi / 180.0) / std.math.exp2(zoom);
}

const Loader = struct {
    ui: *ztk.Ui,
    canvas: Value,
    /// The center of the first view, and the pixels of the world at its zoom.
    at: Point,
    px: f64,
    scale: f64,
    text: std.Io.Writer.Allocating,
    n: Counts = .{},
    failed: ?anyerror = null,

    fn self(ctx: *anyopaque) *Loader {
        return @ptrCast(@alignCast(ctx));
    }

    fn shows(l: *Loader, f: *const Feature) bool {
        if (l.failed != null) return false;
        // The display base shows at each scale.
        if (f.scamin <= 0 or f.category == 0 or l.scale <= @as(f64, @floatFromInt(f.scamin))) return true;
        l.n.hidden += 1;
        return false;
    }

    fn color(buf: *[9]u8, v: u32) Value {
        return .{ .str = std.fmt.bufPrint(buf, "#{x:0>8}", .{v}) catch unreachable };
    }

    /// The path data of the rings around AT, in canvas units.
    fn data(l: *Loader, comptime P: type, rings: *const Rings(P), at: Point, closed: bool) !Value {
        l.text.clearRetainingCapacity();
        const w = &l.text.writer;
        for (0..rings.count) |i| {
            for (rings.ring(i), 0..) |p, k| {
                const x = if (P == Point) (p.x - l.at.x) * l.px else (at.x - l.at.x) * l.px + p.x;
                const y = if (P == Point) (p.y - l.at.y) * l.px else (at.y - l.at.y) * l.px + p.y;
                try w.print("{s}{d:.3} {d:.3}", .{ if (k == 0) "M" else "L", x, y });
            }
            if (closed) try w.writeAll("Z");
        }
        l.n.points += rings.n;
        return .{ .str = l.text.written() };
    }

    fn create(l: *Loader, d: Value, options: []const Value) !void {
        var words: [16]Value = undefined;
        words[0] = l.canvas;
        words[1] = .{ .str = "create" };
        words[2] = .{ .str = "path" };
        words[3] = d;
        @memcpy(words[4..][0..options.len], options);
        _ = try l.ui.call(words[0 .. 4 + options.len]);
    }

    fn fill(l: *Loader, d: Value, v: u32, even_odd: bool) !void {
        var b: [9]u8 = undefined;
        try l.create(d, &.{ .{ .str = "-fill" }, color(&b, v), .{ .str = "-outline" }, .{ .str = "" }, .{ .str = "-fillrule" }, .{ .str = if (even_odd) "evenodd" else "nonzero" } });
    }

    fn stroke(l: *Loader, d: Value, v: u32, width: f32, on: f32, off: f32) !void {
        var b: [9]u8 = undefined;
        var wb: [32]u8 = undefined;
        var db: [64]u8 = undefined;
        // A dash of Tk has whole pixels, at least 1.
        const dash = if (on > 0) std.fmt.bufPrint(&db, "{d:.0} {d:.0}", .{ @max(on, 1), @max(off, 1) }) catch unreachable else "";
        try l.create(d, &.{
            .{ .str = "-fill" },    .{ .str = "" },
            .{ .str = "-outline" }, color(&b, v),
            .{ .str = "-width" },   .{ .str = std.fmt.bufPrint(&wb, "{d:.3}", .{width}) catch unreachable },
            .{ .str = "-dash" },    .{ .str = dash },
        });
    }

    fn area(l: *Loader, rings: *const Rings(Point), v: u32, even_odd: bool) !void {
        try l.fill(try l.data(Point, rings, l.at, true), v, even_odd);
    }

    fn line(l: *Loader, rings: *const Rings(Point), width: f32, on: f32, off: f32, v: u32) !void {
        try l.stroke(try l.data(Point, rings, l.at, false), v, width, on, off);
    }

    fn sign(l: *Loader, at: Point, rings: *const Rings(Local), v: u32, even_odd: bool, width: f32) !void {
        if (width > 0) return l.stroke(try l.data(Local, rings, at, false), v, width, 0, 0);
        try l.fill(try l.data(Local, rings, at, true), v, even_odd);
    }

    fn label(l: *Loader, at: Point, rings: *const Rings(Local), v: u32, halo: u32, halo_px: f32) !void {
        const d = try l.data(Local, rings, at, true);
        if (halo & 0xff != 0 and halo_px > 0) try l.stroke(d, halo, 2 * halo_px, 0, 0);
        try l.fill(d, v, true);
    }

    fn fillArea(ctx: *anyopaque, f: *const Feature, rings: *const Rings(Point), v: u32, even_odd: c_int) callconv(.c) void {
        const l = self(ctx);
        if (!l.shows(f)) return;
        l.n.areas += 1;
        l.area(rings, v, even_odd != 0) catch |e| {
            l.failed = e;
        };
    }
    fn strokeLine(ctx: *anyopaque, f: *const Feature, rings: *const Rings(Point), width: f32, on: f32, off: f32, v: u32) callconv(.c) void {
        const l = self(ctx);
        if (!l.shows(f)) return;
        l.n.lines += 1;
        l.line(rings, width, on, off, v) catch |e| {
            l.failed = e;
        };
    }
    fn drawSymbol(ctx: *anyopaque, f: *const Feature, at: Point, rings: *const Rings(Local), v: u32, even_odd: c_int, width: f32, _: c_int) callconv(.c) void {
        const l = self(ctx);
        if (!l.shows(f)) return;
        l.n.signs += 1;
        l.sign(at, rings, v, even_odd != 0, width) catch |e| {
            l.failed = e;
        };
    }
    fn drawText(ctx: *anyopaque, f: *const Feature, at: Point, rings: *const Rings(Local), v: u32, halo: u32, halo_px: f32, _: c_int, _: i32) callconv(.c) void {
        const l = self(ctx);
        if (!l.shows(f)) return;
        l.n.texts += 1;
        l.label(at, rings, v, halo, halo_px) catch |e| {
            l.failed = e;
        };
    }
};

/// Makes the items of the chart PATH on the canvas CANVAS for a first view,
/// or for the center of the chart at zoom 14.
pub fn load(ui: *ztk.Ui, gpa: std.mem.Allocator, canvas: []const u8, path: [:0]const u8, first: ?c.View) !Counts {
    var err: Error = undefined;
    var chart: ?*Chart = null;
    if (tile57_chart_open(path, &chart, &err) != 0) {
        std.debug.print("{s}: {s}\n", .{ path, std.mem.sliceTo(&err.message, 0) });
        return error.NoChart;
    }
    defer tile57_chart_close(chart.?);
    var info: Info = undefined;
    tile57_chart_get_info(chart.?, &info);
    if (!info.has_bounds) return error.NoBounds;
    const v = first orelse c.View{ .lon = (info.west + info.east) / 2, .lat = (info.south + info.north) / 2, .zoom = 14, .rotation_deg = 0 };
    var l: Loader = .{
        .ui = ui,
        .canvas = .{ .str = canvas },
        .at = world(v.lon, v.lat),
        .px = 256 * std.math.exp2(v.zoom),
        .scale = scaleAt(v.zoom, v.lat),
        .text = .init(gpa),
    };
    defer l.text.deinit();
    // A view of tile57 that covers the chart, whatever the first view shows.
    const nw = world(info.west, info.north);
    const se = world(info.east, info.south);
    const side = struct {
        fn side(size: f64) u32 {
            return @intFromFloat(std.math.clamp(@ceil(size) + 64, 1, max_side));
        }
    }.side;
    var m: Mariner = undefined;
    lookout_mariner_defaults(&m);
    const surface: Surface = .{ .ctx = &l, .fill_area = Loader.fillArea, .stroke_line = Loader.strokeLine, .draw_symbol = Loader.drawSymbol, .draw_text = Loader.drawText };
    const mid_y = (nw.y + se.y) / 2;
    const mid_lat = std.math.atan(std.math.sinh(std.math.pi * (1 - 2 * mid_y))) * 180 / std.math.pi;
    if (tile57_chart_surface(chart.?, (info.west + info.east) / 2, mid_lat, v.zoom, 0, side((se.x - nw.x) * l.px), side((se.y - nw.y) * l.px), &m, &surface, &err) != 0) {
        std.debug.print("{s}: {s}\n", .{ path, std.mem.sliceTo(&err.message, 0) });
        return error.NoSurface;
    }
    if (l.failed) |e| return e;
    return l.n;
}

//! `lookout::chart`: the live chart of the Lookout core as a ztk widget.
//!
//! The core draws each frame out of sight, at the size of the widget in
//! device pixels. On macOS and Linux it draws into a texture that ztk shows
//! (`shared.zig`). When ztk refuses it, and with `LOOKOUT_COPY=1`, the widget
//! gives the pixels to ztk. Both are an external image of ztk
//! (`text/external.zig`), a picture with a texture of its own in the scene. So
//! a widget of ztk over the chart is only a later quad of the same scene: it
//! can be clear, round, and animated on each system.
//!
//! The core says when a frame is due (`lookout_frame_next`): render, wait, or
//! idle. `tick` asks it, and with `idle` no timer stays: a still chart uses no
//! CPU. Each input starts the ticks again (`kick`).

const std = @import("std");
const ztk = @import("ztk");
const ztcl = @import("ztcl");
const c = @import("core.zig");
const shared = @import("shared.zig");
const Widget = ztk.widget.Widget;
const Value = ztcl.Value;

/// The chart that the next `lookout::chart` opens.
pub var chart_path: [:0]const u8 = "";

/// The view of the first frame, or null for the default view of the core.
pub var first_view: ?c.View = null;

/// False with `LOOKOUT_COPY=1`: each frame is a copy of its pixels.
pub var share = shared.available;

/// The clock of the times. The clock of a headless backend stands still.
pub fn nowUs() i64 {
    if (@import("builtin").os.tag == .windows) {
        const w = std.os.windows;
        var n: w.LARGE_INTEGER = undefined;
        var f: w.LARGE_INTEGER = undefined;
        _ = w.ntdll.RtlQueryPerformanceCounter(&n);
        _ = w.ntdll.RtlQueryPerformanceFrequency(&f);
        return @intCast(@divTrunc(@as(i128, n) * 1_000_000, f));
    }
    var t: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.MONOTONIC, &t);
    return @as(i64, t.sec) * 1_000_000 + @divTrunc(@as(i64, t.nsec), 1000);
}

/// The id of the external image. A program has one chart.
const image_id = 1;
/// The time between two frames of a moving chart: 120 Hz at most.
const frame_us = 8_000;

pub const Stats = struct {
    frames: u64 = 0,
    /// The time to the complete frame of the core. With no shared texture it
    /// has the copy of the pixels out of the GPU.
    core_us: i64 = 0,
};

const Data = struct {
    h: ?*c.Handle = null,
    pixels: []u8 = &.{},
    /// The textures of the frames, when nothing is copied.
    ring: ?shared.Ring = null,
    /// Until then the widget looks if ztk refused the first texture. A still
    /// chart draws no other frame that would tell.
    look_until: i64 = 0,
    /// The size that the core has, in device pixels.
    core_size: [2]u32 = .{ 0, 0 },
    /// Of the last frame and of the size sent to the core, in device pixels.
    w: u32 = 0,
    ht: u32 = 0,
    sent: [3]f32 = .{ 0, 0, 0 },
    timer: ?ztk.loop.TimerId = null,
    drag: ?[2]i32 = null,
    building: bool = false,
    stats: Stats = .{},
};

const specs = [_]ztk.options.Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#93aebb", .from_style = true, .style_prop = .background },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "600" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "1", .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "900" },
};

const subcommands = [_][]const u8{ "pan", "scale", "scheme", "view", "zoom" };

pub const class: ztk.widget.Class = .{
    .command = "lookout::chart",
    .tk_class = "Chart",
    .role = "image",
    .focusable = true,
    .specs = &specs,
    .init = init,
    .teardown = teardown,
    .deinit = deinit,
    .measure = measure,
    .paint = paint,
    .event = onEvent,
    .subcommand = subcommand,
    .extra_subcommands = &subcommands,
};

pub fn register(app: *ztk.App) !void {
    try app.it.register(class.command, ztk.widget.classCommand(&class));
    try app.classes.put(app.gpa, class.command, &class);
}

pub fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn teardown(w: *Widget) void {
    const d = data(w);
    if (d.timer) |t| _ = w.app.loop.cancel(t);
    d.timer = null;
}

fn deinit(w: *Widget) void {
    const d = data(w);
    w.app.atlas.ext.drop(w.app.gpa, image_id) catch {};
    if (d.h) |h| {
        if (shared.available) if (d.ring) |*r| r.destroy(h);
        c.lookout_close(h);
    }
    w.app.gpa.free(d.pixels);
    w.app.gpa.destroy(d);
    w.data = null;
}

fn pixels(w: *const Widget, comptime name: []const u8) i32 {
    const v = ztk.options.get(w, name).value;
    return if (v == .pixels) v.pixels else 0;
}

fn measure(w: *Widget) ztk.geom.Size {
    return .{ .w = pixels(w, "-width"), .h = pixels(w, "-height") };
}

fn paint(w: *Widget, b: *ztk.scene.Builder) anyerror!void {
    const d = data(w);
    const st = ztk.anim.shown(w.app, w);
    try ztk.paint.box(w, b, st);
    const r = ztk.paint.contentRect(w, st);
    if (r.w <= 0 or r.h <= 0) return;
    const size = [3]f32{ @floatFromInt(r.w), @floatFromInt(r.h), b.scale };
    if (!std.mem.eql(f32, &size, &d.sent)) {
        d.sent = size;
        // Not in the paint: the open of a library takes time, and a frame
        // of the chart asks for a paint.
        kick(w);
    }
    if (d.w == 0) return;
    // A frame of the last size keeps its own size until the next one comes.
    b.pushClip(r);
    defer b.popClip();
    try b.external(.{
        .x = r.x,
        .y = r.y,
        .w = @intFromFloat(@round(@as(f32, @floatFromInt(d.w)) / b.scale)),
        .h = @intFromFloat(@round(@as(f32, @floatFromInt(d.ht)) / b.scale)),
    }, image_id, d.w, d.ht, st.opacity);
}

/// Starts the ticks again, after an input or a new size.
pub fn kick(w: *Widget) void {
    const d = data(w);
    if (d.h) |h| c.lookout_frame_kick(h);
    schedule(w, 0);
}

fn schedule(w: *Widget, us: i64) void {
    const d = data(w);
    if (d.timer) |t| _ = w.app.loop.cancel(t);
    d.timer = w.app.loop.addNative(us, onTimer, w) catch null;
}

fn onTimer(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    data(w).timer = null;
    const t0 = nowUs();
    const next = tick(w) orelse return;
    schedule(w, @max(0, next - (nowUs() - t0)));
}

/// One tick of the core. Gives the time to the next one, or null when
/// nothing moves.
pub fn tick(w: *Widget) ?i64 {
    const d = data(w);
    if (d.sent[0] == 0) return null;
    const pw: u32 = @intFromFloat(@round(d.sent[0] * d.sent[2]));
    const ph: u32 = @intFromFloat(@round(d.sent[1] * d.sent[2]));
    const h = d.h orelse blk: {
        const h = c.lookout_open(chart_path, @intFromFloat(d.sent[0]), @intFromFloat(d.sent[1]), 0, 1) orelse return null;
        d.h = h;
        break :blk h;
    };
    if (!std.meta.eql(d.core_size, .{ pw, ph })) {
        // The view stays when the shared textures end and the copy begins.
        const first = d.core_size[0] == 0 and d.stats.frames == 0;
        d.core_size = .{ pw, ph };
        c.lookout_set_pixel_density(h, d.sent[2]);
        _ = c.lookout_resize(h, @intFromFloat(d.sent[0]), @intFromFloat(d.sent[1]));
        if (shared.available and share) {
            if (d.ring) |*r| r.destroy(h);
            d.ring = shared.Ring.create(h);
            d.look_until = nowUs() + 1_000_000;
            if (d.ring == null) share = false;
        }
        if (!share) {
            d.pixels = w.app.gpa.realloc(d.pixels, @as(usize, pw) * ph * 4) catch return null;
            // `set` keeps the slice of the pixels: give it the new one at once.
            d.w = 0;
        }
        if (first) {
            var v: c.View = undefined;
            if (first_view) |x| v = x else c.lookout_default_view(h, &v);
            c.lookout_set_view(h, &v);
        }
    }
    if (shared.available) if (d.ring) |*r| if (r.refused()) {
        r.destroy(h);
        d.ring = null;
        share = false;
        d.core_size = .{ 0, 0 };
        c.lookout_frame_kick(h);
        return 0;
    };
    const look = d.ring != null and nowUs() < d.look_until;
    var f: c.Frame = undefined;
    c.lookout_frame_next(h, &f);
    d.building = f.building != 0;
    switch (f.verdict) {
        .idle => return if (look) frame_us else null,
        .wait => return if (f.wait_ms > 0) @as(i64, f.wait_ms) * 1000 else frame_us * 2,
        .render => {},
    }
    const t0 = nowUs();
    if (shared.available) if (d.ring) |*r| switch (r.draw(h)) {
        .frame => |tex| {
            d.stats.core_us += nowUs() - t0;
            w.app.atlas.ext.show(w.app.gpa, image_id, tex) catch return null;
            shown(w, r.w, r.h);
            return frame_us;
        },
        // The draw of the window gives a texture back.
        .busy, .no_frame, .same => return frame_us,
        .failed => {
            // The core cannot draw into a texture: copy from now on.
            r.destroy(h);
            d.ring = null;
            share = false;
            d.core_size = .{ 0, 0 };
            return 0;
        },
    };
    if (c.lookout_render_rgba(h, d.pixels.ptr, d.pixels.len) == 1) {
        d.stats.core_us += nowUs() - t0;
        const ext = &w.app.atlas.ext;
        ext.set(w.app.gpa, image_id, pw, ph, d.pixels) catch return null;
        ext.mark(w.app.gpa, image_id, .{ 0, 0, pw, ph }) catch return null;
        shown(w, pw, ph);
    }
    return frame_us;
}

/// A new frame of PW by PH pixels is in the external image: paint it.
fn shown(w: *Widget, pw: u32, ph: u32) void {
    const d = data(w);
    d.stats.frames += 1;
    d.w = pw;
    d.ht = ph;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn onEvent(w: *Widget, ev: *const ztk.bind.WidgetEvent) void {
    if (!w.alive()) return;
    const d = data(w);
    const h = d.h orelse return;
    switch (ev.type) {
        .button_press => if (ev.button == 1) {
            d.drag = .{ ev.x, ev.y };
        },
        .button_release => if (ev.button == 1) {
            d.drag = null;
        },
        .motion => if (d.drag) |p| {
            c.lookout_pan_logical(h, @floatFromInt(ev.x - p[0]), @floatFromInt(ev.y - p[1]));
            d.drag = .{ ev.x, ev.y };
            kick(w);
        },
        .mouse_wheel => {
            c.lookout_zoom_about_logical(h, ev.delta / 480, @floatFromInt(ev.x), @floatFromInt(ev.y));
            kick(w);
        },
        else => {},
    }
}

fn number(it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const s = try it.str(v);
    return std.fmt.parseFloat(f64, s) catch return it.fail("expected floating-point number but got \"{s}\"", .{s});
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const d = data(w);
    const sub = try it.str(argv[1]);
    const eq = std.mem.eql;
    const h = d.h orelse return it.fail("the chart is not open", .{});
    if (eq(u8, sub, "zoom") and argv.len == 3) {
        c.lookout_zoom_about_logical(h, try number(it, argv[2]), d.sent[0] / 2, d.sent[1] / 2);
    } else if (eq(u8, sub, "pan") and argv.len == 4) {
        c.lookout_pan_logical(h, @floatCast(try number(it, argv[2])), @floatCast(try number(it, argv[3])));
    } else if (eq(u8, sub, "scheme") and argv.len == 2) {
        c.lookout_cycle_scheme(h);
    } else if (eq(u8, sub, "scale") and argv.len == 2) {
        return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d:.0}", .{c.lookout_scale_denominator(h)}) };
    } else if (eq(u8, sub, "view") and argv.len == 2) {
        var v: c.View = undefined;
        c.lookout_get_view(h, &v);
        return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d:.5} {d:.5} {d:.2}", .{ v.lon, v.lat, v.zoom }) };
    } else if (eq(u8, sub, "view") and argv.len == 5) {
        c.lookout_set_view(h, &.{ .lon = try number(it, argv[2]), .lat = try number(it, argv[3]), .zoom = try number(it, argv[4]), .rotation_deg = 0 });
    } else return null;
    kick(w);
    return Value.empty;
}

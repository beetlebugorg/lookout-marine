//! `lookout::view PATH ?OPTION VALUE ...?`: the widget that shows the chart.
//!
//! It gives the chart its size, and shows the newest frame of `surface.zig` as
//! an external image of ztk. It has no bindings: `app/chart/gestures.tcl` moves
//! the chart. The app has one chart, so it has one such widget at a time.

const std = @import("std");
const ztk = @import("ztk");
const ztcl = @import("ztcl");
const chart = @import("chart.zig");
const surface = @import("surface.zig");
const Widget = ztk.widget.Widget;

pub var ch: *chart.Chart = undefined;
pub var screen: *surface.Screen = undefined;

/// The widget that is there, or null.
var shown: ?*Widget = null;

/// The id of the external image.
const image_id = 1;
/// The renderer of ztk says only after its draw that it cannot sample a
/// texture, and a still chart has no next frame that would tell. So a timer
/// looks after each frame, so many times.
const looks = 100;
const look_us = 50_000;

const Data = struct {
    /// The size that the chart has.
    sent: chart.Size = .{ .w = 0, .h = 0 },
    /// Of the frame that shows, in pixels.
    w: u32 = 0,
    h: u32 = 0,
    /// The frame that shows, when it is one. ztk has the use of the texture.
    pixels: ?[]u8 = null,
    texture: ?*ztk.external.Texture = null,
    looks: u32 = 0,
    timer: ?ztk.loop.TimerId = null,
};

const specs = [_]ztk.options.Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#93aebb", .from_style = true, .style_prop = .background },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .default = "600" },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .default = "1", .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "900" },
};

pub const class: ztk.widget.Class = .{
    .command = "lookout::view",
    .tk_class = "Chart",
    .role = "image",
    .focusable = true,
    .specs = &specs,
    .init = init,
    .teardown = teardown,
    .deinit = deinit,
    .measure = measure,
    .paint = paint,
};

pub fn register(app: *ztk.App) !void {
    try app.it.register(class.command, create);
    try app.classes.put(app.gpa, class.command, &class);
}

fn create(it: *ztcl.Interp, argv: []const ztcl.Value, site: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (shown != null) return it.fail("the app has a lookout::view already", .{});
    return ztk.widget.classCommand(&class)(it, argv, site);
}

/// Shows the newest frame. The main thread calls it after `Screen.wake`.
pub fn refresh() void {
    const w = shown orelse return;
    const d = data(w);
    const f = screen.take() orelse return;
    const ext = &w.app.atlas.ext;
    const gpa = w.app.gpa;
    look(d);
    switch (f.of) {
        .texture => |t| {
            defer t.release();
            ext.show(gpa, image_id, t) catch return;
            freePixels(d);
            d.texture = t;
            d.looks = looks;
            if (d.timer == null) d.timer = w.app.loop.addNative(look_us, onTimer, w) catch null;
        },
        .pixels => |p| {
            // `set` keeps the slice, so the old one is free only after it.
            ext.set(gpa, image_id, f.w, f.h, p) catch return screen.giveBack(p);
            freePixels(d);
            d.pixels = p;
            d.texture = null;
            ext.mark(gpa, image_id, .{ 0, 0, f.w, f.h }) catch {};
        },
    }
    d.w = f.w;
    d.h = f.h;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn freePixels(d: *Data) void {
    if (d.pixels) |p| screen.giveBack(p);
    d.pixels = null;
}

/// Ends the textures when ztk refused the one that shows.
fn look(d: *Data) void {
    const t = d.texture orelse return;
    if (!t.refused.load(.acquire)) return;
    d.texture = null;
    ch.act(refuseJob, {}) catch {};
}

fn refuseJob(x: *chart.Chart, _: void) void {
    // The job itself asks for a new frame.
    screen.refuse(x.h);
}

fn onTimer(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = data(w);
    d.timer = null;
    look(d);
    d.looks -|= 1;
    if (d.looks > 0 and d.texture != null) d.timer = w.app.loop.addNative(look_us, onTimer, w) catch null;
}

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
    shown = w;
    screen.setViewed(true);
    // The first frame, also of a chart that is still.
    try ch.act(kickJob, {});
}

fn kickJob(_: *chart.Chart, _: void) void {}

fn teardown(w: *Widget) void {
    const d = data(w);
    if (d.timer) |t| _ = w.app.loop.cancel(t);
    d.timer = null;
    if (shown == w) {
        shown = null;
        screen.setViewed(false);
    }
}

fn deinit(w: *Widget) void {
    const d = data(w);
    w.app.atlas.ext.drop(w.app.gpa, image_id) catch {};
    freePixels(d);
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
    const size: chart.Size = .{ .w = @intCast(r.w), .h = @intCast(r.h), .density = b.scale };
    if (!std.meta.eql(size, d.sent)) {
        try ch.act(chart.Chart.resize, size);
        d.sent = size;
    }
    if (d.w == 0) return;
    // A frame of the last size keeps its own size until the next one comes.
    b.pushClip(r);
    defer b.popClip();
    try b.external(.{
        .x = r.x,
        .y = r.y,
        .w = @intFromFloat(@round(@as(f32, @floatFromInt(d.w)) / b.scale)),
        .h = @intFromFloat(@round(@as(f32, @floatFromInt(d.h)) / b.scale)),
    }, image_id, d.w, d.h, st.opacity);
}

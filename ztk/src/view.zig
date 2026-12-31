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
const way = @import("way.zig");
const Widget = ztk.widget.Widget;

pub var ch: *chart.Chart = undefined;
pub var screen: *surface.Screen = undefined;

/// The widget that is there, or null.
var shown: ?*Widget = null;

/// The renderer of ztk says only after its draw that it cannot sample a
/// texture, and a still chart has no next frame that would tell. So a timer
/// looks after each frame, so many times.
const looks = 100;
const look_us = 50_000;

/// A frame that shows, as the external image `id` of ztk
const Picture = struct {
    id: u32,
    /// In pixels. 0 while there is none.
    w: u32 = 0,
    h: u32 = 0,
    /// The frame, when it is one. ztk has the use of the texture.
    pixels: ?[]u8 = null,
    texture: ?*ztk.external.Texture = null,
};

const Data = struct {
    /// The size that the chart has.
    sent: chart.Size = .{ .w = 0, .h = 0 },
    /// The newest one, and on a long way the last one of the old view.
    picture: Picture = .{ .id = 1 },
    old: Picture = .{ .id = 2 },
    /// The number of the long way of `picture`
    trip: u32 = 0,
    motion: ?way.Motion = null,
    /// A picture of the new view is there.
    came: bool = false,
    /// When the last picture of the motion was drawn, in ms
    drawn: i64 = 0,
    beat: ?ztk.loop.TimerId = null,
    looks: u32 = 0,
    timer: ?ztk.loop.TimerId = null,
    /// The last frame did not get to the screen.
    lost: bool = false,
};

/// The motion looks after its next picture so often. The screen sets the pace.
const beat_us = 4_000;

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
    const news = screen.take();
    const leap = news.leap;
    const frame = news.frame;
    // A last frame of the old view can come together with the way from it.
    const late = if (frame) |f| leap != null and f.trip == d.trip else false;
    if (late) show(w, frame.?);
    if (leap) |l| begin(w, l);
    if (frame) |f| if (!late) {
        show(w, f);
        // Only a picture that is on the screen counts as the new view. Until then a point of
        // the screen belongs to the old one.
        if (d.lost) return;
        if (d.motion != null and f.trip != d.trip) d.came = true;
        d.trip = f.trip;
    };
}

/// The last picture stays as the old one, and the next frame gets the other id.
fn begin(w: *Widget, l: way.Way) void {
    const d = data(w);
    const next: way.Motion = .after(d.motion, d.came, l, .{ @floatFromInt(d.sent.w), @floatFromInt(d.sent.h) });
    if (d.motion == null or d.came) {
        if (d.picture.w == 0) return;
        drop(w, &d.old);
        std.mem.swap(Picture, &d.old, &d.picture);
    }
    d.came = false;
    d.motion = next;
    d.drawn = ch.clock();
    if (d.beat == null) d.beat = w.app.loop.addNative(beat_us, onBeat, w) catch null;
    // With no timer nothing would end it.
    if (d.beat == null) land(w);
}

/// The motion is over: only the newest picture is left. With none of the new
/// view the old one stays.
fn land(w: *Widget) void {
    const d = data(w);
    d.motion = null;
    if (d.beat) |t| _ = w.app.loop.cancel(t);
    d.beat = null;
    if (d.came) drop(w, &d.old) else std.mem.swap(Picture, &d.old, &d.picture);
    d.came = false;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// A hand has the chart now. It is at the place where the core has it.
pub fn arrive() void {
    const w = shown orelse return;
    screen.dropLeap();
    if (data(w).motion != null) land(w);
}

/// The long way that is on now
pub fn motion() ?way.Motion {
    return data(shown orelse return null).motion;
}

/// The number of the long way whose view is on the screen. Null while a way is on, and
/// after it until a picture of the new view is there: the core has the new view already,
/// so a point of the screen is another place for it.
pub fn trip() ?u32 {
    const last = screen.trip();
    // With no widget there is no picture that can be late.
    const d = data(shown orelse return last);
    if (d.motion != null or d.trip != last) return null;
    return d.trip;
}

fn onBeat(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = data(w);
    d.beat = null;
    if (d.motion == null) return;
    const now = ch.clock();
    d.motion.?.tick(@as(f64, @floatFromInt(now - d.drawn)) / 1000, d.came);
    d.drawn = now;
    if (d.motion.?.done()) return land(w);
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    d.beat = w.app.loop.addNative(beat_us, onBeat, w) catch null;
    if (d.beat == null) land(w);
}

fn show(w: *Widget, f: surface.Frame) void {
    const d = data(w);
    const p = &d.picture;
    const ext = &w.app.atlas.ext;
    const gpa = w.app.gpa;
    look(d);
    switch (f.of) {
        .texture => |t| {
            defer t.release();
            ext.show(gpa, p.id, t) catch return lose(d);
            freePixels(p);
            p.texture = t;
            d.looks = looks;
            if (d.timer == null) d.timer = w.app.loop.addNative(look_us, onTimer, w) catch null;
        },
        .pixels => |px| {
            // The place for the change comes first. With an error after `set`, the scene
            // would hold pixels that are given back here.
            ext.pending.ensureUnusedCapacity(gpa, 1) catch {
                screen.giveBack(px);
                return lose(d);
            };
            // `set` keeps the slice, so the old one is free only after it.
            ext.set(gpa, p.id, f.w, f.h, px) catch {
                screen.giveBack(px);
                return lose(d);
            };
            freePixels(p);
            p.pixels = px;
            p.texture = null;
            ext.mark(gpa, p.id, .{ 0, 0, f.w, f.h }) catch unreachable;
        },
    }
    p.w = f.w;
    p.h = f.h;
    d.lost = false;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// The frame is not on the screen. The first time this asks for another one, as a chart at
/// rest draws none by itself. After that the next frame of the core has to do. The memory can
/// be full here, so this takes none.
fn lose(d: *Data) void {
    screen.lost();
    if (d.lost) return;
    d.lost = true;
    chart.Chart.wake(ch);
}

/// Ends a picture that shows no more.
fn drop(w: *Widget, p: *Picture) void {
    if (p.w == 0) return;
    w.app.atlas.ext.drop(w.app.gpa, p.id) catch {};
    freePixels(p);
    p.* = .{ .id = p.id };
}

fn freePixels(p: *Picture) void {
    if (p.pixels) |x| screen.giveBack(x);
    p.pixels = null;
}

/// Ends the textures when ztk refused the one that shows.
fn look(d: *Data) void {
    const t = d.picture.texture orelse return;
    if (!t.refused.load(.acquire)) return;
    d.picture.texture = null;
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
    if (d.looks > 0 and d.picture.texture != null) d.timer = w.app.loop.addNative(look_us, onTimer, w) catch null;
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
    if (d.beat) |t| _ = w.app.loop.cancel(t);
    d.beat = null;
    d.motion = null;
    if (shown == w) {
        shown = null;
        screen.setViewed(false);
    }
}

fn deinit(w: *Widget) void {
    const d = data(w);
    drop(w, &d.picture);
    drop(w, &d.old);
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
        // The two pictures have the old size.
        if (d.motion != null) land(w);
    }
    // A frame of the last size keeps its own size until the next one comes.
    b.pushClip(r);
    defer b.popClip();
    const m = d.motion orelse return picture(b, r, &d.picture, null, st.opacity);
    // The one with less detail is below, and it fills the screen.
    if (m.kind == .closer) try picture(b, r, &d.old, m.old(), st.opacity);
    if (d.came) try picture(b, r, &d.picture, m.new(), st.opacity);
    if (m.kind != .closer) try picture(b, r, &d.old, m.old(), st.opacity);
}

fn picture(b: *ztk.scene.Builder, r: ztk.geom.Rect, p: *const Picture, layer: ?way.Layer, opacity: f32) !void {
    if (p.w == 0) return;
    const box: ztk.geom.Rect = .{
        .x = r.x,
        .y = r.y,
        .w = @intFromFloat(@round(@as(f32, @floatFromInt(p.w)) / b.scale)),
        .h = @intFromFloat(@round(@as(f32, @floatFromInt(p.h)) / b.scale)),
    };
    const l = layer orelse return b.external(box, p.id, p.w, p.h, opacity);
    if (l.opacity <= 0) return;
    // The map of ztk is in pixels of the window, and that of the way in points
    // of the widget.
    const at = b.deviceRect(box);
    if (l.map.turn == 0) {
        // With no turn it is a rectangle. A CPU renderer draws that many times
        // faster than a map. The quad takes parts of a point, which `external`
        // cannot.
        const quads = &b.scene.quads;
        const before = quads.items.len;
        if (b.record) |rec| rec.broken = true;
        try b.external(box, p.id, p.w, p.h, opacity * @as(f32, @floatCast(l.opacity)));
        const scaled: f32 = @floatCast(l.map.scale);
        for (quads.items[before..]) |*q| q.rect = .{
            at[0] + @as(f32, @floatCast(l.map.x)) * b.scale,
            at[1] + @as(f32, @floatCast(l.map.y)) * b.scale,
            at[2] * scaled,
            at[3] * scaled,
        };
        return;
    }
    const c: f32 = @floatCast(@cos(l.map.turn) * l.map.scale);
    const s: f32 = @floatCast(@sin(l.map.turn) * l.map.scale);
    const x: f32 = @floatCast(l.map.x * b.scale);
    const y: f32 = @floatCast(l.map.y * b.scale);
    try b.pushTransform(.{ c, s, -s, c, at[0] + x - c * at[0] + s * at[1], at[1] + y - s * at[0] - c * at[1] });
    defer b.popTransform();
    try b.external(box, p.id, p.w, p.h, opacity * @as(f32, @floatCast(l.opacity)));
}

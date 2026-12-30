//! The way of the chart to the screen.
//!
//! The core draws each frame out of sight, and the widget `lookout::view`
//! (`view.zig`) shows it as an image in the scene of ztk. So a button above the
//! chart is a widget like each other one.
//!
//! A frame goes from the chart thread to the main thread in `Screen.next`:
//!
//! - **A texture** that the renderer of ztk samples, with no copy
//!   (`../chart/shared.zig`). The use that ztk counts for each texture says when
//!   the core can draw into it again.
//! - **Pixels**, when the core has no such texture, or when the renderer of ztk
//!   refused it, as the CPU renderer of X11 does.
//!
//! With no widget the frames are pixels that nobody shows, so a script works
//! with no window.

const std = @import("std");
const c = @import("c.zig");
const chart = @import("chart.zig");
const shared = @import("shared");
const way = @import("way.zig");
const Texture = @import("ztk").external.Texture;

pub const Frame = struct {
    /// In pixels.
    w: u32,
    h: u32,
    /// The number of the long way that led to the view of this frame. 0 before
    /// the first one.
    trip: u32 = 0,
    of: union(enum) {
        /// With one use, which the owner of the frame ends.
        texture: *Texture,
        /// RGBA. It goes back with `Screen.giveBack`.
        pixels: []u8,
    },
};

pub const Screen = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    /// Ends the wait of the main thread, which then takes the frame.
    wake: *const fn (ctx: ?*anyopaque) void,
    /// False: each frame is a copy of its pixels.
    share: bool = shared.available,

    // Only the chart thread:
    ring: ?shared.Ring = null,
    /// The size that `ring` was made for, in pixels.
    ring_size: [2]u32 = .{ 0, 0 },
    /// What the last frame was put for. While that is as now, the core has not to draw the
    /// same picture again.
    held: ?Held = null,

    lock: std.Io.Mutex = .init,
    // Under `lock`:
    /// How many long ways the core went. Only the chart thread changes it.
    trips: u32 = 0,
    next: ?Frame = null,
    /// A long way that the widget has not begun
    leaps: ?way.Way = null,
    /// A widget shows the frames.
    viewed: bool = false,
    /// How often a widget began or ended to show the frames, or lost one. After each of
    /// them the picture of the core is not on the screen.
    views: u32 = 0,
    /// Memory for the pixels of the next frames.
    spare: [2][]u8 = .{ &.{}, &.{} },

    const Held = struct { w: u32, h: u32, trip: u32, views: u32, texture: bool };

    pub fn surface(s: *Screen, arrive: *const fn () void, motion: *const fn () ?way.Motion, at: *const fn () ?u32) chart.Surface {
        return .{ .ctx = s, .open = open, .draw = draw, .close = close, .leap = leap, .arrive = arrive, .motion = motion, .trip = at };
    }

    /// After the chart thread and the widget.
    pub fn deinit(s: *Screen) void {
        s.discard(s.next);
        s.next = null;
        for (&s.spare) |*p| {
            s.gpa.free(p.*);
            p.* = &.{};
        }
    }

    // ---- For the main thread ------------------------------------------------

    pub fn setViewed(s: *Screen, on: bool) void {
        s.lock.lockUncancelable(s.io);
        s.viewed = on;
        s.views += 1;
        s.lock.unlock(s.io);
        if (!on) s.discard(s.take().frame);
    }

    /// A frame that came did not get to the screen, so the core has to draw it again.
    pub fn lost(s: *Screen) void {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        s.views += 1;
    }

    /// What came since the last call. The caller owns the frame.
    pub const News = struct { leap: ?way.Way, frame: ?Frame };

    /// Both with one lock: a frame of a new view with no word of the way to it would be
    /// a jump.
    pub fn take(s: *Screen) News {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        defer s.next = null;
        defer s.leaps = null;
        return .{ .leap = s.leaps, .frame = s.next };
    }

    /// The number of the last long way of the core
    pub fn trip(s: *Screen) u32 {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        return s.trips;
    }

    /// Drops a long way that the widget has not begun.
    pub fn dropLeap(s: *Screen) void {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        s.leaps = null;
    }

    /// The pixels of a frame that nothing shows any more.
    pub fn giveBack(s: *Screen, pixels: []u8) void {
        s.lock.lockUncancelable(s.io);
        const old = s.spare[1];
        s.spare[1] = s.spare[0];
        s.spare[0] = pixels;
        s.lock.unlock(s.io);
        s.gpa.free(old);
    }

    // ---- For the chart thread -----------------------------------------------

    /// The renderer of ztk could not show a texture: copy from now on.
    pub fn refuse(s: *Screen, h: ?*c.Handle) void {
        s.share = false;
        if (h) |x| close(s, x);
    }

    fn open(_: ?*anyopaque, paths: []const [*:0]const u8, size: chart.Size) ?*c.Handle {
        return c.lookout_open_charts(paths.ptr, paths.len, size.w, size.h, 0, 1);
    }

    /// The textures of a chart end before it.
    fn close(ctx: ?*anyopaque, h: *c.Handle) void {
        const s: *Screen = @ptrCast(@alignCast(ctx.?));
        s.held = null;
        if (!shared.available) return;
        if (s.ring) |*r| r.destroy(@ptrCast(h));
        s.ring = null;
    }

    fn draw(ctx: ?*anyopaque, h: *c.Handle, size: chart.Size) chart.Surface.Drawn {
        const s: *Screen = @ptrCast(@alignCast(ctx.?));
        const viewed, const views, const trips = blk: {
            s.lock.lockUncancelable(s.io);
            defer s.lock.unlock(s.io);
            // The main thread is behind: a frame that nobody sees is lost work.
            if (s.viewed and s.next != null) return .busy;
            break :blk .{ s.viewed, s.views, s.trips };
        };
        const w = px(size.w, size.density);
        const ht = px(size.h, size.density);
        const texture = shared.available and s.share and viewed;
        const now: Held = .{ .w = w, .h = ht, .trip = trips, .views = views, .texture = texture };
        c.lookout_set_keeps_picture(h, @intFromBool(viewed and std.meta.eql(s.held, now)));
        if (texture) {
            if (s.ring != null and !std.meta.eql(s.ring_size, .{ w, ht })) close(s, h);
            if (s.ring == null) s.ring = shared.Ring.create(@ptrCast(h));
            s.ring_size = .{ w, ht };
            if (s.ring) |*r| switch (r.draw(@ptrCast(h))) {
                .frame => |t| {
                    t.retain();
                    s.put(.{ .w = r.w, .h = r.h, .of = .{ .texture = t } });
                    s.held = now;
                    return .drawn;
                },
                .busy => return .busy,
                .no_frame, .same => return .later,
                .failed => {},
            };
            s.refuse(h);
        }
        const n = @as(usize, w) * ht * 4;
        const pixels = s.memory(n) catch return .later;
        // 0 while the core opens a chart.
        if (c.lookout_render_rgba(h, pixels.ptr, n) != 1) {
            s.giveBack(pixels);
            return .later;
        }
        s.put(.{ .w = w, .h = ht, .of = .{ .pixels = pixels } });
        s.held = now;
        return .drawn;
    }

    fn leap(ctx: ?*anyopaque, w: way.Way) void {
        const s: *Screen = @ptrCast(@alignCast(ctx.?));
        s.lock.lockUncancelable(s.io);
        // Two ways before one picture of the widget are one way.
        s.leaps = if (s.leaps) |o| .{ .map = o.map.then(w.map), .seconds = w.seconds } else w;
        s.trips += 1;
        s.lock.unlock(s.io);
        s.wake(null);
    }

    fn put(s: *Screen, frame: Frame) void {
        var f = frame;
        f.trip = s.trips;
        const old = blk: {
            s.lock.lockUncancelable(s.io);
            defer s.lock.unlock(s.io);
            defer s.next = f;
            break :blk s.next;
        };
        s.discard(old);
        s.wake(null);
    }

    fn discard(s: *Screen, frame: ?Frame) void {
        const f = frame orelse return;
        switch (f.of) {
            .texture => |t| t.release(),
            .pixels => |p| s.giveBack(p),
        }
    }

    fn memory(s: *Screen, n: usize) std.mem.Allocator.Error![]u8 {
        const p = blk: {
            s.lock.lockUncancelable(s.io);
            defer s.lock.unlock(s.io);
            for (&s.spare) |*x| if (x.len == n) {
                defer x.* = &.{};
                break :blk x.*;
            };
            break :blk @as([]u8, &.{});
        };
        return if (p.len == n) p else s.gpa.alloc(u8, n);
    }

    fn px(points: u32, density: f32) u32 {
        return @intFromFloat(@round(@as(f32, @floatFromInt(points)) * density));
    }
};

//! The way of the chart to the screen.
//!
//! This one has no screen: the core draws each frame out of sight, and
//! `Offscreen.pixels` has the last one. The surface of the window takes its
//! place here, and nothing else changes.

const std = @import("std");
const c = @import("c.zig");
const chart = @import("chart.zig");

pub const Offscreen = struct {
    gpa: std.mem.Allocator,
    /// RGBA, each point with `density` pixels in each direction.
    pixels: []u8 = &.{},
    frames: u32 = 0,

    pub fn surface(o: *Offscreen) chart.Surface {
        return .{ .ctx = o, .open = open, .draw = draw };
    }

    pub fn deinit(o: *Offscreen) void {
        o.gpa.free(o.pixels);
    }

    fn open(_: ?*anyopaque, paths: []const [*:0]const u8, size: chart.Size) ?*c.Handle {
        return c.lookout_open_charts(paths.ptr, paths.len, size.w, size.h, 0, 1);
    }

    fn draw(ctx: ?*anyopaque, h: *c.Handle, size: chart.Size) chart.Surface.Drawn {
        const o: *Offscreen = @ptrCast(@alignCast(ctx.?));
        const n = px(size.w, size.density) * px(size.h, size.density) * 4;
        if (n != o.pixels.len) o.pixels = o.gpa.realloc(o.pixels, n) catch return .hidden;
        // 0 while the core opens a chart.
        if (c.lookout_render_rgba(h, o.pixels.ptr, o.pixels.len) != 1) return .later;
        o.frames += 1;
        return .drawn;
    }

    fn px(points: u32, density: f32) usize {
        return @intFromFloat(@round(@as(f32, @floatFromInt(points)) * density));
    }
};

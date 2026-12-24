//! `lookout-chart CHART check`: compares the chart in a shared texture with a
//! copy of its pixels. It needs a GPU, or a software driver of one, and no
//! display.
//!
//! The core draws a frame into a texture (`shared.zig`). The GPU renderer of
//! ztk draws that texture out of sight, as it does in a window, and the pixels
//! are compared with those of `lookout_render_rgba` for the same view. More
//! frames than textures make sure that each texture comes back.
//!
//! Two empty pictures are equal too, so each picture must also have the colors
//! of a chart.

const std = @import("std");
const builtin = @import("builtin");
const ztk = @import("ztk");
const c = @import("core.zig");
const chart = @import("chart.zig");
const shared = @import("shared.zig");

const w = 1000;
const h = 700;
/// A chart has thousands of colors, and an empty picture has one or two.
const least_colors = 100;
const Renderer = if (builtin.os.tag == .macos) ztk.metal.Metal else ztk.vulkan.Vulkan;

pub fn run(gpa: std.mem.Allocator, io: std.Io) !void {
    if (!shared.available) return error.NoSharedTexture;
    const core = c.lookout_open(chart.chart_path, w, h, 0, 1) orelse return error.OpenFailed;
    defer c.lookout_close(core);
    c.lookout_set_pixel_density(core, 1);
    _ = c.lookout_resize(core, w, h);
    if (chart.first_view) |*v| c.lookout_set_view(core, v);

    const r = try Renderer.init(gpa, .{});
    defer r.deinit();
    const target = try r.createOffscreen(w, h);
    defer r.destroyTarget(target);
    r.setTarget(target);
    var ring = shared.Ring.create(core) orelse return error.NoSharedTexture;
    defer ring.destroy(core);

    // The two sides of ztk: the widgets, and the thread that draws.
    var ui = ztk.atlas.Atlas.init(gpa);
    defer ui.deinit();
    var rs = ztk.atlas.Atlas.init(gpa);
    defer rs.deinit();
    var seen: u32 = ztk.atlas.Atlas.seen_none;
    var scene: ztk.scene.Scene = .{};
    defer scene.deinit(gpa);
    scene.reset(w, h);
    var b = ztk.scene.Builder.init(gpa, &scene, 1);
    try b.external(.{ .x = 0, .y = 0, .w = w, .h = h }, 1, w, h, 1);

    const want = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(want);
    var got: ztk.renderer.Image = .{ .width = w, .height = h, .pixels = try gpa.alloc(u8, w * h * 4) };
    defer gpa.free(got.pixels);
    var worst: usize = 0;
    for (0..8) |step| {
        c.lookout_pan_logical(core, -20, 10);
        c.lookout_frame_kick(core);
        try settle(core, want, io);
        const tex = switch (ring.draw(core)) {
            .frame => |t| t,
            else => |x| {
                std.debug.print("frame {d}: the core gave no texture ({s})\n", .{ step, @tagName(x) });
                return error.NoFrame;
            },
        };
        if (c.lookout_render_rgba(core, want.ptr, want.len) != 1) return error.NoFrame;
        try ui.ext.show(gpa, 1, tex);
        var patches: std.ArrayListUnmanaged(ztk.scene.AtlasPatch) = .empty;
        defer patches.deinit(gpa);
        try ui.takePatchesFor(gpa, &patches, &seen);
        for (patches.items) |p| {
            try rs.applyPatch(p);
            p.deinit(gpa);
        }
        r.syncExternals(&rs);
        if (ring.refused()) return error.RendererRefused;
        try r.draw(&scene, &rs);
        try r.readPixels(target, &got);
        var differ: usize = 0;
        for (0..w * h) |i| {
            for (want[i * 4 ..][0..3], got.pixels[i * 4 ..][0..3]) |x, y| if (@abs(@as(i32, x) - y) > 2) {
                differ += 1;
                break;
            };
        }
        worst = @max(worst, differ);
        const copy_colors = try colors(gpa, want);
        const shared_colors = try colors(gpa, got.pixels);
        std.debug.print("frame {d}: {d} of {d} pixels differ, {d} colors in the copy, {d} in the shared texture\n", .{ step, differ, w * h, copy_colors, shared_colors });
        if (@min(copy_colors, shared_colors) < least_colors) return error.EmptyChart;
    }
    if (worst > w * h / 1000) return error.PicturesDiffer;
    std.debug.print("the shared texture shows the same chart as the copy\n", .{});
}

/// The number of different colors of the RGBA pixels `px`, with no alpha.
fn colors(gpa: std.mem.Allocator, px: []const u8) !usize {
    var seen = try std.DynamicBitSetUnmanaged.initEmpty(gpa, 1 << 24);
    defer seen.deinit(gpa);
    for (0..px.len / 4) |i| seen.set(std.mem.readInt(u24, px[i * 4 ..][0..3], .little));
    return seen.count();
}

/// Draws until the core has nothing new, 20 s at most.
fn settle(core: *c.Handle, px: []u8, io: std.Io) !void {
    const t0 = chart.nowUs();
    while (chart.nowUs() - t0 < 20_000_000) {
        var f: c.Frame = undefined;
        c.lookout_frame_next(core, &f);
        switch (f.verdict) {
            .idle => return,
            .wait => io.sleep(.fromMilliseconds(4), .awake) catch {},
            .render => _ = c.lookout_render_rgba(core, px.ptr, px.len),
        }
    }
    return error.NeverStill;
}

//! The pictures of charts under the chart: MBTiles, and what the core made of a
//! BSB/KAP. A picture is a file of a set of the library, so to add one, to
//! switch it off, and to remove it are actions of `lookout::library`. This file
//! gives the files to the chart that is open, and keeps the choice of a person.
//!
//! The core puts the files into layers by their provider, and of the layers
//! over one water it draws one. The names of those that a person does not see
//! are in the settings file, with the keys of the old app.
//!
//! Only the chart thread uses it.

const std = @import("std");
const c = @import("c.zig");
const Chart = @import("chart.zig").Chart;
const Allocator = std.mem.Allocator;

/// The core has no more.
pub const max = 8;
pub const Layer = struct {
    name: [64]u8 = @splat(0),
    len: u8 = 0,
    /// It covers a part of this view.
    here: bool = false,
    shown: bool = false,
};
/// A part of the state of a frame.
pub const State = struct {
    layers: [max]Layer = @splat(.{}),
    count: u8 = 0,
    /// The layer that this view shows, or -1
    active: i8 = -1,
    /// The chart is not drawn where a picture is.
    alone: bool = false,
};

const File = struct { path: [:0]u8, on: bool };

pub const Pictures = struct {
    /// The files that the chart got, also one that did not open.
    files: std.ArrayList(File) = .empty,

    pub fn deinit(p: *Pictures, gpa: Allocator) void {
        for (p.files.items) |f| gpa.free(f.path);
        p.files.clearAndFree(gpa);
    }

    /// Gives the pictures of the library to the chart `h`. One that is not
    /// there any more goes off, as the core cannot remove it.
    pub fn sync(p: *Pictures, ch: *Chart, h: *c.Handle) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        defer arena.deinit();
        const want = try ch.library.pictures(arena.allocator(), null);
        for (p.files.items) |*f| {
            const on = has(want, f.path);
            if (on == f.on) continue;
            f.on = on;
            _ = ch.api.raster_set_enabled(h, f.path, @intFromBool(on));
            // With no file on, the core hid the layer.
            const l = layerOf(ch, f.path);
            if (on and !hidden(ch, l)) if (find(ch, h, l)) |i| ch.api.raster_set_shown(h, i, 1);
        }
        const first = ch.api.raster_set_count(h);
        for (want) |w| {
            for (p.files.items) |f| {
                if (std.mem.eql(u8, w, f.path)) break;
            } else {
                try p.files.ensureUnusedCapacity(ch.gpa, 1);
                p.files.appendAssumeCapacity(.{ .path = try ch.gpa.dupeSentinel(u8, w, 0), .on = true });
                _ = ch.api.raster_add(h, w);
            }
        }
        // The core shows a new layer when its water is free. So the ones that
        // the person hid go first, and the others can come then.
        const n = ch.api.raster_set_count(h);
        var free = false;
        for (first..n) |i| if (hidden(ch, layer(ch, h, @intCast(i)))) {
            ch.api.raster_set_shown(h, @intCast(i), 0);
            free = true;
        };
        if (free) for (first..n) |i| if (!hidden(ch, layer(ch, h, @intCast(i)))) ch.api.raster_set_shown(h, @intCast(i), 1);
        ch.api.frame_kick(h);
    }

    /// The chart `h` is new.
    pub fn start(p: *Pictures, ch: *Chart, h: *c.Handle) void {
        for (p.files.items) |f| ch.gpa.free(f.path);
        p.files.clearRetainingCapacity();
        p.sync(ch, h) catch {};
        const s = ch.store orelse return;
        if (ch.api.store_flag(s, c.store_raster, "chart_hidden", 0) != 0) ch.api.set_chart_hidden(h, 1);
    }

    /// Writes the choice of the person down. A layer with no file now keeps its
    /// word: a drive that is not plugged in is no choice.
    pub fn keep(p: *Pictures, ch: *Chart, h: *c.Handle) void {
        const s = ch.store orelse return;
        p.write(ch, s, h) catch {};
        ch.api.store_set_flag(s, c.store_raster, "chart_hidden", ch.api.chart_hidden(h));
    }

    fn write(p: *Pictures, ch: *Chart, s: *c.Store, h: *c.Handle) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var here: std.ArrayList([:0]const u8) = .empty;
        for (p.files.items) |f| if (f.on) {
            const l = try a.dupeSentinel(u8, layerOf(ch, f.path), 0);
            if (!has(here.items, l)) try here.append(a, l);
        };
        var out = try words(ch, s, a, here.items);
        for (here.items) |l| if (find(ch, h, l)) |i| if (ch.api.raster_shown(h, i) == 0) try out.append(a, l.ptr);
        ch.api.store_set_list(s, c.store_raster, "hidden", out.items.ptr, out.items.len);
    }

    /// The person removes the set `path` from the library. When it comes back
    /// one day, its pictures show again.
    pub fn forget(_: *Pictures, ch: *Chart, path: [:0]const u8) void {
        const s = ch.store orelse return;
        var arena: std.heap.ArenaAllocator = .init(ch.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const files = ch.library.pictures(a, path) catch return;
        if (files.len == 0) return;
        const gone = a.alloc([:0]const u8, files.len) catch return;
        for (files, gone) |f, *g| g.* = a.dupeSentinel(u8, layerOf(ch, f), 0) catch return;
        const out = words(ch, s, a, gone) catch return;
        ch.api.store_set_list(s, c.store_raster, "hidden", out.items.ptr, out.items.len);
    }

    /// The hidden layers of the settings file, with none of `but`.
    fn words(ch: *Chart, s: *c.Store, a: Allocator, but: []const [:0]const u8) Allocator.Error!std.ArrayList([*:0]const u8) {
        var out: std.ArrayList([*:0]const u8) = .empty;
        var n: usize = 0;
        const all = ch.api.store_list(s, c.store_raster, "hidden", &n) orelse return out;
        for (all[0..n]) |t| {
            const name = std.mem.span(t orelse continue);
            if (!has(but, name)) try out.append(a, try a.dupeSentinel(u8, name, 0));
        }
        return out;
    }

    /// The state for the main thread.
    pub fn read(_: *Pictures, ch: *Chart, h: *c.Handle, out: *State) void {
        out.* = .{ .alone = ch.api.chart_hidden(h) != 0 };
        out.count = @intCast(@min(max, ch.api.raster_set_count(h)));
        const active = ch.api.raster_active_index(h);
        if (active >= 0 and active < out.count) out.active = @intCast(active);
        for (out.layers[0..out.count], 0..) |*l, i| {
            const name = layer(ch, h, @intCast(i));
            var n = @min(name.len, l.name.len);
            // Not in the middle of a character.
            while (n > 0 and n < name.len and name[n] & 0xc0 == 0x80) n -= 1;
            @memcpy(l.name[0..n], name[0..n]);
            l.len = @intCast(n);
            l.here = ch.api.raster_set_in_view(h, @intCast(i)) != 0;
            l.shown = ch.api.raster_shown(h, @intCast(i)) != 0;
        }
    }

    fn has(all: []const [:0]const u8, one: []const u8) bool {
        for (all) |x| if (std.mem.eql(u8, x, one)) return true;
        return false;
    }

    /// The name of the layer `i`. The core keeps it until the next one comes.
    fn layer(ch: *Chart, h: *c.Handle, i: u32) []const u8 {
        var n: usize = 0;
        const p = ch.api.raster_set_name(h, i, &n) orelse return "";
        return p[0..n];
    }

    /// The name of the layer of a file, as the core gives it
    fn layerOf(ch: *Chart, path: [:0]const u8) []const u8 {
        var n: usize = 0;
        const p = ch.api.raster_set_name_for(path, &n) orelse return "";
        return p[0..n];
    }

    fn find(ch: *Chart, h: *c.Handle, name: []const u8) ?u32 {
        for (0..ch.api.raster_set_count(h)) |i| if (std.mem.eql(u8, layer(ch, h, @intCast(i)), name)) return @intCast(i);
        return null;
    }

    fn hidden(ch: *Chart, name: []const u8) bool {
        const s = ch.store orelse return false;
        var n: usize = 0;
        const all = ch.api.store_list(s, c.store_raster, "hidden", &n) orelse return false;
        for (all[0..n]) |t| if (std.mem.eql(u8, name, std.mem.span(t orelse continue))) return true;
        return false;
    }
};

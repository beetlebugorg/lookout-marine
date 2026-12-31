//! `lookout::setup`: what the app itself remembers from start to start, each a yes
//! or a no. `done` says whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time. `full` says whether the window
//! fills the screen, so a plotter on a boat comes back as it was. `lines` says whether
//! the cursor of a mouse has lines to the edges of the chart. `bar` is a text: the
//! numbers that a person chose for the bar at the foot, or empty for those of the app.
//! `guests` is one text: what the person allows each plugin with a panel
//! (`app/guest.tcl`). `old ID` gives the settings that a plugin had with version 1 of the
//! interface, as JSON, or nothing. A plugin that moved takes them over one time.
//! `favorites` is a text of the app too: the charts that a person marked with a star.

const std = @import("std");
const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done, .full = full, .lines = lines, .bar = bar, .favorites = favorites, .damaged = damaged, .guests = guests, .old = old });

const Flag = struct { name: [:0]const u8, on: bool = false };

/// Only the main thread.
var went_through: Flag = .{ .name = "done" };
var fills: Flag = .{ .name = "full" };
var reaches: Flag = .{ .name = "lines" };
/// The names in the bar, with a comma between them.
var chosen: Text("bar", 160) = .{};
/// The charts with a star. An online chart has its link here.
var starred: Text("favorites", 4000) = .{};
/// The path of a damaged settings file that the core set aside. The store has it.
var aside: []const u8 = "";

/// The rights that the person gave to plugins, with their settings: some hundred rights.
var allowed: Text("guests", 16 * 1024) = .{};

/// The settings of version 1: the ID of a plugin and its JSON
const Old = struct { id: []const u8, json: []const u8 };
var olds: std.ArrayList(Old) = .empty;

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    aside = "";
    const s = ch.store orelse return;
    if (ch.api.store_aside(s)) |p| aside = std.mem.span(p);
    chosen.recall(ch, s);
    starred.recall(ch, s);
    allowed.recall(ch, s);
    for ([_]*Flag{ &went_through, &fills, &reaches }) |f| f.on = ch.api.store_flag(s, c_api.store_setup, f.name, 0) != 0;
    forget(ch);
    var n: usize = 0;
    const ids = ch.api.store_keys(s, c_api.store_plugins, &n) orelse return;
    for (ids[0..n]) |id| keepOld(ch, std.mem.span(id orelse continue), std.mem.span(ch.api.store_text(s, c_api.store_plugins, id.?) orelse continue)) catch return;
}

/// Another file of settings has other ones.
pub fn forget(ch: *Chart) void {
    for (olds.items) |o| {
        ch.gpa.free(o.id);
        ch.gpa.free(o.json);
    }
    olds.clearAndFree(ch.gpa);
}

fn keepOld(ch: *Chart, id: []const u8, json: []const u8) std.mem.Allocator.Error!void {
    const name = try ch.gpa.dupe(u8, id);
    errdefer ch.gpa.free(name);
    const text = try ch.gpa.dupe(u8, json);
    errdefer ch.gpa.free(text);
    try olds.append(ch.gpa, .{ .id = name, .json = text });
}

fn old(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(1, 1, "id");
    const id = try c.text(0);
    const first = if (std.mem.endsWith(u8, id, ".nmea0183")) try connection(c.it.alloc(), if (std.c.getenv("LOOKOUT_NMEA")) |t| std.mem.span(t) else "") else "";
    for (olds.items) |o| if (std.mem.eql(u8, o.id, id)) {
        if (first.len > 0 and std.mem.find(u8, o.json, "\"connections\"") == null) break;
        return .{ .str = try c.it.alloc().dupe(u8, o.json) };
    };
    return .{ .str = first };
}

/// The first connection of a boat that has none: ADDRESS as `HOST:PORT`, else a program
/// on this computer, at the port of most gateways.
fn connection(a: std.mem.Allocator, address: []const u8) std.mem.Allocator.Error![]const u8 {
    const host, const port = parts(address) orelse .{ "127.0.0.1", 10110 };
    return std.fmt.allocPrint(a, "{{\"connections\":[{{\"id\":\"lookout-nmea\",\"name\":\"\",\"host\":\"{s}\",\"port\":{d},\"enabled\":true}}]}}", .{ host, port });
}

fn parts(address: []const u8) ?struct { []const u8, u16 } {
    const colon = std.mem.findScalarLast(u8, address, ':') orelse return null;
    const port = std.fmt.parseInt(u16, address[colon + 1 ..], 10) catch return null;
    if (colon == 0) return null;
    for (address[0..colon]) |x| if (!std.ascii.isAlphanumeric(x) and std.mem.findScalar(u8, ".-:[]_", x) == null) return null;
    return .{ address[0..colon], port };
}

test "a boat with no connection asks a program on its own computer" {
    const t = std.testing;
    for ([_][3][]const u8{
        .{ "", "127.0.0.1", "10110" },
        .{ "10.0.0.4:2000", "10.0.0.4", "2000" },
        .{ "gateway", "127.0.0.1", "10110" },
        .{ "a\"b:2000", "127.0.0.1", "10110" },
    }) |one| {
        const text = try connection(t.allocator, one[0]);
        defer t.allocator.free(text);
        const want = try std.fmt.allocPrint(t.allocator, "\"host\":\"{s}\",\"port\":{s},", .{ one[1], one[2] });
        defer t.allocator.free(want);
        try t.expect(std.mem.find(u8, text, want) != null);
    }
}

fn done(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &went_through);
}

fn full(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &fills);
}

fn lines(c: command.Call) ztcl.Error!ztcl.Value {
    return flag(c, &reaches);
}

/// The value, and with one more word a new one, which the next start has too.
fn flag(c: command.Call, f: *Flag) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?bool?");
    if (c.args.len == 1) {
        const new = try c.boolean(0);
        if (new != f.on) try command.app.chart.keep(save, Flag{ .name = f.name, .on = new });
        f.on = new;
    }
    return .{ .int = @intFromBool(f.on) };
}

/// The names of the numbers in the bar, and with one more word new ones.
fn bar(c: command.Call) ztcl.Error!ztcl.Value {
    return chosen.verb(c, "?names?", "names");
}

fn favorites(c: command.Call) ztcl.Error!ztcl.Value {
    return starred.verb(c, "?charts?", "charts");
}

fn guests(c: command.Call) ztcl.Error!ztcl.Value {
    return allowed.verb(c, "?rights?", "rights");
}

/// A text of the app under the key `name`, of less than `most` bytes.
fn Text(comptime name: [:0]const u8, comptime most: usize) type {
    return struct {
        const Self = @This();
        const Bytes = [most:0]u8;
        is: Bytes = @splat(0),

        fn recall(t: *Self, ch: *Chart, s: anytype) void {
            t.is = @splat(0);
            const text = std.mem.span(ch.api.store_text(s, c_api.store_setup, name) orelse return);
            if (text.len < most) @memcpy(t.is[0..text.len], text);
        }

        fn verb(t: *Self, c: command.Call, comptime usage: []const u8, comptime what: []const u8) ztcl.Error!ztcl.Value {
            try c.count(0, 1, usage);
            if (c.args.len == 1) {
                const text = try c.text(0);
                if (text.len >= most or std.mem.findScalar(u8, text, 0) != null)
                    return c.fail("ARGS", "bad " ++ what ++ " \"{s}\": they must have at most {d} bytes", .{ text, most - 1 });
                var new: Bytes = @splat(0);
                @memcpy(new[0..text.len], text);
                if (!std.mem.eql(u8, &new, &t.is)) try command.app.chart.keep(saveText, new);
                t.is = new;
            }
            return .{ .str = try c.it.alloc().dupe(u8, std.mem.sliceTo(&t.is, 0)) };
        }

        fn saveText(x: *Chart, new: Bytes) void {
            const store = x.store orelse return;
            x.api.store_set_text(store, c_api.store_setup, name, &new);
            x.api.store_flush(store);
        }
    };
}

/// The path of the settings file that would not read at this start, else empty.
fn damaged(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(0, 0, "");
    return .{ .str = aside };
}

fn save(x: *Chart, f: Flag) void {
    const store = x.store orelse return;
    x.api.store_set_flag(store, c_api.store_setup, f.name, @intFromBool(f.on));
    x.api.store_flush(store);
}

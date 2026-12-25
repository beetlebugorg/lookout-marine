//! lookout-plugin-new: the first two files of a plugin that works.
//!
//!   zig build new-plugin -- org.example.downwind "Downwind line"
//!
//! It writes plugins/downwind/manifest.json and plugins/downwind/main.zig. The
//! module is the plugin of the walkthrough, taken from plugins/windline, which
//! each build compiles. So a new plugin draws on the chart before its author
//! wrote a line, and the two can not drift apart.
//!
//! The manifest goes through the parser of the host, so an id or a name that
//! Lookout would refuse is refused here, with the same sentence.

const std = @import("std");

const host = @import("plugin/host.zig");
const manifest = @import("plugin/host/manifest.zig");
const install = @import("plugin/host/install.zig");

/// plugins/windline/main.zig.
const example = @embedFile("example");

const usage =
    \\usage: zig build new-plugin -- <id> ["Name"]
    \\
    \\Writes a plugin that draws one line on the chart into plugins/. The id is
    \\your own domain, backwards, and a word for the plugin. The word is also the
    \\name of the directory:
    \\
    \\  zig build new-plugin -- org.example.downwind "Downwind line"
    \\
;

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("new-plugin: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

pub fn main(init: std.process.Init) !void {
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);
    if (argv.len < 2 or argv.len > 3) {
        std.debug.print("{s}", .{usage});
        std.process.exit(2);
    }
    const id = argv[1];
    if (!install.idSafe(id) or std.mem.findScalar(u8, id, '.') == null)
        fail("the id \"{s}\" does not work; use a-z, 0-9, hyphen, and underscore, with dots, as in org.example.downwind", .{id});
    const dir = id[std.mem.findScalarLast(u8, id, '.').? + 1 ..];
    if (dir.len == 0 or std.mem.eql(u8, dir, "common"))
        fail("the id \"{s}\" needs another last word, as that is the name of the directory", .{id});
    const name = if (argv.len == 3) argv[2] else dir;

    const text = try std.fmt.allocPrint(alloc,
        \\{{
        \\  "id": {f},
        \\  "name": {f},
        \\  "version": "0.1.0",
        \\  "api": {d},
        \\  "capabilities": ["vessel.read", "overlay.draw"]
        \\}}
        \\
    , .{ std.json.fmt(id, .{}), std.json.fmt(name, .{}), host.api_version });
    _ = manifest.parseManifest(alloc, text) catch |e| switch (e) {
        error.BadManifest => fail("Lookout refuses this plugin: {s}", .{manifest.refusal()}),
        else => return e,
    };

    var at = std.Io.Dir.cwd().openDir(init.io, "plugins", .{}) catch
        fail("there is no directory plugins here; run it in the checkout of Lookout", .{});
    defer at.close(init.io);
    at.createDir(init.io, dir, .default_dir) catch |e| switch (e) {
        error.PathAlreadyExists => fail("plugins/{s} is there already", .{dir}),
        else => fail("cannot make plugins/{s}: {s}", .{ dir, @errorName(e) }),
    };
    const module = try std.mem.concat(alloc, u8, &.{
        try std.fmt.allocPrint(alloc, "//! {s}: ", .{try oneLine(alloc, name)}),
        try replaced(alloc, example["//! Windline: ".len..], "\"windline\"", try std.fmt.allocPrint(alloc, "\"{s}\"", .{dir})),
    });
    for ([_][2][]const u8{ .{ "manifest.json", text }, .{ "main.zig", module } }) |file| {
        const path = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ dir, file[0] });
        at.writeFile(init.io, .{ .sub_path = path, .data = file[1] }) catch |e|
            fail("cannot write plugins/{s}: {s}", .{ path, @errorName(e) });
    }
    std.debug.print(
        \\plugins/{0s}/manifest.json   who it is, and what it may do
        \\plugins/{0s}/main.zig        the module: a dashed line downwind from the boat
        \\
        \\Build it:             zig build plugins
        \\See it on a chart:    zig build try-plugin -Dplugins=true -- --chart CHART.pmtiles
        \\Give it to a person:  zig-out/packages/{1s}.lkplug
        \\
    , .{ dir, id });
}

/// A name with a line break would end the comment at the top of the module.
fn oneLine(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    const out = try alloc.dupe(u8, name);
    for (out) |*c| if (c.* < ' ') {
        c.* = ' ';
    };
    return out;
}

fn replaced(alloc: std.mem.Allocator, text: []const u8, old: []const u8, new: []const u8) ![]u8 {
    return std.mem.replaceOwned(u8, alloc, text, old, new);
}

test "the example has the two places that a new plugin changes" {
    try std.testing.expect(std.mem.startsWith(u8, example, "//! Windline: "));
    try std.testing.expectEqual(1, std.mem.count(u8, example, "\"windline\""));
}

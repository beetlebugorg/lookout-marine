//! lookout-plugin-pack: a manifest and a module in, one `.lkplug` out.
//!
//!   lookout-plugin-pack plugins/downwind/manifest.json root.wasm [out.lkplug]
//!
//! A `.lkplug` is what a mariner installs: a zip that holds `manifest.json` and
//! the module under the name of the manifest's id, and nothing else. `zig build
//! plugins` runs this for every plugin in the tree, and a plugin of another
//! repository runs it by hand.
//!
//! The manifest goes through the parser of the host, so a manifest that Lookout
//! would refuse on the boat is refused here, with the same sentence.

const std = @import("std");

const host = @import("plugin/host.zig");
const manifest = @import("plugin/host/manifest.zig");
const install = @import("plugin/host/install.zig");

const usage =
    \\usage: lookout-plugin-pack <manifest.json> <module.wasm> [out.lkplug]
    \\
    \\Checks the manifest as Lookout does, and writes the package that a person
    \\installs. Without a third argument the package is <id>.lkplug in this
    \\directory.
    \\
;

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("lookout-plugin-pack: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

pub fn main(init: std.process.Init) !void {
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);
    if (argv.len < 3 or argv.len > 4) {
        std.debug.print("{s}", .{usage});
        std.process.exit(2);
    }
    const cwd = std.Io.Dir.cwd();

    const text = cwd.readFileAlloc(init.io, argv[1], alloc, .limited(host.max_manifest_bytes)) catch |e|
        fail("cannot read {s}: {s}", .{ argv[1], @errorName(e) });
    const m = manifest.parseManifest(alloc, text) catch |e| switch (e) {
        error.BadManifest => fail("{s} is refused: {s}", .{ argv[1], manifest.refusal() }),
        else => return e,
    };
    if (m.api != host.api_version)
        fail("{s} says \"api\": {d}, and this Lookout speaks {d}", .{ argv[1], m.api, host.api_version });
    if (!install.idSafe(m.id))
        fail("the id \"{s}\" cannot be installed; use a-z, 0-9, dot, hyphen, and underscore, as in org.example.downwind", .{m.id});

    const module = cwd.readFileAlloc(init.io, argv[2], alloc, .limited(host.max_module_bytes)) catch |e|
        fail("cannot read {s}: {s}", .{ argv[2], @errorName(e) });
    if (!std.mem.startsWith(u8, module, "\x00asm"))
        fail("{s} is not a WebAssembly module", .{argv[2]});

    const out = if (argv.len == 4) argv[3] else try std.fmt.allocPrint(alloc, "{s}.lkplug", .{m.id});
    const bytes = try zip(alloc, &.{
        .{ .name = "manifest.json", .data = text },
        .{ .name = try std.fmt.allocPrint(alloc, "{s}.wasm", .{m.id}), .data = module },
    });
    cwd.writeFile(init.io, .{ .sub_path = out, .data = bytes }) catch |e|
        fail("cannot write {s}: {s}", .{ out, @errorName(e) });
}

const Member = struct { name: []const u8, data: []const u8 };

/// A zip of `members`, stored and not compressed. It has no clock in it, so one
/// module gives the same package on every machine.
fn zip(alloc: std.mem.Allocator, members: []const Member) ![]u8 {
    var body: std.Io.Writer.Allocating = .init(alloc);
    defer body.deinit();
    var directory: std.Io.Writer.Allocating = .init(alloc);
    defer directory.deinit();
    const w = &body.writer;
    const d = &directory.writer;

    for (members) |m| {
        const at: u32 = @intCast(body.written().len);
        try w.writeAll("PK\x03\x04");
        try common(w, m);
        try w.writeAll(m.name);
        try w.writeAll(m.data);

        try d.writeAll("PK\x01\x02");
        try d.writeInt(u16, 20, .little); // made by: zip 2.0
        try common(d, m);
        try d.splatByteAll(0, 2 + 2 + 2 + 4); // comment, disk, attributes
        try d.writeInt(u32, at, .little);
        try d.writeAll(m.name);
    }
    const start: u32 = @intCast(body.written().len);
    const count: u16 = @intCast(members.len);
    try w.writeAll(directory.written());
    try w.writeAll("PK\x05\x06");
    try w.splatByteAll(0, 4); // this disk, and the disk of the directory
    try w.writeInt(u16, count, .little);
    try w.writeInt(u16, count, .little);
    try w.writeInt(u32, @intCast(directory.written().len), .little);
    try w.writeInt(u32, start, .little);
    try w.writeInt(u16, 0, .little); // comment
    return body.toOwnedSlice();
}

/// The part that a member's own header and its line in the directory share.
fn common(w: *std.Io.Writer, m: Member) !void {
    try w.writeInt(u16, 20, .little); // needs: zip 2.0
    try w.writeInt(u16, 0, .little); // flags
    try w.writeInt(u16, 0, .little); // method: store
    try w.writeInt(u16, 0, .little); // time
    try w.writeInt(u16, 0x21, .little); // 1980-01-01, the first day a zip knows
    try w.writeInt(u32, std.hash.Crc32.hash(m.data), .little);
    try w.writeInt(u32, @intCast(m.data.len), .little);
    try w.writeInt(u32, @intCast(m.data.len), .little);
    try w.writeInt(u16, @intCast(m.name.len), .little);
    try w.writeInt(u16, 0, .little); // extra
}

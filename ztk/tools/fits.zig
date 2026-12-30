//! Compares the sources of the core with the ones that built it, before the app is
//! linked. A core of another day links too, and then the app shows wrong things and
//! says nothing.
//!
//!     fits BUILT HERE
//!
//! Each is a file with the Git trees of the core's sources. No file BUILT means a core
//! from before there was one.

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const built = read(init, args[1]) catch |err| switch (err) {
        error.FileNotFound => "",
        else => return err,
    };
    if (std.mem.eql(u8, built, try read(init, args[2]))) return;
    std.debug.print(
        \\The core in zig-out/lib is from other sources than these. Build it again, in the folder above:
        \\
        \\    zig build lib plugins -Doptimize=fast
        \\
        \\
    , .{});
    std.process.exit(1);
}

fn read(init: std.process.Init, path: []const u8) ![]const u8 {
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, init.arena.allocator(), .limited(4096));
    return std.mem.trim(u8, text, " \r\n");
}

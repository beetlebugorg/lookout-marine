//! Writes the line that says which build this is:
//!
//!     build-text ?VERSION?
//!
//! "1.0.0 (2027-01-02, 3f9889b)" or "Build of 2027-01-02, 3f9889b", with ", with
//! changes" when the folder is not the one of the commit, and "commit not known"
//! in a source with no git. It names no branch, no folder, and no computer.

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    const version: ?[]const u8 = if (args.len > 1) args[1] else null;
    const text = if (try commit(init.io, a)) |c| known: {
        const more = if (try changed(init.io, a)) ", with changes" else "";
        break :known if (version) |v| try std.fmt.allocPrint(a, "{s} ({s}{s})", .{ v, c, more }) else try std.fmt.allocPrint(a, "Build of {s}{s}", .{ c, more });
    } else if (version) |v| try std.fmt.allocPrint(a, "{s} (commit not known)", .{v}) else "Commit not known";
    try std.Io.File.stdout().writeStreamingAll(init.io, text);
}

/// The day and the commit, or null. A source without git can lie in the folder of
/// another repository, so git has to know this file.
fn commit(io: std.Io, a: std.mem.Allocator) !?[]const u8 {
    if (try git(io, a, &.{ "git", "ls-files", "--error-unmatch", "build.zig" }) == null) return null;
    return git(io, a, &.{ "git", "log", "-1", "--format=%cs, %h" });
}

/// Whether a file differs from the commit, or is new. Without an answer it does.
fn changed(io: std.Io, a: std.mem.Allocator) !bool {
    const out = try git(io, a, &.{ "git", "--no-optional-locks", "status", "--porcelain", ":/" }) orelse return true;
    return out.len > 0;
}

fn git(io: std.Io, a: std.mem.Allocator, argv: []const []const u8) !?[]const u8 {
    const r = std.process.run(a, io, .{ .argv = argv }) catch return null;
    if (r.term != .exited or r.term.exited != 0) return null;
    return std.mem.trim(u8, r.stdout, " \r\n");
}

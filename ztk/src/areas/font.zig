//! `lookout::font`: a font of the system for names in a script that the font of
//! the chart does not have. `app/chart/font.tcl` chooses the file.

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("font", .{ .has = has, .use = use });

/// 1 when the font has the letter and the core can draw it. With no file, the
/// font of the chart.
fn has(c: Call) Result {
    try c.count(1, 2, "letter ?file?");
    const text = try c.text(0);
    const letter = one(text) orelse return c.fail("ARGS", "expected one letter but got \"{s}\"", .{text});
    const api = command.app.chart.api;
    if (c.args.len == 1) return .{ .int = api.label_font_covers(letter) };
    const gpa = command.app.chart.gpa;
    const io = command.app.chart.io;
    const bytes = map(gpa, io, try name(c, 1)) orelse return .{ .int = 0 };
    defer unmap(gpa, bytes);
    return .{ .int = api.font_covers(bytes.ptr, bytes.len, letter) };
}

/// The one letter of a text, or null when it has none, more, or broken bytes.
fn one(text: []const u8) ?u21 {
    if (text.len == 0) return null;
    // `utf8Decode` stops the program for a length that is not the one of the letter.
    if ((std.unicode.utf8ByteSequenceLength(text[0]) catch return null) != text.len) return null;
    return std.unicode.utf8Decode(text) catch null;
}

/// An empty name takes the font away.
fn use(c: Call) Result {
    try c.count(1, 1, "file");
    try command.app.chart.act(apply, try name(c, 0));
    return .empty;
}

fn name(c: Call, i: usize) ztcl.Error![:0]const u8 {
    return c.it.alloc().dupeSentinel(u8, try c.text(i), 0);
}

fn apply(ch: *Chart, path: [:0]const u8) void {
    const old = ch.font;
    ch.font = if (path.len > 0) map(ch.gpa, ch.io, path) else null;
    ch.showFont();
    if (old) |b| unmap(ch.gpa, b);
}

const windows = builtin.os.tag == .windows;

/// The bytes of a file. They are mapped and not read, because such a file can
/// have 60 MB. Windows reads it.
fn map(gpa: std.mem.Allocator, io: std.Io, path: [:0]const u8) ?[]const u8 {
    if (windows) return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(64 << 20)) catch null;
    const fd = std.c.open(path, .{ .ACCMODE = .RDONLY, .CLOEXEC = true });
    if (fd < 0) return null;
    defer _ = std.c.close(fd);
    const end = std.c.lseek(fd, 0, std.c.SEEK.END);
    if (end <= 0) return null;
    const n: usize = @intCast(end);
    const p = std.c.mmap(null, n, .{ .READ = true }, .{ .TYPE = .PRIVATE }, fd, 0);
    if (p == std.c.MAP_FAILED) return null;
    return @as([*]const u8, @ptrCast(p))[0..n];
}

fn unmap(gpa: std.mem.Allocator, bytes: []const u8) void {
    if (windows) return gpa.free(bytes);
    _ = std.c.munmap(@ptrCast(@alignCast(@constCast(bytes.ptr))), bytes.len);
}

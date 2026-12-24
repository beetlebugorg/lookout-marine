//! The decoder of the JPEG tiles, for charttable. It reads PNG and WebP
//! itself. A satellite picture is mostly JPEG.
//!
//! It runs on the tile workers, on several at the same time, and has no state.

const std = @import("std");
const cc = @import("../c.zig").c;
const ct = @import("charttable");

pub const decoder: ct.cache.Decoder = .{ .decode = decode };

const max_dim = ct.cache.Decoder.max_dim;

fn decode(_: ?*anyopaque, arena: std.mem.Allocator, bytes: []const u8) ?ct.cache.Image {
    if (!whole(bytes)) return null;
    const len = std.math.cast(c_int, bytes.len) orelse return null;
    var w: c_int = 0;
    var h: c_int = 0;
    var comp: c_int = 0;
    // The size first: a broken file of a few bytes can ask for gigabytes.
    if (cc.stbi_info_from_memory(bytes.ptr, len, &w, &h, &comp) == 0) return null;
    if (w < 1 or h < 1 or w > max_dim or h > max_dim) return null;
    const raw = cc.stbi_load_from_memory(bytes.ptr, len, &w, &h, &comp, 4) orelse return null;
    defer cc.stbi_image_free(raw);
    const n = @as(usize, @intCast(w)) * @as(usize, @intCast(h)) * 4;
    const rgba = arena.dupe(u8, raw[0..n]) catch return null;
    return .{ .w = @intCast(w), .h = @intCast(h), .rgba = rgba };
}

/// True for a JPEG with its end mark. stb_image reads a file that is cut as a
/// whole picture, with gray for the rest. Some files have zeros after the mark.
fn whole(bytes: []const u8) bool {
    return std.mem.startsWith(u8, bytes, "\xff\xd8\xff") and
        std.mem.endsWith(u8, std.mem.trimEnd(u8, bytes, "\x00"), "\xff\xd9");
}

// ---- tests -----------------------------------------------------------------

const testing = std.testing;
/// 16 by 8 pixels, red at the left and blue at the right
const small = @embedFile("testdata/small.jpg");

test "a JPEG tile gives its pixels, and one that is cut gives nothing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const img = decode(null, a, small).?;
    try testing.expectEqual(16, img.w);
    try testing.expectEqual(8, img.h);
    try testing.expectEqual(16 * 8 * 4, img.rgba.len);
    const last = img.rgba[img.rgba.len - 4 ..];
    try testing.expect(img.rgba[0] > 200 and img.rgba[2] < 60 and img.rgba[3] == 255);
    try testing.expect(last[0] < 60 and last[2] > 200 and last[3] == 255);
    try testing.expect(decode(null, a, small ++ "\x00\x00") != null);
    // Each length in memory of its own, so a read past the end is a fault.
    for (0..small.len) |n| {
        const cut = try testing.allocator.dupe(u8, small[0..n]);
        defer testing.allocator.free(cut);
        try testing.expectEqual(null, decode(null, a, cut));
    }
}

test "a JPEG with a size that is too large asks for no memory" {
    var big = small.*;
    // The frame header: the mark, 2 bytes of length, 1 of depth, the height
    const at = std.mem.indexOf(u8, &big, "\xff\xc0").? + 5;
    @memset(big[at..][0..4], 0xff);
    try testing.expectEqual(null, decode(null, testing.failing_allocator, &big));
}

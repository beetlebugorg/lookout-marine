//! Smoke test of the plugin runtime: the wasm32 module built from
//! test/smoke_plugin.zig is loaded, instantiated under a memory cap, and
//! driven through the API exports. Item 4 of the prototype verification bar.
//!
//! Kept out of src/plugin/wasm.zig so that importing the wrapper never drags
//! in the embedded module bytes: the .wasm arrives as an anonymous import
//! wired up by build.zig, which only this test root declares.

const std = @import("std");
const wasm = @import("wasm");

const smoke_wasm = @embedFile("smoke_plugin_wasm");

test "the runtime loads a plugin-shaped module and runs the API exports" {
    var err: wasm.ErrBuf = .{};
    var module = wasm.Module.load(smoke_wasm, &err) catch |e| {
        std.debug.print("load failed: {s}\n", .{err.msg()});
        return e;
    };
    defer module.deinit();

    // 4 MiB cap: well above the module's initial memory (1 MiB linker stack
    // plus data) and well below anything a plugin should need.
    const inst = wasm.Instance.create(module, .{ .max_memory_pages = 64 }, &err) catch |e| {
        std.debug.print("instantiate failed: {s}\n", .{err.msg()});
        return e;
    };
    defer inst.destroy();

    try std.testing.expectEqual(@as(u32, 1), try inst.apiVersion());
    try std.testing.expectEqual(@as(i32, 0), try inst.start("{\"abi\":1,\"config\":{}}"));

    // Write a payload through the module's own lk_alloc, deliver it as an
    // event, and read back the byte sum the module computed — proof the bytes
    // landed at the app address lk_alloc returned.
    const payload = "{\"values\":[]}";
    const buf = try inst.writeAlloc(payload);
    defer inst.free(buf) catch {};
    try std.testing.expectEqual(@as(i32, 0), try inst.event(10, 7, buf));

    var expect_sum: u32 = 0;
    for (payload) |b| expect_sum +%= b;
    const sum_fn = inst.lookup("lk_test_last_sum") orelse return error.MissingExport;
    var result: [1]u64 = undefined;
    try inst.call(sum_fn, &.{}, &result);
    try std.testing.expectEqual(expect_sum, @as(u32, @truncate(result[0])));

    // The host reads plugin memory only through checked translations. A range
    // past the end of linear memory is refused.
    try std.testing.expectError(error.BadAppAddr, inst.slice(0xffff_fff0, 16));
    try std.testing.expectEqual(@as(u32, 1), try inst.apiVersion());
}

test "a small file that asks for much memory is no plugin" {
    // A section of 100,000,000 exports, and no byte of one.
    var err: wasm.ErrBuf = .{};
    try std.testing.expectError(error.LoadFailed, wasm.Module.load("\x00asm\x01\x00\x00\x00" ++ "\x07\x04\x80\xc2\xd7\x2f", &err));
    try std.testing.expect(err.msg().len > 0);
}

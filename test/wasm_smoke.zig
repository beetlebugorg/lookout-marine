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

// Two modules with the five exports and one more thing each, as hex.
// The start function is an empty loop:
const start_loop = "0061736d010000000128076000006000017f60017f017f60027f7f0060027f7f017f60047f7e7f7f017f60047f7f7f7f017f" ++
    "0307060102030405000503010001074407066c6b5f6162690000086c6b5f616c6c6f630001076c6b5f667265650002086c6b" ++
    "5f73746172740003086c6b5f6576656e7400040372756e0005066d656d6f727902000801050a2106040041010b0500418008" ++
    "0b02000b040041000b040041000b070003400c000b0b";
// `run` makes a list of arrays and keeps each one:
const list_of_arrays = "0061736d01000000012b086000006000017f60017f017f60027f7f0060027f7f017f60047f7e7f7f017f5e78015f02630601" ++
    "6307010307060102030405000506010180028002074407066c6b5f6162690000086c6b5f616c6c6f630001076c6b5f667265" ++
    "650002086c6b5f73746172740003086c6b5f6576656e7400040372756e0005066d656d6f727902000a3106040041010b0500" ++
    "4180080b02000b040041000b040041000b1701016307034041e807fb07062000fb000721000c000b0b";

fn load(comptime hex: []const u8, err: *wasm.ErrBuf) !wasm.Module {
    var bytes: [hex.len / 2]u8 = undefined;
    return wasm.Module.load(try std.fmt.hexToBytes(&bytes, hex), err);
}

test "a start function with no end does not hold the host" {
    var err: wasm.ErrBuf = .{};
    var module = try load(start_loop, &err);
    defer module.deinit();
    try std.testing.expectError(error.InstantiateFailed, wasm.Instance.create(module, .{ .start_ms = 50 }, &err));
}

test "the objects of the garbage collector count in the memory of a plugin" {
    var err: wasm.ErrBuf = .{};
    var module = try load(list_of_arrays, &err);
    defer module.deinit();
    const inst = try wasm.Instance.create(module, .{}, &err);
    defer inst.destroy();
    try std.testing.expectError(error.Trap, inst.call(inst.lookup("run").?, &.{}, &.{}));
    try std.testing.expectEqualStrings("memory limit exceeded", inst.exception().?);
}

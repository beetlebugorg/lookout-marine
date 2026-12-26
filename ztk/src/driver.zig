//! Which driver of the graphics a Raspberry Pi loads.
//!
//! The loader of Vulkan opens each driver of the system to ask it for its chips,
//! and none leaves again. Raspberry Pi OS has eleven, and one of them brings
//! LLVM along to draw in software: 74 to 96 MB for nothing. The loader takes a
//! choice from the environment, by the name of the file of a driver.
//!
//! Only the chip of a Pi has a choice here: each Pi with a `v3d` can do Vulkan
//! with the driver of Broadcom. An old chip of a PC can have a driver of its
//! maker that then finds no chip, and there the software has to draw.

const builtin = @import("builtin");
const std = @import("std");

const linux = builtin.os.tag == .linux and builtin.abi != .android;
const choice = "VK_LOADER_DRIVERS_SELECT";
const asked = [_][]const u8{ choice, "VK_LOADER_DRIVERS_DISABLE", "VK_DRIVER_FILES", "VK_ADD_DRIVER_FILES", "VK_ICD_FILENAMES" };
const places = [_][]const u8{ "/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d", "/usr/local/share/vulkan/icd.d" };

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, over: c_int) c_int;

/// Before the first thread, and before Vulkan starts.
pub fn choose(io: std.Io, env: *const std.process.Environ.Map) void {
    if (!linux) return;
    for (asked) |name| if (env.get(name) != null) return;
    if (onlyPi(io, "/sys/class/drm", "/dev/dri") and installed(io, &places)) _ = setenv(choice, "broadcom*", 0);
}

/// True when each chip that can draw is the one of a Raspberry Pi, and this user
/// may use it. Who is not in the group "render" may not, and there the software
/// draws. `folder` says what each chip is, and `devices` has its file.
fn onlyPi(io: std.Io, folder: []const u8, devices: []const u8) bool {
    var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return false;
    defer dir.close(io);
    var it = dir.iterate();
    var found = false;
    while (it.next(io) catch return false) |e| {
        if (!std.mem.startsWith(u8, e.name, "renderD")) continue;
        var path: [64]u8 = undefined;
        var to: [std.fs.max_path_bytes]u8 = undefined;
        const link = std.fmt.bufPrint(&path, "{s}/device/driver", .{e.name}) catch return false;
        const n = dir.readLink(io, link, &to) catch return false;
        if (!std.mem.eql(u8, std.fs.path.basename(to[0..n]), "v3d")) return false;
        const device = std.fmt.bufPrint(&to, "{s}/{s}", .{ devices, e.name }) catch return false;
        const file = std.Io.Dir.cwd().openFile(io, device, .{ .mode = .read_write }) catch return false;
        file.close(io);
        found = true;
    }
    return found;
}

fn installed(io: std.Io, folders: []const []const u8) bool {
    for (folders) |folder| {
        var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch continue;
        defer dir.close(io);
        var it = dir.iterate();
        while (it.next(io) catch null) |e| if (std.mem.startsWith(u8, e.name, "broadcom") and std.mem.endsWith(u8, e.name, ".json")) return true;
    }
    return false;
}

test "only a Raspberry Pi with its driver has a choice" {
    if (!linux) return error.SkipZigTest;
    const t = std.testing;
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = t.io;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const home = buf[0..try tmp.dir.realPathFile(io, ".", &buf)];
    var other = t.tmpDir(.{});
    defer other.cleanup();
    var more: [std.fs.max_path_bytes]u8 = undefined;
    const devices = more[0..try other.dir.realPathFile(io, ".", &more)];
    try t.expect(!onlyPi(io, home, devices));
    // A Pi has cards that only show, and one chip that draws.
    try tmp.dir.createDirPath(io, "card1/device");
    try tmp.dir.symLink(io, "../../../bus/platform/drivers/vc4-drm", "card1/device/driver", .{});
    try tmp.dir.createDirPath(io, "renderD128/device");
    try tmp.dir.symLink(io, "../../../bus/platform/drivers/v3d", "renderD128/device/driver", .{});
    // The device does not open.
    try t.expect(!onlyPi(io, home, devices));
    try other.dir.writeFile(io, .{ .sub_path = "renderD128", .data = "" });
    try t.expect(onlyPi(io, home, devices));
    // A second chip, such as one on the PCIe of a Pi 5, needs its own driver.
    try tmp.dir.createDirPath(io, "renderD129/device");
    try tmp.dir.symLink(io, "../../../bus/pci/drivers/amdgpu", "renderD129/device/driver", .{});
    try other.dir.writeFile(io, .{ .sub_path = "renderD129", .data = "" });
    try t.expect(!onlyPi(io, home, devices));

    try t.expect(!installed(io, &.{ "/nowhere", home }));
    try tmp.dir.writeFile(io, .{ .sub_path = "broadcom_icd.aarch64.json", .data = "{}" });
    try t.expect(installed(io, &.{ "/nowhere", home }));
}

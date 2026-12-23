//! The new app, with Zig 0.17. The core comes from the root of the repository,
//! which builds with Zig 0.16: run `zig build lib` there first.
//!
//!     zig build           the program `lookout`
//!     zig build test      the commands, with a stand-in for the core
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const ztk = b.dependency("ztk", .{ .target = target, .optimize = optimize }).module("ztk");
    // The interpreter of ztk itself: a second copy would have other types.
    const ztcl = ztk.import_table.get("ztcl").?;

    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/chart.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "ztcl", .module = ztcl }},
    }) });
    b.step("test", "Test the commands with a stand-in for the core").dependOn(&b.addRunArtifact(tests).step);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .imports = &.{ .{ .name = "ztk", .module = ztk }, .{ .name = "ztcl", .module = ztcl } },
    });
    const lib = b.option(std.Build.LazyPath, "core", "The folder of liblookout_marine.a and libtile57.a") orelse b.path("../zig-out/lib");
    mod.addObjectFile(lib.path(b, "liblookout_marine.a"));
    mod.addObjectFile(lib.path(b, "libtile57.a"));
    // The program runs app/main.tcl beside it.
    b.installDirectory(.{ .source_dir = b.path("app"), .install_dir = .bin, .install_subdir = "app" });
    // The wasm runtime, which a core with the plugin host needs.
    if (b.option(bool, "plugins", "The core has the plugin host (default: true)") orelse true) {
        mod.addObjectFile(lib.path(b, "libvmlib.a"));
        // The app loads the plugins beside the program.
        b.installDirectory(.{ .source_dir = b.path("../zig-out/plugins"), .install_dir = .bin, .install_subdir = "plugins" });
    }
    for ([_][]const u8{ "vulkan", "png16", "webp", "z" }) |name| mod.linkSystemLibrary(name, .{});
    // The own backend of Zig makes the debug build in a minute, LLVM in ten.
    const llvm: ?bool = if (optimize == .debug) false else null;
    b.installArtifact(b.addExecutable(.{ .name = "lookout", .root_module = mod, .use_llvm = llvm, .use_lld = llvm }));
}

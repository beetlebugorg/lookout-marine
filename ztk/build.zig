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
    // The first screen says which build this is. Git answers in each build: Zig
    // keeps what this file finds out. A source with no git says nothing.
    var code: u8 = 0;
    const text = if (b.runAllowFail(&.{ "git", "log", "-1", "--format=%h" }, &code, .ignore)) |_| text: {
        const git = b.addSystemCommand(&.{ "git", "log", "-1", "--format=%cs, %h" });
        git.has_side_effects = true;
        break :text git.captureStdOut(.{});
    } else |_| b.addWriteFiles().add("build.txt", "");
    mod.addAnonymousImport("build.txt", .{ .root_source_file = text });
    // How the core and ztk share a texture, with the test program that measures it.
    const shared = b.createModule(.{ .root_source_file = b.path("chart/shared.zig"), .target = target, .optimize = optimize, .link_libc = true, .imports = &.{.{ .name = "ztk", .module = ztk }} });
    mod.addImport("shared", shared);
    const lib = b.option(std.Build.LazyPath, "core", "The folder of liblookout_marine.a and libtile57.a") orelse b.path("../zig-out/lib");
    const os = target.result.os.tag;
    // The notes on each system are in chart/build.zig, which has the same lines.
    mod.addObjectFile(lib.path(b, if (os == .windows) "lookout_marine.lib" else "liblookout_marine.a"));
    mod.addObjectFile(lib.path(b, "libtile57.a"));
    switch (os) {
        .windows => for ([_][]const u8{ "ntdll", "gdi32", "shell32", "user32", "winmm", "dnsapi", "d3d12", "dxgi", "dxguid", "winhttp" }) |name| mod.linkSystemLibrary(name, .{}),
        .macos => {
            const sdk = b.option([]const u8, "sdk", "The SDK of macOS (default: xcrun --show-sdk-path)") orelse
                std.mem.trim(u8, b.run(&.{ "xcrun", "--sdk", "macosx", "--show-sdk-path" }), " \n");
            mod.addFrameworkPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "System/Library/Frameworks" }) });
            mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/lib" }) });
            for ([_][]const u8{ "Foundation", "Metal", "QuartzCore", "CoreGraphics", "CoreText" }) |name| mod.linkFramework(name, .{});
            for ([_][]const u8{ "objc", "z" }) |name| mod.linkSystemLibrary(name, .{});
        },
        else => for ([_][]const u8{ "vulkan", "png16", "webp", "z" }) |name| mod.linkSystemLibrary(name, .{}),
    }
    // The program runs app/main.tcl beside it.
    b.installDirectory(.{ .source_dir = b.path("app"), .install_dir = .bin, .install_subdir = "app" });
    // The wasm runtime, which a core with the plugin host needs.
    if (b.option(bool, "plugins", "The core has the plugin host (default: true)") orelse true) {
        mod.addObjectFile(lib.path(b, "libvmlib.a"));
        if (os == .windows) mod.linkSystemLibrary("api-ms-win-core-path-l1-1-0", .{});
        // The app loads the plugins beside the program.
        b.installDirectory(.{ .source_dir = b.path("../zig-out/plugins"), .install_dir = .bin, .install_subdir = "plugins" });
    }
    // The own backend of Zig makes the debug build in a minute, LLVM in ten. It
    // has no threads on ARM and no inline assembly of ztcl for Windows.
    const llvm: ?bool = if (optimize == .debug and os == .linux and target.result.cpu.arch == .x86_64) false else null;
    b.installArtifact(b.addExecutable(.{ .name = "lookout", .root_module = mod, .use_llvm = llvm, .use_lld = llvm }));
}

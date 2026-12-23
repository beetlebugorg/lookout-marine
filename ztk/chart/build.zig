//! Builds `lookout-chart` with Zig 0.17. The core comes from the root of the
//! repository, which builds with Zig 0.16: run `zig build lib` there first.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const windows = target.result.os.tag == .windows;
    // The backend of Zig for Debug is faster. It builds no inline assembly of
    // ztcl for Windows (gc.zig, coro.zig), and has no threads on ARM. LLVM
    // builds those.
    const own: ?bool = if (optimize == .debug and target.result.os.tag == .linux and target.result.cpu.arch == .x86_64) false else null;
    const dep = b.dependency("ztk", .{ .target = target, .optimize = optimize });
    const mod = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .imports = &.{
            .{ .name = "ztk", .module = dep.module("ztk") },
            // The interpreter of ztk itself: a second copy would have other types.
            .{ .name = "ztcl", .module = dep.module("ztk").import_table.get("ztcl").? },
        },
    });
    const lib = b.option(std.Build.LazyPath, "core", "The folder of liblookout_marine.a and libtile57.a") orelse b.path("../../zig-out/lib");
    // The wasm plugin host, with a core of `zig build lib -Dplugins=true`.
    const plugins = b.option(bool, "plugins", "Link libvmlib.a of the core folder") orelse false;
    if (plugins) mod.addObjectFile(lib.path(b, "libvmlib.a"));
    if (windows) {
        // The core of windows-gnu: ztk builds for no other ABI. Its
        // libtile57.a must have no compiler_rt.obj: that of Zig 0.16 has the
        // same symbols as the one of Zig 0.17 here.
        mod.addObjectFile(lib.path(b, "lookout_marine.lib"));
        mod.addObjectFile(lib.path(b, "libtile57.a"));
        if (plugins) {
            // PathCchCombine of WAMR: mingw has it in this API set, and no pathcch.
            mod.linkSystemLibrary("api-ms-win-core-path-l1-1-0", .{});
        }
        for ([_][]const u8{ "ntdll", "gdi32", "shell32", "user32", "winmm", "dnsapi", "d3d12", "dxgi", "dxguid", "winhttp" }) |name| mod.linkSystemLibrary(name, .{});
    } else {
        mod.addObjectFile(lib.path(b, "liblookout_marine.a"));
        mod.addObjectFile(lib.path(b, "libtile57.a"));
        if (target.result.os.tag == .macos) {
            mod.linkSystemLibrary("objc", .{});
            // ztk brings stubs of the frameworks with only the symbols that it
            // uses, so that it builds with no SDK. The core uses more of Metal
            // and Foundation, so the SDK comes before the stubs.
            const sdk = b.option([]const u8, "sdk", "The SDK of macOS (default: xcrun --show-sdk-path)") orelse
                std.mem.trim(u8, b.run(&.{ "xcrun", "--sdk", "macosx", "--show-sdk-path" }), " \n");
            mod.addFrameworkPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "System/Library/Frameworks" }) });
            mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ sdk, "usr/lib" }) });
            for ([_][]const u8{ "Foundation", "Metal", "QuartzCore", "CoreGraphics", "CoreText" }) |name| mod.linkFramework(name, .{});
            // The core has libpng and libwebp in its archive.
            mod.linkSystemLibrary("z", .{});
        } else for ([_][]const u8{ "vulkan", "png16", "webp", "z" }) |name| mod.linkSystemLibrary(name, .{});
    }
    const exe = b.addExecutable(.{ .name = "lookout-chart", .root_module = mod, .use_llvm = own, .use_lld = own });
    // A Raspberry Pi gets its Vulkan from its own system. The one to link here
    // can ask for a newer libc than the target has.
    if (target.result.os.tag == .linux and !target.query.isNative()) exe.linker_allow_shlib_undefined = true;
    b.installArtifact(exe);

    // `zig build package`: the folder zig-out/package/LookoutMarine of a
    // Windows release. `ztk bundle` of the ztk of build.zig.zon gives the
    // program its icon, its name, and its version, and the wasm plugins of
    // -Dplugin-dir go beside it. scripts/package-windows.sh runs it.
    if (windows) {
        const version = b.option([]const u8, "version", "The version of the release (default 0.0.0)") orelse "0.0.0";
        const host = b.dependency("ztk", .{ .target = b.graph.host, .optimize = .ReleaseFast });
        const bundle = b.addRunArtifact(host.artifact("ztk"));
        bundle.addArgs(&.{ "bundle", "--runner" });
        bundle.addArtifactArg(exe);
        bundle.addArg("--icon");
        bundle.addFileArg(b.path("../../windows/LookoutMarine.ico"));
        bundle.addArgs(&.{ "--name", "Lookout Marine", "--version", version, "-o" });
        const program = bundle.addOutputFileArg("LookoutMarine.exe");
        bundle.addFileArg(b.path("app.tcl"));
        const step = b.step("package", "The folder zig-out/package/LookoutMarine of a Windows release");
        step.dependOn(&b.addInstallFileWithDir(program, .{ .custom = "package/LookoutMarine" }, "LookoutMarine.exe").step);
        if (b.option([]const u8, "plugin-dir", "The wasm plugins of `zig build plugins` (zig-out/plugins-bundled of the core)")) |dir| {
            step.dependOn(&b.addInstallDirectory(.{
                .source_dir = .{ .cwd_relative = dir },
                .install_dir = .{ .custom = "package/LookoutMarine" },
                .install_subdir = "plugins",
            }).step);
        }
    }
}

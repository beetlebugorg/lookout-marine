//! Builds `lookout-chart` with Zig 0.17. The core comes from the root of the
//! repository, which builds with Zig 0.16: run `zig build lib` there first.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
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
    mod.addObjectFile(lib.path(b, "liblookout_marine.a"));
    mod.addObjectFile(lib.path(b, "libtile57.a"));
    for ([_][]const u8{ "vulkan", "png16", "webp", "z" }) |name| mod.linkSystemLibrary(name, .{});
    b.installArtifact(b.addExecutable(.{ .name = "lookout-chart", .root_module = mod, .use_llvm = if (optimize == .debug) false else null, .use_lld = if (optimize == .debug) false else null }));
}

//! Builds the module that runs a plugin written in Tcl. ../../build.zig takes it as
//! app/guests/tcl.wasm: `zig build guests` there makes it with the other plugins.
const std = @import("std");

/// The language and no more: a plugin reaches the boat, the chart, and its panel through
/// the commands of `lookout` and `tk`, and nothing else.
const drop = "oo,zlib,interp,event,launch,channels,file,exec,socket,thread,vm,meter,linux,screen,service,notify," ++
    "device,location,motion,audio,mic,tui,sysinfo,signal,watch,appdata,filesync,registry,credential,folder," ++
    "keychain,defaults,jit,encodings,clock";

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const optimize: std.lang.OptimizeMode = .small;
    const ztcl = b.dependency("ztcl", .{ .target = target, .optimize = optimize, .drop = @as([]const u8, drop), .batteries = .core });
    const root = b.createModule(.{
        .root_source_file = b.path("guest.zig"),
        .target = target,
        .optimize = optimize,
        .strip = true,
        .imports = &.{
            .{ .name = "ztcl", .module = ztcl.module("ztcl") },
            .{ .name = "tk", .module = b.createModule(.{ .root_source_file = b.path("../lookout/tk.zig"), .target = target, .optimize = optimize }) },
            .{ .name = "boat", .module = b.createModule(.{ .root_source_file = b.path("../lookout/boat.zig"), .target = target, .optimize = optimize }) },
        },
    });
    const guest = b.addExecutable(.{ .name = "tcl", .root_module = root });
    guest.entry = .disabled;
    guest.rdynamic = true;
    guest.stack_size = 1 << 20;
    b.installArtifact(guest);
}

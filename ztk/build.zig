//! The new app. The core comes from the root of the repository: run
//! `zig build lib` there first.
//!
//!     zig build           the program `lookout`
//!     zig build test      the commands, with a stand-in for the core
//!     zig build guests    the plugins of the app, into app/guests. Each build does
//!                         it too. The tests of the screens need only this step
//!     zig build package   LookoutMarine.app for an iPhone or its simulator:
//!                         scripts/package-iphone.sh runs it. For Windows:
//!                         the folder of the zip, which
//!                         scripts/package-windows.sh makes
//!
//! With `-Dtarget=x86_64-linux-android` (or aarch64) and ANDROID_NDK_HOME, `zig
//! build` makes the runtime of ztk for an Android app with the commands of
//! Lookout: zig-out/lib/ztk/runtime/TRIPLE/libztk.so, for `ztk bundle --runner`.
//! The core is that of `zig build lib -Dtarget=... -Dandroid-ndk=...` there.
const std = @import("std");
const ztk_build = @import("ztk");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const ztk_dep = b.dependency("ztk", .{ .target = target, .optimize = optimize });
    const ztk = ztk_dep.module("ztk");
    // The interpreter of ztk itself: a second copy would have other types.
    const ztcl = ztk.import_table.get("ztcl").?;

    const made = guests(b);
    b.step("guests", "The plugins of the app, into app/guests").dependOn(made.step);
    b.getInstallStep().dependOn(made.step);

    // `lookout --version`, the first screen, and the page About say which build this
    // is. Git answers in each build: Zig keeps what this file finds out.
    const version = b.option([]const u8, "version", "The version of a release, such as 1.0.0");
    var code: u8 = 0;
    _ = b.runAllowFail(&.{ "git", "log", "-1", "--format=%h" }, &code, .ignore) catch {};
    const namer = b.addRunArtifact(b.addExecutable(.{ .name = "build-text", .root_module = b.createModule(.{ .root_source_file = b.path("tools/build-text.zig"), .target = b.graph.host, .optimize = .debug }) }));
    namer.setCwd(b.path("."));
    if (version) |v| namer.addArg(v);
    namer.has_side_effects = true;
    const text = namer.captureStdOut(.{});
    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("src/chart.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "ztcl", .module = ztcl }},
    }) });
    tests.root_module.addAnonymousImport("build.txt", .{ .root_source_file = text });
    b.step("test", "Test the commands with a stand-in for the core").dependOn(&b.addRunArtifact(tests).step);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        // An iPhone brings its own C++ library: Zig cannot build one for it.
        .link_libcpp = target.result.os.tag != .ios,
        .imports = &.{ .{ .name = "ztk", .module = ztk }, .{ .name = "ztcl", .module = ztcl } },
    });
    mod.addAnonymousImport("build.txt", .{ .root_source_file = text });
    // How the core and ztk share a texture, with the test program that measures it.
    const shared = b.createModule(.{ .root_source_file = b.path("chart/shared.zig"), .target = target, .optimize = optimize, .link_libc = true, .imports = &.{.{ .name = "ztk", .module = ztk }} });
    mod.addImport("shared", shared);
    const given = b.option(std.Build.LazyPath, "core", "The folder of liblookout_marine.a and libtile57.a");
    const lib = given orelse coreFolder(b, target.result.os.tag);
    // A script that names the folder has just built the core itself.
    const fits: ?*std.Build.Step = if (given == null and code == 0) coreFits(b) else null;
    if (target.result.abi.isAndroid()) return android(b, ztk_dep, made, text, lib, version);
    const os = target.result.os.tag;
    // The notes on each system are in chart/build.zig, which has the same lines.
    mod.addObjectFile(lib.path(b, coreName(os)));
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
        // ztk brings the folders of the SDK with its frameworks.
        .ios => {
            for ([_][]const u8{ "Foundation", "Metal", "QuartzCore", "CoreGraphics", "CoreText" }) |name| mod.linkFramework(name, .{});
            // The core has libpng in its archive.
            for ([_][]const u8{ "libz", "libc++", "libc++abi" }) |name| mod.addObjectFile(ofSdk(b, &target.result, name));
        },
        else => for ([_][]const u8{ "vulkan", "png16", "webp", "z" }) |name| mod.linkSystemLibrary(name, .{}),
    }
    if (os == .ios) return iphone(b, mod, made, target, version);
    // The program runs app/main.tcl beside it.
    b.installDirectory(.{ .source_dir = made.app, .install_dir = .bin, .install_subdir = "app" });
    // The page "Licenses" reads it.
    const licenses = b.path("../vendor/licenses/licenses.json");
    b.getInstallStep().dependOn(&b.addInstallBinFile(licenses, "app/licenses.json").step);
    // The own backend of Zig makes the debug build in a minute, LLVM in ten. It
    // has no threads on ARM and no inline assembly of ztcl for Windows.
    const llvm: ?bool = if (optimize == .debug and os == .linux and target.result.cpu.arch == .x86_64) false else null;
    const exe = b.addExecutable(.{ .name = "lookout", .root_module = mod, .use_llvm = llvm, .use_lld = llvm });
    if (fits) |step| exe.step.dependOn(step);
    // A Raspberry Pi gets its Vulkan from its own system. The one to link here
    // can ask for a newer libc than the target has.
    if (os == .linux and !target.query.isNative()) exe.linker_allow_shlib_undefined = true;
    b.installArtifact(exe);
    if (os == .windows) windows(b, exe, made, version);
}

const Guests = struct {
    /// The folder `app` with the plugins in `guests`, for each way to pack the app.
    app: std.Build.LazyPath,
    /// Writes the same plugins into the source tree, where `ztk test` runs the app.
    step: *std.Build.Step,
};

/// Builds the plugins of the app from their source, and the bad one of the tests. Git
/// has none of them, so no plugin can be older than its source. `app` leaves out each
/// .wasm of the source tree: only what this build made gets into a package.
fn guests(b: *std.Build) Guests {
    const target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const app = b.addWriteFiles();
    _ = app.addCopyDirectory(b.path("app"), "", .{ .exclude_extensions = &.{".wasm"} });
    const source = b.addUpdateSourceFiles();
    for ([_][2][]const u8{
        .{ "laylines", "plugins/laylines/main.zig" },
        .{ "wind", "plugins/wind/main.zig" },
        .{ "nmea0183", "../plugins/nmea0183/work.zig" },
        .{ "signalk", "../plugins/signalk/work.zig" },
        .{ "ownship", "../plugins/ownship/work.zig" },
        .{ "ais", "../plugins/ais/work.zig" },
        .{ "bad", "test/app/guest/bad.zig" },
    }) |guest| {
        const mod = b.createModule(.{ .root_source_file = b.path(guest[1]), .target = target, .optimize = .small });
        mod.addAnonymousImport("lookout", .{ .root_source_file = b.path("plugins/lookout/lookout.zig") });
        mod.addAnonymousImport("nav", .{ .root_source_file = b.path("../plugins/common/nav.zig") });
        const exe = b.addExecutable(.{ .name = guest[0], .root_module = mod });
        exe.entry = .disabled;
        exe.rdynamic = true;
        const wasm = exe.getEmittedBin();
        if (std.mem.eql(u8, guest[0], "bad")) {
            source.addCopyFileToSource(wasm, "test/app/guest/bad.wasm");
            continue;
        }
        const name = b.fmt("guests/{s}.wasm", .{guest[0]});
        _ = app.addCopyFile(wasm, name);
        source.addCopyFileToSource(wasm, b.fmt("app/{s}", .{name}));
    }
    // The module that runs a plugin written in Tcl has a build of its own, with its ztcl.
    const tcl = b.dependency("lookout_tcl", .{}).artifact("tcl").getEmittedBin();
    _ = app.addCopyFile(tcl, "guests/tcl.wasm");
    source.addCopyFileToSource(tcl, "app/guests/tcl.wasm");
    // First the copy of `app`, and then the files into its source. At the same time, the copy
    // found a half-written file there: the build failed by chance, or had it in the package.
    source.step.dependOn(&app.step);
    return .{ .app = app.getDirectory(), .step = &source.step };
}

/// `zig build package -Dtarget=x86_64-windows-gnu`: the folder
/// zig-out/package/LookoutMarine of a Windows release, which
/// scripts/package-windows.sh zips. `ztk bundle` of the ztk of build.zig.zon
/// gives the program its icon, its name, its version, and the GUI subsystem.
/// The program runs app/main.tcl beside it.
fn windows(b: *std.Build, exe: *std.Build.Step.Compile, made: Guests, version: ?[]const u8) void {
    const host = b.dependency("ztk", .{ .target = b.graph.host, .optimize = .ReleaseFast });
    const bundle = b.addRunArtifact(host.artifact("ztk"));
    bundle.addArgs(&.{ "bundle", "--target", "x86_64-windows", "--runner" });
    bundle.addArtifactArg(exe);
    bundle.addArg("--icon");
    bundle.addFileArg(b.path("../assets/icons/LookoutMarine.ico"));
    bundle.addArgs(&.{ "--name", "Lookout Marine", "--version", version orelse "0.0.0", "-o" });
    const program = bundle.addOutputFileArg("LookoutMarine.exe");
    // The app slot needs a main script. The program reads the one in app/.
    bundle.addFileArg(made.app.path(b, "main.tcl"));
    const dir: std.Build.InstallDir = .{ .custom = "package/LookoutMarine" };
    const step = b.step("package", "The folder zig-out/package/LookoutMarine of a Windows release");
    step.dependOn(&b.addInstallFileWithDir(program, dir, "LookoutMarine.exe").step);
    step.dependOn(&b.addInstallDirectory(.{ .source_dir = made.app, .install_dir = dir, .install_subdir = "app" }).step);
    step.dependOn(&b.addInstallFileWithDir(b.path("../vendor/licenses/licenses.json"), dir, "app/licenses.json").step);
}

/// The runtime of ztk for an Android app, with the commands of Lookout from
/// `register` of src/android.zig. The runtime makes the window, copies the files
/// of the app, and runs `main.tcl`. Its renderer is Vulkan, as that of the core.
fn android(b: *std.Build, dep: *std.Build.Dependency, made: Guests, text: std.Build.LazyPath, core: std.Build.LazyPath, version: ?[]const u8) void {
    const base = ztk_build.androidBase(dep);
    const shared = b.createModule(.{ .root_source_file = b.path("chart/shared.zig"), .target = base.target, .optimize = base.optimize, .link_libc = true, .imports = &.{.{ .name = "ztk", .module = base.ztk }} });
    const ext = b.createModule(.{
        .root_source_file = b.path("src/android.zig"),
        .target = base.target,
        .optimize = base.optimize,
        .link_libc = true,
        .link_libcpp = true,
        .imports = &.{ .{ .name = "ztk", .module = base.ztk }, .{ .name = "ztcl", .module = base.ztcl }, .{ .name = "shared", .module = shared } },
    });
    ext.addAnonymousImport("build.txt", .{ .root_source_file = text });
    // The core has libpng, WebP, and zlib in its archive.
    ext.addObjectFile(core.path(b, "liblookout_marine.a"));
    ext.addObjectFile(core.path(b, "libtile57.a"));
    // The Vulkan of the system, as an input of the link, as ztk gives its
    // libraries: LLD on Windows finds no `-l:` with a full path.
    const ndk = b.graph.environ_map.get("ANDROID_NDK_HOME") orelse return b.getInstallStep().dependOn(&b.addFail("an Android build needs the NDK: set ANDROID_NDK_HOME to its folder").step);
    const host = switch (b.graph.host.result.os.tag) {
        .linux => "linux-x86_64",
        .macos => "darwin-x86_64",
        .windows => "windows-x86_64",
        else => return b.getInstallStep().dependOn(&b.addFail("the NDK has no toolchain for this host").step),
    };
    const t = base.target.result;
    const triple = b.fmt("{s}-linux-android", .{@tagName(t.cpu.arch)});
    const api = b.fmt("{d}", .{t.os.version_range.linux.android});
    ext.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ ndk, "toolchains", "llvm", "prebuilt", host, "sysroot", "usr", "lib", triple, api, "libvulkan.so" }) });
    const lib = ztk_build.androidRuntime(b, base, .{ .extensions = ext });
    b.getInstallStep().dependOn(ztk_build.installAndroid(b, base, lib));

    // `zig build package`: zig-out/LookoutMarine.apk. With no key of ours it gets the
    // debug key of this computer, and such an app is open for a debugger: give it
    // to no tester. The files of the app are in one folder, so they keep
    // their paths, with `main.tcl` at the top.
    const all = b.addWriteFiles();
    _ = all.addCopyDirectory(made.app, "", .{});
    _ = all.addCopyFile(b.path("../vendor/licenses/licenses.json"), "licenses.json");
    if (b.option(std.Build.LazyPath, "cells", "A folder of cells (.000) that the app has in it and opens at each start")) |cells| _ = all.addCopyDirectory(cells, "cells", .{});
    const host_dep = b.dependency("ztk", .{ .target = b.graph.host, .optimize = .ReleaseFast });
    const bundle = b.addRunArtifact(host_dep.artifact("ztk"));
    bundle.addArgs(&.{ "bundle", "--target", triple, "--runner" });
    bundle.addArtifactArg(lib);
    // Not the id of the old app, so a phone can have both.
    bundle.addArgs(&.{ "--id", "org.beetlebug.lookout_marine.preview", "--name", "Lookout Marine", "--allow", "file,channels,clock,event,socket,audio,device" });
    bundle.addArgs(&.{ "--version", version orelse "0.0.0" });
    // Android takes an update only with the same key, and a code that is not lower than that of the app on the device.
    const code = b.option(u32, "version-code", "The version code of the Android app, a number that grows with each release");
    if (code) |n| bundle.addArgs(&.{ "--version-code", b.fmt("{d}", .{n}) });
    const cert = b.option(std.Build.LazyPath, "sign-cert", "The certificate that signs the Android app (PEM)");
    const key = b.option(std.Build.LazyPath, "sign-key", "The private key of that certificate (PEM)");
    const step = b.step("package", "LookoutMarine.apk for Android, signed with -Dsign-cert and -Dsign-key, or with the debug key of this computer");
    // Android takes no older version over a newer one. So with the defaults a tester could not
    // install a signed app, and nobody would see why.
    const wrong: ?[]const u8 = if ((cert == null) != (key == null)) "-Dsign-cert and -Dsign-key go together" else if (key != null and (version == null or code == null)) "a signed Android app needs -Dversion and -Dversion-code" else null;
    if (wrong) |why| {
        const fail = b.addFail(why);
        b.getInstallStep().dependOn(&fail.step);
        return step.dependOn(&fail.step);
    }
    if (cert) |f| {
        bundle.addArg("--sign-cert");
        bundle.addFileArg(f);
        bundle.addArg("--sign-key");
        bundle.addFileArg(key.?);
    }
    bundle.addArg("--icon");
    bundle.addFileArg(b.path("../assets/icons/phone-1024.png"));
    bundle.addArg("-o");
    const apk = bundle.addOutputFileArg("LookoutMarine.apk");
    bundle.addFileArg(all.getDirectory().path(b, "main.tcl"));
    bundle.addDirectoryArg(all.getDirectory());
    step.dependOn(&b.addInstallFile(apk, "LookoutMarine.apk").step);
}

/// `zig build package -Dtarget=aarch64-ios-simulator`: the app of an iPhone and an
/// iPad in zig-out. `ztk bundle` writes it round the program, as it does round its
/// own. Only a Mac with Xcode can build it. With `-Dios-ipa`, an identity, and a profile it is
/// LookoutMarine.ipa, the file that App Store Connect takes.
fn iphone(b: *std.Build, mod: *std.Build.Module, made: Guests, target: std.Build.ResolvedTarget, version: ?[]const u8) void {
    const device = target.result.abi != .simulator;
    const exe = b.addExecutable(.{ .name = "lookout", .root_module = mod });
    // The folder that ztk makes for a device: the libraries of the SDK of iOS 27
    // name only arm64e, and the linker of Zig wants the name of the program.
    if (device) exe.setLibCFile(.{ .cwd_relative = b.pathJoin(&.{ hereOf(b), ".zig-cache/ios-arm64-sdk/libc.txt" }) });

    const all = b.addWriteFiles();
    _ = all.addCopyDirectory(made.app, "", .{});
    _ = all.addCopyFile(b.path("../vendor/licenses/licenses.json"), "licenses.json");
    if (b.option(std.Build.LazyPath, "first", "A chart (.pmtiles) that the app has in it and opens at each start")) |chart| _ = all.addCopyFile(chart, "first.pmtiles");

    const host = b.dependency("ztk", .{ .target = b.graph.host, .optimize = .ReleaseFast });
    const bundle = b.addRunArtifact(host.artifact("ztk"));
    bundle.addArgs(&.{ "bundle", "--target", if (device) "aarch64-ios" else "aarch64-ios-simulator", "--runner" });
    bundle.addArtifactArg(exe);
    // The name at Apple. It can not change after the first upload.
    bundle.addArgs(&.{ "--id", b.option([]const u8, "id", "The bundle identifier") orelse "org.beetlebug.lookout-marine", "--name", "Lookout Marine" });
    // Apple takes only numbers, so 1.0.0-prebeta1 is 1.0.0 there. The page About has it all.
    const full = version orelse "0.0.0";
    bundle.addArgs(&.{ "--version", full[0 .. std.mem.findScalar(u8, full, '-') orelse full.len] });
    if (b.option(u32, "version-code", "The number of the build: larger with each upload")) |n| bundle.addArgs(&.{ "--version-code", b.fmt("{d}", .{n}) });
    bundle.addArg("--icon");
    bundle.addFileArg(b.path("../assets/icons/phone-1024.png"));
    bundle.addArg("--ios-plist");
    bundle.addFileArg(b.path("iphone.plist"));
    bundle.addArg("--ios-privacy");
    bundle.addFileArg(b.path("iphone-privacy.plist"));
    if (b.option([]const u8, "ios-identity", "The identity that signs the app for a device")) |x| bundle.addArgs(&.{ "--ios-identity", x });
    if (b.option([]const u8, "ios-profile", "The provisioning profile of that app")) |x| bundle.addArgs(&.{ "--ios-profile", x });
    bundle.addArg("-o");
    const ipa = b.option(bool, "ios-ipa", "LookoutMarine.ipa for App Store Connect, in place of the folder LookoutMarine.app") orelse false;
    const app = if (ipa) bundle.addOutputFileArg("LookoutMarine.ipa") else bundle.addOutputDirectoryArg("LookoutMarine.app");
    bundle.addFileArg(all.getDirectory().path(b, "main.tcl"));
    bundle.addDirectoryArg(all.getDirectory());
    b.installArtifact(exe);
    const step = b.step("package", "LookoutMarine.app for an iPhone or its simulator");
    step.dependOn(if (ipa)
        &b.addInstallFile(app, "LookoutMarine.ipa").step
    else
        &b.addInstallDirectory(.{ .source_dir = app, .install_dir = .prefix, .install_subdir = "LookoutMarine.app" }).step);
}

fn coreName(os: std.Target.Os.Tag) []const u8 {
    return if (os == .windows) "lookout_marine.lib" else "liblookout_marine.a";
}

/// The folder of the core that `zig build lib` makes above. With no core there, what
/// links it fails with the command that makes it, and not with "file not found".
fn coreFolder(b: *std.Build, os: std.Target.Os.Tag) std.Build.LazyPath {
    const file = b.root.joinString(b.allocator, b.fmt("../zig-out/lib/{s}", .{coreName(os)})) catch @panic("OOM");
    std.Io.Dir.cwd().access(b.graph.io, file, .{}) catch {
        b.graph.poisonCache();
        const none = b.addWriteFiles();
        none.step.dependOn(&b.addFail("the app needs the core: run `zig build lib` for the same system in the folder above first").step);
        return none.getDirectory();
    };
    b.dependOnDirectoryContents(b.path("../zig-out/lib"));
    return b.path("../zig-out/lib");
}

/// Fails when the core above was built from other sources than the ones that lie there now,
/// and names the line that repairs it. The same line of Git is in ../build.zig.
fn coreFits(b: *std.Build) *std.Build.Step {
    const trees = b.addSystemCommand(&.{ "git", "rev-parse", "HEAD:src", "HEAD:include", "HEAD:build.zig", "HEAD:build.zig.zon" });
    trees.has_side_effects = true;
    const tool = b.addExecutable(.{ .name = "fits", .root_module = b.createModule(.{ .root_source_file = b.path("tools/fits.zig"), .target = b.graph.host, .optimize = .debug }) });
    const run = b.addRunArtifact(tool);
    run.addArg(b.root.joinString(b.allocator, "../zig-out/lib/core.txt") catch @panic("OOM"));
    run.addFileArg(trees.captureStdOut(.{}));
    run.has_side_effects = true;
    return &run.step;
}

fn hereOf(b: *std.Build) []const u8 {
    return std.process.currentPathAlloc(b.graph.io, b.allocator) catch @panic("no current folder");
}

/// A library of the SDK of iOS. Those of a device get the name of our program in
/// them, as ztk does it with the other libraries.
fn ofSdk(b: *std.Build, t: *const std.Target, name: []const u8) std.Build.LazyPath {
    const file = b.fmt("{s}.tbd", .{name});
    const sdk = std.zig.system.darwin.getSdk(b.allocator, b.graph.io, t) orelse @panic("an app for an iPhone needs the iOS SDK of Xcode");
    const text = std.Io.Dir.cwd().readFileAlloc(b.graph.io, b.pathJoin(&.{ sdk, "usr/lib", file }), b.allocator, .limited(8 << 20)) catch @panic("the iOS SDK lacks a library");
    return b.addWriteFiles().add(file, std.mem.replaceOwned(u8, b.allocator, text, "[ arm64e-ios,", "[ arm64-ios, arm64e-ios,") catch @panic("OOM"));
}

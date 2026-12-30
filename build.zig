const std = @import("std");

// tile57, the chart engine, and charttable, which draws the chart, are packages of
// Zig: build.zig.zon names the commit of each. This build makes libtile57.a from
// source, and installs it with tile57.h and lookout.h, so the app and Xcode take all
// from zig-out. A folder beside this one counts only when a person names it, as in
// `zig build --fork=../tile57`.

/// The path of a file or directory below the build root.
fn pathFromRoot(b: *std.Build, rel: []const u8) []const u8 {
    return b.root.joinString(b.allocator, rel) catch @panic("OOM");
}

/// The folder of `dep` when `--fork` named one, and not the package with its hash.
/// The build prints which folder it takes, and its commit.
fn forkOf(b: *std.Build, dep: *std.Build.Dependency, name: []const u8) ?[]const u8 {
    const root = dep.builder.root.joinString(b.allocator, "") catch @panic("OOM");
    if (std.mem.indexOf(u8, root, dep.builder.pkg_hash) != null) return null;
    var code: u8 = 0;
    const commit = b.runAllowFail(&.{ "git", "-C", root, "log", "-1", "--format=%h of %cs" }, &code, .ignore) catch "no commit";
    std.debug.print("{s} is from {s}, {s}\n", .{ name, root, std.mem.trim(u8, commit, " \r\n") });
    return root;
}

fn haveFile(b: *std.Build, rel: []const u8) bool {
    std.Io.Dir.cwd().access(b.graph.io, pathFromRoot(b, rel), .{}) catch return false;
    return true;
}

/// The `id` out of a plugin's manifest.json, read at configure time so the
/// installed files are named the way the host looks them up (`<id>.wasm` and
/// `<id>.manifest.json`). Falls back to the directory name, which keeps a
/// plugin buildable while its manifest is being written.
fn manifestId(b: *std.Build, dir_name: []const u8) []const u8 {
    const path = pathFromRoot(b, b.fmt("plugins/{s}/manifest.json", .{dir_name}));
    const text = std.Io.Dir.cwd().readFileAlloc(b.graph.io, path, b.allocator, .limited(64 * 1024)) catch
        return dir_name;
    const parsed = std.json.parseFromSlice(std.json.Value, b.allocator, text, .{}) catch
        return dir_name;
    defer parsed.deinit();
    if (parsed.value != .object) return dir_name;
    return switch (parsed.value.object.get("id") orelse return dir_name) {
        .string => |s| b.dupe(s),
        else => dir_name,
    };
}

/// The directories of plugins/ that hold a plugin, sorted. A plugin is a
/// directory with a main.zig, so a new one builds with no line here. `common`
/// is the SDK and has none.
fn pluginDirs(b: *std.Build) []const []const u8 {
    const io = b.graph.io;
    var names: std.ArrayList([]const u8) = .empty;
    var dir = std.Io.Dir.cwd().openDir(io, pathFromRoot(b, "plugins"), .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |entry| {
        if (entry.kind != .directory) continue;
        if (!haveFile(b, b.fmt("plugins/{s}/main.zig", .{entry.name}))) continue;
        names.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn less(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.less);
    return names.items;
}

/// True when `text` declares a test at top level. zig fmt puts every one of
/// them at column 0, so a line prefix finds them all. The three spellings are
/// a named test, an anonymous one, and one named after a declaration.
fn carriesTests(text: []const u8) bool {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "test")) continue;
        if (line.len > 4 and (line[4] == ' ' or line[4] == '{' or line[4] == '"')) return true;
    }
    return false;
}

/// Each file under plugins/ that carries tests, with '/' on each platform.
fn pluginTestFiles(b: *std.Build) []const []const u8 {
    const io = b.graph.io;
    var found: std.ArrayList([]const u8) = .empty;
    var dir = std.Io.Dir.cwd().openDir(io, pathFromRoot(b, "plugins"), .{ .iterate = true }) catch return &.{};
    defer dir.close(io);
    var walker = dir.walk(b.allocator) catch return &.{};
    defer walker.deinit();
    while (walker.next(io) catch null) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig")) continue;
        const rel = b.fmt("plugins/{s}", .{entry.path});
        std.mem.replaceScalar(u8, rel, '\\', '/');
        const text = std.Io.Dir.cwd().readFileAlloc(io, pathFromRoot(b, rel), b.allocator, .limited(4 * 1024 * 1024)) catch continue;
        if (carriesTests(text)) found.append(b.allocator, rel) catch @panic("OOM");
    }
    std.mem.sort([]const u8, found.items, {}, lessThan);
    return found.items;
}

fn lessThan(_: void, a: []const u8, c: []const u8) bool {
    return std.mem.order(u8, a, c) == .lt;
}

/// Fail the test step for any .zig under src/, plugins/, test/ or tools/ that
/// carries tests and appears on neither list.
///
/// A Zig test build collects a file's tests only when it ANALYSES that file,
/// and reaching a type through a re-export does not analyse the file it came
/// from. So a file can carry tests that nothing ever runs while every build
/// and every gate stays green, which is silent and has happened. Naming every
/// test-bearing file turns the next one into a build error with the fix in it.
///
/// Only those four trees are scanned: that is where code lives. Symlinked
/// directories (tools/) are not descended into, so the files under them are
/// seen once, under their real path.
fn checkTestCoverage(b: *std.Build, step: *std.Build.Step, roots: []const []const u8, reached: []const []const u8) void {
    const io = b.graph.io;
    for ([_][]const u8{ "src", "plugins", "test", "tools" }) |tree| {
        var dir = std.Io.Dir.cwd().openDir(io, pathFromRoot(b, tree), .{ .iterate = true }) catch continue;
        defer dir.close(io);
        var walker = dir.walk(b.allocator) catch continue;
        defer walker.deinit();
        while (walker.next(io) catch null) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".zig")) continue;
            // The walker yields entry.path with the PLATFORM separator, and
            // both declared lists are written with '/'. Left as-is every file
            // under a subdirectory compares unequal on Windows, so every one
            // of them is reported as uncollected and the test step never runs.
            const rel = b.fmt("{s}/{s}", .{ tree, entry.path });
            std.mem.replaceScalar(u8, rel, '\\', '/');
            const text = std.Io.Dir.cwd().readFileAlloc(io, pathFromRoot(b, rel), b.allocator, .limited(4 * 1024 * 1024)) catch continue;
            if (!carriesTests(text)) continue;
            var declared = false;
            for (roots) |p| declared = declared or std.mem.eql(u8, p, rel);
            for (reached) |p| declared = declared or std.mem.eql(u8, p, rel);
            if (declared) continue;
            step.dependOn(&b.addFail(b.fmt(
                "{s} carries tests and nothing collects them. Either root it: add it to pure_test_roots in build.zig. Or reference it from a file already collected (src/root.zig's test block, src/plugin/broker.zig's comptime block) and add it to reached_test_files. Prove whichever you chose the only reliable way: make one of the file's tests fail and check `zig build test` names it.",
                .{rel},
            )).step);
        }
    }
}

// The NDK triple for an *-linux-android target (null otherwise). Mirrors
// tile57's build.zig: the C deps need the NDK sysroot's bionic + arch headers.
fn androidTriple(target: std.Build.ResolvedTarget) ?[]const u8 {
    const t = target.result;
    if (t.abi != .android and t.abi != .androideabi) return null;
    return switch (t.cpu.arch) {
        .aarch64 => "aarch64-linux-android",
        .x86_64 => "x86_64-linux-android",
        .x86 => "i686-linux-android",
        .arm, .thumb => "arm-linux-androideabi",
        else => null,
    };
}

fn ndkSysroot(b: *std.Build, ndk: []const u8) []const u8 {
    const base = b.fmt("{s}/toolchains/llvm/prebuilt", .{ndk});
    // The NDK ships one host toolchain dir. Probe the host-OS default FIRST (what
    // the NDK actually ships — e.g. darwin-x86_64 even on Apple silicon) so the
    // result is correct regardless of how accessAbsolute behaves; only fall
    // through to alternates (a future darwin-arm64 toolchain) if it's absent.
    const candidates: []const []const u8 = switch (@import("builtin").os.tag) {
        .macos => &.{ "darwin-x86_64", "darwin-arm64" },
        .windows => &.{"windows-x86_64"},
        else => &.{ "linux-x86_64", "linux-aarch64" },
    };
    for (candidates) |host| {
        const sysroot = b.fmt("{s}/{s}/sysroot", .{ base, host });
        std.Io.Dir.accessAbsolute(b.graph.io, b.fmt("{s}/usr/include", .{sysroot}), .{}) catch continue;
        return sysroot;
    }
    return b.fmt("{s}/{s}/sysroot", .{ base, candidates[0] }); // default; clear path in errors
}

fn androidLibcFile(b: *std.Build, ndk: []const u8, triple: []const u8, api: u32) std.Build.LazyPath {
    const sysroot = ndkSysroot(b, ndk);
    const content = b.fmt(
        \\include_dir={s}/usr/include
        \\sys_include_dir={s}/usr/include/{s}
        \\crt_dir={s}/usr/lib/{s}/{d}
        \\cc_dir={s}/usr/lib/{s}/{d}
        \\msvc_lib_dir=
        \\kernel32_lib_dir=
        \\darwin_sdk_dir=
        \\
    , .{ sysroot, sysroot, triple, sysroot, triple, api, sysroot, triple, api });
    return b.addWriteFiles().add(b.fmt("android-libc-{s}.txt", .{triple}), content);
}

/// A Zig module of C declarations: translate-c of a header that holds `text`,
/// with `includes` on its search path.
fn cModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    name: []const u8,
    text: []const u8,
    includes: []const std.Build.LazyPath,
    ndk: ?[]const u8,
    sysroot: ?[]const u8,
) *std.Build.Module {
    const tc = b.addTranslateC(.{
        .root_source_file = b.addWriteFiles().add(b.fmt("{s}.h", .{name}), text),
        .target = target,
        .optimize = .fast,
        .link_libc = ndk == null,
    });
    for (includes) |dir| tc.addIncludePath(dir);
    if (ndk) |root| {
        // translate-c takes no libc file, so the paths of the NDK go in by
        // hand. bionic's `_Nonnull` on array params does not parse, and the
        // keywords are hints only, so they are empty here.
        const inc = b.fmt("{s}/usr/include", .{ndkSysroot(b, root)});
        tc.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/{s}", .{ inc, androidTriple(target).? }) });
        tc.addSystemIncludePath(.{ .cwd_relative = inc });
        tc.defineCMacro("_Nonnull", "");
        tc.defineCMacro("_Nullable", "");
        tc.defineCMacro("_Null_unspecified", "");
        // Bionic wants the API level, which the triple of translate-c lacks:
        // clang defines this macro from a versioned triple.
        tc.defineCMacro("__ANDROID_MIN_SDK_VERSION__", b.fmt("{d}", .{target.result.os.version_range.linux.android}));
    }
    if (sysroot) |root| tc.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ root, "usr/include" }) });
    return tc.createModule();
}

pub fn build(b: *std.Build) void {
    // This script looks at files that zig does not know about: the sibling
    // checkouts, the plugin manifests, and each file that
    // carries tests. So zig must run it each time and not keep its result.
    b.graph.poisonCache();

    const target = b.standardTargetOptions(.{});
    // Non-debug by default: the app chases 60 fps and a Debug core visibly
    // drops frames (and bakes/tessellates far slower). `-Doptimize=debug` for
    // development. (Same rationale + mechanism as tile57's build.zig — NOT
    // standardOptimizeOption, which would keep the no-flag default at Debug.)
    const optimize = b.option(std.builtin.Optimize, "optimize", "Prioritize performance, safety, or binary size") orelse .fast;

    // charttable draws the chart. It owns the style, the tile sources, the
    // tessellators and the GPU; src/ct/ drives it and the host keeps only what
    // is above the renderer (the library, picks, overlays, the plugin layer).
    // charttable picks its backend off the target: Metal on Apple, Vulkan
    // everywhere else (charttable src/gpu/gpu.zig). Nothing to select here —
    // the shells link the loader their platform uses.
    const is_apple = target.result.os.tag == .macos or target.result.os.tag == .ios;
    const is_linux = target.result.os.tag == .linux;
    // The wasm plugin host (src/plugin/). The WebAssembly engine of ztcl runs
    // the plugins: Zig code that interprets, so it builds for each target and
    // makes no executable pages, which iOS does not allow.
    // `engine-only` leaves the terminal of ztcl out, a download of 40 MB.
    const plugins = b.option(bool, "plugins", "Build the wasm plugin host (default: true)") orelse true;
    const wasm_engine: ?*std.Build.Module = if (plugins)
        b.dependency("ztcl", .{ .target = target, .optimize = optimize, .@"engine-only" = true }).module("wasm")
    else
        null;

    const build_opts = b.addOptions();
    build_opts.addOption(bool, "plugins", plugins);
    addChartStore(b, build_opts);
    const build_opts_mod = build_opts.createModule();

    // Android cross-compile (mirrors tile57's -Dandroid-ndk): the C deps need the
    // NDK sysroot's bionic + arch headers; the SDL backend also needs SDL3 headers
    // (SDL itself is linked by the android gradle/CMake build, not here).
    const android_ndk = b.option([]const u8, "android-ndk", "Android NDK root (for -Dtarget=*-linux-android)");
    const android_api = b.option(u32, "android-api", "Android API level (default 24)") orelse 24;
    const android_libc: ?std.Build.LazyPath = if (androidTriple(target)) |triple|
        (if (android_ndk) |ndk| androidLibcFile(b, ndk, triple, android_api) else null)
    else
        null;
    const is_android = androidTriple(target) != null;

    // The SDK root of an Xcode cross build. This script cannot read the
    // `--sysroot` flag of `zig build`, so the path comes in as an option too.
    // Pass both: `--sysroot` goes to each compile, and `-Dsysroot` gives this
    // script and the two engines the header and framework paths.
    const sysroot_opt = b.option([]const u8, "sysroot", "SDK root for an Xcode cross build, beside --sysroot");

    const dep_args = .{ .target = target, .optimize = optimize, .@"android-ndk" = android_ndk, .@"android-api" = android_api, .sysroot = sysroot_opt };
    const tile57_dep = b.lazyDependency("tile57", dep_args) orelse
        return; // fetch scheduled; the runner downloads it and re-runs build()

    // The engine archive rides a named lazy path, not dep.artifact() — tile57's
    // default install step has a CLI executable also named `tile57`, and its
    // macOS lib install is a repacked file, not an InstallArtifact. A plain
    // map probe (vs Dependency.namedLazyPath) so the pending-fetch pass of
    // tile57's OWN lazy portrayal-catalogue dependency returns null here
    // instead of panicking; the runner then fetches and re-runs.
    const tile57_lib = tile57_dep.builder.named_lazy_paths.get("libtile57_a") orelse return;
    const tile57_inc = tile57_dep.path("include");
    // Each commit of the engine has the version 0.0.0-dev. Its hash tells them
    // apart. A folder that `--fork` names has the hash of the package that it stands
    // for, and its code can be any, so it has a dot there.
    build_opts.addOption([]const u8, "engine", if (forkOf(b, tile57_dep, "tile57") == null) tile57_dep.builder.pkg_hash else ".");

    // System image codecs, handed to charttable.
    //
    // WebP is not a nicety here: elevation tiles are commonly served as WebP
    // (Open Waters' seascape DEM is), and without libwebp those tiles fetch
    // fine, fail to decode, and the hillshade and colour-relief layers built
    // from them simply never appear — with nothing said anywhere. libpng
    // likewise reads the PNG shapes charttable's own reader declines
    // (interlaced, 16-bit).
    //
    // Default ON, unlike charttable's own build, where they default off so an
    // embedder is never forced into a system dependency. Lookout HAS an
    // embedder — this repo's Apple app — and it would rather have the codecs
    // than a chart with a hole in it. `-Dwebp=false -Dlibpng=false` builds
    // without them on a host that has neither.
    const use_webp = b.option(bool, "webp", "Decode WebP tiles with libwebp") orelse true;
    const use_libpng = b.option(bool, "libpng", "Decode PNG with libpng") orelse true;

    // The renderer, as a Zig module: `@import("charttable")`. It carries its
    // own Metal shim and frameworks, so nothing here declares them.
    const charttable_args = .{
        .target = target,
        .optimize = optimize,
        .webp = use_webp,
        .libpng = use_libpng,
        // charttable finds the headers of the NDK through its sysroot.
        .sysroot = if (sysroot_opt == null and is_android and android_ndk != null) ndkSysroot(b, android_ndk.?) else sysroot_opt,
    };
    const charttable_dep = b.lazyDependency("charttable", charttable_args) orelse
        return; // fetch scheduled; the runner downloads it and re-runs build()
    _ = forkOf(b, charttable_dep, "charttable");
    const charttable_mod = charttable_dep.module("charttable");
    // The Vulkan headers charttable's backend imports. Its published package
    // omits its own vendor/ directory, so without the next line there is no
    // vulkan/vulkan.h unless the machine has one installed. vendor/vulkan/include
    // here holds the same headers, so a fresh clone builds with no Vulkan SDK. Linux alone needs them: Apple builds Metal, Windows builds D3D12,
    // and Android finds the headers in the NDK sysroot.
    const on_android = target.result.abi == .android or target.result.abi == .androideabi;
    if (is_linux and !on_android)
        charttable_mod.addIncludePath(b.path("vendor/vulkan/include"));

    // ---- the basemap bake ----
    // vendor/gshhg/coastline.geojson.gz -> vendor/gshhg/basemap.pmtiles, which
    // src/basemap.zig embeds. The archive is committed and this step is the
    // only thing that writes it, so an app build never compiles the tool.
    //
    // It CANNOT ride an ordinary build. The Apple targets pass --sysroot for
    // their cross compile, that flag reaches every compile in the invocation,
    // and a host tool built under a phone's SDK has no libc to link against.
    const basemap_step = b.step("basemap", "Bake vendor/gshhg/coastline.geojson.gz into basemap.pmtiles");
    if (b.lazyDependency("tile57", .{ .target = b.graph.host, .optimize = .fast })) |host_t57| {
        const bake_mod = b.createModule(.{
            .root_source_file = b.path("tools/basemap.zig"),
            .target = b.graph.host,
            .optimize = .fast,
            .link_libc = true,
        });
        bake_mod.addImport("tiles", host_t57.module("tiles"));
        const bake = b.addRunArtifact(b.addExecutable(.{ .name = "lookout-basemap", .root_module = bake_mod }));
        bake.addFileArg(b.path("vendor/gshhg/coastline.geojson.gz"));
        bake.addArg("vendor/gshhg/basemap.pmtiles");
        basemap_step.dependOn(&bake.step);
    }

    // The C declarations of the core, as Zig modules (see cModule).
    const c_ndk: ?[]const u8 = if (is_android) android_ndk else null;
    const engine_c = cModule(b, target, "engine_c",
        \\#include "tile57.h"
        \\#define STBI_NO_STDIO 1
        \\#include "stb_image.h"
        \\
    , &.{ tile57_inc, b.path("vendor/stb") }, c_ndk, sysroot_opt);
    const jni_c: ?*std.Build.Module = if (is_android)
        cModule(b, target, "jni_c", "#include <jni.h>\n#include <android/native_window_jni.h>\n", &.{}, c_ndk, sysroot_opt)
    else
        null;

    const Cfg = struct {
        b: *std.Build,
        engine_c: *std.Build.Module,
        wasm_engine: ?*std.Build.Module,
        jni_c: ?*std.Build.Module,
        tile57_inc: std.Build.LazyPath,
        tile57_lib: std.Build.LazyPath,
        charttable_mod: *std.Build.Module,
        android: bool,
        sysroot: ?[]const u8,
        build_opts_mod: *std.Build.Module,
        /// charttable leaves the Vulkan loader to its host, so every
        /// executable on a Vulkan target links it (the gradle
        /// shell does the same for its own).
        vk_loader: bool,
        /// `link_archives` adds the prebuilt archive of tile57: for an exe, and
        /// never for a static lib (see addObjectFile below).
        fn apply(self: @This(), mod: *std.Build.Module, link_archives: bool) void {
            const bb = self.b;
            mod.addImport("build_options", self.build_opts_mod); // the plugin-host switch
            mod.addImport("charttable", self.charttable_mod);
            mod.addImport("engine_c", self.engine_c);
            if (self.wasm_engine) |m| mod.addImport("wasm_engine", m);
            if (self.jni_c) |m| mod.addImport("jni_c", m);
            // The world coastline src/basemap.zig embeds. An anonymous import
            // rather than a path: @embedFile cannot reach outside the module's
            // own directory, and the archive sits in vendor/ beside the source
            // data it was baked from.
            mod.addAnonymousImport("basemap_pmtiles", .{
                .root_source_file = bb.path("vendor/gshhg/basemap.pmtiles"),
            });
            // The component list src/licenses.zig embeds, out in vendor/ for
            // the same reason as the basemap: @embedFile cannot reach outside
            // the module's own directory.
            mod.addAnonymousImport("licenses_json", .{
                .root_source_file = bb.path("vendor/licenses/licenses.json"),
            });
            // Its tests compare the commits with the pinned ones.
            mod.addAnonymousImport("core_zon", .{ .root_source_file = bb.path("build.zig.zon") });
            mod.addAnonymousImport("ztk_zon", .{ .root_source_file = bb.path("ztk/build.zig.zon") });
            if (self.android) {
                // Neutralise bionic's nullability keywords for OUR compile of
                // stb_image.c: `_Nonnull` on array params is an error ("cannot be
                // applied to non-pointer type 'unsigned short [3]'"). Defining them
                // empty drops the hints, which are annotations only. cModule does
                // the same for the parse of the headers.
                mod.addCMacro("_Nonnull", "");
                mod.addCMacro("_Nullable", "");
                mod.addCMacro("_Null_unspecified", "");
            }
            // Non-macOS Apple targets (-Dtarget=aarch64-ios[-simulator]) need
            // that SDK's libc AND framework headers (Metal/QuartzCore for the
            // shim): pass -Dsysroot; Zig only bundles macOS's.
            if (self.sysroot) |sysroot| {
                mod.addSystemIncludePath(.{ .cwd_relative = bb.pathJoin(&.{ sysroot, "usr/include" }) });
                // The linker puts --sysroot before this path, so the folder of the SDK is not in it.
                mod.addSystemFrameworkPath(.{ .cwd_relative = "/System/Library/Frameworks" });
            }
            mod.addIncludePath(self.tile57_inc);
            mod.addIncludePath(bb.path("vendor/stb"));
            // The chart's geometry and paint come from charttable, so the host
            // vendors no tessellator. stb stays for PNG decode.
            // -std=gnu99: under the newer clang default, Android's bionic
            // stdlib.h `_Nonnull`-on-array declarations error; gnu99 accepts them
            // (matches tile57's C flags). Harmless for stb elsewhere.
            mod.addCSourceFile(.{ .file = bb.path("vendor/stb/stb_image_impl.c"), .flags = &.{ "-std=gnu99", "-O2", "-fno-sanitize=undefined" } });
            // Zig leaves an archive out of a static lib and says nothing, so a
            // static lib asks for none: the shell links libtile57.a
            // from <prefix>/lib. Exes always link them.
            if (link_archives) mod.addObjectFile(self.tile57_lib);
            if (link_archives and self.vk_loader) mod.linkSystemLibrary("vulkan", .{});
        }
    };
    const cfg = Cfg{ .b = b, .engine_c = engine_c, .wasm_engine = wasm_engine, .jni_c = jni_c, .tile57_inc = tile57_inc, .tile57_lib = tile57_lib, .charttable_mod = charttable_mod, .android = is_android, .sysroot = sysroot_opt, .build_opts_mod = build_opts_mod, .vk_loader = is_android or is_linux };

    // A read's arena and its publishing helpers. Both the plugin shapes and
    // src/pick.zig hang off it, and a file belongs to one module, so it is a
    // module rather than an import by path.
    const owned_mod = b.createModule(.{
        .root_source_file = b.path("src/owned.zig"),
        .target = target,
        .optimize = optimize,
    });

    // What a shell reads about the plugins. host.zig and broker.zig import
    // nothing above src/plugin/, so the part that fills a read gets the shapes
    // as a module.
    const plugins_mod = b.createModule(.{
        .root_source_file = b.path("src/plugins.zig"),
        .target = target,
        .optimize = optimize,
    });
    plugins_mod.addImport("owned", owned_mod);

    // ---- the core: static library (C ABI in capi.zig -> include/lookout.h) ----
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/capi.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        // iOS: std.debug's stack-trace machinery references
        // _dyld_get_image_header_containing_address, which iOS' libdyld doesn't
        // export — strip so the panic path never pulls it in.
        .strip = target.result.os.tag == .ios,
    });
    lib_mod.addImport("plugins", plugins_mod);
    lib_mod.addImport("owned", owned_mod);
    cfg.apply(lib_mod, false);
    const lib = b.addLibrary(.{ .name = "lookout_marine", .linkage = .static, .root_module = lib_mod });
    if (android_libc) |libc| lib.setLibCFile(libc); // NDK sysroot for the C deps

    lib.installHeader(b.path("include/lookout.h"), "lookout.h");
    // lookout.h includes these three, so they install beside it.
    lib.installHeader(b.path("include/lookout-library.h"), "lookout-library.h");
    lib.installHeader(b.path("include/lookout-plugins.h"), "lookout-plugins.h");
    lib.installHeader(b.path("include/lookout-shell.h"), "lookout-shell.h");
    // tile57.h rides along (lookout.h includes it), so the app's header search
    // path is just <prefix>/include.
    lib.installHeader(tile57_dep.path("include/tile57.h"), "tile57.h");
    b.installArtifact(lib);
    // The engine archive lands next to liblookout_marine.a: the app links the
    // pair from one <prefix>/lib (after the ld64 loose-object repack).
    b.getInstallStep().dependOn(&b.addInstallLibFile(tile57_lib, "libtile57.a").step);
    // Archive + headers, no demo exe: what a native shell links, and all that's
    // buildable when the target's Vulkan loader isn't on this machine.
    const lib_step = b.step("lib", "Build the static core + headers only");
    lib_step.dependOn(&b.addInstallArtifact(lib, .{}).step);
    lib_step.dependOn(&b.addInstallLibFile(tile57_lib, "libtile57.a").step);
    // The app reads it before it links this core, see ztk/tools/fits.zig. The same line
    // is in ztk/build.zig. A source with no Git has no such file.
    var code: u8 = 0;
    if (b.runAllowFail(&.{ "git", "rev-parse", "HEAD:src" }, &code, .ignore)) |_| {
        const trees = b.addSystemCommand(&.{ "git", "rev-parse", "HEAD:src", "HEAD:include", "HEAD:build.zig", "HEAD:build.zig.zon" });
        trees.has_side_effects = true;
        const file = b.addInstallLibFile(trees.captureStdOut(.{}), "core.txt");
        lib_step.dependOn(&file.step);
        b.getInstallStep().dependOn(&file.step);
    } else |_| {}

    // ---- the demo executable + tests (host platforms only: an iOS cross-build
    // `-Dtarget=aarch64-ios` produces just the static libs for the app to link) ----
    const cross_only = target.result.os.tag == .ios or
        target.result.abi == .android or target.result.abi == .androideabi;
    if (cross_only) return;

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    cfg.apply(exe_mod, true);
    const exe = b.addExecutable(.{ .name = "lookout-marine-demo", .root_module = exe_mod });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    run.addPassthruArgs();
    b.step("run", "Run the lookout demo").dependOn(&run.step);

    // Tests and the harness set a variable of their own process.
    const environ_mod = b.createModule(.{
        .root_source_file = b.path("src/environ.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    // ---- the plugin replay harness ----
    // lookout-plugin-dev: the core opened offscreen with the plugin host
    // inside it, fed a recorded NMEA log over loopback. Only buildable where
    // the plugin host is, since it drives that host directly.
    const dev_step = b.step("plugin-dev", "Build the plugin replay harness (lookout-plugin-dev)");
    var dev_exe: ?*std.Build.Step.Compile = null;
    if (plugins) {
        const dev_mod = b.createModule(.{
            .root_source_file = b.path("src/plugin_dev_main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cfg.apply(dev_mod, true);
        dev_mod.addImport("environ", environ_mod);
        const dev = b.addExecutable(.{ .name = "lookout-plugin-dev", .root_module = dev_mod });
        dev_exe = dev;
        b.installArtifact(dev);
        dev_step.dependOn(&b.addInstallArtifact(dev, .{}).step);
    } else {
        dev_step.dependOn(&b.addFail("plugin-dev: the harness drives the wasm plugin host, so it cannot be built with -Dplugins=false.").step);
    }

    // ---- the bake, over a real archive ----
    // A raw S-57 cell is 300 KB of survey and the repository holds none, so
    // this bakes an exchange set the mariner already has, named by
    // $LOOKOUT_BAKE_ARCHIVE, and skips without it. A step of its own so that
    // `zig build test` on a machine with no archive still runs clean.
    const bake_host_mod = b.createModule(.{
        .root_source_file = b.path("test/bake_host.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const bake_core_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    bake_core_mod.addImport("plugins", plugins_mod);
    bake_core_mod.addImport("owned", owned_mod);
    cfg.apply(bake_core_mod, is_apple);
    bake_host_mod.addImport("lookout", bake_core_mod);
    // The cells travel with the test rather than by path: a test binary's
    // working directory is the build runner's business, and CI's is not the
    // repository root.
    for ([_][]const u8{ "US3CU1EF", "US4TE3W0", "US5OR2XF" }) |cell| {
        bake_host_mod.addAnonymousImport(b.fmt("cell_{s}", .{cell}), .{
            .root_source_file = b.path(b.fmt("test/cells/{s}.000", .{cell})),
        });
    }
    const bake_host_run = b.addRunArtifact(b.addTest(.{ .root_module = bake_host_mod }));
    b.step("bake-host", "Bake a few cells out of $LOOKOUT_BAKE_ARCHIVE").dependOn(&bake_host_run.step);

    // ---- unit tests ----
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addImport("plugins", plugins_mod);
    test_mod.addImport("owned", owned_mod);
    cfg.apply(test_mod, true);
    test_mod.addImport("environ", environ_mod);
    for ([_][]const u8{ "US3CU1EF", "US4TE3W0", "US5OR2XF" }) |cell| {
        test_mod.addAnonymousImport(b.fmt("cell_{s}", .{cell}), .{
            .root_source_file = b.path(b.fmt("test/cells/{s}.000", .{cell})),
        });
    }
    const tests = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);

    // The day run exits nonzero when its chart is missing, before it opens
    // anything.
    if (dev_exe) |dev| {
        const missing = b.addRunArtifact(dev);
        missing.addArgs(&.{ "--chart", "test/no-such-chart.pmtiles" });
        missing.expectStdErrEqual("lookout-plugin-dev: no chart at test/no-such-chart.pmtiles\n");
        missing.expectExitCode(2);
        test_step.dependOn(&missing.step);
    }

    // ---- plugin-layer unit tests ----
    // Each file rooted the way its own `zig test <file>` roots it, so what the
    // phase gate runs and what an agent runs by hand are the same compilation.
    // These do not need tile57 or a GPU, so they skip cfg.apply.
    const pure_test_roots = [_][]const u8{
        "src/owned.zig",
        "src/shell/format.zig",
        "src/shell/depth.zig",
        "src/shell/palette.zig",
        "src/shell/coastline.zig",
        "src/shell/bake.zig",
        "src/shell/frame.zig",
        "src/shell/extent.zig",
        "src/settings.zig",
        "src/clock.zig",
        "src/background.zig",
        "src/diskroom.zig",
        "src/filewatch.zig",
        "src/cachedir.zig",
        "src/chartsets.zig",
        "src/plugins.zig",
        "src/plugin/setclock.zig",
        "src/plugin/store.zig",
        "src/plugin/stack.zig",
        "src/plugin/aisstore.zig",
        "src/overlay.zig",
        "src/markers.zig",
        "src/waiting.zig",
        "src/undrawn.zig",
        "src/chartlinks.zig",
        "src/noaa.zig",
        "src/chartstore.zig",
        "src/wake.zig",
        "src/noaajob.zig",
        "src/encunpack.zig",
        "src/trash.zig",
        "src/httpgather.zig",
        "src/library.zig",
        "src/png.zig",
        "src/firstrun.zig",
        "src/jni_rows.zig",
        "src/plugin_dev_replay.zig",
        "src/environ.zig",
        // The generator's round trip re-parses the log it writes and runs the
        // ais plugin's own solver over it, so the scenario the harness replays
        // is checked by the gate here rather than only by eye in the harness.
        // It reaches parser.zig and cpa.zig through the tools/ symlinks, which
        // is why their tests appear twice in the summary.
        "tools/nmea_gen.zig",
    };
    // And each file of a plugin that carries tests, so a new plugin is tested
    // with no line here. No path that a test reaches has a wasm builtin, and the
    // host imports resolve to the seam at the bottom of plugins/common/lk.zig.
    const test_roots = std.mem.concat(b.allocator, []const u8, &.{ &pure_test_roots, pluginTestFiles(b) }) catch @panic("OOM");
    for (test_roots) |path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
            .link_libc = true, // the stores' and overlay's lock is os_unfair_lock
        });
        // A plugin file that declares its settings imports lk2 for the types
        // and the schema generator. Nothing a test reaches calls a host
        // import, so the same file compiles for the host and for wasm.
        mod.addImport("lk2", b.createModule(.{
            .root_source_file = b.path("plugins/common/lk2.zig"),
            .target = target,
            .optimize = optimize,
        }));
        // overlay.zig and markers.zig do their geometry in the renderer's
        // world space, so they take its camera. Cheap for the roots that do
        // not: an unimported module is not analysed.
        mod.addImport("charttable", cfg.charttable_mod);
        // src/plugins.zig hangs its shapes off the read arena; cheap for the
        // roots that do not, because an unimported module is not analysed.
        mod.addImport("owned", owned_mod);
        if (cfg.vk_loader) mod.linkSystemLibrary("vulkan", .{});
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    // ---- the wasm plugins ----
    // wasm32-freestanding, no WASI: what every plugin is built as. Exports
    // only — no _start — and rdynamic so the linker keeps them. Each plugin
    // lands in zig-out/plugins as `<id>.wasm` beside `<id>.manifest.json`,
    // which is the pair src/plugin/host.zig loads.
    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const lk_mod = b.createModule(.{
        .root_source_file = b.path("plugins/common/lk.zig"),
        .target = wasm_target,
        .optimize = .small,
    });
    // lk v2: the simple surface. It roots its own copy of lk.zig as the raw
    // shim below it, so a plugin imports one or the other and never both.
    const lk2_mod = b.createModule(.{
        .root_source_file = b.path("plugins/common/lk2.zig"),
        .target = wasm_target,
        .optimize = .small,
    });
    const plugins_step = b.step("plugins", "Build the wasm plugins into zig-out/plugins, and a .lkplug of each that Lookout does not ship into zig-out/packages");
    // The tool that checks a manifest and writes the package. It runs on this
    // machine, whatever the target is. It is installed too, for a plugin that
    // lives in a repository of its own.
    const pack = b.addExecutable(.{ .name = "lookout-plugin-pack", .root_module = b.createModule(.{
        .root_source_file = b.path("src/plugin_pack_main.zig"),
        .target = b.graph.host,
        .optimize = .debug,
        .link_libc = true,
    }) });
    plugins_step.dependOn(&b.addInstallArtifact(pack, .{}).step);
    // The first two files of a new plugin. Its module is the one of windline.
    const new_mod = b.createModule(.{
        .root_source_file = b.path("src/plugin_new_main.zig"),
        .target = b.graph.host,
        .optimize = .debug,
        .link_libc = true,
    });
    new_mod.addAnonymousImport("example", .{ .root_source_file = b.path("plugins/windline/main.zig") });
    const new_plugin = b.addRunArtifact(b.addExecutable(.{ .name = "lookout-plugin-new", .root_module = new_mod }));
    new_plugin.has_side_effects = true;
    new_plugin.setCwd(b.path("."));
    new_plugin.addPassthruArgs();
    b.step("new-plugin", "Write a new plugin: -- org.example.downwind \"Downwind line\"").dependOn(&new_plugin.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = new_mod })).step);
    // The shipped set: the plugins the app carries inside itself, which are
    // ours by id. Everything under org.example.* is a demo or a documentation
    // example and is never bundled.
    const shipped_prefix = "org.beetlebug.";
    // `echo` is BUILT but not installed: it is the host tests' fixture, not a
    // plugin anybody runs. Installed beside the four real ones it would be
    // loaded by the harness and draw its own symbol over own ship. The other
    // four are PROTOTYPE.md's.
    var echo_wasm: ?std.Build.LazyPath = null;
    // The nmea0183 module is installed like the other three AND handed to the
    // multi-connection test below.
    var nmea_wasm: ?std.Build.LazyPath = null;
    // The signalk module is installed like the others AND handed to the
    // Signal K host test below.
    var signalk_wasm: ?std.Build.LazyPath = null;
    // The ais module is installed like the others AND handed to the
    // multi-connection test below, which drives an AIS name from the wire to
    // the row the targets dialog shows.
    var ais_wasm: ?std.Build.LazyPath = null;
    // The ownship module is installed like the others AND handed to the test of
    // the instruments below, which reads the hull that it draws.
    var ownship_wasm: ?std.Build.LazyPath = null;
    // The windline module is the install test's payload: the walkthrough's
    // downwind plugin under the id its package carries.
    var windline_wasm: ?std.Build.LazyPath = null;
    for (pluginDirs(b)) |name| {
        const main_rel = b.fmt("plugins/{s}/main.zig", .{name});
        const mod = b.createModule(.{
            .root_source_file = b.path(main_rel),
            .target = wasm_target,
            .optimize = .small,
        });
        mod.addImport("lk", lk_mod);
        mod.addImport("lk2", lk2_mod);
        const wasm_exe = b.addExecutable(.{ .name = name, .root_module = mod });
        wasm_exe.entry = .disabled;
        wasm_exe.rdynamic = true;

        if (std.mem.eql(u8, name, "echo")) {
            echo_wasm = wasm_exe.getEmittedBin();
            continue;
        }
        // `windline` is BUILT but not installed, for the same reason as echo:
        // it is the documentation's worked example, and beside the five real
        // ones the harness would load it and draw a second line off own ship.
        // Building it keeps the recipes compiling — and hands the install test
        // below its module, which it packs as the doc's org.example.downwind.
        if (std.mem.eql(u8, name, "windline")) {
            windline_wasm = wasm_exe.getEmittedBin();
            continue;
        }
        // `canvasdemo` installs into its own zig-out/plugins-canvas so the
        // standard harness bar stays what it was; a canvas run copies the
        // pair in beside the real plugins deliberately.
        if (std.mem.eql(u8, name, "canvasdemo")) {
            const cid = manifestId(b, name);
            plugins_step.dependOn(&b.addInstallFileWithDir(
                wasm_exe.getEmittedBin(),
                .{ .custom = "plugins-canvas" },
                b.fmt("{s}.wasm", .{cid}),
            ).step);
            plugins_step.dependOn(&b.addInstallFileWithDir(
                b.path("plugins/canvasdemo/manifest.json"),
                .{ .custom = "plugins-canvas" },
                b.fmt("{s}.manifest.json", .{cid}),
            ).step);
            continue;
        }
        if (std.mem.eql(u8, name, "nmea0183")) nmea_wasm = wasm_exe.getEmittedBin();
        if (std.mem.eql(u8, name, "signalk")) signalk_wasm = wasm_exe.getEmittedBin();
        if (std.mem.eql(u8, name, "ownship")) ownship_wasm = wasm_exe.getEmittedBin();
        if (std.mem.eql(u8, name, "ais")) ais_wasm = wasm_exe.getEmittedBin();

        const id = manifestId(b, name);
        const manifest_rel = b.fmt("plugins/{s}/manifest.json", .{name});
        // Two destinations out of one build.
        //
        //   zig-out/plugins is the WORKING set: what LOOKOUT_PLUGINS points at
        //   for the harness and the dev runs, and where a developer drops
        //   extra pairs beside these.
        //
        //   zig-out/plugins-bundled holds the shipped set and nothing else, so
        //   a shell's copy step takes a whole directory and gets exactly what
        //   the product ships, whatever else is lying in the working set.
        const shipped = std.mem.startsWith(u8, id, shipped_prefix);
        // The package, and with it the check of the manifest: a manifest that
        // Lookout refuses fails this build with the reason. Lookout installs no
        // second copy of a plugin that it ships, so that one is only checked.
        var checked: ?*std.Build.Step = null;
        if (haveFile(b, manifest_rel)) {
            const packed_it = b.addRunArtifact(pack);
            packed_it.addFileArg(b.path(manifest_rel));
            packed_it.addFileArg(wasm_exe.getEmittedBin());
            const package = packed_it.addOutputFileArg(b.fmt("{s}.lkplug", .{id}));
            plugins_step.dependOn(&packed_it.step);
            checked = &packed_it.step;
            if (!shipped) plugins_step.dependOn(&b.addInstallFileWithDir(
                package,
                .{ .custom = "packages" },
                b.fmt("{s}.lkplug", .{id}),
            ).step);
        }
        const dests: []const []const u8 = if (shipped)
            &.{ "plugins", "plugins-bundled" }
        else
            &.{"plugins"};
        for (dests) |dest| {
            plugins_step.dependOn(&b.addInstallFileWithDir(
                wasm_exe.getEmittedBin(),
                .{ .custom = dest },
                b.fmt("{s}.wasm", .{id}),
            ).step);
            // A manifest that was refused does not replace the good one.
            if (checked) |good| {
                const install = b.addInstallFileWithDir(b.path(manifest_rel), .{ .custom = dest }, b.fmt("{s}.manifest.json", .{id}));
                install.step.dependOn(good);
                plugins_step.dependOn(&install.step);
            }
        }
    }

    // ---- one command from a plugin to a picture of it ----
    // The plugins of this build, a simulated boat with wind and traffic, and
    // a chart of its harbor. What the caller gives comes last, so it wins.
    const try_step = b.step("try-plugin", "Run your plugin over a chart of Annapolis, or -- --chart CHART");
    if (dev_exe) |dev| {
        const gen = b.addRunArtifact(b.addExecutable(.{ .name = "nmea_gen", .root_module = b.createModule(.{
            .root_source_file = b.path("tools/nmea_gen.zig"),
            .target = b.graph.host,
            .optimize = .debug,
            .link_libc = true,
        }) }));
        const log = gen.addOutputFileArg("annapolis.nmea");
        const go = b.addRunArtifact(dev);
        go.has_side_effects = true;
        go.step.dependOn(plugins_step);
        go.addArg("--plugins");
        go.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "plugins" } });
        go.addArg("--replay");
        go.addFileArg(log);
        go.addArgs(&.{ "--rate", "20", "--until", "60", "--print", "status", "--png", "try-plugin.png" });
        // The chart of Annapolis comes with the package of tile57.
        go.addArg("--sample");
        go.addFileArg(tile57_dep.path("bindings/go/testdata/US5MD1MC.000"));
        go.addPassthruArgs();
        try_step.dependOn(&go.step);
    } else try_step.dependOn(dev_step);

    // ---- wasm plugin host smoke tests ----
    // A module built for the plugin ABI is loaded by the real embedding and
    // driven through its exports: verification-bar item 4, and the guard that
    // keeps the wiring of the engine honest.
    if (plugins) {
        const smoke_plugin_mod = b.createModule(.{
            .root_source_file = b.path("test/smoke_plugin.zig"),
            .target = wasm_target,
            .optimize = .small,
        });
        const smoke_plugin = b.addExecutable(.{ .name = "smoke_plugin", .root_module = smoke_plugin_mod });
        smoke_plugin.entry = .disabled;
        smoke_plugin.rdynamic = true;

        // The wrapper alone: the smoke test needs the runtime, not the chart
        // engine, so it skips cfg.apply and its Metal/tile57 baggage.
        const wasm_mod = b.createModule(.{
            .root_source_file = b.path("src/plugin/wasm.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        wasm_mod.addImport("wasm_engine", wasm_engine.?);

        const smoke_mod = b.createModule(.{
            .root_source_file = b.path("test/wasm_smoke.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        smoke_mod.addImport("wasm", wasm_mod);
        smoke_mod.addAnonymousImport("smoke_plugin_wasm", .{ .root_source_file = smoke_plugin.getEmittedBin() });

        const smoke_run = b.addRunArtifact(b.addTest(.{ .root_module = smoke_mod }));
        b.step("wasm-smoke", "Run the smoke test of the plugin runtime").dependOn(&smoke_run.step);
        test_step.dependOn(&smoke_run.step);

        // host.zig and broker.zig import nothing above src/plugin/, so they
        // build as their own module — which is what lets the tests below use
        // them without the chart core. Rooting at host.zig picks up broker's
        // and the stores' tests too.
        const host_mod = b.createModule(.{
            .root_source_file = b.path("src/plugin/host.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        host_mod.addImport("plugins", plugins_mod);
        host_mod.addImport("owned", owned_mod);
        host_mod.addImport("wasm_engine", wasm_engine.?);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = host_mod })).step);

        // The plugins with no window and no chart, for many boats on one
        // computer: ztk/test/sim. Not part of an install.
        const deck_mod = b.createModule(.{
            .root_source_file = b.path("test/deck.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        deck_mod.addImport("host", host_mod);
        const deck = b.addExecutable(.{ .name = "lookout-deck", .root_module = deck_mod });
        b.step("deck", "Build Lookout with no window, for ztk/test/sim").dependOn(&b.addInstallArtifact(deck, .{}).step);

        // The whole plugin layer end to end: manifests, grants, the broker's
        // natives, the event loop and the overlay store, driven by the echo
        // plugin. The overlay store rides in as its own module and is wired to
        // the broker through OverlaySink.
        if (echo_wasm) |bin| {
            const ov_mod = b.createModule(.{
                .root_source_file = b.path("src/overlay.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            // The store builds its geometry in the renderer's world space, so
            // it takes the renderer's camera even in a host test that never
            // draws anything.
            ov_mod.addImport("charttable", cfg.charttable_mod);
            if (cfg.vk_loader) ov_mod.linkSystemLibrary("vulkan", .{});

            const host_smoke_mod = b.createModule(.{
                .root_source_file = b.path("test/host_smoke.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            host_smoke_mod.addImport("plugins", plugins_mod);
            host_smoke_mod.addImport("owned", owned_mod);
            host_smoke_mod.addImport("host", host_mod);
            host_smoke_mod.addImport("overlay", ov_mod);
            host_smoke_mod.addAnonymousImport("echo_plugin_wasm", .{ .root_source_file = bin });
            host_smoke_mod.addAnonymousImport("echo_manifest", .{ .root_source_file = b.path("plugins/echo/manifest.json") });
            // The manifests the app ships, so the test can prove the real
            // parser accepts them. A schema the parser refuses is a plugin
            // that silently does not load.
            host_smoke_mod.addAnonymousImport("nmea_manifest", .{ .root_source_file = b.path("plugins/nmea0183/manifest.json") });
            host_smoke_mod.addAnonymousImport("ais_manifest", .{ .root_source_file = b.path("plugins/ais/manifest.json") });

            const host_smoke_run = b.addRunArtifact(b.addTest(.{ .root_module = host_smoke_mod }));
            b.step("host-smoke", "Run the plugin host + broker end-to-end test").dependOn(&host_smoke_run.step);
            test_step.dependOn(&host_smoke_run.step);

            // Several connections at once: the real nmea0183 module against two
            // loopback gateways. It needs the plugin's own .wasm, which is
            // built above for installation; the LazyPath is captured there.
            // The ais module comes too: the second test in that file carries an
            // AIS name off the wire all the way to the row the targets dialog
            // shows, which takes both plugins running together.
            if (nmea_wasm) |nbin| {
                if (ais_wasm) |abin| {
                    const nmea_mod = b.createModule(.{
                        .root_source_file = b.path("test/nmea_multi.zig"),
                        .target = target,
                        .optimize = optimize,
                        .link_libc = true,
                    });
                    nmea_mod.addImport("plugins", plugins_mod);
                    nmea_mod.addImport("owned", owned_mod);
                    nmea_mod.addImport("host", host_mod);
                    nmea_mod.addAnonymousImport("nmea_plugin_wasm", .{ .root_source_file = nbin });
                    nmea_mod.addAnonymousImport("nmea_manifest", .{ .root_source_file = b.path("plugins/nmea0183/manifest.json") });
                    nmea_mod.addAnonymousImport("ais_plugin_wasm", .{ .root_source_file = abin });
                    nmea_mod.addAnonymousImport("ais_manifest", .{ .root_source_file = b.path("plugins/ais/manifest.json") });
                    const nmea_run = b.addRunArtifact(b.addTest(.{ .root_module = nmea_mod }));
                    b.step("nmea-multi", "Run the multi-connection nmea0183 test").dependOn(&nmea_run.step);
                    test_step.dependOn(&nmea_run.step);
                }

                // The Signal K plugin against a loopback delta stream, and
                // beside the nmea0183 plugin so the store's election between
                // two sources of one path is exercised end to end.
                if (signalk_wasm) |sbin| {
                    const sk_mod = b.createModule(.{
                        .root_source_file = b.path("test/signalk_host.zig"),
                        .target = target,
                        .optimize = optimize,
                        .link_libc = true,
                    });
                    sk_mod.addImport("plugins", plugins_mod);
                    sk_mod.addImport("owned", owned_mod);
                    sk_mod.addImport("host", host_mod);
                    sk_mod.addAnonymousImport("signalk_plugin_wasm", .{ .root_source_file = sbin });
                    sk_mod.addAnonymousImport("signalk_manifest", .{ .root_source_file = b.path("plugins/signalk/manifest.json") });
                    sk_mod.addAnonymousImport("nmea_plugin_wasm", .{ .root_source_file = nbin });
                    sk_mod.addAnonymousImport("nmea_manifest", .{ .root_source_file = b.path("plugins/nmea0183/manifest.json") });
                    sk_mod.addAnonymousImport("signalk_deltas", .{ .root_source_file = b.path("test/signalk.deltas") });
                    const sk_run = b.addRunArtifact(b.addTest(.{ .root_module = sk_mod }));
                    b.step("signalk-host", "Run the Signal K stream + arbitration test").dependOn(&sk_run.step);
                    test_step.dependOn(&sk_run.step);
                }
            }

            // The instruments of one boat behind one row, from the bytes on a
            // socket to the hull in the overlay store.
            if (nmea_wasm != null and signalk_wasm != null and ownship_wasm != null) {
                const inst_mod = b.createModule(.{
                    .root_source_file = b.path("test/instruments_host.zig"),
                    .target = target,
                    .optimize = optimize,
                    .link_libc = true,
                });
                inst_mod.addImport("plugins", plugins_mod);
                inst_mod.addImport("owned", owned_mod);
                inst_mod.addImport("host", host_mod);
                inst_mod.addImport("overlay", ov_mod);
                inst_mod.addAnonymousImport("nmea_plugin_wasm", .{ .root_source_file = nmea_wasm.? });
                inst_mod.addAnonymousImport("nmea_manifest", .{ .root_source_file = b.path("plugins/nmea0183/manifest.json") });
                inst_mod.addAnonymousImport("signalk_plugin_wasm", .{ .root_source_file = signalk_wasm.? });
                inst_mod.addAnonymousImport("signalk_manifest", .{ .root_source_file = b.path("plugins/signalk/manifest.json") });
                inst_mod.addAnonymousImport("ownship_plugin_wasm", .{ .root_source_file = ownship_wasm.? });
                inst_mod.addAnonymousImport("ownship_manifest", .{ .root_source_file = b.path("plugins/ownship/manifest.json") });
                const inst_run = b.addRunArtifact(b.addTest(.{ .root_module = inst_mod }));
                b.step("instruments-host", "Run the test of two receivers and a magnetic compass").dependOn(&inst_run.step);
                test_step.dependOn(&inst_run.step);
            }

            // The ais module's collision alarm on the data path: the real
            // stores driven by hand, no gateway and no sockets. The overlay
            // store comes too, to prove what did and did not reach the chart.
            if (ais_wasm) |abin| {
                const alarm_mod = b.createModule(.{
                    .root_source_file = b.path("test/ais_alarm.zig"),
                    .target = target,
                    .optimize = optimize,
                    .link_libc = true,
                });
                alarm_mod.addImport("plugins", plugins_mod);
                alarm_mod.addImport("owned", owned_mod);
                alarm_mod.addImport("host", host_mod);
                alarm_mod.addImport("overlay", ov_mod);
                alarm_mod.addAnonymousImport("ais_plugin_wasm", .{ .root_source_file = abin });
                alarm_mod.addAnonymousImport("ais_manifest", .{ .root_source_file = b.path("plugins/ais/manifest.json") });
                const alarm_run = b.addRunArtifact(b.addTest(.{ .root_module = alarm_mod }));
                b.step("ais-alarm", "Run the AIS collision alarm data-path test").dependOn(&alarm_run.step);
                test_step.dependOn(&alarm_run.step);
            }

            // The install path end to end: a .lkplug packed in-test around the
            // windline module (the docs' downwind example), refused packages,
            // hot install, live grant revocation, grants.json persistence and
            // uninstall taking the directory and the overlay with it.
            if (windline_wasm) |wbin| {
                const install_mod = b.createModule(.{
                    .root_source_file = b.path("test/install_host.zig"),
                    .target = target,
                    .optimize = optimize,
                    .link_libc = true,
                });
                install_mod.addImport("plugins", plugins_mod);
                install_mod.addImport("owned", owned_mod);
                install_mod.addImport("host", host_mod);
                install_mod.addImport("environ", environ_mod);
                install_mod.addImport("overlay", ov_mod);
                install_mod.addAnonymousImport("windline_plugin_wasm", .{ .root_source_file = wbin });
                const install_run = b.addRunArtifact(b.addTest(.{ .root_module = install_mod }));
                b.step("install-host", "Run the plugin install + consent test").dependOn(&install_run.step);
                test_step.dependOn(&install_run.step);
            }

            // Time isolation: echo beside a plugin that stops answering. Like
            // echo, the spinner is BUILT and never installed — it is a fixture
            // for this test, not something `zig build plugins` should emit.
            const spin_mod = b.createModule(.{
                .root_source_file = b.path("test/spin_plugin.zig"),
                .target = wasm_target,
                .optimize = .small,
            });
            spin_mod.addImport("lk", lk_mod);
            const spin_plugin = b.addExecutable(.{ .name = "spin_plugin", .root_module = spin_mod });
            spin_plugin.entry = .disabled;
            spin_plugin.rdynamic = true;

            const isolation_mod = b.createModule(.{
                .root_source_file = b.path("test/host_isolation.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            isolation_mod.addImport("plugins", plugins_mod);
            isolation_mod.addImport("owned", owned_mod);
            isolation_mod.addImport("host", host_mod);
            isolation_mod.addImport("overlay", ov_mod);
            isolation_mod.addAnonymousImport("echo_plugin_wasm", .{ .root_source_file = bin });
            isolation_mod.addAnonymousImport("echo_manifest", .{ .root_source_file = b.path("plugins/echo/manifest.json") });
            isolation_mod.addAnonymousImport("spin_plugin_wasm", .{ .root_source_file = spin_plugin.getEmittedBin() });

            const isolation_run = b.addRunArtifact(b.addTest(.{ .root_module = isolation_mod }));
            b.step("host-isolation", "Run the per-plugin thread + watchdog test").dependOn(&isolation_run.step);
            test_step.dependOn(&isolation_run.step);

            // Faults, restarts and load precedence: echo beside a plugin that
            // traps on cue, in lk_event and in lk_start. Built and never
            // installed, like echo and the spinner.
            const trap_mod = b.createModule(.{
                .root_source_file = b.path("test/trap_plugin.zig"),
                .target = wasm_target,
                .optimize = .small,
            });
            trap_mod.addImport("lk", lk_mod);
            const trap_plugin = b.addExecutable(.{ .name = "trap_plugin", .root_module = trap_mod });
            trap_plugin.entry = .disabled;
            trap_plugin.rdynamic = true;

            const restart_mod = b.createModule(.{
                .root_source_file = b.path("test/host_restart.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            restart_mod.addImport("plugins", plugins_mod);
            restart_mod.addImport("owned", owned_mod);
            restart_mod.addImport("host", host_mod);
            restart_mod.addImport("environ", environ_mod);
            restart_mod.addImport("overlay", ov_mod);
            restart_mod.addAnonymousImport("echo_plugin_wasm", .{ .root_source_file = bin });
            restart_mod.addAnonymousImport("echo_manifest", .{ .root_source_file = b.path("plugins/echo/manifest.json") });
            restart_mod.addAnonymousImport("trap_plugin_wasm", .{ .root_source_file = trap_plugin.getEmittedBin() });

            const restart_run = b.addRunArtifact(b.addTest(.{ .root_module = restart_mod }));
            b.step("host-restart", "Run the plugin fault, restart and load-precedence test").dependOn(&restart_run.step);
            test_step.dependOn(&restart_run.step);
        }
    }

    // Every other test-bearing .zig, and the compilation that analyses it.
    // These are not roots of their own: each rides into a compilation rooted
    // somewhere else, so listing it here is the claim that it is analysed
    // there. checkTestCoverage fails the test step for a test-bearing file on
    // neither list.
    const reached_test_files = [_][]const u8{
        // A program of its own, with its test, beside the step new-plugin.
        "src/plugin_new_main.zig",
        // The test module's root, and the core files it reaches. pick and the
        // renderer layer are reached only through root.zig's `test` block.
        "src/root.zig",
        "src/licenses.zig",
        "src/sourcelist.zig",
        "src/pick.zig",
        // Pictures of charts open a second handle, so they cannot be a root.
        "src/pictures.zig",
        "src/shell/glide.zig",
        "src/shell/ahead.zig",
        // The bake job @cImports tile57, so it cannot be a root of its own:
        // only a compilation with the engine's include path analyses it.
        "src/bakejob.zig",
        "src/zips.zig",
        "src/ct/host.zig",
        "src/ct/style.zig",
        "src/ct/tiles.zig",
        "src/ct/signs.zig",
        "src/ct/symbol.zig",
        "src/ct/provided.zig",
        "src/ct/raster.zig",
        // The host test module's root, and the plugin layer under it. The
        // host's and the broker's parts are reached through the comptime block
        // in host.zig and broker.zig.
        "src/plugin/host.zig",
        "src/plugin/broker.zig",
        "src/plugin/guest.zig",
        "src/plugin/net.zig",
        "src/plugin/webio.zig",
        "src/plugin/host/install.zig",
        "src/plugin/host/manifest.zig",
        "src/plugin/host/settings_json.zig",
        "src/plugin/host/read.zig",
        "src/plugin/broker/alerts.zig",
        "src/plugin/broker/budgets.zig",
        "src/plugin/broker/caps.zig",
        "src/plugin/broker/fix.zig",
        "src/plugin/broker/shallow.zig",
        "src/lookahead.zig",
        "src/plugin/broker/http.zig",
        "src/plugin/broker/natives.zig",
        "src/plugin/broker/queue.zig",
        "src/plugin/broker/registry_json.zig",
        "src/plugin/broker/sockets.zig",
        "src/plugin/broker/storage.zig",
        "src/plugin/broker/tables.zig",
        "src/plugin/broker/ws.zig",
        // One module each, rooted by the host test steps. They need the plugin host, so
        // with -Dplugins=false none of them is built and none of their tests
        // runs.
        "test/wasm_smoke.zig",
        "test/host_smoke.zig",
        "test/nmea_multi.zig",
        "test/signalk_host.zig",
        "test/install_host.zig",
        "test/host_isolation.zig",
        "test/host_restart.zig",
        "test/ais_alarm.zig",
        "test/instruments_host.zig",
        // Rooted by the bake-host step. It needs an exchange set, so it skips
        // without $LOOKOUT_BAKE_ARCHIVE rather than running as part of `test`.
        "test/bake_host.zig",
    };
    checkTestCoverage(b, test_step, test_roots, &reached_test_files);
}

/// The store of charts of this build. With none of these options the charts come from
/// NOAA. Only here can the address and the root key come in: no setting, no plugin, and no
/// file on the device names them.
fn addChartStore(b: *std.Build, to: *std.Build.Step.Options) void {
    const base = b.option([]const u8, "chart-store", "The address of a store of charts, such as https://charts.example (default: NOAA)");
    const root = b.option([]const u8, "chart-store-root", "The public root key of that store: 64 letters 0-9 and a-f");
    const from = b.option([]const u8, "chart-store-from", "The oldest list this build takes: EPOCH.VERSION") orelse "0.0";
    const is_test = b.option(bool, "chart-store-test", "The root key is for tests. The app says so, and is no release") orelse false;
    var key: [32]u8 = @splat(0);
    var epoch: u32 = 0;
    var version: u64 = 0;
    if ((base == null) != (root == null)) std.process.fatal("-Dchart-store and -Dchart-store-root belong together", .{});
    if (base) |url| {
        if (std.mem.endsWith(u8, url, "/")) std.process.fatal("-Dchart-store ends with no /", .{});
        // Only a test talks to a store with no TLS.
        if (!std.mem.startsWith(u8, url, "https://") and !(is_test and std.mem.startsWith(u8, url, "http://"))) std.process.fatal("-Dchart-store begins with https://", .{});
        if (root.?.len != 64) std.process.fatal("-Dchart-store-root has 64 letters", .{});
        _ = std.fmt.hexToBytes(&key, root.?) catch std.process.fatal("-Dchart-store-root has the letters 0-9 and a-f", .{});
        var it = std.mem.splitScalar(u8, from, '.');
        epoch = std.fmt.parseInt(u32, it.first(), 10) catch std.process.fatal("-Dchart-store-from is EPOCH.VERSION", .{});
        version = std.fmt.parseInt(u64, it.rest(), 10) catch std.process.fatal("-Dchart-store-from is EPOCH.VERSION", .{});
    }
    to.addOption([]const u8, "chart_store", base orelse "");
    to.addOption([]const u8, "chart_store_root", b.dupe(&key));
    to.addOption(u32, "chart_store_epoch", epoch);
    to.addOption(u64, "chart_store_version", version);
    to.addOption(bool, "chart_store_test", is_test);
}

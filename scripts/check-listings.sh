#!/bin/sh
# Compiles each Zig listing of the plugin pages against the SDK, as a plugin.
#   scripts/check-listings.sh        in the root of the repository, 20 seconds
#
# A listing that is a whole plugin compiles as it stands. A listing that shows a
# part gets the lines around it from the table below. Its name is the page and
# the number of the listing on that page, such as recipes-05. A new listing with
# a part fails until the table has a line for it.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
pages=$root/docs/docs/developer-guide/plugins
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cd "$work"
for page in $(cd "$pages" && find . -name '*.md' | sed 's|^\./||; s|\.md$||'); do
    name=$(echo "$page" | tr / _)
    awk -v b="$name" '/^```zig/{n++;f=1;file=sprintf("%s-%02d.body",b,n);print "// line " NR > file;next}/^```/{f=0}f{print > file}' "$pages/$page.md"
done

# What a listing does not say itself.
for x in *.body; do
    {
        grep -qE 'const std = @import|^//!' "$x" || echo 'const std = @import("std");'
        grep -q '@import("lk2")' "$x" || echo 'const lk = @import("lk2");'
        grep -q 'lk.plugin(@This' "$x" || echo 'comptime { lk.plugin(@This()); }'
        cat "$x"
    } > "${x%.body}.zig"
done

H='const std = @import("std");
const lk = @import("lk2");
comptime { lk.plugin(@This()); }'
# top NAME LINES...: the lines stand before the listing.
top() { n=$1; shift; { echo "$H"; printf '%s\n' "$@"; cat "$n.body"; } > "$n.zig"; }
# infn NAME FUNCTION LINES...: the same, and the listing is the body of FUNCTION.
infn() { n=$1; sig=$2; shift 2; { echo "$H"; printf '%s\n' "$@"; echo "$sig {"; cat "$n.body"; echo "}"; } > "$n.zig"; }

IN='pub const inputs = struct { pub const boat = lk.subscribePosition("navigation.position", .{}); pub const twd = lk.subscribeNumber("environment.wind.directionTrue", .{ .label = "wind" }); pub const depth = lk.subscribeNumber("environment.depth.belowTransducer", .{ .optional = true }); pub const traffic = lk.subscribeAis(.{}); };'
C='var cv = c.canvas("x", .{ .at = inputs.boat.get(), .anchor = .ownship, .space = .points }); defer cv.done();'
top recipes-05 "$IN"; top recipes-07 "$IN"
top recipes-09 'const Fix = struct { lat: f64, lon: f64, sog_mps: f64 }; fn parse(_: []const u8) ?Fix { return .{ .lat = 1, .lon = 2, .sog_mps = 3 }; }'
CN='pub const Connections = lk.connections(.{ .key = "k", .group = "g", .Extra = struct { websocket: lk.Flag = .{ .label = "WebSocket", .default = false } } }); pub fn onData(_: *Connections.Connection, _: []const u8) void {} fn buildUrl(_: *Connections.Connection) []const u8 { return "ws://a"; }'
top sdk_publishing-02 'pub const Connections = lk.connections(.{ .key = "k", .group = "g", .State = struct {} }); fn speedOf(_: []const u8) ?f64 { return 1; }'
top recipes-10 "$CN"; top sdk_connections-05 "$CN"
infn sdk_connections-04 'pub fn onOpen(conn: *Connections.Connection) void' "$CN"
sed -i 's/^}$/_ = p.send(); _ = u.send(); }/' sdk_connections-04.zig
OD='pub fn onData(_: *Connections.Connection, _: []const u8) void {}'; top sdk_connections-02 "$OD"; top sdk_connections-03 "$OD"
infn recipes-11 'pub fn onUpdate() void' "$IN" 'var alarmed = false; var crossing = true;'
top recipes-13 'pub fn onUpdate() void { if (!anchor.get().set) drop(.{ .lat = 1, .lon = 2 }) else weigh(); }'
top recipes-12 "$IN"; sed -i 's/{wind}/{inputs.twd.get()}/' recipes-12.zig
T='var sum: usize = 0; fn take(b: []const u8) void { sum += b.len; }'; top recipes-14 "$T"; top recipes-15 "$T"
infn sdk_alerts-02 'pub fn onUpdate() void' 'var dragging = false; var was_dragging = false; var times: u32 = 0;'
infn sdk_alerts-01 'pub fn onUpdate() void' "$IN" 'const target: lk.Target = .{ .mmsi = 1 };'
top sdk_canvas-01 "$IN"; infn sdk_canvas-02 'pub fn draw(c: *lk.Chart) void' "$IN"; sed -i "/^\/\/ line/i $C" sdk_canvas-02.zig
infn sdk_canvas-03 'pub fn draw(c: *lk.Chart) void' "$IN"; sed -i "/^\/\/ line/i $C const twd = inputs.twd.get(); const r0: f64 = 1; const R: f64 = 9;" sdk_canvas-03.zig
infn sdk_canvas-04 'pub fn draw(c: *lk.Chart) void' "$IN" 'fn plate(_: *lk.Canvas) void {}'; sed -i "/^\/\/ line/i $C const R: f64 = 9; const label = \"a\";" sdk_canvas-04.zig
top sdk_drawing-01 "$IN"; infn sdk_drawing-02 'pub fn draw(c: *lk.Chart) void' "$IN"; sed -i '/^\/\/ line/i const twd = inputs.twd.get();' sdk_drawing-02.zig
infn sdk_publishing-01 'pub fn onUpdate() void' "$IN"; sed -i '/^\/\/ line/i const mps: f64 = 1; const lat: f64 = 1; const lon: f64 = 1; const cog: f64 = 1; const at = lk.Point{ .lat = 1, .lon = 1 };' sdk_publishing-01.zig
top sdk_settings-01 "$IN"
top sdk_subscribing-02 "$IN" 'const limit: f64 = 3; var was_shallow = false;'
top sdk_subscribing-04 "$IN" 'var mb: [16]u8 = undefined; fn mmsiText(m: u32) []const u8 { return std.fmt.bufPrint(&mb, "{d}", .{m}) catch "?"; } fn danger(t: *const lk.Target) bool { return t.mmsi > 5; } fn cpaOf(_: *const lk.Target) ?f64 { return 1; }'
S='const Settings = lk.settings(.{ .tab = .vessels, .groups = .{} });'
top recipes-03 "$S"; top sdk_settings-02 "$S"
infn wire-01 'pub fn onUpdate() void' 'var last: []const u8 = "";'
echo 'comptime { _ = &last; }' >> wire-01.zig
sed -i 's/^}$/last = value; }/' wire-01.zig
export root
if ls ./*.zig | xargs -P 4 -I{} sh -c 'n=$(basename {} .zig)
    if zig build-exe -target wasm32-freestanding -Osmall -fno-entry -rdynamic -femit-bin="$n.wasm" --dep lk2 -Mroot={} -Mlk2="$root/plugins/common/lk2.zig" > "$n.err" 2>&1; then echo "ok   $n"
    else echo "FAIL $n"; sed "s/^/     /" "$n.err" | head -8; exit 1; fi'
then echo "All listings compile."; else echo "A listing does not compile."; exit 1; fi

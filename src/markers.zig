//! The mariner's own marks on the water: a rock they were told about, a crab
//! pot, an anchorage to come back to. Not a route and not a waypoint in a
//! navigation sense: that is a bigger feature and this is not it.
//!
//! The rules this file carries:
//!
//!   1. THE DROP NEVER WAITS FOR TYPING. `add` places a marker and names it in
//!      the same call, so a shell can drop one with a single tap on a moving
//!      boat and never hold a dialog open over the chart.
//!   2. Every marker is born named. "Mark 1", "Mark 2", counting up from the
//!      highest number IN USE, so two marks are never called the same thing
//!      and a mariner who never renames one still has something to say on the
//!      radio.
//!   3. They survive a restart, and they belong to the boat rather than to the
//!      chart that happened to be open, so the file lives beside the mariner's
//!      other per-user state and not beside a cell.
//!
//! No wall clock is read here: the caller injects `now_ms`, so the host and
//! the tests see the same behaviour.
//!
//! LOCKING. None. Every entry point into this store runs under the C ABI's
//! own lock (see capi.zig), which is the same lock the render thread holds
//! while it draws, so the list is never read and written at once.

const std = @import("std");
const builtin = @import("builtin");
const atomicfile = @import("atomicfile.zig");

/// The longest name a marker carries, in characters. A name, not a note: it
/// has to fit beside the mark on the chart and be readable over the radio.
pub const max_name_chars = 32;

/// A cap on the file, so a corrupt or hostile markers.json cannot be read into
/// memory unbounded.
const max_file_bytes = 1 << 20;

/// A cap on how many marks one boat carries. Well past any real use; it is
/// here so a runaway shell cannot grow the file without limit.
pub const max_markers = 4096;

pub const Marker = struct {
    /// Stable for the marker's life and never reused within a run. What a
    /// shell holds while it renames one.
    id: u64,
    lon: f64,
    lat: f64,
    /// Owned by the store, NUL-terminated so a C shell can borrow it whole.
    /// Never empty.
    name: [:0]u8,
    /// When it was dropped, Unix epoch milliseconds.
    dropped_ms: i64,
    /// What a newer version wrote beside these, as JSON: `,"color":"red"`. It
    /// goes back into the file as it was. Owned by the store.
    more: []u8 = &.{},

    fn free(m: Marker, alloc: std.mem.Allocator) void {
        alloc.free(m.name);
        alloc.free(m.more);
    }
};

/// The members of `o` whose names are not in `mine`, as they stand in a file
/// behind the others.
fn others(alloc: std.mem.Allocator, o: std.json.ObjectMap, mine: []const []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var it = o.iterator();
    next: while (it.next()) |e| {
        for (mine) |n| if (std.mem.eql(u8, n, e.key_ptr.*)) continue :next;
        const json = try std.json.Stringify.valueAlloc(alloc, e.value_ptr.*, .{});
        defer alloc.free(json);
        try out.append(alloc, ',');
        try jsonString(alloc, &out, e.key_ptr.*);
        try out.append(alloc, ':');
        try out.appendSlice(alloc, json);
    }
    return out.toOwnedSlice(alloc);
}

/// How long after a write that failed the next one comes.
const retry_ms: i64 = 5_000;

pub const Store = struct {
    alloc: std.mem.Allocator,
    list: std.ArrayList(Marker) = .empty,
    next_id: u64 = 1,
    /// Where load and save go. Null keeps the store in memory only, which is
    /// what a test and a platform with no per-user directory get.
    path: ?[]u8 = null,
    /// True once a save may write the file: it was read and parsed, or was not
    /// there, or a file that would not read was set aside first. False leaves a
    /// file that did not read untouched, so a save never writes an empty list
    /// over a mariner's marks.
    loaded: bool = false,
    /// True while the last write to the file failed.
    failed: bool = false,
    /// When `tick` tried it last.
    tried_ms: i64 = 0,
    /// True when a mark of the file did not read at this start. A copy of the file is
    /// beside it, or it could not be moved and `loaded` is false.
    damaged: bool = false,
    /// What a newer version wrote beside the list, as `Marker.more`
    more: []u8 = &.{},

    pub fn init(alloc: std.mem.Allocator) Store {
        return .{ .alloc = alloc };
    }

    /// Adopt a file and read whatever is in it. A file that will not parse is
    /// ignored rather than fatal: a mariner losing their marks is bad, and
    /// refusing to open the chart over it is worse.
    pub fn open(alloc: std.mem.Allocator, path: []const u8, now_ms: i64) Store {
        var s = Store{ .alloc = alloc };
        s.path = alloc.dupe(u8, path) catch null;
        s.load(now_ms);
        return s;
    }

    pub fn deinit(self: *Store) void {
        if (self.failed) self.save();
        for (self.list.items) |m| m.free(self.alloc);
        self.list.deinit(self.alloc);
        self.alloc.free(self.more);
        if (self.path) |p| self.alloc.free(p);
        self.* = undefined;
    }

    pub fn items(self: *const Store) []const Marker {
        return self.list.items;
    }

    pub fn find(self: *const Store, id: u64) ?*const Marker {
        for (self.list.items) |*m| if (m.id == id) return m;
        return null;
    }

    /// Drop a marker, named at once (rule 1). Returns its id, or 0 when the
    /// store is full or out of memory. A shell shows the marker it got back
    /// and has nothing to undo when it got none.
    pub fn add(self: *Store, lon: f64, lat: f64, now_ms: i64) u64 {
        if (self.list.items.len >= max_markers) return 0;
        var buf: [16]u8 = undefined;
        const name = self.alloc.dupeSentinel(u8, self.nextName(&buf), 0) catch return 0;
        errdefer self.alloc.free(name);
        const id = self.next_id;
        self.list.append(self.alloc, .{
            .id = id,
            .lon = lon,
            .lat = lat,
            .name = name,
            .dropped_ms = now_ms,
        }) catch {
            self.alloc.free(name);
            return 0;
        };
        self.next_id += 1;
        self.save();
        return id;
    }

    /// Rename one marker. An empty or whitespace-only name keeps the old one:
    /// a field the mariner cleared and left is not a request for a nameless
    /// mark. True when the id exists, whatever the name did.
    pub fn rename(self: *Store, id: u64, name: []const u8) bool {
        for (self.list.items) |*m| {
            if (m.id != id) continue;
            const want = clipName(std.mem.trim(u8, name, " \t\r\n"));
            if (want.len == 0) return true;
            const owned = self.alloc.dupeSentinel(u8, want, 0) catch return true;
            self.alloc.free(m.name);
            m.name = owned;
            self.save();
            return true;
        }
        return false;
    }

    pub fn remove(self: *Store, id: u64) bool {
        for (self.list.items, 0..) |m, i| {
            if (m.id != id) continue;
            m.free(self.alloc);
            _ = self.list.orderedRemove(i);
            self.save();
            return true;
        }
        return false;
    }

    /// The next "Mark N": one past the highest number any name in use carries,
    /// so a rename to "Mark 7" pushes the next drop to "Mark 8" rather than
    /// handing out a name already on the chart (rule 2). Written into `buf`,
    /// which needs 16 bytes.
    pub fn nextName(self: *const Store, buf: []u8) []const u8 {
        var high: u64 = 0;
        for (self.list.items) |m| {
            const n = markNumber(m.name) orelse continue;
            if (n > high) high = n;
        }
        return std.fmt.bufPrint(buf, "Mark {d}", .{high + 1}) catch "Mark";
    }

    // ---- persistence ---------------------------------------------------------

    /// Read the file, replacing whatever is held. A file that will not read,
    /// or will not parse, is set aside under a name with the time in it, so the
    /// damage is recoverable and a later save does not write over it. When only
    /// some marks will not read, the good ones load and the whole file is kept
    /// as a copy. `now_ms` is injected: no wall clock is read here.
    pub fn load(self: *Store, now_ms: i64) void {
        const path = self.path orelse return;
        const io = std.Io.Threaded.global_single_threaded.io();
        const text = std.Io.Dir.cwd().readFileAlloc(io, path, self.alloc, .limited(max_file_bytes)) catch |e| {
            // A missing file is a first launch: an empty store a save may write.
            // Any other read failure leaves a file we could not read, so set it
            // aside before a save can write over it.
            self.damaged = e != error.FileNotFound;
            self.loaded = if (e == error.FileNotFound) true else self.setAside(now_ms);
            return;
        };
        defer self.alloc.free(text);
        const read = self.parse(text);
        self.damaged = read != .clean;
        switch (read) {
            // A whole, well formed file: leave it in place for a save to follow.
            .clean => self.loaded = true,
            // Some marks would not read: copy the whole file aside and leave
            // the original in place, then write the good marks over it, so a
            // whole file is always under the name. A move first would leave no
            // file if the save then failed or the power was lost between them.
            // If the copy cannot be made, do not load, so the file is left and
            // nothing is lost.
            .some_bad => if (self.copyAside(now_ms, text)) {
                self.loaded = true;
                self.save();
            } else {
                self.loaded = false;
            },
            // Not JSON, or not our shape: set it aside and start empty.
            .bad_shape => self.loaded = self.setAside(now_ms),
        }
    }

    const Read = enum { clean, some_bad, bad_shape };

    /// Fill from TEXT. `bad_shape`: not JSON, or not an object with a `markers`
    /// array, so the caller sets the whole file aside and starts empty.
    /// `some_bad`: the shape was right but a mark would not read, so the good
    /// marks are loaded and the caller keeps a copy. `clean`: every mark read.
    fn parse(self: *Store, text: []const u8) Read {
        var parsed = std.json.parseFromSlice(std.json.Value, self.alloc, text, .{}) catch return .bad_shape;
        defer parsed.deinit();
        if (parsed.value != .object) return .bad_shape;
        const arr = parsed.value.object.get("markers") orelse return .bad_shape;
        if (arr != .array) return .bad_shape;

        for (self.list.items) |m| m.free(self.alloc);
        self.list.clearRetainingCapacity();
        const beside = others(self.alloc, parsed.value.object, &.{"markers"}) catch return .bad_shape;
        self.alloc.free(self.more);
        self.more = beside;
        self.next_id = 1;

        var bad = false;
        for (arr.array.items) |it| {
            if (self.list.items.len >= max_markers) {
                // More marks than the store holds: keep the file rather than
                // drop the rest without a copy.
                bad = true;
                break;
            }
            if (it != .object) {
                bad = true;
                continue;
            }
            const o = it.object;
            const lon = jnum(o.get("lon")) orelse {
                bad = true;
                continue;
            };
            const lat = jnum(o.get("lat")) orelse {
                bad = true;
                continue;
            };
            if (!std.math.isFinite(lon) or !std.math.isFinite(lat)) {
                bad = true;
                continue;
            }
            // A number too large to hold reads as an unreadable mark, not a
            // crash: an out-of-range @intFromFloat is undefined, so jint checks
            // the range first. A missing id or time keeps its default.
            var id: u64 = 0;
            if (o.get("id")) |v| {
                id = jint(u64, v) orelse {
                    bad = true;
                    continue;
                };
            }
            var dropped: i64 = 0;
            if (o.get("dropped_ms")) |v| {
                dropped = jint(i64, v) orelse {
                    bad = true;
                    continue;
                };
            }
            const raw = if (o.get("name")) |n| (if (n == .string) n.string else "") else "";
            var buf: [16]u8 = undefined;
            const want = clipName(std.mem.trim(u8, raw, " \t\r\n"));
            const name = self.alloc.dupeSentinel(u8, if (want.len > 0) want else self.nextName(&buf), 0) catch {
                bad = true;
                continue;
            };
            const more = others(self.alloc, o, &.{ "id", "lon", "lat", "dropped_ms", "name" }) catch {
                self.alloc.free(name);
                bad = true;
                continue;
            };
            self.list.append(self.alloc, .{
                .id = if (id > 0) id else self.next_id,
                .lon = lon,
                .lat = lat,
                .name = name,
                .dropped_ms = dropped,
                .more = more,
            }) catch {
                self.alloc.free(name);
                self.alloc.free(more);
                bad = true;
                continue;
            };
            const used = self.list.items[self.list.items.len - 1].id;
            if (used >= self.next_id) self.next_id = used + 1;
        }
        return if (bad) .some_bad else .clean;
    }

    /// A fresh name for a damaged copy. Free it with `alloc`.
    fn brokenName(self: *Store, now_ms: i64) ?[:0]u8 {
        return atomicfile.asideName(self.alloc, self.path orelse return null, now_ms) catch null;
    }

    /// Move a file that will not read at all to a broken name, leaving the path
    /// free for a fresh save. Returns true when the file is moved, false when
    /// it could not be (so a save leaves it). Used for a file of the wrong
    /// shape: there are no good marks to write back, so a move is right.
    fn setAside(self: *Store, now_ms: i64) bool {
        const io = std.Io.Threaded.global_single_threaded.io();
        const path = self.path orelse return false;
        const broken = self.brokenName(now_ms) orelse return false;
        defer self.alloc.free(broken);
        const cwd = std.Io.Dir.cwd();
        cwd.rename(path, cwd, broken, io) catch return false;
        return true;
    }

    /// Copy BYTES to a broken name, leaving the original file in its place.
    /// Used when some marks read and some do not: the original stays whole
    /// under its name until the save replaces it, so a crash or a failed save
    /// never leaves the path empty. Returns true when the copy is written.
    fn copyAside(self: *Store, now_ms: i64, bytes: []const u8) bool {
        const io = std.Io.Threaded.global_single_threaded.io();
        const broken = self.brokenName(now_ms) orelse return false;
        defer self.alloc.free(broken);
        const tmp = std.fmt.allocPrint(self.alloc, "{s}.tmp", .{broken}) catch return false;
        defer self.alloc.free(tmp);
        // On the disk before the damaged file is written over.
        atomicfile.writeSyncRename(io, tmp, broken, bytes) catch return false;
        return true;
    }

    /// Write the file. Through a temporary and a rename, and the temporary's
    /// bytes reach the disk before the rename, so a machine that loses power
    /// keeps the marks it had rather than a half file or a whole name on an
    /// empty one.
    pub fn save(self: *Store) void {
        // Never write over a file that did not read: the empty list
        // this would write must not land on a mariner's marks.
        if (self.path == null or !self.loaded) return;
        self.failed = false;
        self.writeFile() catch {
            self.failed = true;
        };
    }

    /// Try a write that failed once more, when it is time for that.
    pub fn tick(self: *Store, now_ms: i64) void {
        if ((self.dueIn(now_ms) orelse return) > 0) return;
        self.tried_ms = now_ms;
        self.save();
    }

    /// How long until `tick` writes the file, in milliseconds. Null when nothing waits.
    pub fn dueIn(self: *const Store, now_ms: i64) ?i64 {
        if (!self.failed) return null;
        return std.math.clamp(retry_ms - (now_ms - self.tried_ms), 0, retry_ms);
    }

    fn writeFile(self: *const Store) !void {
        const path = self.path.?;
        var text = std.ArrayList(u8).empty;
        defer text.deinit(self.alloc);
        try self.write(&text);

        const io = std.Io.Threaded.global_single_threaded.io();
        const dir = std.fs.path.dirname(path) orelse ".";
        std.Io.Dir.cwd().createDirPath(io, dir) catch {};
        const tmp = try std.fmt.allocPrint(self.alloc, "{s}.tmp", .{path});
        defer self.alloc.free(tmp);
        try atomicfile.writeSyncRename(io, tmp, path, text.items);
    }

    fn write(self: *const Store, out: *std.ArrayList(u8)) !void {
        try out.appendSlice(self.alloc, "{\"markers\":[");
        for (self.list.items, 0..) |m, i| {
            if (i > 0) try out.append(self.alloc, ',');
            try out.print(self.alloc, "{{\"id\":{d},\"lon\":{d},\"lat\":{d},\"dropped_ms\":{d},\"name\":", .{
                m.id, m.lon, m.lat, m.dropped_ms,
            });
            try jsonString(self.alloc, out, m.name);
            try out.appendSlice(self.alloc, m.more);
            try out.append(self.alloc, '}');
        }
        try out.append(self.alloc, ']');
        try out.appendSlice(self.alloc, self.more);
        try out.appendSlice(self.alloc, "}\n");
    }
};

/// The number in "Mark 7", or null for any other name. Trailing text disqualifies
/// it: "Mark 7 buoy" is a name the mariner typed, not a generated one.
fn markNumber(name: []const u8) ?u64 {
    const prefix = "Mark ";
    if (!std.mem.startsWith(u8, name, prefix)) return null;
    const digits = name[prefix.len..];
    if (digits.len == 0 or digits.len > 19) return null;
    for (digits) |c| if (c < '0' or c > '9') return null;
    return std.fmt.parseInt(u64, digits, 10) catch null;
}

/// The first `max_name_chars` characters, cut on a UTF-8 boundary so a clipped
/// name is still text.
pub fn clipName(name: []const u8) []const u8 {
    var chars: usize = 0;
    var i: usize = 0;
    while (i < name.len) {
        const len = std.unicode.utf8ByteSequenceLength(name[i]) catch 1;
        if (i + len > name.len) break;
        if (chars == max_name_chars) return name[0..i];
        chars += 1;
        i += len;
    }
    return name[0..i];
}

fn jnum(v: ?std.json.Value) ?f64 {
    const x = v orelse return null;
    return switch (x) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        .number_string => |s| std.fmt.parseFloat(f64, s) catch null,
        else => null,
    };
}

/// A JSON number as an integer of type T, or null when it is not a finite
/// number T can hold. A value at or past 2^53, where an f64 is no longer an
/// exact integer, is refused too, so a mark id or time that large reads as
/// unreadable rather than crash @intFromFloat. No real id or time is that big.
fn jint(comptime T: type, v: std.json.Value) ?T {
    const f = jnum(v) orelse return null;
    if (!std.math.isFinite(f)) return null;
    const limit: f64 = 9007199254740992.0; // 2^53
    if (@abs(f) >= limit) return null;
    const lo: f64 = @floatFromInt(std.math.minInt(T));
    if (f < lo) return null;
    return @intFromFloat(f);
}

/// One JSON string literal, escaped. Control bytes go out as \u00xx. Public
/// because the core writes marker names into the overlay batch it posts, and
/// one escaper for both is one behaviour to get right.
pub fn jsonString(alloc: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    // Linux allows a name of a file that is no UTF-8. One such byte makes the next
    // start refuse the whole file, so the sign for an unknown letter stands for it.
    if (!std.unicode.utf8ValidateSlice(s)) {
        const text = try std.fmt.allocPrint(alloc, "{f}", .{std.unicode.fmtUtf8(s)});
        defer alloc.free(text);
        return jsonString(alloc, out, text);
    }
    const hex = "0123456789abcdef";
    try out.append(alloc, '"');
    for (s) |c| switch (c) {
        '"' => try out.appendSlice(alloc, "\\\""),
        '\\' => try out.appendSlice(alloc, "\\\\"),
        '\n' => try out.appendSlice(alloc, "\\n"),
        '\r' => try out.appendSlice(alloc, "\\r"),
        '\t' => try out.appendSlice(alloc, "\\t"),
        else => if (c < 0x20) {
            try out.appendSlice(alloc, "\\u00");
            try out.append(alloc, hex[(c >> 4) & 0xf]);
            try out.append(alloc, hex[c & 0xf]);
        } else try out.append(alloc, c),
    };
    try out.append(alloc, '"');
}

/// Set by a test to keep a chart handle out of the mariner's own directory.
/// Read only in a test build.
pub var test_support_dir: ?[]const u8 = null;

/// The per-user directory the marks live in: beside the plugin install root,
/// because both are the mariner's own state and neither belongs to a chart.
/// Null on a platform that names no place in the environment.
pub fn supportDirAlloc(alloc: std.mem.Allocator) ?[]u8 {
    if (builtin.is_test) {
        if (test_support_dir) |d| return alloc.dupe(u8, d) catch null;
    }
    switch (builtin.os.tag) {
        .windows => {
            const appdata = std.mem.span(std.c.getenv("APPDATA") orelse return null);
            if (appdata.len == 0) return null;
            return std.fmt.allocPrint(alloc, "{s}\\Lookout Marine", .{appdata}) catch null;
        },
        .macos, .ios => {
            const home = std.mem.span(std.c.getenv("HOME") orelse return null);
            if (home.len == 0) return null;
            return std.fmt.allocPrint(alloc, "{s}/Library/Application Support/Lookout Marine", .{home}) catch null;
        },
        .linux => {
            if (std.c.getenv("XDG_DATA_HOME")) |x| {
                const s = std.mem.span(x);
                if (s.len > 0) return std.fmt.allocPrint(alloc, "{s}/lookout-marine", .{s}) catch null;
            }
            const home = std.mem.span(std.c.getenv("HOME") orelse return null);
            if (home.len == 0) return null;
            return std.fmt.allocPrint(alloc, "{s}/.local/share/lookout-marine", .{home}) catch null;
        },
        else => return null,
    }
}

/// `<support dir>/markers.json`, or null where there is no such directory.
pub fn defaultPathAlloc(alloc: std.mem.Allocator) ?[]u8 {
    const dir = supportDirAlloc(alloc) orelse return null;
    defer alloc.free(dir);
    return std.fmt.allocPrint(alloc, "{s}/markers.json", .{dir}) catch null;
}

// -- tests ---------------------------------------------------------------------

const t = std.testing;

/// markers.json inside a test temp directory, as the store takes it.
fn tmpPath(tmp: *t.TmpDir) ![]u8 {
    return std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}/markers.json", .{tmp.sub_path});
}

/// The single `markers.json.broken-*` file a damaged open left behind, read
/// whole. The caller frees it.
fn readBroken(tmp: *t.TmpDir) ![]u8 {
    const io = std.Io.Threaded.global_single_threaded.io();
    const dir_path = try std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer t.allocator.free(dir_path);
    var d = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    while (try it.next(io)) |e| {
        if (e.kind != .file) continue;
        if (std.mem.startsWith(u8, e.name, "markers.json.broken-"))
            return d.readFileAlloc(io, e.name, t.allocator, .limited(max_file_bytes));
    }
    return error.NoBrokenFile;
}

test "a drop is named at once, counting up" {
    var s = Store.init(t.allocator);
    defer s.deinit();
    const a = s.add(-76.4767, 38.9763, 1_000);
    const b = s.add(-76.4700, 38.9800, 2_000);
    try t.expect(a != 0 and b != 0 and a != b);
    try t.expectEqualStrings("Mark 1", s.find(a).?.name);
    try t.expectEqualStrings("Mark 2", s.find(b).?.name);
    try t.expectEqual(@as(i64, 1_000), s.find(a).?.dropped_ms);
}

test "the numbering never hands out a name already in use" {
    var s = Store.init(t.allocator);
    defer s.deinit();
    _ = s.add(-76.4, 38.9, 0); // Mark 1
    const b = s.add(-76.4, 38.9, 0); // Mark 2
    // A rename up the range: the next drop clears it rather than colliding.
    try t.expect(s.rename(b, "Mark 7"));
    const c = s.add(-76.4, 38.9, 0);
    try t.expectEqualStrings("Mark 8", s.find(c).?.name);

    // Removing the highest frees the number again, and nothing in use repeats.
    try t.expect(s.remove(c));
    const d = s.add(-76.4, 38.9, 0);
    try t.expectEqualStrings("Mark 8", s.find(d).?.name);

    var seen = std.StringHashMap(void).init(t.allocator);
    defer seen.deinit();
    for (s.items()) |m| {
        try t.expect(!seen.contains(m.name));
        try seen.put(m.name, {});
    }

    // A mariner's own name is not a generated one, so it never moves the count.
    const e = s.add(-76.4, 38.9, 0); // Mark 9
    try t.expect(s.rename(e, "Mark 40 crab pot"));
    const f = s.add(-76.4, 38.9, 0);
    try t.expectEqualStrings("Mark 9", s.find(f).?.name);
}

test "a rename holds, and an empty field keeps the old name" {
    var s = Store.init(t.allocator);
    defer s.deinit();
    const id = s.add(-76.4, 38.9, 0);
    try t.expect(s.rename(id, "  Crab pot  "));
    try t.expectEqualStrings("Crab pot", s.find(id).?.name);
    try t.expect(s.rename(id, "   "));
    try t.expectEqualStrings("Crab pot", s.find(id).?.name);
    try t.expect(s.rename(id, ""));
    try t.expectEqualStrings("Crab pot", s.find(id).?.name);
    try t.expect(!s.rename(id + 999, "nobody"));
}

test "a name is cut to 32 characters on a character boundary" {
    try t.expectEqual(@as(usize, 32), clipName(&@as([40]u8, @splat('a'))).len);
    try t.expectEqualStrings(&@as([32]u8, @splat('a')), clipName(&@as([40]u8, @splat('a'))));
    // Thirty-three three-byte characters clip to thirty-two whole ones.
    const wide = std.mem.asBytes(&@as([33]["\u{00e5}".len]u8, @splat("\u{00e5}".*)));
    try t.expectEqual(@as(usize, 64), clipName(wide).len);
    try t.expect(std.unicode.utf8ValidateSlice(clipName(wide)));

    var s = Store.init(t.allocator);
    defer s.deinit();
    const id = s.add(-76.4, 38.9, 0);
    try t.expect(s.rename(id, &@as([100]u8, @splat('b'))));
    try t.expectEqual(@as(usize, 32), s.find(id).?.name.len);
}

test "markers survive a restart, with their names and their ids" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);

    var kept_id: u64 = 0;
    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        _ = s.add(-76.4767, 38.9763, 1_700_000_000_000);
        kept_id = s.add(-76.4700, 38.9800, 1_700_000_001_000);
        try t.expect(s.rename(kept_id, "Crab pot"));
    }
    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expectEqual(@as(usize, 2), s.items().len);
        try t.expectEqualStrings("Mark 1", s.items()[0].name);
        try t.expectEqualStrings("Crab pot", s.items()[1].name);
        try t.expectApproxEqAbs(@as(f64, -76.4700), s.find(kept_id).?.lon, 1e-9);
        try t.expectApproxEqAbs(@as(f64, 38.9800), s.find(kept_id).?.lat, 1e-9);
        try t.expectEqual(@as(i64, 1_700_000_001_000), s.find(kept_id).?.dropped_ms);
        // An id is never reused across a restart either.
        const fresh = s.add(-76.5, 38.9, 0);
        try t.expect(fresh > kept_id);
        try t.expectEqualStrings("Mark 2", s.find(fresh).?.name);
    }
    {
        // And the removal is written through too.
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expect(s.remove(kept_id));
    }
    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expectEqual(@as(usize, 2), s.items().len);
        try t.expect(s.find(kept_id) == null);
    }
}

test "a mark whose write failed is written later, also at the close" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);
    var s = Store.open(t.allocator, path, 0);
    // A folder with the name of the new file: each write fails, as on a full disk.
    try tmp.dir.createDirPath(io, "markers.json.tmp");
    try t.expect(s.add(-76.4, 38.9, 5) != 0);
    s.tick(100_000);
    // It waits some seconds, and does not try in each frame.
    try t.expectEqual(@as(?i64, retry_ms - 1), s.dueIn(100_001));
    try tmp.dir.deleteDir(io, "markers.json.tmp");
    s.tick(100_001);
    try t.expect(s.failed);
    s.tick(100_000 + retry_ms);
    try t.expect(!s.failed and s.dueIn(200_000) == null);

    try tmp.dir.createDirPath(io, "markers.json.tmp");
    try t.expect(s.add(-76.5, 38.8, 6) != 0);
    try tmp.dir.deleteDir(io, "markers.json.tmp");
    s.deinit();
    var again = Store.open(t.allocator, path, 0);
    defer again.deinit();
    try t.expectEqual(@as(usize, 2), again.items().len);
    try t.expect(!again.damaged);
}

test "what a newer version wrote beside a mark stays with it" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "markers.json", .data =
        \\{"version": 3, "markers": [
        \\ {"id": 1, "lon": -76.4, "lat": 38.9, "name": "Rock", "dropped_ms": 5, "color": "red", "notes": ["a \"b\"", {"n": 2}]},
        \\ {"id": 2, "lon": -76.5, "lat": 38.8, "name": "Pot", "dropped_ms": 6, "color": "blue"}]}
    });
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);
    {
        var s = Store.open(t.allocator, path, 0);
        defer s.deinit();
        try t.expect(s.rename(1, "Big rock"));
        try t.expect(s.remove(2));
        try t.expect(s.add(-76.6, 38.7, 7) != 0);
    }
    const now = try tmp.dir.readFileAlloc(io, "markers.json", t.allocator, .unlimited);
    defer t.allocator.free(now);
    try t.expectEqualStrings(
        \\{"markers":[{"id":1,"lon":-76.4,"lat":38.9,"dropped_ms":5,"name":"Big rock","color":"red","notes":["a \"b\"",{"n":2}]},{"id":3,"lon":-76.6,"lat":38.7,"dropped_ms":7,"name":"Mark 1"}],"version":3}
        \\
    , now);
}

test "a damaged markers file is set aside, not written over" {
    const io = std.Io.Threaded.global_single_threaded.io();
    // Cut in the middle, empty, and not JSON: each is kept aside whole, and the
    // store that opens over it never writes an empty list back (rule 3).
    const cases = [_][]const u8{
        "{\"markers\":[{\"lon\":", // cut in the middle
        "", // empty
        "not json at all", // not JSON
        "{\"markers\":{\"7\":{}}}", // markers is an object, not an array
        "{\"version\":2,\"marks\":[]}", // a newer shape, with no markers key
        "[{\"lon\":-76.4,\"lat\":38.9}]", // a bare array, no object around it
    };
    for (cases) |bad| {
        var tmp = t.tmpDir(.{});
        defer tmp.cleanup();
        try tmp.dir.writeFile(io, .{ .sub_path = "markers.json", .data = bad });
        const path = try tmpPath(&tmp);
        defer t.allocator.free(path);

        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expectEqual(@as(usize, 0), s.items().len); // empty, not a failed open
        const kept = try readBroken(&tmp); // the damage is kept aside, whole
        defer t.allocator.free(kept);
        try t.expectEqualStrings(bad, kept);
        try t.expect(s.add(-76.4, 38.9, 0) != 0); // and a drop still saves
    }
}

test "an unreadable mark keeps the good ones, a copy, and does not crash" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    // A good mark, one whose lon is a string, and one whose id is too large to
    // hold: the last two must not drop the good one and must not crash.
    const bad =
        "{\"markers\":[" ++
        "{\"id\":1,\"lon\":-76.4,\"lat\":38.9,\"name\":\"Rock\"}," ++
        "{\"id\":2,\"lon\":\"-76.5\",\"lat\":38.9,\"name\":\"bad lon\"}," ++
        "{\"id\":99999999999999999999,\"lon\":-76.6,\"lat\":38.9,\"name\":\"huge id\"}" ++
        "]}";
    try tmp.dir.writeFile(io, .{ .sub_path = "markers.json", .data = bad });
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);

    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expectEqual(@as(usize, 1), s.items().len);
        try t.expectEqualStrings("Rock", s.items()[0].name);
        // The whole original, with the unreadable marks, is kept aside.
        const kept = try readBroken(&tmp);
        defer t.allocator.free(kept);
        try t.expectEqualStrings(bad, kept);
    }
    // The good mark was written back: a reopen still has it, and nothing else.
    var s2 = Store.open(t.allocator, path, 1_700_000_000_001);
    defer s2.deinit();
    try t.expectEqual(@as(usize, 1), s2.items().len);
    try t.expectEqualStrings("Rock", s2.items()[0].name);
}

test "a failed save leaves the whole file in place, not an empty one" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const bad =
        "{\"markers\":[" ++
        "{\"id\":1,\"lon\":-76.4,\"lat\":38.9,\"name\":\"Rock\"}," ++
        "{\"id\":2,\"lon\":\"-76.5\",\"lat\":38.9,\"name\":\"bad lon\"}" ++
        "]}";
    try tmp.dir.writeFile(io, .{ .sub_path = "markers.json", .data = bad });
    // A directory sitting where the save's temporary file must go, so the save
    // can neither write nor rename. The original must stay whole under its name.
    try tmp.dir.createDirPath(io, "markers.json.tmp");
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);

    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        try t.expectEqual(@as(usize, 1), s.items().len);
    }
    // Second start: the file was never moved away, so the good mark still
    // shows. With a move first, this read would find an empty store.
    var s2 = Store.open(t.allocator, path, 1_700_000_000_001);
    defer s2.deinit();
    try t.expectEqual(@as(usize, 1), s2.items().len);
}

test "a save writes nothing over a file that was not read" {
    // When the file cannot be read and cannot be set aside, the store does not
    // load, so a save leaves the bytes rather than overwrite with an empty list.
    const io = std.Io.Threaded.global_single_threaded.io();
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "markers.json", .data = "not json" });
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);

    var s = Store.init(t.allocator);
    defer s.deinit();
    s.path = try t.allocator.dupe(u8, path);
    s.loaded = false; // as if the set-aside had failed
    s.save();
    const after = try std.Io.Dir.cwd().readFileAlloc(io, path, t.allocator, .limited(max_file_bytes));
    defer t.allocator.free(after);
    try t.expectEqualStrings("not json", after);
}

test "a name with quotes and newlines round trips" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const path = try tmpPath(&tmp);
    defer t.allocator.free(path);
    {
        var s = Store.open(t.allocator, path, 1_700_000_000_000);
        defer s.deinit();
        const id = s.add(-76.4, 38.9, 0);
        try t.expect(s.rename(id, "the \"rock\"\tSam named"));
    }
    var s = Store.open(t.allocator, path, 1_700_000_000_000);
    defer s.deinit();
    try t.expectEqualStrings("the \"rock\"\tSam named", s.items()[0].name);
}

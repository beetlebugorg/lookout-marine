//! The signed list of a store of NOAA's charts.
//!
//! The store has the charts as NOAA made them. A small file, the head, is signed and names
//! an index by its hash, and the index names each chart by its hash. So a device can take
//! the bytes from any server, and still knows what it got.
//!
//! Three rules hold for each file here. All numbers are little endian. A reserved byte is
//! 0. A file that breaks one rule is refused as a whole.
//!
//! This module opens no socket and reads no clock.

const std = @import("std");
const noaa = @import("noaa.zig");
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const head_size = 320;
pub const Hash = [32]u8;

const cert_at = 104;
const cert_size = 152;
const set = "noaa-enc";
const index_start = 32;
const entry_size = 104;
const box_size = 16;
pub const most_index = 8 << 20;
const most_charts = 20_000;
const most_boxes = 32;
const most_zip = 16 << 20;
const most_directory = 64 << 10;
/// 180 degrees, in 1e-7 degree
const half_turn = 1_800_000_000;

/// Where the charts are, and who signs their list. Only a build of the app says it: no
/// setting, no plugin, and no file of the device.
pub const Store = struct {
    /// `https://` and a name, with no `/` at the end
    base: []const u8,
    /// The public root key
    root: [32]u8,
    /// The oldest head that this build takes
    floor: Age = .{},
};

pub const Error = error{
    /// The file is no head, no index, or is cut off.
    WrongFile,
    /// It is not signed by the key that this app knows.
    NotSigned,
    /// The app has seen a newer one, or was built after it.
    TooOld,
    /// Two different heads have the same version.
    TwoHeads,
};

/// A head counts by the number of its certificate first, and then by its version.
/// So a key that was stolen cannot shut out the next one.
pub const Age = struct {
    epoch: u32 = 0,
    version: u64 = 0,

    pub fn before(a: Age, b: Age) bool {
        return if (a.epoch != b.epoch) a.epoch < b.epoch else a.version < b.version;
    }
};

pub const Head = struct {
    age: Age,
    /// When it was signed, and when NOAA made its list, in seconds since 1970
    signed_at: u64,
    listed_at: u64,
    index_size: u32,
    index_hash: Hash,

    /// The head in `bytes`. `root` is the public key that the app has built in, `floor` the
    /// oldest head it takes, and `known` the last good one of this device.
    pub fn read(bytes: []const u8, root: [32]u8, floor: Age, known: ?*const [head_size]u8) Error!Head {
        if (bytes.len != head_size) return error.WrongFile;
        const b = bytes[0..head_size];
        const cert = b[cert_at..][0..cert_size];
        if (!kind(b, "LKHEAD01") or !kind(cert, "LKCERT01")) return error.WrongFile;
        try signed(root, cert[0..88], cert[88..152]);
        try signed(cert[40..72].*, b[0..256], b[256..320]);
        if (!zero(cert[20..24]) or !zero(cert[72..88]) or !zero(b[44..48]) or !zero(b[80..104])) return error.WrongFile;
        const h = parts(b);
        // The end of a certificate counts for the signer. A boat that was away for a year
        // still takes what was signed in time.
        if (h.signed_at < int(u64, cert, 24) or h.signed_at > int(u64, cert, 32)) return error.NotSigned;
        if (h.index_size < index_start or h.index_size > most_index) return error.WrongFile;
        if (h.age.before(floor)) return error.TooOld;
        if (known) |k| {
            const last = parts(k);
            if (h.age.before(last.age)) return error.TooOld;
            if (!last.age.before(h.age) and !std.mem.eql(u8, b[0..256], k[0..256])) return error.TwoHeads;
        }
        return h;
    }

    fn parts(b: *const [head_size]u8) Head {
        return .{
            .age = .{ .epoch = int(u32, b, cert_at + 16), .version = int(u64, b, 16) },
            .signed_at = int(u64, b, 24),
            .listed_at = int(u64, b, 32),
            .index_size = int(u32, b, 40),
            .index_hash = b[48..80].*,
        };
    }
};

/// The charts of the index in `bytes`, which `head` names. `base` is the address of the
/// store. A chart that has no file there has no address in the catalog.
pub fn readIndex(gpa: std.mem.Allocator, bytes: []const u8, head: *const Head, base: []const u8) (Error || std.mem.Allocator.Error)!noaa.Catalog {
    if (bytes.len != head.index_size or bytes.len < index_start) return error.WrongFile;
    if (!std.mem.eql(u8, &hashOf(bytes), &head.index_hash)) return error.NotSigned;
    if (!kind(bytes, "LKINDX01") or !zero(bytes[20..32])) return error.WrongFile;
    const count = int(u32, bytes, 16);
    if (count > most_charts) return error.WrongFile;

    var cat: noaa.Catalog = .{ .arena = .init(gpa), .whole = true, .bundles = false };
    errdefer cat.deinit();
    const a = cat.arena.allocator();
    var cells: std.ArrayList(noaa.Cell) = try .initCapacity(a, count);
    var gone: std.ArrayList([]const u8) = .empty;
    var last: []const u8 = "";
    var at: usize = index_start;
    for (0..count) |_| {
        if (at + entry_size > bytes.len) return error.WrongFile;
        const e = bytes[at..][0..entry_size];
        at += entry_size;
        const name = e[0..8];
        // The name goes into the name of a file, so it has a strict form.
        if (!isName(name) or std.mem.order(u8, name, last) != .gt) return error.WrongFile;
        last = name;
        const state = std.enums.fromInt(State, e[8]) orelse return error.WrongFile;
        const boxes = e[9];
        // An old app must not lose all new charts over a district that it does not know.
        const districts = int(u16, e, 18) & ((1 << noaa.regions.len) - 1);
        if (boxes > most_boxes or !zero(e[96..104])) return error.WrongFile;
        if (at + @as(usize, boxes) * box_size > bytes.len) return error.WrongFile;
        const raw = bytes[at..][0 .. @as(usize, boxes) * box_size];
        at += raw.len;

        const size = int(u32, e, 24);
        const directory = int(u32, e, 28);
        const edition = int(u16, e, 10);
        const update = int(u16, e, 12);
        const has_file = state == .active or state == .off_the_list;
        if (has_file) {
            if (edition == 0 or boxes == 0 or size == 0 or size > most_zip or directory == 0 or directory > most_directory) return error.WrongFile;
        } else if (edition != 0 or update != 0 or size != 0 or directory != 0 or !zero(e[32..96])) return error.WrongFile;

        const panels = try a.alloc(noaa.Box, boxes);
        for (panels, 0..) |*p, i| p.* = try box(raw[i * box_size ..][0..box_size]);
        if (state == .cancelled) {
            try gone.append(a, try a.dupe(u8, name));
            continue;
        }
        var cell: noaa.Cell = .{
            .name = try a.dupe(u8, name),
            .title = "",
            .scale = int(u32, e, 20),
            .edition = edition,
            .update = update,
            .districts = districts,
            .band = name[2] - '0',
            .box = noaa.around(panels),
            .panels = if (panels.len > 1) panels else &.{},
        };
        if (has_file) {
            cell.zip_url = try std.fmt.allocPrint(a, "{s}/z/{x}", .{ base, e[32..64] });
            cell.zip_bytes = size;
            cell.zip_hash = e[32..64].*;
            cell.newer = state == .active and
                (int(u16, e, 14) > edition or (int(u16, e, 14) == edition and int(u16, e, 16) > update));
        }
        cells.appendAssumeCapacity(cell);
    }
    if (at != bytes.len) return error.WrongFile;
    cat.cells = cells.items;
    cat.cancelled = gone.items;
    return cat;
}

const State = enum(u8) {
    active = 1,
    /// NOAA withdrew it. Nobody may draw it any more.
    cancelled = 2,
    /// The list of NOAA does not have it, and does not call it cancelled.
    off_the_list = 3,
    /// The store has no good file of it yet.
    no_file = 4,
};

pub fn hashOf(bytes: []const u8) Hash {
    var out: Hash = undefined;
    Sha256.hash(bytes, &out, .{});
    return out;
}

/// The address of the index that `head` names.
pub fn indexUrl(buf: []u8, base: []const u8, head: *const Head) error{NoSpaceLeft}![]const u8 {
    return std.fmt.bufPrint(buf, "{s}/i/{x}", .{ base, &head.index_hash });
}

/// `US`, the band, and five of 0-9A-Z
fn isName(name: *const [8]u8) bool {
    if (name[0] != 'U' or name[1] != 'S' or name[2] < '1' or name[2] > '6') return false;
    for (name[3..]) |c| if (!std.ascii.isDigit(c) and !std.ascii.isUpper(c)) return false;
    return true;
}

fn box(b: *const [box_size]u8) Error!noaa.Box {
    const west = int(i32, b, 0);
    const south = int(i32, b, 4);
    const east = int(i32, b, 8);
    const north = int(i32, b, 12);
    if (west > east or south > north or west < -half_turn or east > half_turn or
        south < -half_turn / 2 or north > half_turn / 2) return error.WrongFile;
    return .{
        // A box can begin at 180 degrees, which is -180 for the catalog.
        .start = if (west == half_turn) -180 else degrees(west),
        .width = degrees(@as(i64, east) - west),
        .south = degrees(south),
        .north = degrees(north),
        .known = true,
    };
}

fn degrees(n: i64) f64 {
    return @as(f64, @floatFromInt(n)) / 1e7;
}

fn signed(key: [32]u8, bytes: []const u8, signature: *const [64]u8) Error!void {
    const public = Ed25519.PublicKey.fromBytes(key) catch return error.NotSigned;
    Ed25519.Signature.fromBytes(signature.*).verify(bytes, public) catch return error.NotSigned;
}

fn kind(b: []const u8, magic: *const [8]u8) bool {
    return std.mem.eql(u8, b[0..8], magic) and std.mem.eql(u8, b[8..16], set);
}

fn zero(b: []const u8) bool {
    return std.mem.allEqual(u8, b, 0);
}

fn int(comptime T: type, b: []const u8, at: usize) T {
    return std.mem.readInt(T, b[at..][0..@sizeOf(T)], .little);
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;

// A head and an index as the program of the store writes them, with keys that are only
// for tests: the seed of the root key is 32 times "r", and that of the signer 32 times "s".
const test_file = @embedFile("testdata/chartstore.bin");
const test_root: [32]u8 = test_file[0..32].*;
const test_head: [head_size]u8 = test_file[32..][0..head_size].*;
const test_index = test_file[32 + head_size ..].*;
const test_base = "https://store.example";

fn keyOf(seed: u8) !Ed25519.KeyPair {
    return .generateDeterministic(@splat(seed));
}

/// Signs `b` again, as the signer does.
fn sign(b: *[head_size]u8) !void {
    const root = try keyOf('r');
    const signer = try keyOf('s');
    b[cert_at + 88 ..][0..64].* = (try root.sign(b[cert_at..][0..88], null)).toBytes();
    b[256..320].* = (try signer.sign(b[0..256], null)).toBytes();
}

/// A signed head for `index`
fn headFor(index: []const u8) ![head_size]u8 {
    var b = test_head;
    std.mem.writeInt(u32, b[40..44], @intCast(index.len), .little);
    b[48..80].* = hashOf(index);
    try sign(&b);
    return b;
}

fn readAll(index: []const u8) !noaa.Catalog {
    const b = try headFor(index);
    const head = try Head.read(&b, test_root, .{}, null);
    return readIndex(t.allocator, index, &head, test_base);
}

test "a head and an index of the store read back" {
    const head = try Head.read(&test_head, test_root, .{}, null);
    try t.expectEqual(Age{ .epoch = 3, .version = 42 }, head.age);
    try t.expectEqual(1500, head.signed_at);
    try t.expectEqual(1400, head.listed_at);
    var buf: [128]u8 = undefined;
    const url = try indexUrl(&buf, test_base, &head);
    try t.expect(std.mem.startsWith(u8, url, test_base ++ "/i/"));
    try t.expectEqual(test_base.len + 3 + 64, url.len);

    var cat = try readIndex(t.allocator, &test_index, &head, test_base);
    defer cat.deinit();
    try t.expect(cat.whole);
    try t.expectEqual(4, cat.cells.len);
    // A cancelled one is on no water, and its name stays known.
    try t.expectEqual(1, cat.cancelled.len);
    try t.expectEqualStrings("US4CA1AA", cat.cancelled[0]);
    try t.expectEqual(null, cat.find("US4CA1AA"));

    const annapolis = cat.find("US5MD1MC").?;
    try t.expectEqual(7, annapolis.edition);
    try t.expectEqual(3, annapolis.update);
    try t.expect(annapolis.newer);
    try t.expectEqual(5, annapolis.band);
    try t.expectEqual(1000, annapolis.zip_bytes);
    try t.expectEqualStrings(test_base ++ "/z/" ++ @as([64]u8, @bitCast(@as([32][2]u8, @splat("01".*)))), annapolis.zip_url);
    try t.expectEqual(@as(Hash, @splat(1)), annapolis.zip_hash.?);
    try t.expectApproxEqAbs(-76.5, annapolis.box.start, 1e-9);
    try t.expectApproxEqAbs(0.1, annapolis.box.width, 1e-9);
    try t.expectApproxEqAbs(39, annapolis.box.north, 1e-9);

    // Over the date line it has two boxes, and one around both.
    const attu = cat.find("US3AK1XX").?;
    try t.expect(!attu.newer);
    try t.expectEqual(2, attu.boxes().len);
    try t.expectApproxEqAbs(179, attu.box.start, 1e-9);
    try t.expectApproxEqAbs(2.5, attu.box.width, 1e-9);
    try t.expectApproxEqAbs(52.5, attu.box.north, 1e-9);

    // One that the list lost stays, and one with no file has no address.
    try t.expect(cat.find("US2GONEX").?.zip_url.len > 0);
    try t.expectEqual(0, cat.find("US6NEW01").?.zip_url.len);
}

test "each byte of the head and the index counts" {
    const head = try Head.read(&test_head, test_root, .{}, null);
    for (0..head_size) |i| {
        var b = test_head;
        b[i] ^= 1;
        if (Head.read(&b, test_root, .{}, null)) |_| return error.TestUnexpectedResult else |_| {}
    }
    for (0..test_index.len) |i| {
        var b = test_index;
        b[i] ^= 1;
        try t.expectError(error.NotSigned, readIndex(t.allocator, &b, &head, test_base));
    }
    for ([_]usize{ 0, 1, 104, 319 }) |n| try t.expectError(error.WrongFile, Head.read(test_head[0..n], test_root, .{}, null));
    try t.expectError(error.WrongFile, readIndex(t.allocator, test_index[0 .. test_index.len - 1], &head, test_base));
    const other = try keyOf('x');
    try t.expectError(error.NotSigned, Head.read(&test_head, other.public_key.toBytes(), .{}, null));
}

test "an older head is refused, and so are two of one version" {
    const old = Age{ .epoch = 3, .version = 42 };
    _ = try Head.read(&test_head, test_root, old, &test_head);
    try t.expectError(error.TooOld, Head.read(&test_head, test_root, .{ .epoch = 3, .version = 43 }, null));
    try t.expectError(error.TooOld, Head.read(&test_head, test_root, .{ .epoch = 4 }, null));
    // A higher certificate counts more than a higher version.
    _ = try Head.read(&test_head, test_root, .{ .epoch = 2, .version = 1000 }, null);

    var next = test_head;
    next[16] = 43;
    try sign(&next);
    _ = try Head.read(&next, test_root, .{}, &test_head);
    try t.expectError(error.TooOld, Head.read(&test_head, test_root, .{}, &next));
    var twin = test_head;
    twin[32] ^= 1;
    try sign(&twin);
    try t.expectError(error.TwoHeads, Head.read(&twin, test_root, .{}, &test_head));
}

test "a head that was signed outside the time of its certificate is refused" {
    for ([_]u64{ 999, 2001 }) |at| {
        var b = test_head;
        std.mem.writeInt(u64, b[24..32], at, .little);
        try sign(&b);
        try t.expectError(error.NotSigned, Head.read(&b, test_root, .{}, null));
    }
}

test "an index that is signed and still wrong is refused" {
    const Bad = struct { at: usize, to: u8 };
    // The first entry is US2GONEX with one box, at 32, and the second US3AK1XX at 152.
    try t.expectEqualStrings("US2GONEX", test_index[32..40]);
    try t.expectEqualStrings("US3AK1XX", test_index[152..160]);
    for ([_]Bad{
        .{ .at = 16, .to = 4 }, // fewer charts than there are
        .{ .at = 16, .to = 6 }, // more
        .{ .at = 25, .to = 1 }, // a reserved byte
        .{ .at = 32, .to = 'X' }, // no name of a chart
        .{ .at = 35, .to = '/' },
        .{ .at = 34, .to = '9' },
        .{ .at = 154, .to = '1' }, // out of order
        .{ .at = 40, .to = 0 }, // no such state
        .{ .at = 40, .to = 5 },
        .{ .at = 40, .to = 2 }, // cancelled, with a file
        .{ .at = 41, .to = 33 }, // boxes
        .{ .at = 41, .to = 0 },
        .{ .at = 42, .to = 0 }, // no edition
        .{ .at = 59, .to = 0x7f }, // a file that is too large
        .{ .at = 63, .to = 0x7f },
        .{ .at = 128, .to = 1 }, // reserved
        .{ .at = 139, .to = 0x7f }, // the west side is no longitude
    }) |bad| {
        var b = test_index;
        b[bad.at] = bad.to;
        if (readAll(&b)) |cat| {
            var c = cat;
            c.deinit();
            std.debug.print("byte {d} as {d} was taken\n", .{ bad.at, bad.to });
            return error.TestUnexpectedResult;
        } else |e| try t.expectEqual(error.WrongFile, e);
    }
    // The districts 1 and 17, and one that is newer than this app
    var b = test_index;
    b[50] = 1;
    b[51] = 0x81;
    var cat = try readAll(&b);
    defer cat.deinit();
    const c = cat.find("US2GONEX").?;
    try t.expect(c.isIn(1) and c.isIn(17) and !c.isIn(5));
}

/// One chart of a list that a test makes. `zip` is its file, and an empty one is no file.
pub const TestChart = struct { name: *const [8]u8, state: u8 = 1, edition: u16 = 1, update: u16 = 0, listed: u16 = 0, districts: u16 = 0, zip: []const u8 = "", box: [4]i32 = .{ -765000000, 388000000, -764000000, 390000000 } };

/// A signed head with its index, for tests: the charts in the order of their names. Owned
/// by `alloc`.
pub fn testList(alloc: std.mem.Allocator, version: u64, signed_at: u64, charts: []const TestChart) !struct { head: [head_size]u8, index: []u8 } {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, test_index[0..index_start]);
    std.mem.writeInt(u32, out.items[16..20], @intCast(charts.len), .little);
    for (charts) |c| {
        var e: [entry_size + box_size]u8 = @splat(0);
        e[0..8].* = c.name.*;
        e[8] = c.state;
        e[9] = 1;
        if (c.zip.len > 0) {
            std.mem.writeInt(u16, e[10..12], c.edition, .little);
            std.mem.writeInt(u16, e[12..14], c.update, .little);
            std.mem.writeInt(u32, e[24..28], @intCast(c.zip.len), .little);
            std.mem.writeInt(u32, e[28..32], 128, .little);
            e[32..64].* = hashOf(c.zip);
        }
        std.mem.writeInt(u16, e[14..16], @max(c.edition, c.listed), .little);
        std.mem.writeInt(u16, e[16..18], c.update, .little);
        std.mem.writeInt(u16, e[18..20], c.districts, .little);
        std.mem.writeInt(u32, e[20..24], 12_000, .little);
        for (c.box, 0..) |v, i| std.mem.writeInt(i32, e[entry_size + i * 4 ..][0..4], v, .little);
        try out.appendSlice(alloc, &e);
    }
    const index = try out.toOwnedSlice(alloc);
    return .{ .head = try testHead(version, signed_at, index), .index = index };
}

/// A signed head that names `index`, for tests
pub fn testHead(version: u64, signed_at: u64, index: []const u8) ![head_size]u8 {
    var b = test_head;
    std.mem.writeInt(u64, b[16..24], version, .little);
    std.mem.writeInt(u64, b[24..32], signed_at, .little);
    std.mem.writeInt(u32, b[40..44], @intCast(index.len), .little);
    b[48..80].* = hashOf(index);
    try sign(&b);
    return b;
}

pub const test_store: Store = .{ .base = test_base, .root = test_root };

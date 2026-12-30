//! What a folder of charts holds.
//!
//! A chart folder holds files that are not charts. An exchange set carries
//! CATALOG.031 and a README. A bake leaves partition.tpart beside the archives.
//! A cell carries the text files its features reference. The app must name each
//! file before it tries to open it, or it offers the mariner a dead end.
//!
//! The verdict has two parts. This file makes the part that needs only the
//! name. A .pmtiles archive gets its second verdict from tile57, which opens
//! the archive and reports whether it carries a vector chart this build draws.
//!
//! S-57 names a dataset with 8 characters: 2 for the producer, 1 digit for the
//! usage band, 5 the producer assigns. The extension is 000 for the base cell,
//! and 001 upward for the updates that follow it. An update never opens alone.
//! It applies to its base cell, and tile57 reads the chain when it bakes.

const std = @import("std");
const owned = @import("owned");
const format = @import("shell/format.zig");

/// What a file is, from its name alone.
pub const Kind = enum {
    /// A baked archive. It opens as a chart if tile57 accepts it.
    baked,
    /// An S-57 base cell. It bakes before it draws.
    source,
    /// An S-57 update file. It bakes with its base cell.
    update,
    /// A picture chart. It belongs in the raster chart list.
    raster,
    /// A picture chart in a format that bakes first.
    raster_source,
    /// Not a chart.
    other,
};

/// The usage bands S-57 numbers 1 to 6, in the words the readouts use.
pub const bandName = format.bandName;

/// The name of the file, without its directory.
pub fn baseName(path: []const u8) []const u8 {
    if (std.mem.lastIndexOfAny(u8, path, "/\\")) |i| return path[i + 1 ..];
    return path;
}

/// The part of `basename` before the last dot, and the part after it. A name
/// with no dot has an empty extension.
fn split(basename: []const u8) struct { stem: []const u8, ext: []const u8 } {
    const i = std.mem.lastIndexOfScalar(u8, basename, '.') orelse
        return .{ .stem = basename, .ext = "" };
    return .{ .stem = basename[0..i], .ext = basename[i + 1 ..] };
}

/// True when `stem` is a chart dataset name, of either standard.
///
/// CATALOG.031 passes an extension test for an update file, so the name test
/// is what rejects it. Its third character is a letter.
pub fn isDatasetName(stem: []const u8) bool {
    return isS57Name(stem) or isS101Name(stem);
}

/// An S-57 dataset name: two characters for the producing agency, one for the
/// usage band, five the agency chooses. US5MD1MC.
fn isS57Name(stem: []const u8) bool {
    if (stem.len != 8) return false;
    if (!std.ascii.isAlphabetic(stem[0]) or !std.ascii.isAlphabetic(stem[1])) return false;
    if (stem[2] < '1' or stem[2] > '6') return false;
    for (stem[3..]) |c| if (!std.ascii.isAlphanumeric(c)) return false;
    return true;
}

/// An S-101 dataset name: 101 for the product, two characters for the agency,
/// and up to eight the agency chooses. 101AA00DS0001.
///
/// S-100 numbers the product where S-57 put the agency, so the name is longer
/// and the agency has moved along it. An S-101 name states no usage band. The
/// scale is in the dataset.
fn isS101Name(stem: []const u8) bool {
    if (stem.len < 5 or stem.len > 13) return false;
    if (!std.mem.eql(u8, stem[0..3], "101")) return false;
    if (!std.ascii.isAlphabetic(stem[3]) or !std.ascii.isAlphabetic(stem[4])) return false;
    for (stem[5..]) |c| if (!std.ascii.isAlphanumeric(c)) return false;
    return true;
}

/// The producing agency's code, which each standard reserves two characters
/// for: the first two of an S-57 name (US5MD12M -> US), and the two after the
/// product number in an S-101 name (101AA00DS0001 -> AA). Null when the name
/// is not a dataset name.
///
/// This is what lets a library be named by WHO MADE IT rather than by the
/// folder it arrived in — "All_ENCs.zip" and "ENC_ROOT" say nothing, and the
/// charts themselves know.
pub fn producerCode(stem: []const u8) ?[]const u8 {
    if (isS57Name(stem)) return stem[0..2];
    if (isS101Name(stem)) return stem[3..5];
    return null;
}

/// The hydrographic office a producer code belongs to. The code is the
/// country's, and for these that is the office a mariner names. A code not
/// listed returns null, and the set keeps its folder name.
pub fn agency(code: []const u8) ?[:0]const u8 {
    const offices = [_]struct { []const u8, [:0]const u8 }{
        .{ "US", "NOAA" },
        .{ "GB", "UKHO" },
        .{ "CA", "CHS" },
        .{ "AU", "AHO" },
        .{ "NZ", "LINZ" },
        .{ "NL", "Netherlands Hydrographic Office" },
        .{ "DE", "BSH" },
        .{ "FR", "Shom" },
        .{ "NO", "Norwegian Hydrographic Service" },
        .{ "DK", "Danish Geodata Agency" },
        .{ "SE", "Swedish Maritime Administration" },
        .{ "FI", "Finnish Transport Agency" },
        .{ "IE", "INFOMAR" },
        .{ "JP", "Japan Hydrographic Association" },
        .{ "BR", "DHN" },
        .{ "ZA", "SANHO" },
    };
    for (offices) |o| {
        if (std.ascii.eqlIgnoreCase(code, o[0])) return o[1];
    }
    return null;
}

/// The usage band an S-57 dataset name states, or null when the name states
/// none. An S-101 name states no band, and neither does a name that is not a
/// dataset name.
pub fn usageBand(stem: []const u8) ?u8 {
    if (!isS57Name(stem)) return null;
    return stem[2] - '0';
}

/// True when `ext` is a 3 digit S-57 extension of `low` to `high`.
fn isDigitExt(ext: []const u8, low: u16, high: u16) bool {
    if (ext.len != 3) return false;
    const n = std.fmt.parseInt(u16, ext, 10) catch return false;
    return n >= low and n <= high;
}

/// What a file is, from its name.
pub fn classify(basename: []const u8) Kind {
    const p = split(basename);
    if (std.ascii.eqlIgnoreCase(p.ext, "pmtiles")) return .baked;
    if (std.ascii.eqlIgnoreCase(p.ext, "mbtiles")) return .raster;
    if (std.ascii.eqlIgnoreCase(p.ext, "kap") or std.ascii.eqlIgnoreCase(p.ext, "bsb"))
        return .raster_source;
    if (!isDatasetName(p.stem)) return .other;
    if (isDigitExt(p.ext, 0, 0)) return .source;
    if (isDigitExt(p.ext, 1, 999)) return .update;
    return .other;
}

/// The cell name a chart file carries, or null when the name is not a dataset
/// name. A bake writes the cell name as the archive stem, so this answers for
/// both a source cell and a baked archive.
pub fn cellName(basename: []const u8) ?[]const u8 {
    const p = split(basename);
    return if (isDatasetName(p.stem)) p.stem else null;
}

// ---- scanning a folder ------------------------------------------------------

/// What tile57 reports about one chart file.
pub const Facts = struct {
    /// The compilation scale the bake embedded. 0 when the archive states none.
    scale: i32 = 0,
    /// West, south, east, north. Null when the archive states no bounds.
    bounds: ?[4]f64 = null,
    /// DSID EDTN and UPDN, after the update chain is applied. Both 0 for a
    /// file that states no dataset identity: a baked archive, a picture, or an
    /// entry read from a zip listing.
    edition: u32 = 0,
    update: u32 = 0,
    /// An older engine made this chart, and it can miss a danger.
    outdated: bool = false,
    /// This prepared chart lacks an update, or its file was cut.
    incomplete: bool = false,
};

/// What a baked archive turned out to hold.
pub const Verdict = enum {
    /// A vector chart this build draws.
    chart,
    /// Images, not vector tiles. A baked RNC or imagery. It draws, through
    /// the raster chart list.
    raster,
    /// Neither. A foreign archive, or one that does not open.
    no,
};

/// Opens a baked archive and reports what it holds. capi.zig binds this to
/// tile57, which is the only thing that can tell a chart from a picture: both
/// open, and both carry coverage and a scale.
pub const Verify = *const fn (ctx: ?*anyopaque, path: [:0]const u8, out: *Facts) Verdict;

/// What the engine reports one file to be.
pub const InventoryKind = enum { other, source, update, baked, raster };

pub const InventoryRow = struct {
    /// Owned by the allocator the take was given, and freed with the row list.
    /// The engine's own strings are valid only until its handle closes, and the
    /// take closes it before returning, so a row holds a copy.
    path: []const u8,
    name: []const u8 = "",
    kind: InventoryKind = .other,
    bytes: u64 = 0,
    scale: i32 = 0,
    bounds: ?[4]f64 = null,
    /// DSID EDTN and UPDN. 0 when the file states neither.
    edition: u32 = 0,
    update: u32 = 0,
    /// An older engine made this chart, and it can miss a danger.
    outdated: bool = false,
    /// This prepared chart lacks an update, or its file was cut.
    incomplete: bool = false,
};

/// What a scan wants to know of a path.
pub const Look = struct {
    /// The charts of a .zip draw from there, so each has to state its edition, its
    /// scale, and its bounds. That reads all of them. Else their names are enough.
    into_zip: bool = false,
};

/// What a path holds. Appends a row per file that looks like a chart and
/// returns true. False when the path cannot be read.
///
/// root.zig binds this to tile57_inventory_open. A null function reads names
/// instead, which is what the archive listing does: an entry inflates before
/// it can be read.
///
/// `ctx` is a `*const Look`, or null for one with nothing set.
pub const TakeInventory = *const fn (
    ctx: ?*anyopaque,
    alloc: std.mem.Allocator,
    path: []const u8,
    out: *std.ArrayList(InventoryRow),
) bool;

/// One chart file the scan found.
pub const Cell = struct {
    /// The absolute path, owned by the Scan.
    path: [:0]u8,
    /// The 8 character dataset name. A slice of `path`.
    name: []const u8,
    kind: Kind,
    /// 1 to 6. 0 when the name carries no usage band.
    band: u8,
    bytes: u64,
    facts: Facts = .{},
    /// False when the file carries a chart name and tile57 refused it.
    usable: bool = true,
};

/// What one folder holds.
pub const Scan = struct {
    alloc: std.mem.Allocator,
    /// The folder or file the scan started from.
    root: []u8,
    /// The baked archives and the source cells, by name.
    cells: []Cell,
    /// The picture charts, which belong in the raster chart list.
    raster: []Cell,
    /// S-57 update files. Each one bakes with its base cell.
    updates: usize,
    /// The path of each update file.
    update_files: []const [:0]const u8 = &.{},
    /// Files that are not charts.
    other: usize,
    /// Files that carry a chart name and that tile57 refused.
    refused: usize,
    /// Files with the name of a chart that are none in a form the engine knows, such
    /// as an encrypted chart. Not in `refused`.
    unknown: usize = 0,
    /// The agency every chart here came from, when they all came from one.
    /// Null when they disagree, or when nothing here carries a dataset name:
    /// a mixed folder has no one name, and picking one of them would be wrong.
    producer: ?[2]u8 = null,

    pub fn deinit(self: *Scan) void {
        for (self.cells) |c| self.alloc.free(c.path);
        for (self.raster) |c| self.alloc.free(c.path);
        for (self.update_files) |p| self.alloc.free(p);
        self.alloc.free(self.update_files);
        self.alloc.free(self.cells);
        self.alloc.free(self.raster);
        self.alloc.free(self.root);
    }

    /// How many cells bake before they draw.
    pub fn sourceCount(self: *const Scan) usize {
        var n: usize = 0;
        for (self.cells) |c| if (c.kind == .source) {
            n += 1;
        };
        return n;
    }

    /// The bytes of every cell.
    pub fn totalBytes(self: *const Scan) u64 {
        var n: u64 = 0;
        for (self.cells) |c| n += c.bytes;
        return n;
    }
};

/// The same text for a base file and each update file that can belong to it, in
/// `a`. An update lies beside its base. Some chart offices give each update a
/// folder with its number for a name, CHART/1/0/CHART.000 and
/// CHART/1/1/CHART.001, so the numbered folders beside one another are one place.
/// That is the rule of tile57, which bakes the chart.
pub fn family(a: std.mem.Allocator, path: []const u8) ![]const u8 {
    const stem = split(path).stem;
    const name = std.fs.path.basename(stem);
    const folder = std.fs.path.dirname(path) orelse return stem;
    const number = std.fs.path.basename(folder);
    if (number.len == 0 or number.len > 3) return stem;
    for (number) |c| if (!std.ascii.isDigit(c)) return stem;
    return std.fmt.allocPrint(a, "{s}/#/{s}", .{ std.fs.path.dirname(folder) orelse "", name });
}

/// `family` with the edition that the file states.
fn ofEdition(a: std.mem.Allocator, r: InventoryRow) ![]const u8 {
    return std.fmt.allocPrint(a, "{s}#{d}", .{ try family(a, r.path), r.edition });
}

/// True when `x` is a later issue of the chart `y`: by the edition, then by the
/// last update. Where a file states no edition, the numbers of the folders say it:
/// CHART/2/0 is later than CHART/1/0.
pub fn isLater(x: Cell, y: Cell) bool {
    if (x.facts.edition != 0 and y.facts.edition != 0) {
        if (x.facts.edition != y.facts.edition) return x.facts.edition > y.facts.edition;
        if (x.facts.update != y.facts.update) return x.facts.update > y.facts.update;
    }
    const a = folderNumbers(x.path);
    const b = folderNumbers(y.path);
    return std.mem.eql(u8, a.over, b.over) and std.mem.order(u32, &a.numbers, &b.numbers) == .gt;
}

/// The numbers of the two folders over a file, and the folder over these. Two paths
/// with a number in only one of the two have another `over`, or count as 0.
fn folderNumbers(path: []const u8) struct { over: []const u8, numbers: [2]u32 } {
    var over = std.fs.path.dirname(path) orelse "";
    var numbers: [2]u32 = .{ 0, 0 };
    for (0..2) |_| {
        const name = std.fs.path.basename(over);
        if (name.len == 0 or name.len > 3) break;
        const n = std.fmt.parseInt(u32, name, 10) catch break;
        numbers = .{ n, numbers[0] };
        over = std.fs.path.dirname(over) orelse "";
    }
    return .{ .over = over, .numbers = numbers };
}

/// The agency every cell agrees on, or null. A set of charts from two offices
/// has no single name, and one of the two would be a lie about the rest.
fn agreedProducer(cells: []const Cell) ?[2]u8 {
    var found: ?[2]u8 = null;
    for (cells) |c| {
        const code = producerCode(c.name) orelse return null;
        const two: [2]u8 = .{ code[0], code[1] };
        if (found) |f| {
            if (!std.mem.eql(u8, &f, &two)) return null;
        } else found = two;
    }
    return found;
}

/// Walk `root` and name everything under it. `root` is a folder or a single
/// file. A folder is walked to the bottom, because a bake mirrors the exchange
/// set's tree and a library is nested, not flat.
///
/// `verify` gives the second verdict on each baked archive. Pass null to take
/// the name as the whole answer, which is what a caller without the engine
/// does.
pub fn scan(
    alloc: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    verify: ?Verify,
    verify_ctx: ?*anyopaque,
) !Scan {
    return scanWith(alloc, io, root, verify, verify_ctx, null, null);
}

/// The same, with the engine reporting what each file is. A null `inventory`
/// keeps the name-reading walk.
pub fn scanWith(
    alloc: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    verify: ?Verify,
    verify_ctx: ?*anyopaque,
    inventory: ?TakeInventory,
    inventory_ctx: ?*anyopaque,
) !Scan {
    var cells: std.ArrayList(Cell) = .empty;
    var raster: std.ArrayList(Cell) = .empty;
    var updates: std.ArrayList([:0]const u8) = .empty;
    errdefer {
        for (cells.items) |c| alloc.free(c.path);
        for (raster.items) |c| alloc.free(c.path);
        for (updates.items) |p| alloc.free(p);
        cells.deinit(alloc);
        raster.deinit(alloc);
        updates.deinit(alloc);
    }
    var counts = struct { other: usize = 0, refused: usize = 0, unknown: usize = 0 }{};

    if (inventory) |ask| {
        var rows = std.ArrayList(InventoryRow).empty;
        defer {
            for (rows.items) |r| {
                alloc.free(r.path);
                alloc.free(r.name);
            }
            rows.deinit(alloc);
        }
        if (ask(inventory_ctx, alloc, root, &rows)) {
            // The update files beside each base cell, keyed by the
            // path without its extension: the folder and the stem. A base
            // cell states UPDN 0 however many updates have been written beside
            // it, and NOAA's catalog states the number of the last one, so a
            // cell fully up to date read as one update behind for every update
            // it had. An update file in another folder is for another copy of
            // the cell, except in a numbered one (`family`): there it counts
            // when it is of the same edition.
            //
            // The engine stops at the first update that is missing, so the ones after
            // it do not count: a whole copy of the chart is newer than that one.
            var keys = std.heap.ArenaAllocator.init(alloc);
            defer keys.deinit();
            const ka = keys.allocator();
            const Numbers = std.StaticBitSet(1000);
            var beside = std.StringHashMap(Numbers).init(ka);
            for (rows.items) |r| {
                if (r.kind != .update) continue;
                const p = split(r.path);
                const n = std.fmt.parseInt(u32, p.ext, 10) catch continue;
                for ([_][]const u8{ p.stem, try ofEdition(ka, r) }) |key| {
                    const slot = try beside.getOrPutValue(key, .empty);
                    if (n < Numbers.bit_length) slot.value_ptr.set(n);
                }
            }
            for (rows.items) |r| {
                // The engine opens a picture that is ready, and it names a
                // .kap `other`, because that one bakes first. So its name
                // decides, as in the walk below. A .bsb beside it holds only
                // text about the chart. A path with no file has a row too, with
                // no bytes.
                const sheet = r.bytes > 0 and std.ascii.eqlIgnoreCase(split(r.path).ext, "kap");
                if (!sheet) switch (r.kind) {
                    .update => {
                        const path = try alloc.dupeSentinel(u8, r.path, 0);
                        errdefer alloc.free(path);
                        try updates.append(alloc, path);
                        continue;
                    },
                    .other => {
                        // A .zip that a person chose, which cannot be listed.
                        if (std.ascii.endsWithIgnoreCase(root, ".zip") and std.mem.eql(u8, r.path, root)) {
                            counts.refused += 1;
                            continue;
                        }
                        const named = classify(std.fs.path.basename(r.path)) == .source;
                        (if (!named) &counts.other else if (isCutOff(io, r.path)) &counts.refused else &counts.unknown).* += 1;
                        continue;
                    },
                    else => {},
                };
                const path = try alloc.dupeSentinel(u8, r.path, 0);
                errdefer alloc.free(path);
                // A Cell's name is a slice of its path, and the Scan frees the
                // path alone. The engine states the name; this locates it in the
                // path so the ownership stays as it was, and falls back to the
                // stem for a dataset whose DSNM differs from its file name. A
                // picture gets the name of its file with the extension, as in
                // the walk below, because `stemOf` cuts at the last dot.
                const base = std.fs.path.basename(path);
                const at = base.ptr - path.ptr;
                const picture = sheet or r.kind == .raster;
                const name = if (picture)
                    base
                else if (std.mem.indexOf(u8, base, r.name)) |off|
                    path[at + off ..][0..r.name.len]
                else
                    base[0 .. base.len - std.fs.path.extension(base).len];
                var update = r.update;
                if (r.kind == .source) {
                    var there = beside.get(split(path).stem) orelse Numbers.empty;
                    if (beside.get(try ofEdition(ka, r))) |more| there.setUnion(more);
                    while (update + 1 < Numbers.bit_length and there.isSet(update + 1)) update += 1;
                }
                const cell: Cell = .{
                    .path = path,
                    .name = name,
                    .kind = if (sheet) .raster_source else switch (r.kind) {
                        .source => .source,
                        .baked => .baked,
                        .raster => .raster,
                        else => unreachable,
                    },
                    // The band digit an S-57 name states is the producer's own,
                    // so it is read where the name has one. An S-101 name
                    // states none.
                    .band = usageBand(name) orelse 0,
                    .bytes = r.bytes,
                    .facts = .{
                        .scale = r.scale,
                        .bounds = r.bounds,
                        .edition = r.edition,
                        .update = update,
                        .outdated = r.outdated,
                        .incomplete = r.incomplete,
                    },
                };
                if (picture) try raster.append(alloc, cell) else try cells.append(alloc, cell);
            }
            const found = try cells.toOwnedSlice(alloc);
            return .{
                .alloc = alloc,
                .root = try alloc.dupe(u8, root),
                .cells = found,
                .raster = try raster.toOwnedSlice(alloc),
                .updates = updates.items.len,
                .update_files = try updates.toOwnedSlice(alloc),
                .other = counts.other,
                .refused = counts.refused,
                .unknown = counts.unknown,
                .producer = agreedProducer(found),
            };
        }
    }

    const cwd = std.Io.Dir.cwd();
    if (cwd.openDir(io, root, .{ .iterate = true })) |*d| {
        var dir = d.*;
        defer dir.close(io);
        var w = try dir.walk(alloc);
        defer w.deinit();
        while (try w.next(io)) |e| {
            if (e.kind == .directory) continue;
            const path = try std.fs.path.joinZ(alloc, &.{ root, e.path });
            errdefer alloc.free(path);
            try take(alloc, path, e.basename, fileSize(io, path), verify, verify_ctx, &cells, &raster, &updates, &counts);
        }
    } else |_| {
        // A single file. The open panel takes one archive as readily as a
        // folder of them.
        const path = try alloc.dupeSentinel(u8, root, 0);
        errdefer alloc.free(path);
        try take(alloc, path, baseName(root), fileSize(io, path), verify, verify_ctx, &cells, &raster, &updates, &counts);
    }

    const by_name = struct {
        fn lessThan(_: void, a: Cell, b: Cell) bool {
            return std.mem.lessThan(u8, a.path, b.path);
        }
    }.lessThan;
    std.mem.sort(Cell, cells.items, {}, by_name);
    std.mem.sort(Cell, raster.items, {}, by_name);

    const owned_cells = try cells.toOwnedSlice(alloc);
    return .{
        .alloc = alloc,
        .root = try alloc.dupe(u8, root),
        .cells = owned_cells,
        .raster = try raster.toOwnedSlice(alloc),
        .updates = updates.items.len,
        .update_files = try updates.toOwnedSlice(alloc),
        .other = counts.other,
        .refused = counts.refused,
        .producer = agreedProducer(owned_cells),
    };
}

/// One entry of an archive's listing: the name as stored, and what it weighs
/// unpacked.
pub const Entry = struct {
    name: []const u8,
    bytes: u64 = 0,
};

/// `scan` over an ARCHIVE's entry names instead of a folder's files. `root` is
/// the archive itself, and each Cell's `path` is the ENTRY NAME — which is
/// what the engine's zip bake takes back, so what this reports can be handed
/// straight to it.
///
/// There is no verify pass. Verifying means opening the archive and asking the
/// engine what it is, and an entry has no path to open; inside a .zip a name
/// is the whole answer. So a `.pmtiles` in here is believed rather than
/// checked, and the refused count is always zero — a foreign archive that a
/// folder scan would reject is only found when it is read.
pub fn scanEntries(alloc: std.mem.Allocator, root: []const u8, entries: []const Entry) !Scan {
    var cells: std.ArrayList(Cell) = .empty;
    var raster: std.ArrayList(Cell) = .empty;
    var updates: std.ArrayList([:0]const u8) = .empty;
    errdefer {
        for (cells.items) |c| alloc.free(c.path);
        for (raster.items) |c| alloc.free(c.path);
        for (updates.items) |p| alloc.free(p);
        cells.deinit(alloc);
        raster.deinit(alloc);
        updates.deinit(alloc);
    }
    var counts = struct { other: usize = 0, refused: usize = 0 }{};

    for (entries) |e| {
        if (e.name.len == 0 or e.name[e.name.len - 1] == '/') continue;
        // A prepared chart is written under the entry's own path.
        if (climbs(e.name)) continue;
        const path = try alloc.dupeSentinel(u8, e.name, 0);
        errdefer alloc.free(path);
        try take(alloc, path, baseName(e.name), e.bytes, null, null, &cells, &raster, &updates, &counts);
    }

    const by_name = struct {
        fn lessThan(_: void, a: Cell, b: Cell) bool {
            return std.mem.lessThan(u8, a.path, b.path);
        }
    }.lessThan;
    std.mem.sort(Cell, cells.items, {}, by_name);
    std.mem.sort(Cell, raster.items, {}, by_name);

    const owned_cells = try cells.toOwnedSlice(alloc);
    return .{
        .alloc = alloc,
        .root = try alloc.dupe(u8, root),
        .cells = owned_cells,
        .raster = try raster.toOwnedSlice(alloc),
        .updates = updates.items.len,
        .update_files = try updates.toOwnedSlice(alloc),
        .other = counts.other,
        .refused = counts.refused,
        .producer = agreedProducer(owned_cells),
    };
}

/// True for an entry name that leads out of the folder it is unpacked into.
pub fn climbs(name: []const u8) bool {
    var parts = std.mem.tokenizeAny(u8, name, "/\\");
    while (parts.next()) |p| if (std.mem.eql(u8, p, "..")) return true;
    return false;
}

/// Name one file and put it on the list it belongs on. `path` is owned by this
/// function from here down: it goes on a list or it is freed.
fn take(
    alloc: std.mem.Allocator,
    path: [:0]u8,
    basename: []const u8,
    bytes: u64,
    verify: ?Verify,
    verify_ctx: ?*anyopaque,
    cells: *std.ArrayList(Cell),
    raster: *std.ArrayList(Cell),
    updates: *std.ArrayList([:0]const u8),
    counts: anytype,
) !void {
    const kind = classify(basename);
    switch (kind) {
        .other => {
            alloc.free(path);
            counts.other += 1;
            return;
        },
        .update => {
            try updates.append(alloc, path);
            return;
        },
        else => {},
    }

    const name_start = path.len - basename.len;
    const stem = cellName(basename);
    var cell: Cell = .{
        .path = path,
        .name = if (stem) |s| path[name_start .. name_start + s.len] else path[name_start..],
        .kind = kind,
        .band = if (stem) |s| usageBand(s) orelse 0 else 0,
        .bytes = bytes,
    };

    if (kind == .raster or kind == .raster_source) {
        try raster.append(alloc, cell);
        return;
    }

    // A baked archive keeps its chart name whatever it holds inside. Only the
    // engine can tell a chart from a picture archive or a foreign bake.
    if (kind == .baked) {
        if (verify) |v| {
            var facts: Facts = .{};
            switch (v(verify_ctx, path, &facts)) {
                .chart => cell.facts = facts,
                .raster => {
                    // A baked RNC. It is a chart, and the raster chart list is
                    // where it draws.
                    cell.kind = .raster;
                    try raster.append(alloc, cell);
                    return;
                },
                .no => {
                    counts.refused += 1;
                    alloc.free(path);
                    return;
                },
            }
        }
    }
    try cells.append(alloc, cell);
}

/// True for a file with the name of a chart, which the engine did not take, when it is
/// a chart that was cut off. A chart file begins with the length of its first record,
/// in five digits. An encrypted chart does not, and to get it again changes nothing.
fn isCutOff(io: std.Io, path: []const u8) bool {
    const f = std.Io.Dir.cwd().openFile(io, path, .{}) catch return true;
    defer f.close(io);
    var first: [5]u8 = undefined;
    const n = f.readPositionalAll(io, &first, 0) catch return true;
    for (first[0..n]) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

fn fileSize(io: std.Io, path: [:0]const u8) u64 {
    const f = std.Io.Dir.cwd().openFile(io, path, .{}) catch return 0;
    defer f.close(io);
    const st = f.stat(io) catch return 0;
    return st.size;
}

// ---- the read a shell draws ---------------------------------------------------

/// What a scanned file is. The same six `Kind` names, as the header states
/// them.
pub const FileKind = enum(c_int) {
    /// A baked archive: it draws now.
    baked = 0,
    /// An S-57 base cell: it bakes before it draws.
    source = 1,
    /// An S-57 update file: it bakes with its base cell.
    update = 2,
    /// A picture chart: it draws now, through the raster chart list.
    raster = 3,
    /// A picture chart in a format that bakes first.
    raster_source = 4,
    /// Not a chart.
    other = 5,
};

fn fileKindOf(k: Kind) FileKind {
    return switch (k) {
        .baked => .baked,
        .source => .source,
        .update => .update,
        .raster => .raster,
        .raster_source => .raster_source,
        .other => .other,
    };
}

/// One chart file the scan found.
pub const File = extern struct {
    /// The absolute path, or the entry name inside an archive.
    path: [*:0]const u8,
    /// The 8 character dataset name.
    name: [*:0]const u8,
    kind: FileKind,
    /// 1 to 6, or 0 when the name has no usage band.
    band: c_int,
    /// The band in the words the readouts use. Empty when `band` is 0.
    band_name: [*:0]const u8,
    bytes: u64,
    /// 0 when the archive states none.
    scale: f64,
    /// 1 when the archive states its coverage, and the four edges of it.
    located: c_int,
    west: f64,
    south: f64,
    east: f64,
    north: f64,
    /// The dataset edition and update number from DSID. Both 0 when the file
    /// states no identity.
    edition: u32,
    update: u32,
    /// 1 when this source cell was written after the chart prepared from it,
    /// so the chart draws an older edition until it is prepared again. Also 1
    /// when an older engine made that chart. 0 for every other file.
    stale: c_int = 0,
    incomplete: c_int = 0,
};

/// What one folder or archive holds.
pub const Found = extern struct {
    /// The folder or file the scan started from.
    root: [*:0]const u8,
    /// S-57 update files. Each one bakes with its base cell.
    updates: usize,
    /// Files that are not charts.
    other: usize,
    /// Files that carry a chart name and that tile57 refused. Always 0 for an
    /// archive, where the name is the whole answer.
    refused: usize,
    /// How many cells bake before they draw.
    sources: usize,
    /// The bytes of every cell.
    bytes: u64,
    /// The two-letter agency every chart here came from. Empty when they
    /// disagree, or when no file here has a dataset name.
    producer: [*:0]const u8,
};

/// A scan, held until the shell frees it.
pub const Read = struct {
    arena: std.heap.ArenaAllocator,
    found: Found = undefined,
    /// The baked archives and the source cells, by name.
    cells: []const *const File = &.{},
    /// The picture charts, which belong in the raster chart list.
    raster: []const *const File = &.{},

    pub fn free(self: *Read) void {
        const gpa = self.arena.child_allocator;
        self.arena.deinit();
        gpa.destroy(self);
    }
};

/// The scan as structs.
pub fn toRead(gpa: std.mem.Allocator, s: *const Scan) !*Read {
    const self = try gpa.create(Read);
    errdefer gpa.destroy(self);
    self.* = .{ .arena = std.heap.ArenaAllocator.init(gpa) };
    errdefer self.arena.deinit();
    const a = self.arena.allocator();

    self.found = .{
        .root = try owned.str(a, s.root),
        .updates = s.updates,
        .other = s.other,
        .refused = s.refused,
        .sources = s.sourceCount(),
        .bytes = s.totalBytes(),
        .producer = if (s.producer) |p| try owned.str(a, &p) else try owned.str(a, ""),
    };
    self.cells = try readFiles(a, s.cells);
    self.raster = try readFiles(a, s.raster);
    return self;
}

/// A file name without its extension, which is what a prepared chart and the
/// file it was made from have in common.
pub fn stemOf(name: []const u8) []const u8 {
    const base = baseName(name);
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return base;
    return base[0..dot];
}

/// One scanned file as the C struct, with its strings in `a`.
pub fn fileOf(a: std.mem.Allocator, c: Cell) !File {
    return .{
        .path = try owned.str(a, c.path),
        .name = try owned.str(a, c.name),
        .kind = fileKindOf(c.kind),
        .band = c.band,
        .band_name = if (c.band >= 1 and c.band <= 6)
            try owned.str(a, bandName(c.band))
        else
            try owned.str(a, ""),
        .bytes = c.bytes,
        .scale = c.facts.scale,
        .located = @intFromBool(c.facts.bounds != null),
        .west = if (c.facts.bounds) |b| b[0] else 0,
        .south = if (c.facts.bounds) |b| b[1] else 0,
        .east = if (c.facts.bounds) |b| b[2] else 0,
        .north = if (c.facts.bounds) |b| b[3] else 0,
        .edition = c.facts.edition,
        .update = c.facts.update,
    };
}

fn readFiles(a: std.mem.Allocator, cells: []const Cell) ![]const *const File {
    const out = try a.alloc(File, cells.len);
    const by_ptr = try a.alloc(*const File, cells.len);
    for (cells, out, by_ptr) |c, *dst, *p| {
        owned.fill(File, dst, try fileOf(a, c));
        p.* = dst;
    }
    return by_ptr;
}

test "a baked archive and a source cell are charts" {
    try std.testing.expectEqual(Kind.baked, classify("US5MD1MC.pmtiles"));
    try std.testing.expectEqual(Kind.source, classify("US5MD1MC.000"));
    try std.testing.expectEqual(Kind.update, classify("US5MD1MC.004"));
}

test "the files beside a chart are not charts" {
    // Every one of these reached the recent list by being picked in the open
    // panel. None of them opens.
    try std.testing.expectEqual(Kind.other, classify("CATALOG.031"));
    try std.testing.expectEqual(Kind.other, classify("partition.tpart"));
    try std.testing.expectEqual(Kind.other, classify("delete_old_cluster.sh"));
    try std.testing.expectEqual(Kind.other, classify("README.TXT"));
    try std.testing.expectEqual(Kind.other, classify("US348MCA.TXT"));
    try std.testing.expectEqual(Kind.other, classify("US5MD1MC.pmtiles.sha"));
    try std.testing.expectEqual(Kind.other, classify("index.json"));
}

test "a picture chart is named as one" {
    // The mariner picked a chart. It is the other kind, and the open panel
    // for raster charts takes it.
    try std.testing.expectEqual(Kind.raster, classify("ncds_08.mbtiles"));
    try std.testing.expectEqual(Kind.raster_source, classify("11013_1.KAP"));
}

test "a .kap that the engine names other is a picture to prepare" {
    const engine = struct {
        fn take(_: ?*anyopaque, a: std.mem.Allocator, _: []const u8, out: *std.ArrayList(InventoryRow)) bool {
            for ([_]struct { []const u8, []const u8, InventoryKind, u64 }{
                .{ "/c/chart.1.KAP", "", .other, 900 },
                .{ "/c/chart.2.KAP", "", .other, 900 },
                .{ "/c/11013.BSB", "", .other, 900 },
                .{ "/c/chart.1.pmtiles", "chart.1", .raster, 900 },
                .{ "/c/gone.KAP", "", .other, 0 },
            }) |row| {
                const path = a.dupe(u8, row[0]) catch return false;
                const name = a.dupe(u8, row[1]) catch return false;
                out.append(a, .{ .path = path, .name = name, .kind = row[2], .bytes = row[3] }) catch return false;
            }
            return true;
        }
    };
    var s = try scanWith(std.testing.allocator, std.testing.io, "/c", null, null, engine.take, null);
    defer s.deinit();
    try std.testing.expectEqual(0, s.cells.len);
    try std.testing.expectEqual(3, s.raster.len);
    try std.testing.expectEqual(Kind.raster_source, s.raster[0].kind);
    try std.testing.expectEqualStrings("chart.1", stemOf(s.raster[0].name));
    try std.testing.expectEqualStrings("chart.2", stemOf(s.raster[1].name));
    try std.testing.expectEqual(Kind.raster, s.raster[2].kind);
    try std.testing.expectEqualStrings("chart.1", stemOf(s.raster[2].name));
    try std.testing.expectEqual(2, s.other);
}

test "a dataset name carries the producer and the usage band" {
    try std.testing.expect(isDatasetName("US5MD1MC"));
    try std.testing.expect(isDatasetName("GB5X01SE")); // any producer, not only US
    try std.testing.expect(!isDatasetName("US5MD1M")); // 7 characters
    try std.testing.expect(!isDatasetName("US5MD1MCX")); // 9 characters
    try std.testing.expect(!isDatasetName("US7MD1MC")); // band 7 does not exist
    try std.testing.expect(!isDatasetName("U55MD1MC")); // producer is 2 letters
    try std.testing.expect(!isDatasetName("CATALOG.")); // the third character is a letter

    try std.testing.expectEqual(@as(?u8, 5), usageBand("US5MD1MC"));
    try std.testing.expectEqual(@as(?u8, 1), usageBand("US1EEZ1M"));
    try std.testing.expectEqual(@as(?u8, null), usageBand("partition"));
}

test "an S-101 cell is a chart" {
    // S-100 names a dataset by product, producer and a free-text part:
    // 101 for S-101, AA for the agency, DS0001 for the dataset. The name is
    // longer than an S-57 one and states no usage band.
    try std.testing.expectEqual(Kind.source, classify("101AA00DS0001.000"));
    try std.testing.expectEqual(Kind.update, classify("101AA00DS0001.001"));
    try std.testing.expectEqual(Kind.baked, classify("101AA00DS0001.pmtiles"));
    try std.testing.expectEqual(Kind.other, classify("101AA00DS0001.yaml"));

    try std.testing.expect(isDatasetName("101AA00DS0001"));
    try std.testing.expect(isDatasetName("101GB")); // the free part may be empty
    try std.testing.expect(!isDatasetName("101AA00DS00012")); // 14 characters
    try std.testing.expect(!isDatasetName("1010000DS0001")); // the agency is 2 letters
    try std.testing.expect(!isDatasetName("102AA00DS0001")); // another S-100 product
    try std.testing.expect(!isDatasetName("101AA00DS-001")); // the free part is alphanumeric

    // The agency moved along the name when S-100 numbered the product first.
    try std.testing.expectEqualStrings("AA", producerCode("101AA00DS0001").?);
    try std.testing.expectEqualStrings("US", producerCode("US5MD1MC").?);
    // An S-101 name states no band. The scale is in the dataset.
    try std.testing.expectEqual(@as(?u8, null), usageBand("101AA00DS0001"));
    try std.testing.expectEqualStrings("101AA00DS0001", cellName("101AA00DS0001.000").?);
}

test "a cell name comes off either kind of chart file" {
    try std.testing.expectEqualStrings("US5MD1MC", cellName("US5MD1MC.000").?);
    try std.testing.expectEqualStrings("US5MD1MC", cellName("US5MD1MC.pmtiles").?);
    try std.testing.expectEqual(@as(?[]const u8, null), cellName("partition.tpart"));
}

test "the band names match the readouts" {
    try std.testing.expectEqualStrings("Overview", bandName(1));
    try std.testing.expectEqualStrings("Harbor", bandName(5));
    try std.testing.expectEqualStrings("Berthing", bandName(6));
}

test "a name with no directory is its own base name" {
    try std.testing.expectEqualStrings("US5MD1MC.000", baseName("/a/b/US5MD1MC.000"));
    try std.testing.expectEqualStrings("US5MD1MC.000", baseName("US5MD1MC.000"));
}

// ---- the scan ---------------------------------------------------------------

const t = std.testing;

/// An exchange set beside a bake, with the files that are not charts. Every
/// name here is one the open panel accepted at least once.
fn writeTestTree(tmp: *t.TmpDir, io: std.Io) !void {
    try tmp.dir.createDirPath(io, "US5MD1MC");
    try tmp.dir.createDirPath(io, "US4MD1PM");
    const files = [_]struct { p: []const u8, d: []const u8 }{
        .{ .p = "US5MD1MC/US5MD1MC.000", .d = "cell" },
        .{ .p = "US5MD1MC/US5MD1MC.001", .d = "update" },
        .{ .p = "US5MD1MC/US348MCA.TXT", .d = "note" },
        .{ .p = "US4MD1PM/US4MD1PM.pmtiles", .d = "archive" },
        .{ .p = "CATALOG.031", .d = "catalog" },
        .{ .p = "README.TXT", .d = "readme" },
        .{ .p = "partition.tpart", .d = "sidecar" },
        .{ .p = "ncds_08.mbtiles", .d = "picture" },
    };
    for (files) |f| try tmp.dir.writeFile(io, .{ .sub_path = f.p, .data = f.d });
}

fn tmpRoot(tmp: *t.TmpDir) ![]u8 {
    return std.fmt.allocPrint(t.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
}

test "a scan finds the charts and counts the rest" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, null, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 2), s.cells.len);
    try t.expectEqualStrings("US4MD1PM", s.cells[0].name);
    try t.expectEqual(Kind.baked, s.cells[0].kind);
    try t.expectEqual(@as(u8, 4), s.cells[0].band);
    try t.expectEqualStrings("US5MD1MC", s.cells[1].name);
    try t.expectEqual(Kind.source, s.cells[1].kind);
    try t.expectEqual(@as(u8, 5), s.cells[1].band);

    // The picture chart is found, and it is kept apart from the ENC.
    try t.expectEqual(@as(usize, 1), s.raster.len);
    try t.expectEqualStrings("ncds_08.mbtiles", baseName(s.raster[0].path));

    try t.expectEqual(@as(usize, 1), s.updates);
    try t.expectEqual(@as(usize, 4), s.other); // the TXTs, the catalog, the sidecar
    try t.expectEqual(@as(usize, 1), s.sourceCount());
    try t.expect(s.totalBytes() > 0);
}

/// Refuses every archive, as tile57 does for a foreign bake.
fn refuseAll(_: ?*anyopaque, _: [:0]const u8, _: *Facts) Verdict {
    return .no;
}

/// Accepts every archive and reports one Annapolis harbor chart.
fn acceptAll(_: ?*anyopaque, _: [:0]const u8, out: *Facts) Verdict {
    out.* = .{ .scale = 12000, .bounds = .{ -76.6, 38.9, -76.4, 39.0 } };
    return .chart;
}

/// Every archive holds images, as a baked RNC does.
fn rasterAll(_: ?*anyopaque, _: [:0]const u8, _: *Facts) Verdict {
    return .raster;
}

test "an archive the engine refuses is not offered as a chart" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, refuseAll, null);
    defer s.deinit();

    // The source cell stays. Only the archive needed the engine's verdict.
    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqualStrings("US5MD1MC", s.cells[0].name);
    try t.expectEqual(@as(usize, 1), s.refused);
}

test "a baked RNC joins the raster charts, not the ENC" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, rasterAll, null);
    defer s.deinit();

    // The archive moves across. The source cell is untouched: it never went to
    // the engine.
    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqual(Kind.source, s.cells[0].kind);
    try t.expectEqual(@as(usize, 2), s.raster.len); // the .mbtiles and the archive
    try t.expectEqual(@as(usize, 0), s.refused);
}

test "the engine's facts reach the cell" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, acceptAll, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 2), s.cells.len);
    try t.expectEqual(@as(i32, 12000), s.cells[0].facts.scale);
    try t.expectEqual(@as(f64, -76.6), s.cells[0].facts.bounds.?[0]);
    try t.expectEqual(@as(usize, 0), s.refused);
}

/// An inventory of one source cell that states a DSID edition and update.
fn oneEdition(
    _: ?*anyopaque,
    alloc: std.mem.Allocator,
    _: []const u8,
    out: *std.ArrayList(InventoryRow),
) bool {
    out.append(alloc, .{
        .path = alloc.dupe(u8, "/Charts/ENC_ROOT/US5MD1MC/US5MD1MC.000") catch return false,
        .name = alloc.dupe(u8, "US5MD1MC") catch return false,
        .kind = .source,
        .bytes = 4096,
        .edition = 27,
        .update = 3,
    }) catch return false;
    return true;
}

test "the dataset edition reaches the cell and the C struct" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var s = try scanWith(t.allocator, io, "/Charts", null, null, oneEdition, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqual(@as(u32, 27), s.cells[0].facts.edition);
    try t.expectEqual(@as(u32, 3), s.cells[0].facts.update);

    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const f = try fileOf(arena.allocator(), s.cells[0]);
    try t.expectEqual(@as(u32, 27), f.edition);
    try t.expectEqual(@as(u32, 3), f.update);
}

/// A base cell with three update files beside it, as an exchange set holds
/// them after three updates.
fn oneUpdatedCell(
    _: ?*anyopaque,
    alloc: std.mem.Allocator,
    _: []const u8,
    out: *std.ArrayList(InventoryRow),
) bool {
    out.append(alloc, .{
        .path = alloc.dupe(u8, "/Charts/US1GC09M/US1GC09M.000") catch return false,
        .name = alloc.dupe(u8, "US1GC09M") catch return false,
        .kind = .source,
        .bytes = 900,
        .edition = 74,
        .update = 0,
    }) catch return false;
    for ([_][]const u8{ "001", "002", "003" }) |ext| {
        const path = std.fmt.allocPrint(alloc, "/Charts/US1GC09M/US1GC09M.{s}", .{ext}) catch return false;
        out.append(alloc, .{
            .path = path,
            .name = alloc.dupe(u8, "US1GC09M") catch return false,
            .kind = .update,
            .bytes = 90,
        }) catch return false;
    }
    return true;
}

test "a cell's update number is the last update written beside it" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var s = try scanWith(t.allocator, io, "/Charts", null, null, oneUpdatedCell, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqual(@as(u32, 74), s.cells[0].facts.edition);
    // The base file states 0. The three updates beside it say otherwise, and
    // NOAA's catalog states 3 for the same cell.
    try t.expectEqual(@as(u32, 3), s.cells[0].facts.update);
    try t.expectEqual(@as(usize, 3), s.updates);
}

/// Two copies of one cell in two folders, and an update beside only the first.
fn twoCopiesOneUpdated(
    _: ?*anyopaque,
    alloc: std.mem.Allocator,
    _: []const u8,
    out: *std.ArrayList(InventoryRow),
) bool {
    for ([_][]const u8{ "/Charts/old", "/Charts/new" }) |dir| {
        out.append(alloc, .{
            .path = std.fmt.allocPrint(alloc, "{s}/US1GC09M/US1GC09M.000", .{dir}) catch return false,
            .name = alloc.dupe(u8, "US1GC09M") catch return false,
            .kind = .source,
            .bytes = 900,
            .edition = 74,
            .update = 0,
        }) catch return false;
    }
    out.append(alloc, .{
        .path = alloc.dupe(u8, "/Charts/old/US1GC09M/US1GC09M.001") catch return false,
        .name = alloc.dupe(u8, "US1GC09M") catch return false,
        .kind = .update,
        .bytes = 90,
    }) catch return false;
    return true;
}

test "an update file counts only for the cell in its own folder" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var s = try scanWith(t.allocator, io, "/Charts", null, null, twoCopiesOneUpdated, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 2), s.cells.len);
    for (s.cells) |c| {
        const want: u32 = if (std.mem.startsWith(u8, c.path, "/Charts/old/")) 1 else 0;
        try t.expectEqual(want, c.facts.update);
    }
}

test "an update in a numbered folder counts for the base of its edition" {
    const engine = struct {
        fn take(_: ?*anyopaque, a: std.mem.Allocator, _: []const u8, out: *std.ArrayList(InventoryRow)) bool {
            for ([_]struct { []const u8, u32 }{
                .{ "/c/GB5X01SW/1/0/GB5X01SW.000", 1 },
                .{ "/c/GB5X01SW/1/1/GB5X01SW.001", 1 },
                .{ "/c/GB5X01SW/1/2/GB5X01SW.002", 1 },
                .{ "/c/GB5X01SW/2/0/GB5X01SW.000", 2 },
                .{ "/c/GB5X01SW/2/1/GB5X01SW.001", 2 },
                // A folder for each edition.
                .{ "/c/GB5X01SE/1/GB5X01SE.000", 1 },
                .{ "/c/GB5X01SE/1/GB5X01SE.001", 1 },
                .{ "/c/GB5X01SE/2/GB5X01SE.000", 2 },
            }) |row| {
                const update = !std.mem.endsWith(u8, row[0], ".000");
                out.append(a, .{
                    .path = a.dupe(u8, row[0]) catch return false,
                    .name = a.dupe(u8, stemOf(std.fs.path.basename(row[0]))) catch return false,
                    .kind = if (update) .update else .source,
                    .bytes = 9,
                    .edition = row[1],
                }) catch return false;
            }
            return true;
        }
    };
    var s = try scanWith(t.allocator, t.io, "/c", null, null, engine.take, null);
    defer s.deinit();
    try t.expectEqual(@as(usize, 4), s.updates);
    for ([_]u32{ 2, 1, 1, 0 }, s.cells) |want, c| try t.expectEqual(want, c.facts.update);
    // The edition decides, and not the number of the update.
    try t.expect(isLater(s.cells[1], s.cells[0]) and !isLater(s.cells[0], s.cells[1]));
    try t.expect(isLater(s.cells[3], s.cells[2]) and !isLater(s.cells[2], s.cells[3]));
}

test "an update after a missing one does not count" {
    const engine = struct {
        fn take(_: ?*anyopaque, a: std.mem.Allocator, _: []const u8, out: *std.ArrayList(InventoryRow)) bool {
            for ([_]struct { []const u8, u32 }{
                .{ "/gap/US3WA1EF.000", 0 },
                .{ "/gap/US3WA1EF.001", 1 },
                .{ "/gap/US3WA1EF.002", 2 },
                .{ "/gap/US3WA1EF.004", 4 },
                .{ "/gap/US3WA1EF.005", 5 },
                // The office writes the base again with the updates in it.
                .{ "/new/US3WA1EF.000", 3 },
                .{ "/new/US3WA1EF.004", 4 },
            }) |row| out.append(a, .{
                .path = a.dupe(u8, row[0]) catch return false,
                .name = a.dupe(u8, "US3WA1EF") catch return false,
                .kind = if (std.mem.endsWith(u8, row[0], ".000")) .source else .update,
                .bytes = 9,
                .edition = 7,
                .update = row[1],
            }) catch return false;
            return true;
        }
    };
    var s = try scanWith(t.allocator, t.io, "/c", null, null, engine.take, null);
    defer s.deinit();
    for ([_]u32{ 2, 4 }, s.cells) |want, c| try t.expectEqual(want, c.facts.update);
    try t.expect(isLater(s.cells[1], s.cells[0]));
}

test "a file that states no identity reports edition 0" {
    const io = std.Io.Threaded.global_single_threaded.io();
    var s = try scanWith(t.allocator, io, "/Charts", null, null, oneBaked, null);
    defer s.deinit();

    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqual(@as(u32, 0), s.cells[0].facts.edition);
    try t.expectEqual(@as(u32, 0), s.cells[0].facts.update);
}

/// An inventory of one baked archive, which states no DSID.
fn oneBaked(
    _: ?*anyopaque,
    alloc: std.mem.Allocator,
    _: []const u8,
    out: *std.ArrayList(InventoryRow),
) bool {
    out.append(alloc, .{
        .path = alloc.dupe(u8, "/Charts/US5MD1MC/US5MD1MC.pmtiles") catch return false,
        .name = alloc.dupe(u8, "US5MD1MC") catch return false,
        .kind = .baked,
        .bytes = 900,
    }) catch return false;
    return true;
}

test "a single file scans as itself" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);
    const one = try std.fmt.allocPrint(t.allocator, "{s}/US5MD1MC/US5MD1MC.000", .{root});
    defer t.allocator.free(one);

    var s = try scan(t.allocator, io, one, null, null);
    defer s.deinit();
    try t.expectEqual(@as(usize, 1), s.cells.len);
    try t.expectEqualStrings("US5MD1MC", s.cells[0].name);
}

test "the read has what a shell needs to draw the list" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try writeTestTree(&tmp, io);
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, acceptAll, null);
    defer s.deinit();
    const r = try toRead(t.allocator, &s);
    defer r.free();

    try t.expectEqual(@as(usize, 2), r.cells.len);
    try t.expectEqual(@as(usize, 1), r.found.sources);
    try t.expectEqual(@as(usize, 1), r.found.updates);
    try t.expectEqual(@as(usize, 4), r.found.other);

    const first = r.cells[0];
    try t.expectEqualStrings("US4MD1PM", std.mem.span(first.name));
    try t.expectEqual(FileKind.baked, first.kind);
    try t.expectEqualStrings("Approach", std.mem.span(first.band_name));
    try t.expectEqual(@as(f64, 12000), first.scale);
}

test "an archive's entries classify by name, like a folder's files" {
    const a = t.allocator;
    // The shape NOAA ships: one directory per cell, the cell's referenced text
    // beside it, the catalogue at the top.
    var s = try scanEntries(a, "/Charts/All_ENCs.zip", &.{
        .{ .name = "ENC_ROOT/CATALOG.031", .bytes = 4_000_000 },
        .{ .name = "ENC_ROOT/README.TXT", .bytes = 900 },
        .{ .name = "ENC_ROOT/US1EEZ3M/US1EEZ3M.000", .bytes = 60_896 },
        .{ .name = "ENC_ROOT/US1EEZ3M/US1EEZ3M.001", .bytes = 59_563 },
        .{ .name = "ENC_ROOT/US1EEZ3M/US1EEZ3M.002", .bytes = 19_958 },
        .{ .name = "ENC_ROOT/US1EEZ3M/US1EEZ3A.TXT", .bytes = 992 },
        .{ .name = "ENC_ROOT/US5MD12M/US5MD12M.000", .bytes = 429_900 },
        .{ .name = "MBTILES/USA-Atlantic.mbtiles", .bytes = 4_015_247_360 },
        .{ .name = "KAP/13205_1.KAP", .bytes = 3_000_000 },
        .{ .name = "ENC_ROOT/", .bytes = 0 }, // a directory entry, not a chart
    });
    defer s.deinit();

    try t.expectEqual(@as(usize, 2), s.cells.len); // the two .000 cells
    try t.expectEqual(@as(usize, 2), s.raster.len); // the KAP sheet and the mbtiles
    try t.expectEqual(@as(usize, 2), s.updates); // .001 and .002
    // CATALOG.031, README.TXT and the cell's own .TXT are not charts.
    try t.expectEqual(@as(usize, 3), s.other);
    try t.expectEqual(@as(usize, 0), s.refused);

    // A cell's path is the ENTRY NAME, which is what the engine's zip bake
    // takes back — not a filesystem path that does not exist.
    try t.expectEqualStrings("ENC_ROOT/US1EEZ3M/US1EEZ3M.000", s.cells[0].path);
    try t.expectEqualStrings("US1EEZ3M", s.cells[0].name);
    try t.expectEqual(Kind.source, s.cells[0].kind);
    try t.expectEqual(@as(u8, 1), s.cells[0].band);
    try t.expectEqual(@as(u64, 60_896), s.cells[0].bytes);

    // A sheet must be baked; imagery is already drawable and only has to be
    // got out of the archive. The kinds are what tells the two apart.
    try t.expectEqualStrings("KAP/13205_1.KAP", s.raster[0].path);
    try t.expectEqual(Kind.raster_source, s.raster[0].kind);
    try t.expectEqualStrings("MBTILES/USA-Atlantic.mbtiles", s.raster[1].path);
    try t.expectEqual(Kind.raster, s.raster[1].kind);
    // The size comes from the listing: nothing here can stat an entry, and
    // this one is over 4 GB, which is the whole reason it streams.
    try t.expectEqual(@as(u64, 4_015_247_360), s.raster[1].bytes);
}

test "an archive with nothing in it that is a chart" {
    const a = t.allocator;
    var s = try scanEntries(a, "/Charts/photos.zip", &.{
        .{ .name = "holiday/IMG_0001.JPG", .bytes = 2_000_000 },
        .{ .name = "holiday/notes.txt", .bytes = 40 },
    });
    defer s.deinit();
    try t.expectEqual(@as(usize, 0), s.cells.len);
    try t.expectEqual(@as(usize, 0), s.raster.len);
    try t.expectEqual(@as(usize, 2), s.other);
}

test "a library is named by the agency that made it" {
    const a = t.allocator;
    // Every NOAA chart carries US in the first two characters: that is the
    // producer field of an S-57 dataset name, not a guess from the folder.
    var s = try scanEntries(a, "/Charts/All_ENCs.zip", &.{
        .{ .name = "ENC_ROOT/US1EEZ3M/US1EEZ3M.000" },
        .{ .name = "ENC_ROOT/US5MD12M/US5MD12M.000" },
        .{ .name = "ENC_ROOT/US4MD11M/US4MD11M.pmtiles" },
    });
    defer s.deinit();
    try t.expect(s.producer != null);
    try t.expectEqualStrings("US", &s.producer.?);

    const r = try toRead(a, &s);
    defer r.free();
    try t.expectEqualStrings("US", std.mem.span(r.found.producer));
}

test "charts from two offices have no one name" {
    const a = t.allocator;
    var s = try scanEntries(a, "/Charts/mixed", &.{
        .{ .name = "US5MD12M.000" },
        .{ .name = "GB5X01SW.000" },
    });
    defer s.deinit();
    try t.expect(s.producer == null);

    // The read states no producer with an empty string.
    const r = try toRead(a, &s);
    defer r.free();
    try t.expectEqualStrings("", std.mem.span(r.found.producer));
}

test "a scan reaches S-101 cells in a subfolder" {
    // An S-101 exchange set puts its datasets under a directory of their own,
    // and the mariner picks the folder above it.
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const io = std.Io.Threaded.global_single_threaded.io();
    try tmp.dir.createDirPath(io, "S-101_1.2/000");
    try tmp.dir.createDirPath(io, "S-101_1.2/yaml");
    try tmp.dir.writeFile(io, .{ .sub_path = "S-101_1.2/000/101AA00DS0001.000", .data = "cell" });
    try tmp.dir.writeFile(io, .{ .sub_path = "S-101_1.2/000/101AA00DS0002.000", .data = "cell" });
    try tmp.dir.writeFile(io, .{ .sub_path = "S-101_1.2/yaml/101AA00DS0001.yaml", .data = "meta" });
    const root = try tmpRoot(&tmp);
    defer t.allocator.free(root);

    var s = try scan(t.allocator, io, root, null, null);
    defer s.deinit();
    try t.expectEqual(@as(usize, 2), s.cells.len);
    try t.expectEqual(Kind.source, s.cells[0].kind);
    try t.expectEqualStrings("101AA00DS0001", s.cells[0].name);
    // The yaml beside them is not a chart.
    try t.expectEqual(@as(usize, 1), s.other);
    // The agency the charts agree on, which titles the set.
    try t.expectEqualStrings("AA", &s.producer.?);
    // An S-101 name states no usage band.
    try t.expectEqual(@as(u8, 0), s.cells[0].band);
}

test "a folder of pictures has no producer to report" {
    const a = t.allocator;
    var s = try scanEntries(a, "/Charts/MBTILES", &.{
        .{ .name = "USA-Atlantic-CMap.mbtiles" },
        .{ .name = "13205_1.KAP" },
    });
    defer s.deinit();
    try t.expect(s.producer == null);
}

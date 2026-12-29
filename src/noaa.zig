//! NOAA's ENC product catalog, and what a region selection covers.
//!
//! NOAA publishes ENCProdCat.xml, listing every United States cell with its
//! edition, its issue date, the url of its own exchange-set zip, and the Coast
//! Guard district it is filed under. This module reads that document, prices a
//! selection, and reports which installed cells have been reissued.
//!
//! A region here is a Coast Guard district, the unit NOAA files a cell under.
//! A district is an administrative boundary and water is continuous across it.
//! NOAA files most cells under one district, so a cell on a district line
//! covers water in two of them and mostly ships with only one. Selecting a district
//! and taking its tagged cells alone leaves a gap along that line.
//!
//! selectRegions therefore includes a cell when NOAA files it under a chosen
//! district, or when its coverage overlaps a cell that NOAA does. The result
//! is a superset of NOAA's own per-district bundle. Selecting too much is the
//! safe direction, because a cell reaching into the chosen water belongs on
//! the chart however NOAA files it.
//!
//! This module opens no socket. The catalog arrives as bytes the shell
//! fetched. See lookout_set_http_provider.

const std = @import("std");

/// One cell in the catalog. The slices point into the catalog's arena and
/// live exactly as long as it does.
pub const Cell = struct {
    /// The cell name. It is also the file stem: "US5MD1MC".
    name: []const u8,
    /// NOAA's long name: "Chesapeake Bay Entrance".
    title: []const u8,
    /// Compilation scale, 1:N. 0 when the catalog does not state one.
    scale: u32 = 0,
    /// Edition and update number. Together they say whether a cell already on
    /// this device is the one NOAA is publishing now.
    edition: u32 = 0,
    update: u32 = 0,
    /// Issue date as NOAA writes it, "20250903". Shown, never parsed.
    issued: []const u8 = "",
    /// This cell's own exchange-set zip.
    zip_url: []const u8 = "",
    zip_bytes: u64 = 0,
    /// The Coast Guard districts NOAA files it under, a bit for each region in the order of
    /// `regions`. Most cells have one, and some at a border have two or three.
    districts: u16 = 0,
    /// What the zip must be, for a cell of a signed list. Null for one of NOAA's own list,
    /// which has no hash.
    zip_hash: ?[32]u8 = null,
    /// NOAA has a newer one, and the store of the signed list does not have it yet.
    newer: bool = false,
    /// Usage band, 1 overview to 6 berthing, from the third character of the
    /// cell name (US5MD1MC is band 5). 0 when the name does not carry one.
    band: u8 = 0,
    /// Coverage, from every vertex of every panel.
    box: Box = .{},
    /// The box of each panel, when it has more than one. The water between two
    /// panels has no chart.
    panels: []const Box = &.{},

    pub fn isIn(self: *const Cell, district: u8) bool {
        return self.districts & bitOf(district) != 0;
    }

    /// The boxes that have a chart in them: `box`, or one for each panel.
    pub fn boxes(self: *const Cell) []const Box {
        return if (self.panels.len > 0) self.panels else (&self.box)[0..1];
    }

    /// Is there a chart of this cell in `b`?
    pub fn touches(self: *const Cell, b: Box) bool {
        for (self.boxes()) |p| if (p.overlaps(b)) return true;
        return false;
    }
};

/// A cell's coverage as a longitude span and a latitude span.
///
/// Longitude is a start and a width rather than a west and an east, because a
/// west/east pair cannot describe a cell crossing the antimeridian. The min
/// and max of the raw longitudes of an Aleutian cell running 179E to 179W are
/// -179 and +179, which describe a box around the whole world. Alaska has
/// enough such cells to matter.
pub const Box = struct {
    /// Western edge, in [-180, 180).
    start: f64 = 0,
    /// Degrees of longitude eastward from `start`, in [0, 360].
    width: f64 = 0,
    south: f64 = 0,
    north: f64 = 0,
    /// False when the catalog listed no vertices for the cell.
    known: bool = false,

    /// Do these two boxes share any water?
    pub fn overlaps(a: Box, b: Box) bool {
        if (!a.known or !b.known) return false;
        if (a.north < b.south or b.north < a.south) return false;
        return overlapsLon(a, b);
    }

    /// Longitude overlap on the circle. Shifting b's start into the turn that
    /// begins at a's start reduces this to an interval test with one wrap.
    fn overlapsLon(a: Box, b: Box) bool {
        if (a.width >= 360 or b.width >= 360) return true;
        var d = @mod(b.start - a.start, 360.0);
        if (d < 0) d += 360;
        // b starts inside a, or b wraps past 360 back into a's opening.
        return d < a.width or d + b.width > 360;
    }
};

/// The regions a mariner picks from, the Coast Guard districts NOAA
/// ships. NOAA disestablished 2, 3, 4, 6, 10, 12 and 16, and no cell lists
/// them.
pub const Region = struct {
    /// Stable id, used by the shells and written to the store. Null
    /// terminated, so the C API can hand the table out as it stands.
    id: [:0]const u8,
    district: u8,
    /// The name of the water. NOAA files cells under a Coast Guard district
    /// number, and a mariner picks the place instead.
    name: [:0]const u8,
    blurb: [:0]const u8,
    /// Where to draw this region on a picker's map, in degrees. A rough
    /// extent for display. What a region actually selects comes from the
    /// catalog, so these numbers never decide which cells download.
    west: f64,
    south: f64,
    east: f64,
    north: f64,
    /// The map panel a picker draws this region on.
    panel: Panel = .lower48,
};

/// A picker's map panels. The values are lookout-library.h's
/// LOOKOUT_NOAA_PANEL_ numbers.
pub const Panel = enum(u8) { lower48 = 0, alaska = 1, hawaii = 2 };

pub const regions = [_]Region{
    .{ .id = "d1", .district = 1, .name = "Northeast", .blurb = "Maine south to northern New Jersey", .west = -74.5, .south = 39.6, .east = -66.9, .north = 45.2 },
    .{ .id = "d5", .district = 5, .name = "Mid-Atlantic", .blurb = "New Jersey to North Carolina, and the Chesapeake and Delaware bays", .west = -78.5, .south = 33.8, .east = -73.4, .north = 40.6 },
    .{ .id = "d7", .district = 7, .name = "Southeast", .blurb = "South Carolina, Georgia and eastern Florida, with Puerto Rico and the Virgin Islands", .west = -83.4, .south = 24.2, .east = -75.0, .north = 33.9 },
    .{ .id = "d8", .district = 8, .name = "Gulf Coast", .blurb = "Western Florida to Texas, and the Western Rivers", .west = -97.4, .south = 25.8, .east = -81.0, .north = 31.4 },
    .{ .id = "d9", .district = 9, .name = "Great Lakes", .blurb = "All five lakes and the St Lawrence Seaway", .west = -92.4, .south = 41.2, .east = -76.0, .north = 49.0 },
    .{ .id = "d11", .district = 11, .name = "California", .blurb = "The California coast", .west = -125.0, .south = 32.5, .east = -117.1, .north = 42.0 },
    .{ .id = "d13", .district = 13, .name = "Pacific Northwest", .blurb = "Oregon and Washington", .west = -125.4, .south = 42.0, .east = -122.0, .north = 49.0 },
    .{ .id = "d14", .district = 14, .name = "Pacific Islands", .blurb = "Hawaii, Guam and American Samoa", .west = -160.6, .south = 18.6, .east = -154.6, .north = 22.4, .panel = .hawaii },
    .{ .id = "d17", .district = 17, .name = "Alaska", .blurb = "All of Alaska", .west = -169.0, .south = 51.5, .east = -130.5, .north = 71.4, .panel = .alaska },
};

/// The bit of a district in `Cell.districts`, or 0 for one that no region has.
pub fn bitOf(district: u8) u16 {
    for (regions, 0..) |r, i| if (r.district == district) return @as(u16, 1) << @intCast(i);
    return 0;
}

/// The region with this id, or null.
pub fn regionById(id: []const u8) ?Region {
    for (regions) |r| if (std.mem.eql(u8, r.id, id)) return r;
    return null;
}

/// Read a comma separated list of region ids into district numbers.
///
/// Returns the districts written into `buf`. An id no region answers to is
/// skipped, and a repeated id is written once.
pub fn districtsFromIds(buf: []u8, ids: []const u8) []u8 {
    var n: usize = 0;
    var it = std.mem.splitScalar(u8, ids, ',');
    outer: while (it.next()) |raw| {
        const id = std.mem.trim(u8, raw, " \t\r\n");
        if (id.len == 0) continue;
        const r = regionById(id) orelse continue;
        for (buf[0..n]) |seen| {
            if (seen == r.district) continue :outer;
        }
        if (n == buf.len) break;
        buf[n] = r.district;
        n += 1;
    }
    return buf[0..n];
}

/// Where the catalog is published. The shell receives this url and returns
/// the bytes.
pub const catalog_url = "https://www.charts.noaa.gov/ENCs/ENCProdCat.xml";

/// A catalog is about 10 MB of XML for about 7,000 cells. Past this limit the
/// response is some other document.
pub const max_catalog_bytes: usize = 32 << 20;

/// The parsed catalog. Owns one arena holding every string the cells point
/// at, so the whole thing frees in one call.
pub const Catalog = struct {
    arena: std.heap.ArenaAllocator,
    cells: []Cell = &.{},
    /// NOAA's own validity date for this snapshot, "20250903".
    date: []const u8 = "",
    /// The file has its end. One that was cut off lists too few cells.
    whole: bool = false,
    /// The names that a signed list calls cancelled, in order. Nobody may draw them.
    cancelled: []const []const u8 = &.{},
    /// A district comes as one file from NOAA. A store has only the charts.
    bundles: bool = true,

    pub fn deinit(self: *Catalog) void {
        self.arena.deinit();
    }

    /// The cell of this name, or null. A linear scan, because callers read the
    /// catalog in bulk far more often than by name.
    pub fn find(self: *const Catalog, name: []const u8) ?*const Cell {
        for (self.cells) |*c| if (std.mem.eql(u8, c.name, name)) return c;
        return null;
    }
};

/// What a selection costs. `bytes` sums the cells' own zips, so it measures
/// the download rather than the prepared chart on disk.
pub const Cost = struct {
    /// The download: the cells the regions name that this device does not
    /// already hold.
    cells: u32 = 0,
    bytes: u64 = 0,
    /// The cells the regions name that are already installed. A mariner who
    /// picks the same water twice fetches the second half of it.
    held: u32 = 0,
    /// What fetching those again costs, for a repair or a refresh.
    held_bytes: u64 = 0,
};

/// One transfer in a download plan: a whole district's bundle, or one cell.
///
/// NOAA publishes a zip per Coast Guard district beside the per-cell zips its
/// catalog names, and one for the whole country. A region needs the cells NOAA
/// files under it AND every cell that reaches into the same water, so a
/// district's bundle is most of a region and never quite all of it: the rest
/// come one at a time.
///
/// Neither bundle url is in the catalog. The catalog states each cell's own
/// zip; the bundles are a convention of NOAA's download site. One that has
/// moved answers 404, and the service falls back to the cells it stood for.
pub const Transfer = struct {
    /// The cell this brings, as an index into the catalog. Null for a bundle.
    cell: ?u32 = null,
    /// The district a bundle covers. Zero for a single cell.
    district: u8 = 0,
    /// How many of the picked cells this transfer brings, for the count a
    /// mariner watches.
    cells: u32 = 1,
    /// What it weighs. A bundle is measured by the cells it holds, because
    /// the catalog does not state a bundle's size: it is within a tenth of
    /// the sum, and a figure that moves when the plan changes shape reads as
    /// a different download.
    bytes: u64 = 0,
};

/// Where the bundles live.
pub const bundle_base = "https://www.charts.noaa.gov/ENCs/";

/// The url of a district's bundle, into `buf`.
pub fn bundleUrl(buf: []u8, district: u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "{s}{d:0>2}CGD_ENCs.zip", .{ bundle_base, district });
}

/// The most cells worth asking for one at a time before a district's bundle is
/// the lighter request.
///
/// NOAA serves a public archive. A region holds hundreds of cells, and asking
/// for each one is hundreds of requests against their servers for water one
/// bundle already answers. Only a mariner who is missing a handful is better
/// served cell by cell, and this is where a handful ends.
pub const bundle_at: u32 = 25;

/// How to fetch a selection with the fewest requests.
///
/// A district's bundle stands in for every cell NOAA files under it, in one
/// request. That is the point: the alternative is hundreds of requests for
/// water a single zip already holds. A region is a superset of its district,
/// so the cells that reach in from next door still come one at a time, and
/// there are a couple of dozen of those rather than a couple of hundred.
///
/// The exception is a mariner missing only a few cells of a district they
/// already hold. Fewer than `bundle_at` requests is a lighter ask than a
/// hundred megabytes they would mostly throw away.
///
/// `again` fetches held cells too, the way a set is repaired, and then
/// the bundle is always the lighter ask.
pub fn planFetches(
    alloc: std.mem.Allocator,
    cat: *const Catalog,
    districts: []const u8,
    held: []const []const u8,
    again: bool,
) ![]Transfer {
    const picked = try selectRegions(alloc, cat, districts);
    defer alloc.free(picked);

    // How many cells each picked district still owes. The count decides, not
    // the bytes: the cost being managed here is requests against NOAA.
    var bundled: [256]bool = @splat(false);
    for (districts) |d| {
        if (d == 0) continue;
        var missing: u32 = 0;
        for (cat.cells) |c| {
            if (!c.isIn(d) or c.zip_url.len == 0) continue;
            if (again or !isHeld(held, c.name)) missing += 1;
        }
        if (cat.bundles and missing >= bundle_at) bundled[d] = true;
    }

    var out: std.ArrayList(Transfer) = .empty;
    errdefer out.deinit(alloc);

    // A bundle counts only the cells this device lacks, so the download's
    // total matches the picker's count. Its bytes are the whole district's,
    // because the whole district transfers.
    var before: u16 = 0;
    for (0..256) |d| {
        if (!bundled[d]) continue;
        defer before |= bitOf(@intCast(d));
        var cells: u32 = 0;
        var bytes: u64 = 0;
        for (cat.cells) |c| {
            if (!c.isIn(@intCast(d)) or c.zip_url.len == 0) continue;
            bytes += c.zip_bytes;
            // One in two bundles is one chart.
            if (c.districts & before == 0 and (again or !isHeld(held, c.name))) cells += 1;
        }
        try out.append(alloc, .{ .district = @intCast(d), .cells = cells, .bytes = bytes });
    }

    // Everything the bundles do not carry: the cells of an unbundled district,
    // and the cells of a neighbouring one that reach into this water.
    for (picked) |i| {
        const c = cat.cells[i];
        if (c.zip_url.len == 0) continue;
        if (c.districts & before != 0) continue;
        if (!again and isHeld(held, c.name)) continue;
        try out.append(alloc, .{ .cell = i, .cells = 1, .bytes = c.zip_bytes });
    }

    return out.toOwnedSlice(alloc);
}

/// A cell already on this device.
pub const Installed = struct {
    name: []const u8,
    edition: u32,
    update: u32,
};

// ---- parsing --------------------------------------------------------------
//
// The catalog is flat and regular, a run of <cell> blocks holding leaf tags,
// so this scans for tags rather than building a tree. A DOM of 7,000 cells
// costs more than the document.

/// The text between <name> and </name> in `s`, first occurrence, trimmed.
fn tag(s: []const u8, comptime name: []const u8) ?[]const u8 {
    const open = "<" ++ name ++ ">";
    const close = "</" ++ name ++ ">";
    const i = std.mem.indexOf(u8, s, open) orelse return null;
    const after = s[i + open.len ..];
    const j = std.mem.indexOf(u8, after, close) orelse return null;
    return std.mem.trim(u8, after[0..j], " \t\r\n");
}

/// A tag's value as a number, or 0 when it is absent or not all digits.
fn tagInt(s: []const u8, comptime name: []const u8, comptime T: type) T {
    const v = tag(s, name) orelse return 0;
    if (v.len == 0) return 0;
    return std.fmt.parseInt(T, v, 10) catch 0;
}

/// Every district that the cell has.
fn districtsOf(block: []const u8) u16 {
    const open = "<coast_guard_district>";
    var out: u16 = 0;
    var rest = block;
    while (std.mem.indexOf(u8, rest, open)) |i| : (rest = rest[i + open.len ..]) {
        out |= bitOf(tagInt(rest[i..], "coast_guard_district", u8));
    }
    return out;
}

/// The usage band a cell name states. S-57 puts it in the third character.
fn bandOf(name: []const u8) u8 {
    if (name.len < 3) return 0;
    const c = name[2];
    return if (c >= '1' and c <= '6') c - '0' else 0;
}

/// A cell's coverage, from every vertex of every panel.
///
/// This gathers the vertices first and decides the span afterward. One vertex
/// does not show whether the cell crosses the antimeridian.
fn coverage(alloc: std.mem.Allocator, block: []const u8) !Box {
    var lons: std.ArrayList(f64) = .empty;
    defer lons.deinit(alloc);
    var south: f64 = std.math.floatMax(f64);
    var north: f64 = -std.math.floatMax(f64);

    var rest = block;
    while (std.mem.indexOf(u8, rest, "<vertex>")) |vi| {
        rest = rest[vi + "<vertex>".len ..];
        const lat_s = tag(rest, "lat") orelse continue;
        const lon_s = tag(rest, "long") orelse continue;
        const lat = std.fmt.parseFloat(f64, lat_s) catch continue;
        const lon = std.fmt.parseFloat(f64, lon_s) catch continue;
        south = @min(south, lat);
        north = @max(north, lat);
        try lons.append(alloc, lon);
    }
    if (lons.items.len == 0) return .{};

    const span = lonSpan(lons.items);
    return .{
        .start = span.start,
        .width = span.width,
        .south = south,
        .north = north,
        .known = true,
    };
}

/// The box of each panel of a cell, or none for a cell with one panel.
fn panelBoxes(alloc: std.mem.Allocator, block: []const u8) ![]const Box {
    if (std.mem.count(u8, block, "<panel>") < 2) return &.{};
    var out: std.ArrayList(Box) = .empty;
    var it = std.mem.splitSequence(u8, block, "<panel>");
    _ = it.next();
    while (it.next()) |p| {
        const b = try coverage(alloc, p);
        if (b.known) try out.append(alloc, b);
    }
    return out.toOwnedSlice(alloc);
}

/// The narrowest box around all of these.
pub fn around(all: []const Box) Box {
    var out: Box = .{};
    for (all) |first| {
        var b: Box = .{ .start = first.start, .south = 90, .north = -90, .known = true };
        for (all) |x| {
            b.width = @min(360, @max(b.width, @mod(x.start - first.start, 360) + x.width));
            b.south = @min(b.south, x.south);
            b.north = @max(b.north, x.north);
        }
        if (!out.known or b.width < out.width) out = b;
    }
    return out;
}

/// The narrowest longitude span containing every one of these points.
///
/// Sort the points and find the widest gap between neighbors. The span is the
/// rest of the circle. This holds whether or not the points straddle the
/// antimeridian, where a plain min and max fails.
fn lonSpan(lons: []f64) struct { start: f64, width: f64 } {
    if (lons.len == 1) return .{ .start = lons[0], .width = 0 };
    std.mem.sort(f64, lons, {}, std.sort.asc(f64));

    var gap: f64 = -1;
    var after: usize = 0;
    for (lons, 0..) |lo, i| {
        const next = if (i + 1 < lons.len) lons[i + 1] else lons[0] + 360;
        const d = next - lo;
        if (d > gap) {
            gap = d;
            after = i;
        }
    }
    // The span begins at the point just past the widest gap and runs to the
    // point the gap started from, the long way round if that is what is left.
    const start = lons[(after + 1) % lons.len];
    const width = 360 - gap;
    return .{ .start = start, .width = @max(width, 0) };
}

/// Parse a NOAA ENCProdCat.xml. The returned catalog owns every string in it,
/// so the caller may free `xml` at once.
pub fn parse(gpa: std.mem.Allocator, xml: []const u8) !Catalog {
    var cat = Catalog{ .arena = std.heap.ArenaAllocator.init(gpa) };
    errdefer cat.arena.deinit();
    const a = cat.arena.allocator();

    cat.date = try a.dupe(u8, tag(xml, "date_valid") orelse "");

    var cells: std.ArrayList(Cell) = .empty;
    defer cells.deinit(a);

    var rest = xml;
    while (std.mem.indexOf(u8, rest, "<cell>")) |i| {
        const after = rest[i + "<cell>".len ..];
        const end = std.mem.indexOf(u8, after, "</cell>") orelse break;
        const block = after[0..end];
        rest = after[end + "</cell>".len ..];

        const name = tag(block, "name") orelse continue;
        if (name.len == 0) continue;
        // NOAA keeps a chart that it cancelled in the list for a while. It gets
        // no update any more, so it is as one that the list does not have.
        if (std.mem.eql(u8, tag(block, "status") orelse "", "Cancelled")) continue;

        try cells.append(a, .{
            .name = try a.dupe(u8, name),
            .title = try a.dupe(u8, tag(block, "lname") orelse ""),
            .scale = tagInt(block, "cscale", u32),
            .edition = tagInt(block, "edtn", u32),
            .update = tagInt(block, "updn", u32),
            .issued = try a.dupe(u8, tag(block, "isdt") orelse ""),
            .zip_url = try a.dupe(u8, tag(block, "zipfile_location") orelse ""),
            .zip_bytes = tagInt(block, "zipfile_size", u64),
            .districts = districtsOf(block),
            .band = bandOf(name),
            .box = try coverage(a, block),
            .panels = try panelBoxes(a, block),
        });
    }

    cat.cells = try cells.toOwnedSlice(a);
    // The root element closes the file, whatever its name is.
    const last = std.mem.trimEnd(u8, rest, " \t\r\n");
    cat.whole = std.mem.endsWith(u8, last, "Catalog>") and std.mem.indexOf(u8, last, "<cell>") == null;
    return cat;
}

// ---- selection ------------------------------------------------------------

/// Every cell that covers any part of the chosen regions, by index into
/// `cat.cells`, ascending.
///
/// Two passes. The first collects the cells NOAA files under a chosen
/// district. The second adds every cell whose coverage overlaps one of those,
/// turning the district's own cells into the charts that cover its water. See
/// the note at the top of this file.
///
/// The caller owns the returned slice.
pub fn selectRegions(
    alloc: std.mem.Allocator,
    cat: *const Catalog,
    districts: []const u8,
) ![]u32 {
    const in = try alloc.alloc(bool, cat.cells.len);
    defer alloc.free(in);
    @memset(in, false);

    // Pass one: NOAA's own filing.
    var members: std.ArrayList(u32) = .empty;
    defer members.deinit(alloc);
    for (cat.cells, 0..) |c, i| {
        for (districts) |d| {
            if (c.isIn(d)) {
                in[i] = true;
                try members.append(alloc, @intCast(i));
                break;
            }
        }
    }

    // Pass two: everything that reaches into the same water at the same
    // scale. A cell already in needs no test, and a member is never tested
    // against itself.
    //
    // The bands must match. A band 1 cell covers an entire ocean basin, so
    // testing every band against every other selects a third of the country
    // for one district: measured against NOAA's own catalog, district 5 went
    // from 910 cells to 3,005. The gap this pass closes is a cell that
    // straddles a district line, and such a cell is the same scale as the
    // neighbor it abuts.
    for (cat.cells, 0..) |c, i| {
        if (in[i] or !c.box.known or c.band == 0) continue;
        for (members.items) |mi| {
            const m = cat.cells[mi];
            if (m.band != c.band) continue;
            if (c.box.overlaps(m.box)) {
                in[i] = true;
                break;
            }
        }
    }

    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(alloc);
    for (in, 0..) |hit, i| {
        if (hit) try out.append(alloc, @intCast(i));
    }
    return out.toOwnedSlice(alloc);
}

/// What a person sees: the box, and the zoom of the camera, with a world of 512
/// pixels at zoom 0.
pub const View = struct {
    box: Box,
    zoom: f64,

    /// How far the middle of the chart `b` is from the middle of the view, in
    /// halves of the view. It only puts charts in order.
    pub fn away(v: View, b: Box) f64 {
        const x = @mod(b.start + b.width / 2 - v.box.start - v.box.width / 2 + 540, 360) - 180;
        const y = (b.south + b.north - v.box.south - v.box.north) / 2;
        return @max(@abs(x) / @max(v.box.width, 1e-9), @abs(y) / @max(v.box.north - v.box.south, 1e-9));
    }
};

/// The zoom from which a chart of the scale 1:`scale` is on the screen. The
/// numbers are the ones of tile57 (src/tiles/band.zig).
pub fn shownFrom(scale: u32) f64 {
    return if (scale == 0) 11 else if (scale <= 8_000) 16 else if (scale <= 32_000) 13 else if (scale <= 130_000) 11 else if (scale <= 500_000) 9 else if (scale <= 2_300_000) 7 else 0;
}

/// The answer of `wanted`. The first `seen` charts touch the view.
pub const Wanted = struct { charts: []u32, seen: usize };

/// The charts that the view needs and this device does not have, by index into
/// `cat.cells`: each one that touches the view and that the screen can show at
/// its zoom. The coarse ones come first, because each fills more of the empty
/// screen, and of one kind the nearest to the middle.
///
/// After them come the overview charts of all waters, so that no place is empty
/// later. They are about 100, and small.
///
/// The caller frees `charts`.
pub fn wanted(alloc: std.mem.Allocator, cat: *const Catalog, view: View, held: []const []const u8) !Wanted {
    const Pick = struct { i: u32, rest: bool, from: f64, away: f64 };
    var picks: std.ArrayList(Pick) = .empty;
    defer picks.deinit(alloc);
    for (cat.cells, 0..) |*c, i| {
        if (!c.box.known or c.zip_url.len == 0) continue;
        const from = shownFrom(c.scale);
        const seen = from <= view.zoom and c.touches(view.box);
        if (!seen and from > shownFrom(2_300_000)) continue;
        if (isHeld(held, c.name)) continue;
        try picks.append(alloc, .{ .i = @intCast(i), .rest = !seen, .from = from, .away = view.away(c.box) });
    }
    std.mem.sort(Pick, picks.items, {}, struct {
        fn before(_: void, a: Pick, b: Pick) bool {
            if (a.rest != b.rest) return b.rest;
            if (a.from != b.from) return a.from < b.from;
            if (a.away != b.away) return a.away < b.away;
            return a.i < b.i;
        }
    }.before);
    const out = try alloc.alloc(u32, picks.items.len);
    var seen: usize = 0;
    for (picks.items, out) |p, *o| {
        o.* = p.i;
        seen += @intFromBool(!p.rest);
    }
    return .{ .charts = out, .seen = seen };
}

/// What a set of selected indices costs to download.
/// What picking these regions costs. `held` names the cells already on the
/// device, sorted, so a mariner who picks water they have already downloaded
/// is told what is left rather than made to fetch it again.
pub fn cost(cat: *const Catalog, picked: []const u32, held: []const []const u8) Cost {
    var c = Cost{};
    for (picked) |i| {
        if (i >= cat.cells.len) continue;
        if (isHeld(held, cat.cells[i].name)) {
            c.held += 1;
            c.held_bytes += cat.cells[i].zip_bytes;
            continue;
        }
        // A store lists a chart also when it has no file of it.
        if (cat.cells[i].zip_url.len == 0) continue;
        c.cells += 1;
        c.bytes += cat.cells[i].zip_bytes;
    }
    return c;
}

/// True when `name` is in the sorted list of cells this device holds.
pub fn isHeld(held: []const []const u8, name: []const u8) bool {
    var lo: usize = 0;
    var hi: usize = held.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        switch (std.mem.order(u8, held[mid], name)) {
            .lt => lo = mid + 1,
            .gt => hi = mid,
            .eq => return true,
        }
    }
    return false;
}

// ---- updates --------------------------------------------------------------

/// Which of the cells on this device NOAA has reissued, by index into
/// `installed`.
///
/// A cell is out of date when the catalog holds a higher edition, or the same
/// edition with a higher update number. A lower edition in the catalog is
/// ignored. It means the catalog download was bad, and acting on it re-fetches
/// a mariner's whole library over one failed request.
///
/// A cell the catalog no longer lists has no newer edition to get. `withdrawn`
/// finds these.
///
/// The caller owns the returned slice.
pub fn outdated(
    alloc: std.mem.Allocator,
    cat: *const Catalog,
    installed: []const Installed,
) ![]u32 {
    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(alloc);
    for (installed, 0..) |have, i| {
        const c = cat.find(have.name) orelse continue;
        const newer = c.edition > have.edition or
            (c.edition == have.edition and c.update > have.update);
        if (newer) try out.append(alloc, @intCast(i));
    }
    return out.toOwnedSlice(alloc);
}

/// The least charts a catalog of NOAA lists. It has about 7,200. One with fewer
/// than this is a bad answer, and says nothing about a chart that it misses.
pub const least_listed = 3000;

/// How many of `held`, sorted by name, the catalog no longer lists. NOAA replaces its old charts
/// with new ones in a regular grid, and the old ones get no update any more.
/// 0 when the catalog is cut off or lists fewer than `least` charts.
pub fn withdrawn(cat: *const Catalog, held: anytype, least: usize) u32 {
    // A signed list names what NOAA cancelled. A name that it lacks is another office's.
    if (!cat.bundles) {
        var n: u32 = 0;
        for (cat.cancelled) |name| for (held) |h| if (std.mem.eql(u8, h.name, name)) {
            n += 1;
        };
        return n;
    }
    if (!cat.whole or cat.cells.len < least) return 0;
    const order = struct {
        fn of(name: []const u8, h: @TypeOf(held[0])) std.math.Order {
            return std.mem.order(u8, name, h.name);
        }
    }.of;
    var listed: usize = 0;
    for (cat.cells) |c| {
        if (std.sort.binarySearch(@TypeOf(held[0]), held, c.name, order) != null) listed += 1;
    }
    return @intCast(held.len -| listed);
}

// ---- tests ----------------------------------------------------------------

const testing = std.testing;

test "a chart that the catalog no longer lists is withdrawn, and a bad catalog withdraws none" {
    const held = [_]Installed{
        .{ .name = "US5MD12M", .edition = 40, .update = 2 },
        .{ .name = "US5MD1MC", .edition = 27, .update = 3 },
        .{ .name = "US5MD2MC", .edition = 12, .update = 0 },
    };
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();
    try testing.expectEqual(@as(u32, 1), withdrawn(&cat, &held, 3));
    // Nearly empty
    try testing.expectEqual(@as(u32, 0), withdrawn(&cat, &held, 4));
    // Cut off after a chart, and inside of one
    for ([_][]const u8{ "<cell><name>US5MD2MC", "</cell>\n<cell><name>US5NJ1MC", "</ENC_Product" }) |at| {
        var cut = try parse(testing.allocator, sample[0 .. std.mem.indexOf(u8, sample, at).? + 7]);
        defer cut.deinit();
        try testing.expectEqual(@as(u32, 0), withdrawn(&cut, &held, 1));
    }
}

/// A catalog of three cells: two in district 5, one in district 1 that
/// reaches down over the district line into the same water.
const sample =
    \\<ENC_Product_Catalog><date_valid>20250903</date_valid>
    \\<cell><name>US5MD1MC</name><lname>Chesapeake Bay Entrance</lname>
    \\<cscale>20000</cscale><edtn>27</edtn><updn>3</updn><isdt>20250801</isdt>
    \\<zipfile_location>https://charts.noaa.gov/ENCs/US5MD1MC.zip</zipfile_location>
    \\<zipfile_size>1048576</zipfile_size><coast_guard_district>5</coast_guard_district>
    \\<panel><vertex><lat>36.0</lat><long>-76.5</long></vertex>
    \\<vertex><lat>37.0</lat><long>-75.5</long></vertex></panel></cell>
    \\<cell><name>US5MD2MC</name><lname>Chesapeake Bay North</lname>
    \\<cscale>20000</cscale><edtn>12</edtn><updn>0</updn><isdt>20250801</isdt>
    \\<zipfile_location>https://charts.noaa.gov/ENCs/US5MD2MC.zip</zipfile_location>
    \\<zipfile_size>2097152</zipfile_size><coast_guard_district>5</coast_guard_district>
    \\<panel><vertex><lat>38.0</lat><long>-76.5</long></vertex>
    \\<vertex><lat>39.0</lat><long>-75.5</long></vertex></panel></cell>
    \\<cell><name>US5NJ1MC</name><lname>Southern New Jersey</lname>
    \\<cscale>20000</cscale><edtn>4</edtn><updn>1</updn><isdt>20250801</isdt>
    \\<zipfile_location>https://charts.noaa.gov/ENCs/US5NJ1MC.zip</zipfile_location>
    \\<zipfile_size>4194304</zipfile_size><coast_guard_district>1</coast_guard_district>
    \\<panel><vertex><lat>38.5</lat><long>-75.8</long></vertex>
    \\<vertex><lat>40.0</lat><long>-74.0</long></vertex></panel></cell>
    \\</ENC_Product_Catalog>
;

test "parse reads every field the picker shows" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();

    try testing.expectEqualStrings("20250903", cat.date);
    try testing.expectEqual(@as(usize, 3), cat.cells.len);

    const c = cat.cells[0];
    try testing.expectEqualStrings("US5MD1MC", c.name);
    try testing.expectEqualStrings("Chesapeake Bay Entrance", c.title);
    try testing.expectEqual(@as(u32, 20000), c.scale);
    try testing.expectEqual(@as(u32, 27), c.edition);
    try testing.expectEqual(@as(u32, 3), c.update);
    try testing.expectEqualStrings("20250801", c.issued);
    try testing.expectEqualStrings("https://charts.noaa.gov/ENCs/US5MD1MC.zip", c.zip_url);
    try testing.expectEqual(@as(u64, 1048576), c.zip_bytes);
    try testing.expect(c.isIn(5) and c.districts == bitOf(5));
    try testing.expect(c.box.known);
}

test "a region selects every cell covering its water" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();

    const picked = try selectRegions(testing.allocator, &cat, &.{5});
    defer testing.allocator.free(picked);

    // Both district-5 cells, plus the district-1 cell reaching over the line
    // into the same water. NOAA's filing alone leaves a gap across southern
    // New Jersey.
    try testing.expectEqual(@as(usize, 3), picked.len);

    const c = cost(&cat, picked, &.{});
    try testing.expectEqual(@as(u32, 3), c.cells);
    try testing.expectEqual(@as(u64, 1048576 + 2097152 + 4194304), c.bytes);
}

test "an overview cell does not drag in the harbors beneath it" {
    // US1EEZ5M covers the whole eastern seaboard. Without the band match it
    // overlaps every harbor cell on the coast, and picking district 5 selected
    // a third of NOAA's catalog.
    const xml =
        \\<x><cell><name>US1EEZ5M</name><coast_guard_district>5</coast_guard_district>
        \\<panel><vertex><lat>24</lat><long>-82</long></vertex>
        \\<vertex><lat>45</lat><long>-65</long></vertex></panel></cell>
        \\<cell><name>US5MA1MC</name><coast_guard_district>1</coast_guard_district>
        \\<panel><vertex><lat>42.2</lat><long>-71.1</long></vertex>
        \\<vertex><lat>42.4</lat><long>-70.9</long></vertex></panel></cell>
        \\<cell><name>US1EEZ1M</name><coast_guard_district>1</coast_guard_district>
        \\<panel><vertex><lat>40</lat><long>-74</long></vertex>
        \\<vertex><lat>45</lat><long>-66</long></vertex></panel></cell></x>
    ;
    var cat = try parse(testing.allocator, xml);
    defer cat.deinit();
    try testing.expectEqual(@as(u8, 1), cat.cells[0].band);
    try testing.expectEqual(@as(u8, 5), cat.cells[1].band);

    const picked = try selectRegions(testing.allocator, &cat, &.{5});
    defer testing.allocator.free(picked);

    // The district-5 overview cell, and the district-1 overview cell that
    // overlaps it at the same scale. The Boston harbor cell stays out.
    try testing.expectEqual(@as(usize, 2), picked.len);
    try testing.expectEqual(@as(u32, 0), picked[0]);
    try testing.expectEqual(@as(u32, 2), picked[1]);
}

test "a cell name states its usage band" {
    try testing.expectEqual(@as(u8, 5), bandOf("US5MD1MC"));
    try testing.expectEqual(@as(u8, 1), bandOf("US1EEZ1M"));
    try testing.expectEqual(@as(u8, 0), bandOf("US"));
    try testing.expectEqual(@as(u8, 0), bandOf("USXMD1MC"));
    try testing.expectEqual(@as(u8, 0), bandOf("US9MD1MC"));
}

test "selection is symmetric across a district line" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();

    // District 1's cell overlaps a district-5 cell, so selecting district 1
    // pulls that neighbor in.
    const picked = try selectRegions(testing.allocator, &cat, &.{1});
    defer testing.allocator.free(picked);
    try testing.expectEqual(@as(usize, 2), picked.len);
}

test "an empty selection is free" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();
    const picked = try selectRegions(testing.allocator, &cat, &.{});
    defer testing.allocator.free(picked);
    try testing.expectEqual(@as(usize, 0), picked.len);
    try testing.expectEqual(@as(u32, 0), cost(&cat, picked, &.{}).cells);
}

test "a cell across the antimeridian keeps a narrow span" {
    // An Aleutian cell from 179E to 179W is 2 degrees wide.
    var lons = [_]f64{ 179.0, 179.5, -179.5, -179.0 };
    const span = lonSpan(&lons);
    try testing.expectApproxEqAbs(@as(f64, 179.0), span.start, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 2.0), span.width, 1e-9);
}

test "an ordinary cell spans west to east" {
    var lons = [_]f64{ -76.5, -75.5, -76.0 };
    const span = lonSpan(&lons);
    try testing.expectApproxEqAbs(@as(f64, -76.5), span.start, 1e-9);
    try testing.expectApproxEqAbs(@as(f64, 1.0), span.width, 1e-9);
}

test "boxes across the antimeridian meet each other and miss the far side" {
    const a = Box{ .start = 179.0, .width = 2.0, .south = 51, .north = 53, .known = true };
    const b = Box{ .start = -179.5, .width = 1.0, .south = 51, .north = 53, .known = true };
    const far = Box{ .start = -76.5, .width = 1.0, .south = 36, .north = 37, .known = true };

    try testing.expect(a.overlaps(b));
    try testing.expect(b.overlaps(a));
    try testing.expect(!a.overlaps(far));
    // A box with no vertices never claims to cover anything.
    try testing.expect(!a.overlaps(.{}));
}

test "latitude separates boxes that share a longitude span" {
    const north = Box{ .start = -76.5, .width = 1.0, .south = 44, .north = 45, .known = true };
    const south = Box{ .start = -76.5, .width = 1.0, .south = 36, .north = 37, .known = true };
    try testing.expect(!north.overlaps(south));
}

test "outdated names only what NOAA has actually reissued" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();

    const have = [_]Installed{
        .{ .name = "US5MD1MC", .edition = 27, .update = 3 }, // current
        .{ .name = "US5MD2MC", .edition = 11, .update = 9 }, // older edition
        .{ .name = "US5NJ1MC", .edition = 4, .update = 0 }, // same edition, older update
        .{ .name = "US5XX9MC", .edition = 1, .update = 0 }, // withdrawn: not listed
    };
    const stale = try outdated(testing.allocator, &cat, &have);
    defer testing.allocator.free(stale);

    try testing.expectEqual(@as(usize, 2), stale.len);
    try testing.expectEqual(@as(u32, 1), stale[0]);
    try testing.expectEqual(@as(u32, 2), stale[1]);
}

test "a catalog older than the device reissues no cell" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();

    // Every cell on the device is ahead of the catalog, which means the
    // catalog download was bad.
    const have = [_]Installed{
        .{ .name = "US5MD1MC", .edition = 28, .update = 0 },
        .{ .name = "US5MD2MC", .edition = 12, .update = 1 },
    };
    const stale = try outdated(testing.allocator, &cat, &have);
    defer testing.allocator.free(stale);
    try testing.expectEqual(@as(usize, 0), stale.len);
}

test "Alaska and Hawaii have panels of their own" {
    for (regions) |r| {
        const want: Panel = switch (r.district) {
            17 => .alaska,
            14 => .hawaii,
            else => .lower48,
        };
        try testing.expectEqual(want, r.panel);
    }
}

test "every shipped region has a distinct id and a real district" {
    for (regions, 0..) |r, i| {
        try testing.expect(r.district > 0);
        try testing.expect(r.id.len > 0);
        try testing.expect(r.name.len > 0);
        for (regions[i + 1 ..]) |other| {
            try testing.expect(!std.mem.eql(u8, r.id, other.id));
            try testing.expect(r.district != other.district);
        }
        try testing.expectEqual(r.district, regionById(r.id).?.district);
    }
    try testing.expect(regionById("d3") == null);
}

test "a cell with no vertices parses and matches no coverage" {
    const xml =
        \\<x><cell><name>US1BOGUS</name><coast_guard_district>9</coast_guard_district></cell>
        \\<cell><name>US2ELSE</name>
        \\<panel><vertex><lat>1</lat><long>1</long></vertex>
        \\<vertex><lat>2</lat><long>2</long></vertex></panel></cell></x>
    ;
    var cat = try parse(testing.allocator, xml);
    defer cat.deinit();
    try testing.expectEqual(@as(usize, 2), cat.cells.len);
    try testing.expect(!cat.cells[0].box.known);

    // The boxless cell is selected by its district tag. The other stays out,
    // because there is no coverage to overlap.
    const picked = try selectRegions(testing.allocator, &cat, &.{9});
    defer testing.allocator.free(picked);
    try testing.expectEqual(@as(usize, 1), picked.len);
    try testing.expectEqual(@as(u32, 0), picked[0]);
}

test "region ids read into districts, skipping unknowns and repeats" {
    var buf: [16]u8 = undefined;
    try testing.expectEqualSlices(u8, &.{ 5, 8 }, districtsFromIds(&buf, "d5,d8"));
    try testing.expectEqualSlices(u8, &.{5}, districtsFromIds(&buf, "d5, d5 , d3"));
    try testing.expectEqualSlices(u8, &.{}, districtsFromIds(&buf, ""));
    try testing.expectEqualSlices(u8, &.{}, districtsFromIds(&buf, "nonsense"));
    try testing.expectEqualSlices(u8, &.{ 1, 17 }, districtsFromIds(&buf, " d1 ,d17"));
}

test "a district buffer smaller than the request fills and stops" {
    var buf: [2]u8 = undefined;
    try testing.expectEqualSlices(u8, &.{ 1, 5 }, districtsFromIds(&buf, "d1,d5,d7,d8"));
}

test "cost leaves out the cells the device already holds" {
    var cat = try parse(testing.allocator, sample);
    defer cat.deinit();
    const picked = try selectRegions(testing.allocator, &cat, &.{5});
    defer testing.allocator.free(picked);
    try testing.expect(picked.len >= 2);

    // Sorted, the way setHeld hands them over.
    var held: [1][]const u8 = .{cat.cells[picked[0]].name};
    const whole = cost(&cat, picked, &.{});
    const rest = cost(&cat, picked, &held);
    try testing.expectEqual(whole.cells - 1, rest.cells);
    try testing.expectEqual(@as(u32, 1), rest.held);
    try testing.expect(rest.bytes < whole.bytes);
    try testing.expect(isHeld(&held, cat.cells[picked[0]].name));
}

// ---- the download plan --------------------------------------------------

/// A catalog with `per` cells in every shipped district, plus one cell that
/// straddles the line between the first two: the case a district's own bundle
/// cannot answer.
///
/// Built rather than pasted, because the point of these tests is that every
/// region is covered and there are nine of them.
fn manyDistricts(alloc: std.mem.Allocator, per: u32) !Catalog {
    var xml: std.ArrayList(u8) = .empty;
    defer xml.deinit(alloc);
    try xml.appendSlice(alloc, "<ENC_Product_Catalog><date_valid>20250903</date_valid>");
    for (regions) |r| {
        for (0..per) |k| {
            // Each district gets its own strip of water, so nothing overlaps
            // by accident. The straddler below is the only cell that does.
            const lat: f64 = @as(f64, @floatFromInt(r.district)) * 2.0;
            const lon: f64 = @as(f64, @floatFromInt(k)) * 0.5 - 80.0;
            const row = try std.fmt.allocPrint(
                alloc,
                "<cell><name>US5{d:0>2}{d:0>3}</name><lname>Cell</lname>" ++
                    "<cscale>20000</cscale><edtn>1</edtn><updn>0</updn>" ++
                    "<zipfile_location>https://charts.noaa.gov/ENCs/US5{d:0>2}{d:0>3}.zip</zipfile_location>" ++
                    "<zipfile_size>1000</zipfile_size>" ++
                    "<coast_guard_district>{d}</coast_guard_district>" ++
                    "<panel><vertex><lat>{d:.2}</lat><long>{d:.2}</long></vertex>" ++
                    "<vertex><lat>{d:.2}</lat><long>{d:.2}</long></vertex></panel></cell>",
                .{
                    r.district, k,   r.district, k,         r.district,
                    lat,        lon, lat + 0.4,  lon + 0.4,
                },
            );
            defer alloc.free(row);
            try xml.appendSlice(alloc, row);
        }
    }
    // One cell filed under the second district whose water reaches into the
    // first. A bundle for the first district does not carry it.
    const a = regions[0].district;
    const b = regions[1].district;
    const strad = try std.fmt.allocPrint(
        alloc,
        "<cell><name>US5STRAD1</name><lname>Straddler</lname>" ++
            "<cscale>20000</cscale><edtn>1</edtn><updn>0</updn>" ++
            "<zipfile_location>https://charts.noaa.gov/ENCs/US5STRAD1.zip</zipfile_location>" ++
            "<zipfile_size>1000</zipfile_size>" ++
            "<coast_guard_district>{d}</coast_guard_district>" ++
            "<panel><vertex><lat>{d:.2}</lat><long>-80.00</long></vertex>" ++
            "<vertex><lat>{d:.2}</lat><long>-79.60</long></vertex></panel></cell>",
        .{ b, @as(f64, @floatFromInt(a)) * 2.0, @as(f64, @floatFromInt(a)) * 2.0 + 0.4 },
    );
    defer alloc.free(strad);
    try xml.appendSlice(alloc, strad);
    try xml.appendSlice(alloc, "</ENC_Product_Catalog>");
    return parse(alloc, xml.items);
}

/// Every cell a plan brings, by catalog index: a bundle brings its district,
/// a cell brings itself. Fails the test when one arrives twice.
fn planCovers(
    alloc: std.mem.Allocator,
    cat: *const Catalog,
    plan: []const Transfer,
) ![]bool {
    const seen = try alloc.alloc(bool, cat.cells.len);
    @memset(seen, false);
    for (plan) |t| {
        if (t.cell) |i| {
            try testing.expect(!seen[i]);
            seen[i] = true;
            continue;
        }
        for (cat.cells, 0..) |c, i| {
            if (!c.isIn(t.district) or c.zip_url.len == 0) continue;
            try testing.expect(!seen[i]);
            seen[i] = true;
        }
    }
    return seen;
}

test "every region's plan brings every cell the region selects" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();

    for (regions) |r| {
        const picked = try selectRegions(testing.allocator, &cat, &.{r.district});
        defer testing.allocator.free(picked);
        try testing.expect(picked.len > 0);

        const plan = try planFetches(testing.allocator, &cat, &.{r.district}, &.{}, false);
        defer testing.allocator.free(plan);

        const seen = try planCovers(testing.allocator, &cat, plan);
        defer testing.allocator.free(seen);
        for (picked) |i| {
            if (!seen[i]) {
                std.debug.print("region {s} misses {s}\n", .{ r.id, cat.cells[i].name });
                return error.RegionNotCovered;
            }
        }
    }
}

test "a region needs one bundle and the strays around it" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();

    // The first district is the one the straddler reaches into.
    const d = regions[0].district;
    const plan = try planFetches(testing.allocator, &cat, &.{d}, &.{}, false);
    defer testing.allocator.free(plan);

    var bundles: u32 = 0;
    var singles: u32 = 0;
    for (plan) |t| {
        if (t.cell == null) {
            bundles += 1;
            try testing.expectEqual(d, t.district);
        } else singles += 1;
    }
    try testing.expectEqual(@as(u32, 1), bundles);
    // Forty cells in the district, and one neighbour that reaches in.
    try testing.expectEqual(@as(u32, 1), singles);
    try testing.expectEqual(@as(usize, 2), plan.len);
}

test "a district mostly held comes cell by cell instead of whole" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();
    const d = regions[0].district;

    // All but two, sorted the way setHeld hands them over.
    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(testing.allocator);
    for (cat.cells) |c| {
        if (c.isIn(d) and names.items.len < 38) try names.append(testing.allocator, c.name);
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);

    const plan = try planFetches(testing.allocator, &cat, &.{d}, names.items, false);
    defer testing.allocator.free(plan);
    for (plan) |t| try testing.expect(t.cell != null);
    // The two that are missing, and the straddler next door.
    try testing.expectEqual(@as(usize, 3), plan.len);
}

test "a bundle over held water counts only the charts it adds" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();
    const d = regions[0].district;

    // Ten held leaves thirty missing, past bundle_at, so the district still
    // goes as one bundle.
    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(testing.allocator);
    var district_bytes: u64 = 0;
    for (cat.cells) |c| {
        if (!c.isIn(d)) continue;
        district_bytes += c.zip_bytes;
        if (names.items.len < 10) try names.append(testing.allocator, c.name);
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);

    const plan = try planFetches(testing.allocator, &cat, &.{d}, names.items, false);
    defer testing.allocator.free(plan);
    var bundle: ?Transfer = null;
    for (plan) |t| {
        if (t.cell == null) bundle = t;
    }
    const b = bundle orelse return error.NoBundle;
    try testing.expectEqual(@as(u32, 30), b.cells);
    // The whole district still transfers.
    try testing.expectEqual(district_bytes, b.bytes);

    // Asked again, the held ten count too.
    const again = try planFetches(testing.allocator, &cat, &.{d}, names.items, true);
    defer testing.allocator.free(again);
    for (again) |t| {
        if (t.cell == null) try testing.expectEqual(@as(u32, 40), t.cells);
    }
}

test "repairing a held district fetches the bundle again" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();
    const d = regions[0].district;

    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(testing.allocator);
    for (cat.cells) |c| if (c.isIn(d)) try names.append(testing.allocator, c.name);
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);

    const held = try planFetches(testing.allocator, &cat, &.{d}, names.items, false);
    defer testing.allocator.free(held);
    for (held) |t| try testing.expect(t.cell != null);

    const again = try planFetches(testing.allocator, &cat, &.{d}, names.items, true);
    defer testing.allocator.free(again);
    var bundles: u32 = 0;
    for (again) |t| {
        if (t.cell == null) bundles += 1;
    }
    try testing.expectEqual(@as(u32, 1), bundles);
}

test "picking every region plans one bundle each and covers them all" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();

    var all: [regions.len]u8 = undefined;
    for (regions, 0..) |r, i| all[i] = r.district;

    const picked = try selectRegions(testing.allocator, &cat, &all);
    defer testing.allocator.free(picked);
    const plan = try planFetches(testing.allocator, &cat, &all, &.{}, false);
    defer testing.allocator.free(plan);

    const seen = try planCovers(testing.allocator, &cat, plan);
    defer testing.allocator.free(seen);
    for (picked) |i| try testing.expect(seen[i]);

    var bundles: u32 = 0;
    for (plan) |t| {
        if (t.cell == null) bundles += 1;
    }
    try testing.expectEqual(@as(u32, regions.len), bundles);
    // One request per district instead of one per cell.
    try testing.expect(plan.len < picked.len);
}

test "a bundle url names the district, padded the way NOAA writes it" {
    var buf: [128]u8 = undefined;
    try testing.expectEqualStrings(
        "https://www.charts.noaa.gov/ENCs/01CGD_ENCs.zip",
        try bundleUrl(&buf, 1),
    );
    try testing.expectEqualStrings(
        "https://www.charts.noaa.gov/ENCs/17CGD_ENCs.zip",
        try bundleUrl(&buf, 17),
    );
}

test "the plan never asks for a chart twice" {
    var cat = try manyDistricts(testing.allocator, 40);
    defer cat.deinit();
    var all: [regions.len]u8 = undefined;
    for (regions, 0..) |r, i| all[i] = r.district;

    const plan = try planFetches(testing.allocator, &cat, &all, &.{}, false);
    defer testing.allocator.free(plan);
    // planCovers fails the test on any cell brought by two transfers.
    const seen = try planCovers(testing.allocator, &cat, plan);
    defer testing.allocator.free(seen);
}

/// A chart for the tests of `wanted`: its box is `size` degrees high and wide.
fn chartAt(name: []const u8, scale: u32, west: f64, south: f64, size: f64) Cell {
    return .{
        .name = name,
        .title = "",
        .scale = scale,
        .zip_url = "https://charts.example/x.zip",
        .box = .{ .start = west, .width = size, .south = south, .north = south + size, .known = true },
    };
}

fn expectWanted(cells: []Cell, view: View, held: []const []const u8, seen: usize, names: []const []const u8) !void {
    const cat: Catalog = .{ .arena = undefined, .cells = cells };
    const got = try wanted(testing.allocator, &cat, view, held);
    defer testing.allocator.free(got.charts);
    try testing.expectEqual(seen, got.seen);
    try testing.expectEqual(names.len, got.charts.len);
    for (names, got.charts) |n, i| try testing.expectEqualStrings(n, cells[i].name);
}

test "a view needs the charts that the screen can show there, the coarse and the near ones first" {
    var cells = [_]Cell{
        chartAt("far harbor", 12_000, -70, 38, 0.1),
        chartAt("harbor", 12_000, -76.55, 38.9, 0.1),
        chartAt("next harbor", 12_000, -76.45, 38.9, 0.1),
        chartAt("berth", 4_000, -76.5, 38.95, 0.02),
        chartAt("approach", 80_000, -76.8, 38.7, 0.6),
        chartAt("coast", 180_000, -77, 38, 3),
        chartAt("sea", 1_200_000, -80, 30, 12),
        chartAt("other sea", 1_200_000, -160, 50, 12),
        chartAt("ocean", 3_500_000, -80, 10, 40),
    };
    const box: Box = .{ .start = -76.54, .width = 0.1, .south = 38.92, .north = 39.0, .known = true };
    try expectWanted(&cells, .{ .box = box, .zoom = 13.2 }, &.{}, 6, &.{ "ocean", "sea", "coast", "approach", "harbor", "next harbor", "other sea" });
    // One step away the harbors are too fine for the screen.
    try expectWanted(&cells, .{ .box = box, .zoom = 12.9 }, &.{ "ocean", "other sea", "sea" }, 2, &.{ "coast", "approach" });
    try expectWanted(&cells, .{ .box = box, .zoom = 16 }, &.{ "approach", "coast", "harbor", "next harbor", "ocean", "other sea", "sea" }, 1, &.{"berth"});
    // The whole country is the overview, and never all of its charts.
    try expectWanted(&cells, .{ .box = .{ .start = -180, .width = 360, .south = -80, .north = 80, .known = true }, .zoom = 3 }, &.{}, 1, &.{ "ocean", "sea", "other sea" });
}

test "a view over the 180th meridian needs the charts of both sides" {
    var cells = [_]Cell{
        chartAt("west side", 80_000, 179.5, 51, 0.4),
        chartAt("east side", 80_000, -179.9, 51, 0.4),
        chartAt("not near", 80_000, 0, 51, 0.4),
    };
    const view: View = .{ .box = .{ .start = 179.8, .width = 0.5, .south = 51.1, .north = 51.3, .known = true }, .zoom = 11 };
    try expectWanted(&cells, view, &.{}, 2, &.{ "east side", "west side" });
}

test "a chart that NOAA cancelled is withdrawn, and no water loads or counts it" {
    const at = "<status>Cancelled</status><cscale>20000</cscale><edtn>12</edtn>";
    const text = try std.mem.replaceOwned(u8, testing.allocator, sample, "<cscale>20000</cscale><edtn>12</edtn>", at);
    defer testing.allocator.free(text);
    var cat = try parse(testing.allocator, text);
    defer cat.deinit();
    try testing.expect(cat.whole and cat.find("US5MD2MC") == null);
    // One chart is left. Its neighbor touched only the cancelled one.
    const plan = try planFetches(testing.allocator, &cat, &.{5}, &.{}, false);
    defer testing.allocator.free(plan);
    try testing.expectEqual(1, plan.len);
    const picked = try selectRegions(testing.allocator, &cat, &.{5});
    defer testing.allocator.free(picked);
    try testing.expectEqual(1, cost(&cat, picked, &.{}).cells);
    const held = [_]Installed{.{ .name = "US5MD2MC", .edition = 12, .update = 0 }};
    try testing.expectEqual(1, withdrawn(&cat, &held, 1));
}

test "a chart that NOAA files under two districts belongs to both, and counts one time" {
    // As US3NJ1AC in the list of December 2026
    var xml: std.ArrayList(u8) = .empty;
    defer xml.deinit(testing.allocator);
    try xml.appendSlice(testing.allocator, "<EncProductCatalog>");
    for (0..60) |i| {
        try xml.print(testing.allocator, "<cell><name>US5AA{d:0>3}</name><zipfile_location>https://charts.example/{d}.zip</zipfile_location><zipfile_size>10</zipfile_size>", .{ i, i });
        // The districts 1, both, and 5
        if (i < 40) try xml.appendSlice(testing.allocator, "<coast_guard_district>1</coast_guard_district>");
        if (i >= 20) try xml.appendSlice(testing.allocator, "<coast_guard_district>5</coast_guard_district>");
        try xml.appendSlice(testing.allocator, "</cell>");
    }
    try xml.appendSlice(testing.allocator, "</EncProductCatalog>");
    var cat = try parse(testing.allocator, xml.items);
    defer cat.deinit();

    for ([_]struct { []const u8, usize }{ .{ &.{1}, 40 }, .{ &.{5}, 40 }, .{ &.{ 1, 5 }, 60 }, .{ &.{9}, 0 } }) |c| {
        const picked = try selectRegions(testing.allocator, &cat, c[0]);
        defer testing.allocator.free(picked);
        try testing.expectEqual(c[1], picked.len);
        const plan = try planFetches(testing.allocator, &cat, c[0], &.{}, false);
        defer testing.allocator.free(plan);
        var cells: usize = 0;
        for (plan) |t| cells += t.cells;
        try testing.expectEqual(c[1], cells);
        // Each district comes as one file.
        try testing.expectEqual(if (c[1] == 0) 0 else c[0].len, plan.len);
    }
}

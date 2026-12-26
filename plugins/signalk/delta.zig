//! One Signal K delta document, mapped onto the wire shapes the host takes.
//!
//! A delta names a CONTEXT and carries updates for it. The context says whose
//! data it is: own ship, or another vessel the server heard on AIS. The plugin
//! publishes own ship into the vessel store and upserts every other vessel
//! into the AIS store.
//!
//! UNITS. Signal K is SI and its angles are RADIANS. The host's angles are
//! DEGREES. Every angle therefore converts here, once, and nothing downstream
//! has to ask. Speeds, depths and positions pass through: both sides use
//! metres, metres per second and decimal degrees.
//!
//! TIMESTAMPS. A Signal K update carries the instrument's own ISO-8601 time.
//! The store measures staleness against the host clock, so that time is never
//! published. It has one use: a server answers a subscription with the last
//! value of each path, however old, and `cachedAgeMs` says how old.
//!
//! SOURCES. An update names the instrument it comes from. The name goes along as
//! a number, because one server can carry two receivers and the plugin has to
//! tell them apart.
//!
//! Nothing here talks to the host, so the tests run natively.

const std = @import("std");
const lk = @import("lk2");

/// The vessel paths the host reads. Same names as the API's table.
pub const Path = enum {
    position,
    heading_true,
    heading_mag,
    variation,
    cog_true,
    sog,
    depth,
    wind_speed_apparent,
    wind_angle_apparent,
    wind_direction_true,
    wind_speed_true,

    pub fn text(self: Path) []const u8 {
        return switch (self) {
            .position => "navigation.position",
            .heading_true => "navigation.headingTrue",
            .heading_mag => "navigation.headingMagnetic",
            .variation => "navigation.magneticVariation",
            .cog_true => "navigation.courseOverGroundTrue",
            .sog => "navigation.speedOverGround",
            .depth => "environment.depth.belowTransducer",
            .wind_speed_apparent => "environment.wind.speedApparent",
            .wind_angle_apparent => "environment.wind.angleApparent",
            .wind_direction_true => "environment.wind.directionTrue",
            .wind_speed_true => "environment.wind.speedTrue",
        };
    }
};

/// How a Signal K value becomes a host value.
const Conv = enum {
    /// Both sides hold the same SI quantity in the same unit.
    same,
    /// Radians to degrees, wrapped into 0..360. A compass direction.
    compass,
    /// Radians to degrees, wrapped into -180..180. An angle off the bow,
    /// positive to starboard, or a variation, positive to the east.
    signed,
    /// `{"longitude":..,"latitude":..}` to `{"lat":..,"lon":..}`.
    position,
};

const Mapping = struct {
    /// The Signal K path, which is the same string on both sides for every
    /// path in this table. The units behind it are not.
    sk: []const u8,
    to: Path,
    conv: Conv,
};

/// Every Signal K path this plugin reads. A path outside this table is ignored
/// and counted: a Signal K server offers hundreds, and Lookout needs these.
pub const vocabulary = [_]Mapping{
    .{ .sk = "navigation.position", .to = .position, .conv = .position },
    .{ .sk = "navigation.headingTrue", .to = .heading_true, .conv = .compass },
    .{ .sk = "navigation.headingMagnetic", .to = .heading_mag, .conv = .compass },
    .{ .sk = "navigation.magneticVariation", .to = .variation, .conv = .signed },
    .{ .sk = "navigation.courseOverGroundTrue", .to = .cog_true, .conv = .compass },
    .{ .sk = "navigation.speedOverGround", .to = .sog, .conv = .same },
    .{ .sk = "environment.depth.belowTransducer", .to = .depth, .conv = .same },
    .{ .sk = "environment.wind.speedApparent", .to = .wind_speed_apparent, .conv = .same },
    .{ .sk = "environment.wind.angleApparent", .to = .wind_angle_apparent, .conv = .signed },
    .{ .sk = "environment.wind.directionTrue", .to = .wind_direction_true, .conv = .compass },
    .{ .sk = "environment.wind.speedTrue", .to = .wind_speed_true, .conv = .same },
};

fn lookup(sk_path: []const u8) ?Mapping {
    for (vocabulary) |m| {
        if (std.mem.eql(u8, m.sk, sk_path)) return m;
    }
    return null;
}

pub const Position = struct { lat: f64, lon: f64 };

pub const Value = union(enum) {
    number: f64,
    position: Position,
    /// The server sent an explicit null: it holds the path and has no value
    /// for it now. The host takes the same meaning.
    none,
};

pub const Update = struct {
    path: Path,
    value: Value,
    /// The instrument, from `$source`.
    source: lk.SourceId = 0,
    kind: lk.SourceKind = .sent,
    /// The time the server put on the value, or null when it put none.
    at_ms: ?i64 = null,
};

/// One delta may carry every path in the vocabulary at once, from more than one
/// source. What is over four sources for each path is left out.
pub const max_updates = vocabulary.len * 4;

pub const Updates = struct {
    buf: [max_updates]Update = undefined,
    n: usize = 0,
    /// The MMSI of the boat, when the server said it.
    mmsi: ?u32 = null,

    pub fn slice(self: *const Updates) []const Update {
        return self.buf[0..self.n];
    }

    /// The newest value of one source for a path replaces an earlier one in the
    /// same document. Two sources stay two values, and the caller picks one.
    fn put(self: *Updates, u: Update) void {
        for (self.buf[0..self.n]) |*old| {
            if (old.path == u.path and old.source == u.source) {
                old.* = u;
                return;
            }
        }
        if (self.n == self.buf.len) return;
        self.buf[self.n] = u;
        self.n += 1;
    }
};

/// One AIS target, in the units `ais_upsert` takes.
pub const TargetFields = struct {
    mmsi: u32,
    lat: ?f64 = null,
    lon: ?f64 = null,
    /// Metres per second, which is what Signal K sends and what the host
    /// takes. No conversion, unlike the AIS wire format.
    sog: ?f64 = null,
    cog: ?f64 = null,
    heading: ?f64 = null,
    /// The server sent null for it: the vessel has none now.
    no_sog: bool = false,
    no_cog: bool = false,
    no_heading: bool = false,
    /// Points into the document text that was parsed.
    name: ?[]const u8 = null,
    /// The time the server put on the position, and on the last other value
    /// when the delta carried no position. The store ages a target by its
    /// position.
    at_ms: ?i64 = null,

    /// True when the delta carried nothing but the MMSI. Refreshing the
    /// timestamp of a target that is still transmitting is worth an upsert;
    /// a delta that named a vessel and said nothing about it is not.
    pub fn empty(self: TargetFields) bool {
        return self.lat == null and self.lon == null and self.sog == null and
            self.cog == null and self.heading == null and self.name == null and
            !self.no_sog and !self.no_cog and !self.no_heading;
    }
};

pub const Hello = struct {
    /// Which context is own ship. Empty when the hello left it out. It points
    /// into the document text.
    self_id: []const u8,
    /// The server's clock when the stream opened, or null.
    at_ms: ?i64 = null,
};

/// What one document turned out to be.
pub const Outcome = union(enum) {
    /// The server's first message.
    hello: Hello,
    /// Values for own ship.
    own: Updates,
    /// Values for another vessel.
    target: TargetFields,
    /// Nothing this plugin publishes.
    ignored,
};

/// What was thrown away, so a status line can say so.
pub const Counts = struct {
    /// Paths that are not in the vocabulary.
    unmapped: u64 = 0,
    /// Vessel contexts with no MMSI to derive.
    no_mmsi: u64 = 0,
    /// Documents that are not JSON, or are JSON that is not a delta.
    unreadable: u64 = 0,
    /// Deltas the plugin mapped to at least one value.
    used: u64 = 0,
};

/// The MRN prefix an AIS MMSI arrives under.
const mmsi_prefix = "urn:mrn:imo:mmsi:";
const vessels_prefix = "vessels.";

/// Strip the `vessels.` a context carries, so two identities compare.
fn bare(context: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, context, vessels_prefix))
        context[vessels_prefix.len..]
    else
        context;
}

/// The MMSI inside a vessel context, or null.
///
/// Only the MRN form is read: `urn:mrn:imo:mmsi:` and nine digits, which is
/// what the spec's vessel key pattern allows. A server that names a vessel by
/// UUID has no MMSI to give, and a target with no MMSI has no key in the AIS
/// store. A bare number is refused too — it is the shape of the spec's own
/// legacy sample files, which also carry degrees where the current spec has
/// radians, and reading one would put a target on the wrong heading.
pub fn mmsiOf(context: []const u8) ?u32 {
    const id = bare(context);
    if (!std.mem.startsWith(u8, id, mmsi_prefix)) return null;
    return mmsiDigits(id[mmsi_prefix.len..]);
}

fn mmsiDigits(digits: []const u8) ?u32 {
    if (digits.len != 9 or digits[0] == '0') return null;
    for (digits) |c| {
        if (c < '0' or c > '9') return null;
    }
    return std.fmt.parseInt(u32, digits, 10) catch null;
}

/// True when this context is own ship.
///
/// A delta with no context at all is own ship, and so is the literal
/// `vessels.self`. A server whose own vessel has an MMSI sends own ship under
/// that MMSI, which is why the hello's `self` is matched too: without it the
/// plugin would draw its own boat a second time as an AIS target.
pub fn isSelf(context: []const u8, self_id: []const u8) bool {
    if (context.len == 0) return true;
    const id = bare(context);
    if (std.mem.eql(u8, id, "self")) return true;
    if (self_id.len == 0) return false;
    return std.mem.eql(u8, id, bare(self_id));
}

/// Radians to degrees, wrapped into 0..360.
pub fn compassDeg(rad: f64) f64 {
    const d = @mod(std.math.radiansToDegrees(rad), 360.0);
    return if (d < 0) d + 360.0 else d;
}

/// Radians to degrees, wrapped into -180..180. Dead astern reads +180, the
/// same side of the range the nmea0183 plugin puts it on.
pub fn signedDeg(rad: f64) f64 {
    const d = compassDeg(rad);
    return if (d > 180.0) d - 360.0 else d;
}

/// How long after the hello a value can come from the server's memory. The
/// server sends all of it at once, so this is time for a slow network.
pub const bootstrap_ms: i64 = 10_000;

/// A time this much off is right. Clocks of a server and its instruments differ
/// a little, and a value waits its turn on the wire.
pub const clock_slack_ms: i64 = 2_000;

/// How old a value is that came `since_open_ms` after the stream opened.
///
/// A server that answers a subscription sends the last value of each path. A
/// sounder that died an hour ago has one, and each reconnect would make it look
/// new. Both times here come from the server, so the host clock does not matter.
///
/// A GPS puts its own time on its values, and the server's clock can be minutes
/// off. Such a value lies before the hello or in the future, and nobody can say
/// if it is live. It counts as old, because an old place that looks new is worse
/// than a boat that comes a few seconds late.
///
/// Only the start of a stream is judged. A clock that is off, or a log that a
/// server replays, is wrong for ever, and its live values must count: they do
/// after `bootstrap_ms`. A value with no time counts as live.
pub fn cachedAgeMs(hello_ms: ?i64, value_ms: ?i64, since_open_ms: i64) i64 {
    if (since_open_ms < 0 or since_open_ms > bootstrap_ms) return 0;
    const opened = hello_ms orelse return 0;
    const at = value_ms orelse return 0;
    const age = opened +| since_open_ms -| at;
    if (age >= -clock_slack_ms and age <= since_open_ms + clock_slack_ms) return 0;
    return if (age < 0) -age else age;
}

/// Finds a GPS that hangs and sends its last fix again and again.
///
/// The server puts the time of the GPS on the position, so a fix that comes again
/// with the same time and the same place is nothing new. It is the rule of
/// `frozen.zig` in the nmea0183 plugin. Four are kept of each GPS: it sends its place in
/// up to three kinds of sentence, and each can round the place and the time in its
/// own way. A position with no time counts as new.
pub const Fixes = struct {
    const Fix = struct { at_ms: i64, lat: f64, lon: f64 };
    const Gps = struct { source: lk.SourceId, forms: [4]?Fix = @splat(null), next: usize = 0 };

    gps: [8]?Gps = @splat(null),
    next: usize = 0,

    /// True when this position came before. Any other one is kept.
    pub fn repeats(self: *Fixes, u: Update) bool {
        if (u.value != .position) return false;
        const g = u.value.position;
        const fix: Fix = .{ .at_ms = u.at_ms orelse return false, .lat = g.lat, .lon = g.lon };
        for (&self.gps) |*slot| {
            const s = &(slot.* orelse continue);
            if (s.source != u.source) continue;
            for (s.forms) |f| if (std.meta.eql(f, fix)) return true;
            s.forms[s.next] = fix;
            s.next = (s.next + 1) % s.forms.len;
            return false;
        }
        self.gps[self.next] = .{ .source = u.source, .forms = .{ fix, null, null, null }, .next = 1 };
        self.next = (self.next + 1) % self.gps.len;
        return false;
    }
};

test "a position that comes again with its old time is nothing new" {
    const T = std.testing;
    var f: Fixes = .{};
    const at = struct {
        fn make(source: lk.SourceId, at_ms: ?i64, lat: f64) Update {
            return .{ .path = .position, .value = .{ .position = .{ .lat = lat, .lon = -76.4 } }, .source = source, .at_ms = at_ms };
        }
    }.make;
    // One GPS hangs with RMC, GGA, and GLL. Each has other digits, and only RMC has
    // the part of a second. Another GPS works beside it.
    for (0..20) |i| {
        try T.expectEqual(i > 0, f.repeats(at(1, 5_000, 38.5)));
        try T.expectEqual(i > 0, f.repeats(at(1, 5_200, 38.500004)));
        try T.expectEqual(i > 0, f.repeats(at(1, 5_000, 38.50001)));
        try T.expect(!f.repeats(at(2, 5_000 + @as(i64, @intCast(i)) * 1_000, 38.5)));
    }
    // At anchor the place stands and the time runs. A log can start again.
    try T.expect(!f.repeats(at(1, 6_000, 38.5)));
    try T.expect(!f.repeats(at(1, 4_000, 38.5)));
    // No time, no rule.
    for (0..3) |_| try T.expect(!f.repeats(at(1, null, 38.5)));
}

/// Milliseconds since the epoch of `2026-08-05T12:00:00.123Z`, or null for any
/// other shape. A time with an offset is null: nobody sends one, and a wrong
/// guess is worse than no time.
pub fn isoMs(s: []const u8) ?i64 {
    if (s.len < 20 or s[s.len - 1] != 'Z') return null;
    if (s[4] != '-' or s[7] != '-' or s[10] != 'T' or s[13] != ':' or s[16] != ':') return null;
    const y = decimal(s[0..4]) orelse return null;
    const mo = decimal(s[5..7]) orelse return null;
    const d = decimal(s[8..10]) orelse return null;
    const h = decimal(s[11..13]) orelse return null;
    const mi = decimal(s[14..16]) orelse return null;
    const sec = decimal(s[17..19]) orelse return null;
    if (y < 1970 or mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 or sec > 60) return null;
    var ms: i64 = 0;
    if (s.len > 20) {
        if (s[19] != '.') return null;
        const frac = s[20 .. s.len - 1];
        if (frac.len == 0) return null;
        for (0..3) |i| {
            const c = if (i < frac.len) frac[i] else '0';
            if (c < '0' or c > '9') return null;
            ms = ms * 10 + (c - '0');
        }
    }
    // Days from the civil date, with the year starting in March.
    const yy = if (mo <= 2) y - 1 else y;
    const doy = @divTrunc(153 * (if (mo > 2) mo - 3 else mo + 9) + 2, 5) + d - 1;
    const days = yy * 365 + @divTrunc(yy, 4) - @divTrunc(yy, 100) + @divTrunc(yy, 400) + doy - 719468;
    return (days * 86400 + h * 3600 + mi * 60 + sec) * 1000 + ms;
}

fn decimal(s: []const u8) ?i64 {
    var v: i64 = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        v = v * 10 + (c - '0');
    }
    return v;
}

/// The time of one update, or null.
fn timeOf(update: std.json.Value) ?i64 {
    if (update != .object) return null;
    return isoMs(jstr(update.object.get("timestamp")) orelse return null);
}

/// Read one document. `self_id` is what the last hello said own ship is, or
/// empty before one arrived. `counts` accumulates what was thrown away.
///
/// `alloc` is scratch. The `hello` and `name` payloads point into memory it
/// owns, so a caller that keeps either must copy it.
pub fn parse(
    alloc: std.mem.Allocator,
    text: []const u8,
    self_id: []const u8,
    counts: *Counts,
) Outcome {
    const root = std.json.parseFromSliceLeaky(std.json.Value, alloc, text, .{}) catch {
        counts.unreadable += 1;
        return .ignored;
    };
    if (root != .object) {
        counts.unreadable += 1;
        return .ignored;
    }
    const o = root.object;

    // The hello is the one message with no updates. `version` and `roles` are
    // the two fields the spec requires of it. `self` is optional, so a hello
    // without one leaves the plugin unable to tell own ship from traffic.
    const updates = o.get("updates") orelse {
        if (o.get("version") != null and o.get("roles") != null)
            return .{ .hello = .{
                .self_id = jstr(o.get("self")) orelse "",
                .at_ms = timeOf(root),
            } };
        counts.unreadable += 1;
        return .ignored;
    };
    if (updates != .array) {
        counts.unreadable += 1;
        return .ignored;
    }

    const context = jstr(o.get("context")) orelse "";
    if (isSelf(context, self_id)) return own(updates.array.items, counts);

    // Anything that is not a vessel — an aircraft, a shore station, the
    // server's own metadata — has no place in either store.
    if (!std.mem.startsWith(u8, context, vessels_prefix)) return .ignored;

    const mmsi = mmsiOf(context) orelse {
        counts.no_mmsi += 1;
        return .ignored;
    };
    return target(mmsi, updates.array.items, counts);
}

/// The instrument behind one update. `$source` names it. An older server sends
/// the object `source` in its place, and `$source` is the label and the address
/// out of that, with a dot between them.
fn sourceOf(update: std.json.Value) lk.SourceId {
    if (update != .object) return lk.sourceId("");
    if (jstr(update.object.get("$source"))) |name| return lk.sourceId(name);
    const s = update.object.get("source") orelse return lk.sourceId("");
    if (s != .object) return lk.sourceId("");
    const label = jstr(s.object.get("label")) orelse "";
    const address = jstr(s.object.get("src")) orelse jstr(s.object.get("talker")) orelse "";
    var buf: [128]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "{s}.{s}", .{ label, address }) catch label;
    return lk.sourceId(name);
}

/// Our own transponder, heard on the radio, comes back as the own ship when the
/// server knows the MMSI of the boat. It has the position of a GPS, some seconds
/// late, so it waits behind each instrument. `AI` is the talker of AIS.
fn kindOf(update: std.json.Value) lk.SourceKind {
    if (update != .object) return .sent;
    const name = jstr(update.object.get("$source")) orelse return .sent;
    return if (std.mem.endsWith(u8, name, ".AI")) .derived else .sent;
}

fn own(updates: []const std.json.Value, counts: *Counts) Outcome {
    var out = Updates{};
    for (updates) |u| {
        const at_ms = timeOf(u);
        const source = sourceOf(u);
        const kind = kindOf(u);
        for (valuesOf(u)) |v| {
            const item = switch (v) {
                .object => |x| x,
                else => continue,
            };
            const sk_path = jstr(item.get("path")) orelse continue;
            const raw = item.get("value") orelse continue;
            // What the vessel is, and not what it measures.
            if (sk_path.len == 0) {
                if (raw == .object) {
                    if (jstr(raw.object.get("mmsi"))) |digits| out.mmsi = mmsiDigits(digits) orelse out.mmsi;
                }
                continue;
            }
            const m = lookup(sk_path) orelse {
                counts.unmapped += 1;
                continue;
            };
            const value = convert(m.conv, raw) orelse continue;
            out.put(.{ .path = m.to, .value = value, .source = source, .kind = kind, .at_ms = at_ms });
        }
    }
    if (out.n == 0 and out.mmsi == null) return .ignored;
    counts.used += 1;
    return .{ .own = out };
}

fn target(mmsi: u32, updates: []const std.json.Value, counts: *Counts) Outcome {
    var g = TargetFields{ .mmsi = mmsi };
    for (updates) |u| {
        const at_ms = timeOf(u);
        for (valuesOf(u)) |v| {
            const item = switch (v) {
                .object => |x| x,
                else => continue,
            };
            const sk_path = jstr(item.get("path")) orelse continue;
            const raw = item.get("value") orelse continue;
            if (g.lat == null) g.at_ms = at_ms;

            // A vessel's name is not a navigation path, so it is read here and
            // not through the vocabulary. Signal K sends it either as its own
            // path or inside the object at the empty path.
            if (std.mem.eql(u8, sk_path, "name")) {
                if (jstr(raw)) |n| g.name = n;
                continue;
            }
            if (sk_path.len == 0) {
                if (raw == .object) {
                    if (jstr(raw.object.get("name"))) |n| g.name = n;
                }
                continue;
            }

            const m = lookup(sk_path) orelse {
                counts.unmapped += 1;
                continue;
            };
            const value = convert(m.conv, raw) orelse continue;
            switch (m.to) {
                .position => if (value == .position) {
                    g.lat = value.position.lat;
                    g.lon = value.position.lon;
                    g.at_ms = at_ms;
                },
                .sog => {
                    g.sog = if (value == .number) value.number else null;
                    g.no_sog = value == .none;
                },
                .cog_true => {
                    g.cog = if (value == .number) value.number else null;
                    g.no_cog = value == .none;
                },
                .heading_true => {
                    g.heading = if (value == .number) value.number else null;
                    g.no_heading = value == .none;
                },
                // Depth, wind and the magnetic compass belong to the boat
                // carrying the instrument. Another vessel's are not this
                // chart's business.
                else => counts.unmapped += 1,
            }
        }
    }
    if (g.empty()) return .ignored;
    counts.used += 1;
    return .{ .target = g };
}

/// The `values` array of one update, or nothing.
fn valuesOf(update: std.json.Value) []const std.json.Value {
    if (update != .object) return &.{};
    const v = update.object.get("values") orelse return &.{};
    if (v != .array) return &.{};
    return v.array.items;
}

/// One Signal K value in the host's unit, or null when the value is not the
/// shape the path calls for. A number where a position belongs is a fault in
/// the server, and guessing at it would put the boat somewhere.
fn convert(conv: Conv, raw: std.json.Value) ?Value {
    if (raw == .null) return .none;
    switch (conv) {
        .position => {
            if (raw != .object) return null;
            const lat = jnum(raw.object.get("latitude")) orelse return null;
            const lon = jnum(raw.object.get("longitude")) orelse return null;
            if (!std.math.isFinite(lat) or !std.math.isFinite(lon)) return null;
            if (@abs(lat) > 90.0 or @abs(lon) > 180.0) return null;
            return .{ .position = .{ .lat = lat, .lon = lon } };
        },
        .same, .compass, .signed => {
            const n = jnum(raw) orelse return null;
            if (!std.math.isFinite(n)) return null;
            // More than one turn is a broken sensor, or degrees in the place of
            // radians. Put onto the compass, it would read as a good course.
            if (conv != .same and @abs(n) > 2.0 * std.math.pi + 0.001) return .none;
            return .{ .number = switch (conv) {
                .compass => compassDeg(n),
                .signed => signedDeg(n),
                else => n,
            } };
        },
    }
}

fn jstr(v: ?std.json.Value) ?[]const u8 {
    return switch (v orelse return null) {
        .string => |s| s,
        else => null,
    };
}

fn jnum(v: ?std.json.Value) ?f64 {
    return switch (v orelse return null) {
        .integer => |i| @floatFromInt(i),
        .float => |f| f,
        .number_string => |s| std.fmt.parseFloat(f64, s) catch null,
        else => null,
    };
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const fx = @import("fixtures.zig");
const t = std.testing;

const Harness = struct {
    arena: std.heap.ArenaAllocator,
    counts: Counts = .{},
    self_id: []const u8 = "",

    fn init() Harness {
        return .{ .arena = std.heap.ArenaAllocator.init(t.allocator) };
    }

    fn deinit(self: *Harness) void {
        self.arena.deinit();
    }

    fn read(self: *Harness, text: []const u8) Outcome {
        return parse(self.arena.allocator(), text, self.self_id, &self.counts);
    }
};

fn find(u: Updates, path: Path) ?Value {
    for (u.slice()) |x| {
        if (x.path == path) return x.value;
    }
    return null;
}

fn expectNumber(u: Updates, path: Path, expected: f64, eps: f64) !void {
    const v = find(u, path) orelse return error.PathMissing;
    try t.expect(v == .number);
    try t.expectApproxEqAbs(expected, v.number, eps);
}

test "path text matches the host's vocabulary" {
    try t.expectEqualStrings("navigation.position", Path.position.text());
    try t.expectEqualStrings("navigation.headingTrue", Path.heading_true.text());
    try t.expectEqualStrings("navigation.headingMagnetic", Path.heading_mag.text());
    try t.expectEqualStrings("navigation.magneticVariation", Path.variation.text());
    try t.expectEqualStrings("navigation.courseOverGroundTrue", Path.cog_true.text());
    try t.expectEqualStrings("navigation.speedOverGround", Path.sog.text());
    try t.expectEqualStrings("environment.depth.belowTransducer", Path.depth.text());
    try t.expectEqualStrings("environment.wind.speedApparent", Path.wind_speed_apparent.text());
    try t.expectEqualStrings("environment.wind.angleApparent", Path.wind_angle_apparent.text());
    try t.expectEqualStrings("environment.wind.directionTrue", Path.wind_direction_true.text());
    try t.expectEqualStrings("environment.wind.speedTrue", Path.wind_speed_true.text());
}

test "the spec's own delta becomes an AIS target, and its name comes from the empty path" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.spec_data_model);
    try t.expect(out == .target);
    const g = out.target;
    try t.expectEqual(fx.spec_data_model_expect.mmsi, g.mmsi);
    // Speed over ground is metres per second on both sides. An AIS wire
    // format would need a conversion here and Signal K does not.
    try t.expectApproxEqAbs(fx.spec_data_model_expect.sog_mps, g.sog.?, 1e-12);
    // Course over ground is radians in Signal K and degrees in the host.
    try t.expectApproxEqAbs(fx.spec_data_model_expect.cog_deg, g.cog.?, 1e-12);
    try t.expectEqualStrings(fx.spec_data_model_expect.name, g.name.?);
    try t.expect(g.lat == null);
    try t.expectEqual(fx.spec_data_model_expect.unmapped, h.counts.unmapped);
    try t.expectEqual(@as(u64, 1), h.counts.used);
}

test "the same delta is own ship once the hello has named that MMSI" {
    var h = Harness.init();
    defer h.deinit();
    // A server whose own vessel has an MMSI sends own ship under it. Without
    // the hello the plugin would draw its own boat again as an AIS target.
    h.self_id = fx.spec_data_model_identity;
    const out = h.read(fx.spec_data_model);
    try t.expect(out == .own);
    try expectNumber(out.own, .sog, fx.spec_data_model_expect.sog_mps, 1e-12);
    try expectNumber(out.own, .cog_true, fx.spec_data_model_expect.cog_deg, 1e-12);
}

test "two sources for one path in one delta stay two values" {
    var h = Harness.init();
    defer h.deinit();
    h.self_id = fx.spec_multiple_values_identity;
    const out = h.read(fx.spec_multiple_values);
    try t.expect(out == .own);
    const got = out.own.slice();
    try t.expectEqual(@as(usize, 2), got.len);
    try t.expect(got[0].source != got[1].source);
    try t.expectApproxEqAbs(fx.spec_multiple_values_expect_cog_deg, got[1].value.number, 1e-12);
}

test "the object source and the name $source are the same instrument" {
    var h = Harness.init();
    defer h.deinit();
    const a = h.read("{\"updates\":[{\"$source\":\"n2k.17\",\"values\":[{\"path\":\"navigation.speedOverGround\",\"value\":1}]}]}").own.slice()[0];
    const b = h.read("{\"updates\":[{\"source\":{\"label\":\"n2k\",\"src\":\"17\"},\"values\":[{\"path\":\"navigation.speedOverGround\",\"value\":1}]}]}").own.slice()[0];
    const c = h.read("{\"updates\":[{\"values\":[{\"path\":\"navigation.speedOverGround\",\"value\":1}]}]}").own.slice()[0];
    try t.expectEqual(a.source, b.source);
    try t.expect(c.source != a.source);
}

test "a vessel named by UUID has no MMSI and is counted" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.spec_multiple_values) == .ignored);
    try t.expectEqual(@as(u64, 1), h.counts.no_mmsi);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "the context may be the last key, and a target with nothing mapped is not upserted" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.spec_sources) == .ignored);
    // The context was read: the rate of turn was counted as unmapped, which
    // only happens after the MMSI came out of the context.
    try t.expectEqual(@as(u64, 1), h.counts.unmapped);
    try t.expectEqual(@as(u64, 0), h.counts.no_mmsi);
    try t.expectEqual(@as(u64, 0), h.counts.used);
}

test "an object value and a null value outside the vocabulary are counted, not misread" {
    var h = Harness.init();
    defer h.deinit();
    h.self_id = fx.spec_multiple_values_identity;
    try t.expect(h.read(fx.spec_notifications) == .ignored);
    try t.expectEqual(@as(u64, 2), h.counts.unmapped);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "the hello names own ship" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.hello);
    try t.expect(out == .hello);
    try t.expectEqualStrings(fx.hello_expect_self, out.hello.self_id);
    // 2018-06-21T15:09:16.704Z.
    try t.expectEqual(@as(?i64, 1529593756704), out.hello.at_ms);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "a hello with no self is legal and leaves own ship unnamed" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.hello_minimal);
    try t.expect(out == .hello);
    try t.expectEqual(@as(usize, 0), out.hello.self_id.len);
    try t.expect(out.hello.at_ms == null);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "a position keeps its degrees and takes the host's field names" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.position_delta);
    try t.expect(out == .own);
    const v = find(out.own, .position) orelse return error.PathMissing;
    try t.expect(v == .position);
    try t.expectApproxEqAbs(fx.position_expect.lat, v.position.lat, 1e-12);
    try t.expectApproxEqAbs(fx.position_expect.lon, v.position.lon, 1e-12);
}

test "an angle arrives in radians and publishes in degrees" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.heading_delta);
    try t.expect(out == .own);
    // A plugin that passed the number through would put the boat on a
    // heading of 1.57 degrees.
    try expectNumber(out.own, .heading_true, 90.0, 1e-12);
}

test "a magnetic heading and a variation arrive as themselves, west negative" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.magnetic_delta);
    try t.expect(out == .own);
    try t.expectEqual(@as(usize, 2), out.own.slice().len);
    try expectNumber(out.own, .heading_mag, 90.0, 1e-9);
    try expectNumber(out.own, .variation, -10.0, 1e-9);
}

test "an angle of more than one turn is no value" {
    var h = Harness.init();
    defer h.deinit();
    // Degrees in the place of radians, or a broken sensor. A full turn is right.
    const out = h.read("{\"updates\":[{\"values\":[{\"path\":\"navigation.headingMagnetic\",\"value\":90},{\"path\":\"navigation.courseOverGroundTrue\",\"value\":6.2832}]}]}");
    try t.expect(out == .own);
    try t.expect(find(out.own, .heading_mag).? == .none);
    try expectNumber(out.own, .cog_true, 0.0, 0.01);
}

test "the server says the MMSI of the boat under the empty path" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read("{\"updates\":[{\"values\":[{\"path\":\"\",\"value\":{\"mmsi\":\"899000808\"}}]}]}");
    try t.expect(out == .own);
    try t.expectEqual(@as(?u32, 899000808), out.own.mmsi);
    // A name alone is no value of ours, and half a number is no MMSI.
    try t.expect(h.read("{\"updates\":[{\"values\":[{\"path\":\"\",\"value\":{\"name\":\"COPPER KETTLE\"}}]}]}") == .ignored);
    try t.expect(h.read("{\"updates\":[{\"values\":[{\"path\":\"\",\"value\":{\"mmsi\":\"8990\"}}]}]}") == .ignored);
}

test "a compass direction wraps into 0..360 and never reads negative" {
    try t.expectApproxEqAbs(@as(f64, 0.0), compassDeg(0.0), 1e-12);
    try t.expectApproxEqAbs(@as(f64, 180.0), compassDeg(std.math.pi), 1e-12);
    try t.expectApproxEqAbs(@as(f64, 270.0), compassDeg(-std.math.pi / 2.0), 1e-9);
    try t.expectApproxEqAbs(@as(f64, 10.0), compassDeg(std.math.degreesToRadians(370.0)), 1e-9);
    try t.expectApproxEqAbs(@as(f64, 0.0), compassDeg(2.0 * std.math.pi), 1e-9);
}

test "an angle off the bow keeps its sign, positive to starboard" {
    try t.expectApproxEqAbs(@as(f64, 45.0), signedDeg(std.math.pi / 4.0), 1e-9);
    try t.expectApproxEqAbs(@as(f64, -45.0), signedDeg(-std.math.pi / 4.0), 1e-9);
    try t.expectApproxEqAbs(@as(f64, 180.0), signedDeg(std.math.pi), 1e-9);
    // 315 degrees off the bow is 45 degrees to port.
    try t.expectApproxEqAbs(@as(f64, -45.0), signedDeg(std.math.degreesToRadians(315.0)), 1e-9);
}

test "wind crosses as four values and two of them convert" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.wind_delta);
    try t.expect(out == .own);
    try t.expectEqual(@as(usize, 4), out.own.slice().len);
    try expectNumber(out.own, .wind_speed_true, fx.wind_expect_true_speed_mps, 1e-12);
    try expectNumber(out.own, .wind_speed_apparent, fx.wind_expect_speed_mps, 1e-12);
    try expectNumber(out.own, .wind_angle_apparent, fx.wind_expect_angle_deg, 1e-12);
    try expectNumber(out.own, .wind_direction_true, fx.wind_expect_direction_deg, 1e-12);
}

test "own ship is the empty context and the literal vessels.self" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.no_context_delta) == .own);
    try t.expect(h.read(fx.null_delta) == .own);
    try t.expect(isSelf("", ""));
    try t.expect(isSelf("vessels.self", ""));
    try t.expect(isSelf("self", ""));
    // The hello's identity matches with or without the branch prefix, which
    // the spec's own samples write both ways.
    try t.expect(isSelf("vessels.urn:mrn:signalk:uuid:abc", "urn:mrn:signalk:uuid:abc"));
    try t.expect(isSelf("urn:mrn:signalk:uuid:abc", "vessels.urn:mrn:signalk:uuid:abc"));
    try t.expect(!isSelf("vessels.urn:mrn:imo:mmsi:899000606", "urn:mrn:signalk:uuid:abc"));
}

test "an explicit null is a value the source no longer has" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.null_delta);
    try t.expect(out == .own);
    const v = find(out.own, .depth) orelse return error.PathMissing;
    try t.expect(v == .none);
}

test "a vessel with a course or a speed of null has none now" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read("{\"context\":\"vessels.urn:mrn:imo:mmsi:899000404\",\"updates\":[{\"values\":[{\"path\":\"navigation.courseOverGroundTrue\",\"value\":null},{\"path\":\"navigation.speedOverGround\",\"value\":null}]}]}");
    try t.expect(out == .target);
    try t.expect(out.target.no_sog and out.target.no_cog and !out.target.no_heading);
}

test "a path outside the vocabulary is ignored quietly and counted" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.mixed_delta);
    // The one mapped path in the document still publishes.
    try t.expect(out == .own);
    try t.expectEqual(@as(usize, 1), out.own.slice().len);
    try expectNumber(out.own, .sog, fx.mixed_expect_sog_mps, 1e-12);
    try t.expectEqual(@as(u64, fx.mixed_expect_unmapped), h.counts.unmapped);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "a delta with nothing this plugin maps yields nothing at all" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.only_unmapped_delta) == .ignored);
    try t.expectEqual(@as(u64, 2), h.counts.unmapped);
    try t.expectEqual(@as(u64, 0), h.counts.used);
}

test "a vessel name arrives as its own path too" {
    var h = Harness.init();
    defer h.deinit();
    const out = h.read(fx.name_path_delta);
    try t.expect(out == .target);
    try t.expectEqual(@as(u32, 899000505), out.target.mmsi);
    try t.expectEqualStrings("COPPER KETTLE", out.target.name.?);
    try t.expectApproxEqAbs(@as(f64, 4.1), out.target.sog.?, 1e-12);
}

test "a context that is not a vessel is ignored and is not a fault" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.aton_context_delta) == .ignored);
    try t.expectEqual(@as(u64, 0), h.counts.no_mmsi);
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

test "a value of the wrong shape is dropped, not guessed at" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read(fx.bad_position_delta) == .ignored);
    try t.expect(h.read(fx.out_of_range_position_delta) == .ignored);
    try t.expectEqual(@as(u64, 0), h.counts.used);
}

test "a malformed document is counted, not published" {
    var h = Harness.init();
    defer h.deinit();
    try t.expect(h.read("not json") == .ignored);
    try t.expect(h.read("[1,2,3]") == .ignored);
    try t.expect(h.read("{\"updates\":\"nope\"}") == .ignored);
    try t.expect(h.read("{}") == .ignored);
    try t.expectEqual(@as(u64, 4), h.counts.unreadable);
}

test "an MMSI comes out of the context URN" {
    try t.expectEqual(@as(u32, 899000505), mmsiOf("vessels.urn:mrn:imo:mmsi:899000505").?);
    try t.expectEqual(@as(u32, 899000909), mmsiOf("urn:mrn:imo:mmsi:899000909").?);
    // A UUID identity holds no MMSI.
    try t.expect(mmsiOf("vessels.urn:mrn:signalk:uuid:705f5f1a-efaf-44aa-9cb8-a0fd6305567c") == null);
    // Neither does a truncated URN, a non-digit, or a count of digits that is
    // not nine.
    try t.expect(mmsiOf("vessels.urn:mrn:imo:mmsi:") == null);
    try t.expect(mmsiOf("vessels.urn:mrn:imo:mmsi:89900050x") == null);
    try t.expect(mmsiOf("vessels.urn:mrn:imo:mmsi:8990005050") == null);
    try t.expect(mmsiOf("vessels.urn:mrn:imo:mmsi:89900050") == null);
    try t.expect(mmsiOf("vessels.urn:mrn:imo:mmsi:089900050") == null);
    // The bare-number context of the spec's legacy sample files.
    try t.expect(mmsiOf("vessels.899000505") == null);
}

test "a time is read to the millisecond, and any other shape is no time" {
    try t.expectEqual(@as(?i64, 0), isoMs("1970-01-01T00:00:00Z"));
    try t.expectEqual(@as(?i64, 1785888000000), isoMs("2026-08-05T00:00:00.000Z"));
    try t.expectEqual(@as(?i64, 951782400500), isoMs("2000-02-29T00:00:00.5Z"));
    // The reference server writes five digits for a GPS time.
    try t.expectEqual(@as(?i64, 1408129406650), isoMs("2014-08-15T19:03:26.65000Z"));
    for ([_][]const u8{ "", "Z", "2026-08-05", "2026-08-05T00:00:00+02:00", "2026-08-05T00:00:00.Z", "2026-13-05T00:00:00Z", "2026-08-05 00:00:00.0Z" }) |s|
        try t.expectEqual(@as(?i64, null), isoMs(s));
}

test "a value from the server's memory has its true age, and a live one has none" {
    const open: i64 = 1_000_000_000;
    // The sounder died 22 s before the stream opened, and the value came at once.
    try t.expectEqual(@as(i64, 22_050), cachedAgeMs(open, open - 22_000, 50));
    // Live: newer than the hello, or as old as two clocks may differ.
    try t.expectEqual(@as(i64, 0), cachedAgeMs(open, open + 300, 400));
    try t.expectEqual(@as(i64, 0), cachedAgeMs(open, open - clock_slack_ms, 400));
    // The server's clock is five minutes behind the GPS, or before it.
    try t.expectEqual(@as(i64, 299_950), cachedAgeMs(open, open + 300_000, 50));
    try t.expectEqual(@as(i64, 300_050), cachedAgeMs(open, open - 300_000, 50));
    // A server without a clock in its hello, or a value without a time.
    try t.expectEqual(@as(i64, 0), cachedAgeMs(null, open - 22_000, 50));
    try t.expectEqual(@as(i64, 0), cachedAgeMs(open, null, 50));
    // A log from 2014 is old for ever, and it counts after the first seconds.
    try t.expect(cachedAgeMs(open, 0, bootstrap_ms) > 0);
    try t.expectEqual(@as(i64, 0), cachedAgeMs(open, 0, bootstrap_ms + 1));
}

test "the values the reference server has kept carry the time of the instrument" {
    var h = Harness.init();
    defer h.deinit();
    const hello = h.read(fx.server_hello);
    try t.expect(hello == .hello);
    h.self_id = hello.hello.self_id;

    const depth = h.read(fx.server_cached_depth);
    try t.expect(depth == .own);
    try expectNumber(depth.own, .depth, 3.4, 1e-12);
    const age = cachedAgeMs(hello.hello.at_ms, depth.own.slice()[0].at_ms, 0);
    try t.expectEqual(fx.server_cached_age_ms, age);

    // A target ages by its position, also when a younger value comes after it.
    const ship = h.read(fx.server_cached_target);
    try t.expect(ship == .target);
    try t.expectEqual(fx.server_cached_age_ms, cachedAgeMs(hello.hello.at_ms, ship.target.at_ms, 0));
}

test "every fixture in the file reads without a fault" {
    var h = Harness.init();
    defer h.deinit();
    for (fx.all) |doc| {
        _ = h.read(doc);
    }
    try t.expectEqual(@as(u64, 0), h.counts.unreadable);
}

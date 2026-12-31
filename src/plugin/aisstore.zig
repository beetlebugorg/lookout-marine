//! The AIS target store: MMSI-keyed, upserted, aged and evicted.
//!
//! A target arrives in pieces — a position report every few seconds, a static
//! report with the name every few minutes — so an update merges: fields the
//! caller leaves null keep the value they had. Each target carries the time of
//! its last position: a triangle which stopped updating is the dangerous case,
//! so consumers get the age and present staleness before the target is
//! dropped.
//!
//! Provenance is per target, not per field: a target belongs to the source that
//! last updated it, and `clearSource` drops the targets that source owns. That
//! keeps disable-clears working with one MMSI reachable from two receivers.
//!
//! No wall clock is read here — `ts_ms` and `now_ms` come from the caller, so
//! the host, the replay harness and the tests agree.
//!
//! Locking: one mutex around the whole store, taken by the host's publish and
//! fanout threads. The render thread reads a snapshot, never the live map.

const std = @import("std");

const setclock = @import("setclock.zig");
const store = @import("store.zig");

pub const SourceId = store.SourceId;
const Lock = store.Lock;

/// The longest name the wire format carries: a vessel's static report has 20
/// characters, and an aid to navigation may add a 14-character extension.
pub const max_name = 34;

/// Distinct MMSIs held at once. The busiest harbours run a few thousand live
/// targets; without a cap a publisher inventing MMSIs grows the set forever,
/// and the memory budgets never see host-side growth.
pub const max_targets = 4096;

/// A target not heard from for this long is gone. 600 s is well past the
/// slowest class A static report, so it only fires when the target really has
/// left range or switched off.
pub const default_evict_ms: i64 = 600_000;

/// An aid to navigation transmits about every three minutes, so the vessel
/// limit would drop one that is still on station and still talking. Thirty
/// minutes is ten missed reports.
pub const default_aton_evict_ms: i64 = 1_800_000;

/// So long a speed, a course, or a heading counts for reports of the place that come
/// without it. One report can lack it, and a server can send it on its own. After that
/// it says nothing about the vessel now, and an old one can hide a collision.
pub const motion_ms: i64 = 60_000;

/// One target. The name lives inline so a snapshot is a plain copy with no
/// pointers back into the store.
pub const Target = struct {
    mmsi: u32,
    lat: ?f64 = null,
    lon: ?f64 = null,
    /// Speed over ground, METRES PER SECOND. The AIS wire format reports
    /// knots; converting is the parsing plugin's job, so everything above this
    /// store — navigation.speedOverGround, the CPA math, the overlay — reads
    /// one unit and never has to ask which.
    sog: ?f64 = null,
    /// Course over ground, degrees true in [0,360).
    cog: ?f64 = null,
    /// True heading, degrees in [0,360).
    heading: ?f64 = null,
    name_buf: [max_name]u8 = @splat(0),
    name_len: u8 = 0,
    /// True once the target has reported as an aid to navigation. An AtoN ages
    /// on its own clock and gets no CPA: it is not going anywhere.
    aton: bool = false,
    /// The navaid type, 0..31, as type 21 carries it.
    aton_type: ?u8 = null,
    /// True for an aid with nothing in the water: a station broadcasts it.
    virtual_aton: bool = false,
    /// True when the aid reports itself off its charted position. Null when it
    /// has never said either way.
    off_position: ?bool = null,
    /// True while a beacon of distress says that somebody only tests it. Null when
    /// it has not said.
    under_test: ?bool = null,
    /// When this target was last heard to say where it is, as the caller stamped
    /// it. Until it has a position, when it was last heard at all.
    ts_ms: i64 = 0,
    /// When the speed, the course, and the heading last came
    sog_ms: i64 = 0,
    cog_ms: i64 = 0,
    heading_ms: i64 = 0,
    /// The count of the reports when that one came, as many have the same time.
    heard: u64 = 0,
    /// It was heard after the last `evict`.
    just_came: bool = true,
    track: Track = .{},
    /// The source that last updated it.
    source: SourceId = 0,

    pub fn name(self: *const Target) ?[]const u8 {
        return if (self.name_len == 0) null else self.name_buf[0..self.name_len];
    }

    pub fn ageMs(self: Target, now_ms: i64) i64 {
        return now_ms - self.ts_ms;
    }

    /// True when the target has both halves of a position, which is what the
    /// overlay needs before it can draw anything.
    pub fn hasPosition(self: Target) bool {
        return self.lat != null and self.lon != null;
    }
};

/// The speed of a ship that sends none, from its places of the last 80 seconds
const Track = struct {
    measures: bool = false,
    /// The oldest one first
    places: [12]Place = undefined,
    n: usize = 0,

    const Place = struct { lat: f64, lon: f64, ts_ms: i64 };
    const apart_ms = 8_000;
    const short_ms = 30_000;
    const long_ms = 80_000;
    /// The error of a GPS makes no speed. A ship that came less far in 80 seconds is
    /// slower than half a knot, and the alarm counts that as one that stands.
    const far_m = 20.0;
    /// AIS can send no more than 102.2 knots. Faster is a place that jumped.
    const fastest_mps = 53.0;

    /// The ship was at LAT, LON. Its speed, when it is measured, and `before` is the one
    /// until now. The nearest place in time that is far enough away counts, so that the
    /// time in which a ship stood makes it no slower when it goes.
    fn at(tr: *Track, lat: f64, lon: f64, ts_ms: i64, before: f64) ?f64 {
        if (tr.n > 0 and ts_ms < tr.places[tr.n - 1].ts_ms) tr.n = 0;
        defer tr.add(.{ .lat = lat, .lon = lon, .ts_ms = ts_ms });
        if (!tr.measures) return null;
        var looked: f64 = 0;
        var k = tr.n;
        while (k > 0 and looked < long_ms / 1000) {
            k -= 1;
            const f = tr.places[k];
            if (ts_ms - f.ts_ms < short_ms) continue;
            looked = @as(f64, @floatFromInt(ts_ms - f.ts_ms)) / 1000;
            const east = (@mod(lon - f.lon + 180, 360) - 180) * @cos(std.math.degreesToRadians(lat));
            const m = std.math.hypot(east, lat - f.lat) * 111_195.0;
            if (m < far_m) continue;
            if (m / looked <= fastest_mps) return m / looked;
            tr.n = 0;
            return null;
        }
        if (looked == 0) return null;
        // With less time to look at, all we know is that it was no faster than that.
        return if (looked < long_ms / 1000) @min(before, far_m / looked) else 0;
    }

    fn add(tr: *Track, p: Place) void {
        if (tr.n > 0 and p.ts_ms - tr.places[tr.n - 1].ts_ms < apart_ms) return;
        if (tr.n == tr.places.len) {
            std.mem.copyForwards(Place, tr.places[0 .. tr.n - 1], tr.places[1..]);
            tr.n -= 1;
        }
        tr.places[tr.n] = p;
        tr.n += 1;
    }
};

/// One `ais_upsert` entry. Null fields are absent, not zero: they leave the
/// stored value alone.
pub const Update = struct {
    mmsi: u32,
    lat: ?f64 = null,
    lon: ?f64 = null,
    sog: ?f64 = null,
    cog: ?f64 = null,
    heading: ?f64 = null,
    /// The report says that the vessel sends no speed, no course, or no heading now. That
    /// is not a report that leaves it out: an old one would steer the closest approach.
    /// Without a speed the ship would count as one that stands, so the store measures it
    /// from the places that the ship sends (`Track`).
    no_sog: bool = false,
    no_cog: bool = false,
    no_heading: bool = false,
    name: ?[]const u8 = null,
    /// Set true by a type 21 report. Never set back to false: a target that
    /// has once identified as an aid to navigation stays one.
    aton: ?bool = null,
    aton_type: ?u8 = null,
    virtual_aton: ?bool = null,
    off_position: ?bool = null,
    /// True while a beacon of distress says that somebody only tests it. Null when
    /// it has not said.
    under_test: ?bool = null,
    ts_ms: i64,
    /// The caller's clock now, or null when it has none. With it, a report that
    /// is older than the place in the store does not move the target.
    now_ms: ?i64 = null,
};

pub const Error = error{
    /// MMSI 0 is the wire's "no identity"; it cannot key a target.
    InvalidMmsi,
    /// Half a position, an out-of-range one, or a non-finite number.
    InvalidPosition,
    InvalidNumber,
    /// max_targets distinct MMSIs are held, and each one was heard after this new
    /// one or is a beacon of distress. Known targets keep updating.
    TargetSetFull,
};

pub const AisStore = struct {
    alloc: std.mem.Allocator,
    mu: Lock = .{},
    targets: std.AutoHashMapUnmanaged(u32, Target) = .empty,
    evict_after_ms: i64 = default_evict_ms,
    aton_evict_after_ms: i64 = default_aton_evict_ms,
    seq_no: u64 = 0,

    pub fn init(alloc: std.mem.Allocator) AisStore {
        return .{ .alloc = alloc };
    }

    pub fn deinit(self: *AisStore) void {
        self.targets.deinit(self.alloc);
        self.* = undefined;
    }

    /// The target that gives its place to the new one of `u` in a full set: the one
    /// that nobody heard for the longest time. A ship at rest sends each three minutes,
    /// and one that moves each few seconds, so a ship that comes stays. A beacon of
    /// distress gives its place only to another one, when there is nothing else, and the
    /// alarm of the old one came already. Null when `u` is older than all of them.
    fn oldestLocked(self: *AisStore, u: Update) ?u32 {
        var oldest: ?*const Target = null;
        var it = self.targets.valueIterator();
        while (it.next()) |tgt| {
            const o = oldest orelse {
                oldest = tgt;
                continue;
            };
            const a = .{ @intFromBool(isDistress(tgt.mmsi)), tgt.ts_ms, tgt.heard };
            const b = .{ @intFromBool(isDistress(o.mmsi)), o.ts_ms, o.heard };
            const before = inline for (a, b) |x, y| {
                if (x != y) break x < y;
            } else false;
            if (before) oldest = tgt;
        }
        const o = oldest.?;
        if (isDistress(u.mmsi)) return o.mmsi;
        return if (!isDistress(o.mmsi) and u.ts_ms >= o.ts_ms) o.mmsi else null;
    }

    /// Merge one update into the target set and stamp it with `source_id`. The age
    /// of a target is the age of its position, as a mariner steers by the place on
    /// the chart. So a report with only a name does not refresh the timestamp.
    ///
    /// A boat can hear a ship two times: over its own receiver, and from a server
    /// that sends the last place it knows when Lookout connects. That place can be
    /// an hour old. It must not take a ship from where its own receiver sees it.
    pub fn upsert(self: *AisStore, u: Update, source_id: SourceId) !void {
        if (u.mmsi == 0) return Error.InvalidMmsi;
        if ((u.lat == null) != (u.lon == null)) return Error.InvalidPosition;
        if (u.lat) |lat| {
            const lon = u.lon.?;
            if (!std.math.isFinite(lat) or !std.math.isFinite(lon)) return Error.InvalidPosition;
            if (@abs(lat) > 90 or @abs(lon) > 180) return Error.InvalidPosition;
        }
        inline for (.{ u.sog, u.cog, u.heading }) |maybe| {
            if (maybe) |v| if (!std.math.isFinite(v)) return Error.InvalidNumber;
        }

        self.mu.lock();
        defer self.mu.unlock();

        if (self.targets.count() >= max_targets and !self.targets.contains(u.mmsi)) {
            _ = self.targets.remove(self.oldestLocked(u) orelse return Error.TargetSetFull);
        }
        const gop = try self.targets.getOrPut(self.alloc, u.mmsi);
        if (!gop.found_existing) gop.value_ptr.* = .{ .mmsi = u.mmsi };
        const tgt = gop.value_ptr;

        // The test of a beacon and a real call have the same number, and each has its own
        // place. A test takes nothing from a real call, which goes when nobody hears it
        // for long. A real call begins anew, so it does not get the place of the test.
        if (u.under_test) |trial| if (tgt.under_test) |was| if (trial != was) {
            if (trial) return;
            tgt.* = .{ .mmsi = u.mmsi };
        };

        // A stored time in the future says that somebody set the clock back.
        // Then each new report looks older, and the ships would stand still.
        const old = if (u.now_ms) |now| tgt.hasPosition() and u.ts_ms < tgt.ts_ms and tgt.ts_ms <= now else false;
        if (!old) {
            if (u.lat) |v| tgt.lat = v;
            if (u.lon) |v| tgt.lon = v;
            if (u.sog) |v| tgt.sog = v;
            // Angles are canonical in [0,360) so consumers never rotate a symbol
            // by a negative or a wrapped bearing.
            if (u.cog) |v| tgt.cog = wrap360(v) else if (u.no_cog) tgt.cog = null;
            if (u.heading) |v| tgt.heading = wrap360(v) else if (u.no_heading) tgt.heading = null;
            inline for (.{ "sog", "cog", "heading" }) |field| {
                const came = &@field(tgt, field ++ "_ms");
                // A clock that somebody set back makes no old value fresh.
                came.* = if (@field(u, field) != null) u.ts_ms else @min(came.*, u.ts_ms);
            }
            const place = u.lat != null;
            if (place and u.ts_ms - tgt.cog_ms > motion_ms) tgt.cog = null;
            if (place and u.ts_ms - tgt.heading_ms > motion_ms) tgt.heading = null;
            if (u.sog != null) {
                tgt.track.measures = false;
            } else if (u.no_sog or (place and u.ts_ms - tgt.sog_ms > motion_ms)) tgt.track.measures = true;
            if (u.off_position) |v| tgt.off_position = v;
            if (u.under_test) |v| tgt.under_test = v;
            // A name says nothing about the place, so it makes no old place fresh.
            if (u.lat != null and !tgt.aton) if (tgt.track.at(u.lat.?, u.lon.?, u.ts_ms, tgt.sog orelse 0)) |v| {
                tgt.sog = v;
            };
            if (u.lat != null or !tgt.hasPosition()) {
                tgt.ts_ms = u.ts_ms;
                tgt.heard = self.seq_no;
                tgt.just_came = true;
            }
            tgt.source = source_id;
        }
        if (u.name) |n| {
            const trimmed = std.mem.trim(u8, n, " ");
            const len = @min(trimmed.len, max_name);
            @memcpy(tgt.name_buf[0..len], trimmed[0..len]);
            tgt.name_len = @intCast(len);
        }
        // An aid to navigation reports its nature every time; a position
        // report from the same MMSI must not take it away again.
        if (u.aton) |v| {
            if (v) tgt.aton = true;
        }
        if (u.aton_type) |v| tgt.aton_type = v;
        if (u.virtual_aton) |v| tgt.virtual_aton = v;
        self.seq_no +%= 1;
    }

    /// A copy of one target, or null when the MMSI is unknown.
    pub fn get(self: *AisStore, mmsi: u32) ?Target {
        self.mu.lock();
        defer self.mu.unlock();
        return self.targets.get(mmsi);
    }

    pub fn count(self: *AisStore) usize {
        self.mu.lock();
        defer self.mu.unlock();
        return self.targets.count();
    }

    /// A change counter. The AIS_CHANGED fanout is capped at 2 Hz, so the host
    /// compares this against the value it last sent and skips the snapshot when
    /// nothing moved.
    pub fn seq(self: *AisStore) u64 {
        self.mu.lock();
        defer self.mu.unlock();
        return self.seq_no;
    }

    /// Every target, copied, sorted by MMSI. Sorted because a hash map iterates
    /// in an order that shifts with insertions, and both the AIS_CHANGED
    /// payload and the harness's golden output have to be reproducible. The
    /// caller frees the slice with the allocator it passed.
    pub fn snapshot(self: *AisStore, alloc: std.mem.Allocator) ![]Target {
        self.mu.lock();
        defer self.mu.unlock();

        const out = try alloc.alloc(Target, self.targets.count());
        errdefer alloc.free(out);
        var i: usize = 0;
        var it = self.targets.valueIterator();
        while (it.next()) |v| : (i += 1) out[i] = v.*;
        std.mem.sort(Target, out, {}, byMmsi);
        return out;
    }

    /// Drop targets older than the limit for their kind — `evict_after_ms` for
    /// a vessel, `aton_evict_after_ms` for an aid to navigation. Returns how
    /// many went. Age is measured strictly, so a target exactly at the limit
    /// survives one more tick. The host calls this on its fanout tick.
    pub fn evict(self: *AisStore, now_ms: i64) !usize {
        return self.removeWhere(.{ .older_than = now_ms });
    }

    /// Somebody set the clock `by_ms` further, and it says `now_ms`. Each age stays, so
    /// no ship goes from the chart for it, and no old one stays there.
    pub fn clockSet(self: *AisStore, by_ms: i64, now_ms: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        var it = self.targets.valueIterator();
        while (it.next()) |tgt| {
            inline for (.{ "ts_ms", "sog_ms", "cog_ms", "heading_ms" }) |field| {
                const at = &@field(tgt, field);
                at.* = setclock.moved(at.*, by_ms, now_ms, tgt.just_came);
            }
            tgt.track.n = 0;
        }
    }

    /// Drop every target the source owns — the target set half of "disable
    /// clears". A target whose last update came from another source stays, so
    /// two receivers seeing the same MMSI do not blank each other out.
    pub fn clearSource(self: *AisStore, source_id: SourceId) !usize {
        return self.removeWhere(.{ .source = source_id });
    }

    const Predicate = union(enum) { older_than: i64, source: SourceId };

    /// Collect first, then remove: modifying a hash map while iterating it is
    /// not defined, and the target set is tens of entries, not thousands.
    fn removeWhere(self: *AisStore, pred: Predicate) !usize {
        self.mu.lock();
        defer self.mu.unlock();

        var doomed: std.ArrayList(u32) = .empty;
        defer doomed.deinit(self.alloc);
        var it = self.targets.iterator();
        while (it.next()) |e| {
            if (pred == .older_than) e.value_ptr.just_came = false;
            const hit = switch (pred) {
                .older_than => |now_ms| e.value_ptr.ageMs(now_ms) >
                    if (e.value_ptr.aton) self.aton_evict_after_ms else self.evict_after_ms,
                .source => |sid| e.value_ptr.source == sid,
            };
            if (hit) try doomed.append(self.alloc, e.key_ptr.*);
        }
        for (doomed.items) |mmsi| _ = self.targets.remove(mmsi);
        if (doomed.items.len > 0) self.seq_no +%= 1;
        return doomed.items.len;
    }
};

fn byMmsi(_: void, a: Target, b: Target) bool {
    return a.mmsi < b.mmsi;
}

/// True for a beacon that somebody in distress switched on: a survival craft
/// (970), a person in the water (972), or an EPIRB (974). ITU-R M.585.
pub fn isDistress(mmsi: u32) bool {
    return switch (mmsi / 1_000_000) {
        970, 972, 974 => true,
        else => false,
    };
}

/// Order TARGETS by what a boat at OWN must know first: a beacon of distress,
/// then the nearest. A target with no position comes last, and with no OWN the
/// order of the others stays.
///
/// A plugin keeps a fixed number of targets, so this decides which ones it has
/// in a busy harbor. By MMSI, the beacons and the aids to navigation were the
/// first ones to go.
pub fn mostImportantFirst(targets: []Target, own: ?struct { lat: f64, lon: f64 }) void {
    const By = struct {
        lat: f64,
        lon: f64,
        cos: f64,

        fn rank(by: @This(), tg: Target) f64 {
            if (isDistress(tg.mmsi)) return -1;
            const lat = tg.lat orelse return std.math.inf(f64);
            const lon = tg.lon orelse return std.math.inf(f64);
            const east = (@mod(lon - by.lon + 180, 360) - 180) * by.cos;
            const north = lat - by.lat;
            return east * east + north * north;
        }

        fn less(by: @This(), a: Target, b: Target) bool {
            return by.rank(a) < by.rank(b);
        }

        fn distress(_: void, a: Target, b: Target) bool {
            return isDistress(a.mmsi) and !isDistress(b.mmsi);
        }
    };
    const at = own orelse return std.mem.sort(Target, targets, {}, By.distress);
    std.mem.sort(Target, targets, By{ .lat = at.lat, .lon = at.lon, .cos = @cos(std.math.degreesToRadians(at.lat)) }, By.less);
}

test "a beacon of distress comes first, then the nearest target" {
    var list = [_]Target{
        .{ .mmsi = 899000101, .lat = 10, .lon = -179.0 },
        .{ .mmsi = 899000202 },
        .{ .mmsi = 899000303, .lat = 10, .lon = 179.95 },
        .{ .mmsi = 899000404, .lat = 10.2, .lon = -179.95 },
        .{ .mmsi = 972009999, .lat = 12, .lon = -179.9 },
    };
    mostImportantFirst(&list, null);
    try t.expectEqual(972009999, list[0].mmsi);
    try t.expectEqual(899000101, list[1].mmsi);
    // Own ship is just east of the 180th meridian, and 899000303 just west.
    mostImportantFirst(&list, .{ .lat = 10, .lon = -179.99 });
    for (list, [_]u32{ 972009999, 899000303, 899000404, 899000101, 899000202 }) |got, want|
        try t.expectEqual(want, got.mmsi);
}

fn wrap360(deg: f64) f64 {
    const m = @mod(deg, 360.0);
    return if (m < 0) m + 360.0 else m;
}

// -- tests -------------------------------------------------------------------

const t = std.testing;

test "an upsert merges fields and leaves the rest alone" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();

    // A position report, then a static report with only the name.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.47, .sog = 5.1, .cog = 210, .ts_ms = 1_000 }, 1);
    try s.upsert(.{ .mmsi = 899000404, .name = "TANGERINE OTTER", .ts_ms = 2_000 }, 1);

    const a = s.get(899000404).?;
    try t.expectEqualStrings("TANGERINE OTTER", a.name().?);
    try t.expectApproxEqAbs(@as(f64, 38.98), a.lat.?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 5.1), a.sog.?, 1e-9);
    // The name came later, and the position is as old as before.
    try t.expectEqual(@as(i64, 1_000), a.ts_ms);
    try t.expect(a.heading == null);

    // A later position report keeps the name.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.99, .lon = -76.46, .heading = 211, .ts_ms = 3_000 }, 1);
    const b = s.get(899000404).?;
    try t.expectEqualStrings("TANGERINE OTTER", b.name().?);
    try t.expectApproxEqAbs(@as(f64, 38.99), b.lat.?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 211), b.heading.?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 210), b.cog.?, 1e-9);
    try t.expectEqual(@as(usize, 1), s.count());
}

test "a ship that says that it has no course loses the old one" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.47, .sog = 5.1, .cog = 90, .heading = 91, .ts_ms = 1_000 }, 1);
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.46, .sog = 5.1, .heading = 270, .no_cog = true, .ts_ms = 2_000 }, 1);
    var a = s.get(899000404).?;
    try t.expectEqual(null, a.cog);
    try t.expectEqual(270, a.heading.?);
    // An older report does not take the course of a newer one away.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.45, .cog = 30, .ts_ms = 3_000, .now_ms = 4_000 }, 1);
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.44, .no_cog = true, .no_heading = true, .ts_ms = 2_500, .now_ms = 4_000 }, 1);
    a = s.get(899000404).?;
    try t.expectEqual(30, a.cog.?);
    try t.expectEqual(270, a.heading.?);
}

test "a ship that says that it has no speed gets the one of its places" {
    // From Iris: 10 knots in the first report, and then none, with 10 m in each 10 seconds.
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    var lon: f64 = 179.9999;
    var ms: i64 = 1_000;
    const step = 10.0 / (111_195.0 * @cos(std.math.degreesToRadians(39.0)));
    try s.upsert(.{ .mmsi = 899000404, .lat = 39, .lon = lon, .sog = 5.144, .cog = 90, .ts_ms = ms }, 1);
    for (0..9) |i| {
        lon += step;
        if (lon > 180) lon -= 360;
        ms += 10_000;
        try s.upsert(.{ .mmsi = 899000404, .lat = 39, .lon = lon, .no_sog = true, .cog = 90, .ts_ms = ms }, 1);
        // The old speed is all there is until the first measure.
        try t.expectApproxEqAbs(@as(f64, if (i < 2) 5.144 else 1.0), s.get(899000404).?.sog.?, 0.01);
    }
    // One place that jumps is no speed.
    try s.upsert(.{ .mmsi = 899000404, .lat = 40, .lon = lon, .no_sog = true, .ts_ms = ms + 40_000 }, 1);
    try t.expectApproxEqAbs(1.0, s.get(899000404).?.sog.?, 0.01);
    // The word of the ship counts first.
    try s.upsert(.{ .mmsi = 899000404, .lat = 39, .lon = lon, .sog = 3, .ts_ms = ms + 80_000 }, 1);
    try s.upsert(.{ .mmsi = 899000404, .lat = 39, .lon = lon, .ts_ms = ms + 120_000 }, 1);
    try t.expectEqual(3, s.get(899000404).?.sog.?);
}

test "a ship that never sent more than its place gets the speed of its places" {
    // From Paige, lookout-marine#150: straight to the south with 6 m/s.
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    for (0..8) |i| {
        const m = 2_000 - 60 * @as(f64, @floatFromInt(i));
        try s.upsert(.{ .mmsi = 899000404, .lat = 39 + m / 111_195.0, .lon = 1, .ts_ms = 1_000_000 + 10_000 * @as(i64, @intCast(i)) }, 1);
        if (i >= 3) try t.expectApproxEqAbs(6, s.get(899000404).?.sog.?, 0.05);
    }
}

test "a ship at anchor with no speed stands, whatever the error of its GPS" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    for (0..100) |i| {
        const off: f64 = if (i % 2 == 0) 0 else 15.0 / 111_195.0;
        try s.upsert(.{ .mmsi = 7, .lat = 39 + off, .lon = 1, .no_sog = true, .no_cog = true, .ts_ms = 10_000 * @as(i64, @intCast(i)) }, 1);
        try t.expectEqual(0, s.get(7).?.sog orelse 0);
    }
}

test "a slow ship with no speed keeps the one it makes" {
    // From Cole: half a meter each second, and a report each 10 seconds.
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1, .sog = 5, .ts_ms = 0 }, 1);
    for (1..60) |i| {
        const n: f64 = @floatFromInt(i);
        try s.upsert(.{ .mmsi = 7, .lat = 39 + n * 5 / 111_195.0, .lon = 1, .no_sog = true, .ts_ms = 10_000 * @as(i64, @intCast(i)) }, 1);
        if (i >= 5) try t.expectApproxEqAbs(0.5, s.get(7).?.sog.?, 0.01);
    }
}

test "a ship with no speed at 0.3 m/s is not one that stands" {
    // From Iris: 18 m in a minute.
    for ([_]i64{ 2, 5, 10, 30, 180 }) |every| {
        var s = AisStore.init(t.allocator);
        defer s.deinit();
        var at: i64 = 0;
        while (at < 1000) : (at += every) {
            const m = 0.3 * @as(f64, @floatFromInt(at));
            try s.upsert(.{ .mmsi = 7, .lat = 39 - m / 111_195.0, .lon = 1, .no_sog = true, .ts_ms = at * 1000 }, 1);
            if (at >= 90 and at >= every) try t.expectApproxEqAbs(0.3, s.get(7).?.sog.?, 0.01);
        }
    }
}

test "a ship with no speed that stood for ten minutes and then comes has its speed at once" {
    // From Iris: 3 m/s after the time at rest.
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    var m: f64 = 0;
    for (0..70) |i| {
        if (i > 60) m += 30;
        try s.upsert(.{ .mmsi = 7, .lat = 39 + m / 111_195.0, .lon = 1, .no_sog = true, .ts_ms = 10_000 * @as(i64, @intCast(i)) }, 1);
        const sog = s.get(7).?.sog orelse 0;
        if (i == 60) try t.expectEqual(0, sog);
        if (i == 61) try t.expectApproxEqAbs(1, sog, 0.01);
        if (i >= 63) try t.expectApproxEqAbs(3, sog, 0.01);
    }
}

test "a boat that swings slowly at its anchor stands" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    for (0..400) |i| {
        // 60 m from side to side, in twenty minutes.
        const off = 30 * @sin(@as(f64, @floatFromInt(i)) * std.math.tau / 120.0) / 111_195.0;
        try s.upsert(.{ .mmsi = 7, .lat = 39 + off, .lon = 1, .no_sog = true, .ts_ms = 10_000 * @as(i64, @intCast(i)) }, 1);
        try t.expectEqual(0, s.get(7).?.sog orelse 0);
    }
}

test "a fresh place does not keep an old speed, course, or heading" {
    // From Cole: a server that leaves them out, and says nothing of it.
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1.011, .sog = 5.1, .cog = 90, .heading = 91, .ts_ms = 0 }, 1);
    // Reports of the place alone keep them for a minute.
    var at: i64 = 10_000;
    while (at <= motion_ms) : (at += 10_000) try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1.011, .ts_ms = at }, 1);
    try t.expectEqual(5.1, s.get(7).?.sog.?);
    // One that comes on its own, as from a server, counts from then.
    try s.upsert(.{ .mmsi = 7, .cog = 95, .ts_ms = 65_000 }, 1);
    try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1.011, .ts_ms = 90_000 }, 1);
    const a = s.get(7).?;
    try t.expect(a.sog.? < 0.7);
    try t.expectEqual(95, a.cog.?);
    try t.expectEqual(null, a.heading);
}

test "somebody sets the clock, and a course goes at its time" {
    for ([_]i64{ -3 * 3_600_000, 3 * 3_600_000 }) |by| {
        var s = AisStore.init(t.allocator);
        defer s.deinit();
        try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1, .cog = 5, .ts_ms = 0, .now_ms = 0 }, 1);
        _ = try s.evict(30_000);
        s.clockSet(by, 30_100 + by);
        try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1, .ts_ms = 60_000 + by }, 1);
        try t.expect(s.get(7).?.cog != null);
        try s.upsert(.{ .mmsi = 7, .lat = 39, .lon = 1, .ts_ms = 60_001 + by }, 1);
        try t.expectEqual(null, s.get(7).?.cog);
    }
}

test "an older place does not move a ship, and a clock set back does not freeze it" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();

    // The own receiver hears the ship at 3,600,000. A server sends what it last
    // knew an hour before, with a name.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.47, .sog = 5.1, .cog = 210, .ts_ms = 3_600_000, .now_ms = 3_600_000 }, 1);
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.90, .lon = -76.40, .sog = 0, .cog = 10, .heading = 10, .name = "TANGERINE OTTER", .ts_ms = 5, .now_ms = 3_601_000 }, 2);
    try s.upsert(.{ .mmsi = 899000404, .sog = 0, .ts_ms = 5, .now_ms = 3_601_000 }, 2);
    var a = s.get(899000404).?;
    try t.expectEqual(@as(?f64, 38.98), a.lat);
    try t.expectEqual(@as(?f64, 5.1), a.sog);
    try t.expectEqual(@as(?f64, 210), a.cog);
    try t.expectEqual(@as(?f64, null), a.heading);
    try t.expectEqual(@as(i64, 3_600_000), a.ts_ms);
    try t.expectEqual(@as(SourceId, 1), a.source);
    // The name is new, and it does not get old.
    try t.expectEqualStrings("TANGERINE OTTER", a.name().?);

    // Somebody sets the clock back by half an hour. The ship moves on.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.99, .lon = -76.46, .ts_ms = 1_800_000, .now_ms = 1_800_000 }, 1);
    a = s.get(899000404).?;
    try t.expectEqual(@as(?f64, 38.99), a.lat);
    try t.expectEqual(@as(i64, 1_800_000), a.ts_ms);
}

test "a name is trimmed and truncated, and angles come out canonical" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 1, .name = "  MARY ELLEN CARTER OF HALIFAX AND POINTS EAST  ", .cog = -30, .heading = 725, .ts_ms = 0 }, 1);
    const a = s.get(1).?;
    try t.expectEqualStrings("MARY ELLEN CARTER OF HALIFAX AND P", a.name().?);
    try t.expectApproxEqAbs(@as(f64, 330), a.cog.?, 1e-9);
    try t.expectApproxEqAbs(@as(f64, 5), a.heading.?, 1e-9);
}

test "an aid to navigation keeps its nature and gets the AtoN eviction clock" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{
        .mmsi = 998990002,
        .lat = 38.98,
        .lon = -76.47,
        .name = "VIRTUAL WRECK MARK",
        .aton = true,
        .aton_type = 28,
        .virtual_aton = true,
        .off_position = false,
        .ts_ms = 0,
    }, 1);
    // A vessel beside it, heard at the same instant.
    try s.upsert(.{ .mmsi = 899000404, .lat = 38.98, .lon = -76.47, .ts_ms = 0 }, 1);

    const a = s.get(998990002).?;
    try t.expect(a.aton);
    try t.expect(a.virtual_aton);
    try t.expectEqual(@as(u8, 28), a.aton_type.?);
    try t.expect(!a.off_position.?);

    // The vessel goes at ten minutes; the aid stays until thirty.
    try t.expectEqual(@as(usize, 1), try s.evict(600_001));
    try t.expect(s.get(998990002) != null);
    try t.expectEqual(@as(usize, 0), try s.evict(1_800_000));
    try t.expectEqual(@as(usize, 1), try s.evict(1_800_001));
    try t.expect(s.get(998990002) == null);
}

test "an AtoN that also sends a position report stays an AtoN" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 998990001, .lat = 38.98, .lon = -76.47, .aton = true, .aton_type = 25, .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 998990001, .lat = 38.99, .lon = -76.46, .ts_ms = 1_000 }, 1);
    const a = s.get(998990001).?;
    try t.expect(a.aton);
    try t.expectEqual(@as(u8, 25), a.aton_type.?);
    try t.expectApproxEqAbs(@as(f64, 38.99), a.lat.?, 1e-9);
}

test "a target that cannot be drawn is rejected, not stored" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try t.expectError(Error.InvalidMmsi, s.upsert(.{ .mmsi = 0, .ts_ms = 0 }, 1));
    try t.expectError(Error.InvalidPosition, s.upsert(.{ .mmsi = 1, .lat = 38.9, .ts_ms = 0 }, 1));
    try t.expectError(Error.InvalidPosition, s.upsert(.{ .mmsi = 1, .lat = 91, .lon = 181, .ts_ms = 0 }, 1));
    try t.expectError(Error.InvalidNumber, s.upsert(.{ .mmsi = 1, .sog = std.math.nan(f64), .ts_ms = 0 }, 1));
    try t.expectEqual(@as(usize, 0), s.count());
}

test "age is what the caller's clock says" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 7, .lat = 38.9, .lon = -76.4, .ts_ms = 10_000 }, 1);
    try t.expectEqual(@as(i64, 5_000), s.get(7).?.ageMs(15_000));
    try t.expect(s.get(7).?.hasPosition());
}

test "a target is evicted after ten minutes, not before" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 1, .lat = 38.9, .lon = -76.4, .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 2, .lat = 38.9, .lon = -76.4, .ts_ms = 300_000 }, 1);

    try t.expectEqual(@as(usize, 0), try s.evict(600_000)); // exactly 600 s stays
    try t.expectEqual(@as(usize, 1), try s.evict(600_001));
    try t.expect(s.get(1) == null);
    try t.expect(s.get(2) != null);

    // Hearing from a target resets its age.
    try s.upsert(.{ .mmsi = 2, .lat = 38.91, .lon = -76.4, .ts_ms = 800_000 }, 1);
    try t.expectEqual(@as(usize, 0), try s.evict(1_000_000));
    try t.expectEqual(@as(usize, 1), s.count());
}

test "clearing a source drops the targets it owns and keeps the others" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 1, .lat = 38.9, .lon = -76.4, .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 2, .lat = 38.9, .lon = -76.4, .ts_ms = 0 }, 2);
    // A second receiver hears target 3 last, so target 3 becomes its target.
    try s.upsert(.{ .mmsi = 3, .lat = 38.9, .lon = -76.4, .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 3, .lat = 38.91, .lon = -76.4, .ts_ms = 1_000 }, 2);

    try t.expectEqual(@as(usize, 1), try s.clearSource(1));
    try t.expect(s.get(1) == null);
    try t.expect(s.get(2) != null);
    try t.expect(s.get(3) != null);
    try t.expectEqual(@as(SourceId, 2), s.get(3).?.source);

    try t.expectEqual(@as(usize, 2), try s.clearSource(2));
    try t.expectEqual(@as(usize, 0), s.count());
}

test "a snapshot is sorted, self-contained and detached from the store" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    try s.upsert(.{ .mmsi = 300, .lat = 1, .lon = 1, .name = "C", .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 100, .lat = 1, .lon = 1, .name = "A", .ts_ms = 0 }, 1);
    try s.upsert(.{ .mmsi = 200, .lat = 1, .lon = 1, .name = "B", .ts_ms = 0 }, 1);

    const snap = try s.snapshot(t.allocator);
    defer t.allocator.free(snap);
    try t.expectEqual(@as(usize, 3), snap.len);
    try t.expectEqual(@as(u32, 100), snap[0].mmsi);
    try t.expectEqual(@as(u32, 200), snap[1].mmsi);
    try t.expectEqual(@as(u32, 300), snap[2].mmsi);
    try t.expectEqualStrings("A", snap[0].name().?);
    try t.expectEqual(@as(i64, 4_000), snap[0].ageMs(4_000));

    // Later store changes do not reach a snapshot already taken.
    _ = try s.clearSource(1);
    try t.expectEqual(@as(usize, 0), s.count());
    try t.expectEqualStrings("A", snap[0].name().?);
}

test "the change counter moves only when the target set does" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    const start = s.seq();
    try s.upsert(.{ .mmsi = 1, .lat = 38.9, .lon = -76.4, .ts_ms = 0 }, 1);
    try t.expect(s.seq() != start);

    const after_upsert = s.seq();
    try t.expectEqual(@as(usize, 0), try s.evict(1_000)); // nothing old enough
    try t.expectEqual(after_upsert, s.seq());
    try t.expectEqual(@as(usize, 1), try s.evict(700_000));
    try t.expect(s.seq() != after_upsert);
}

test "a test of a beacon gives no place to a real call, and does not move one" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    const beacon = 972_899_001;
    try s.upsert(.{ .mmsi = beacon, .lat = 39, .lon = 1, .under_test = true, .ts_ms = 0 }, 1);
    // Somebody is in the water, and the beacon does not know its place yet.
    try s.upsert(.{ .mmsi = beacon, .under_test = false, .ts_ms = 30_000 }, 1);
    try t.expect(!s.get(beacon).?.hasPosition());
    try t.expectEqual(@as(i64, 30_000), s.get(beacon).?.ts_ms);
    // It has one now, and a test comes after it.
    try s.upsert(.{ .mmsi = beacon, .lat = 39, .lon = 1, .under_test = false, .ts_ms = 60_000 }, 1);
    try s.upsert(.{ .mmsi = beacon, .lat = 39, .lon = 1.01, .under_test = true, .ts_ms = 90_000 }, 1);
    const got = s.get(beacon).?;
    try t.expectEqual(@as(?f64, 1), got.lon);
    try t.expectEqual(@as(?bool, false), got.under_test);
    try t.expectEqual(@as(i64, 60_000), got.ts_ms);
    // Nobody hears the real call any more, so a test can come again.
    try t.expectEqual(@as(usize, 1), try s.evict(60_001 + default_evict_ms));
    try s.upsert(.{ .mmsi = beacon, .lat = 39, .lon = 1.01, .under_test = true, .ts_ms = 700_000 }, 1);
    try t.expectEqual(@as(?bool, true), s.get(beacon).?.under_test);
}

test "a full target set gives the place of the one that nobody heard for the longest time" {
    var s = AisStore.init(t.allocator);
    defer s.deinit();
    const person = 972899001;
    try s.upsert(.{ .mmsi = person, .ts_ms = 0 }, 1);
    for (1..max_targets) |i| try s.upsert(.{ .mmsi = @intCast(i), .ts_ms = 10 + @as(i64, @intCast(i)) }, 1);
    // A known one keeps its place, and it is not the oldest any more.
    try s.upsert(.{ .mmsi = 1, .lat = 38.9, .lon = -76.4, .ts_ms = 9_000 }, 1);
    // An old report from a server takes no place.
    try t.expectError(Error.TargetSetFull, s.upsert(.{ .mmsi = 9001, .ts_ms = 5 }, 1));
    try s.upsert(.{ .mmsi = 9002, .ts_ms = 9_001 }, 1);
    try t.expectEqual(null, s.get(2));
    try t.expect(s.get(1) != null and s.get(3) != null and s.get(9002) != null);
    // A person in the water keeps the place, and one more person gets one, whatever the time.
    try t.expect(s.get(person) != null);
    try s.upsert(.{ .mmsi = person + 1, .ts_ms = 1 }, 1);
    try t.expect(s.get(person) != null and s.get(person + 1) != null and s.get(3) == null);
    try t.expectEqual(@as(usize, max_targets), s.targets.count());
}

test "of the reports with one time, the first one gives its place, and a new call of distress has one" {
    // From Iris: a burst in one millisecond, where the order of the table decided.
    for ([_]u32{ 899100000, 972000000 }) |first| {
        var s = AisStore.init(t.allocator);
        defer s.deinit();
        for (0..max_targets + 500) |i| {
            try s.upsert(.{ .mmsi = first + @as(u32, @intCast(i)), .ts_ms = 7 }, 1);
            if (i >= max_targets) try t.expectEqual(null, s.get(first + @as(u32, @intCast(i - max_targets))));
        }
        try t.expectEqual(@as(usize, max_targets), s.targets.count());
        // With calls of distress alone, a ship gets no place.
        const ship = s.upsert(.{ .mmsi = 899000001, .ts_ms = 8 }, 1);
        if (first == 972000000) try t.expectError(Error.TargetSetFull, ship) else try ship;
    }
}

test "somebody sets the clock, and a ship goes from the chart at its time" {
    for ([_]i64{ -3 * 3_600_000, 3 * 3_600_000 }) |by| {
        var s = AisStore.init(t.allocator);
        defer s.deinit();
        try s.upsert(.{ .mmsi = 1, .lat = 38.9, .lon = -76.4, .ts_ms = 0, .now_ms = 0 }, 1);
        _ = try s.evict(300_000);
        s.clockSet(by, 300_100 + by);
        try t.expectEqual(@as(usize, 0), try s.evict(600_000 + by));
        try t.expectEqual(@as(usize, 1), try s.evict(600_001 + by));
    }
}

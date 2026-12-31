//! Looks at the chart ahead of the boat, each two seconds, and raises the alarm.
//!
//! `shell/ahead.zig` decides where to look and what counts. This part has the thread: it
//! takes the boat from the store, asks tile57 what lies on its way, and gives the words
//! to the broker. It draws nothing and waits for no picture, so a dark screen changes
//! nothing.

const std = @import("std");
const cc = @import("c.zig").c;
const ahead = @import("shell/ahead.zig");
const phost = @import("plugin/guest.zig");
const lock = @import("lock.zig");
const Broker = phost.broker.Broker;
const Raised = phost.broker.alerts.Raised;

pub const key = "lookout:ahead";
/// The note that nobody looks ahead. It has a key of its own, as it is no danger.
pub const blind_key = "lookout:ahead:blind";
pub const unread = "Lookout cannot search this chart for dangers.";
pub const bare = "Lookout has no chart of this water that it can search.";
pub const no_course = "The GPS gives no course.";
pub const no_speed = "The GPS gives no speed.";
pub const no_thread = "Lookout could not start the search.";
pub const over = "It is not ahead any more.";
/// Nobody asked any more, so nobody knows whether the danger is ahead.
pub const off = "This warning is off now.";

/// What the person set
pub const Settings = struct {
    on: bool = true,
    /// Water that is less deep is not safe, in meters
    contour: f64 = 0,
    /// How high the boat is over the water, in meters. Null while nobody said it: then a
    /// bridge or a cable is in no warning.
    height: ?f64 = null,
    feet: bool = false,
};

/// What the chart gives for a way. `closed` is no chart at all, or one that opens now.
/// With `failed` it cannot say what is there. `unread` is a chart that nobody can ask: a
/// picture, one from the network, or one that says nothing about its coverage.
pub const Answer = enum { given, closed, failed, unread };

/// The chart
pub const Chart = struct {
    ctx: *anyopaque,
    ask: *const fn (ctx: *anyopaque, points: []const cc.tile57_way_point, boat: *const cc.tile57_vessel, cb: *const cc.tile57_way_cb) Answer,
};

/// The finds of one look that can be a warning, the first ones of the way. A harbor has
/// hundreds of buoys, and they must not take the room of a rock.
const Finds = struct {
    const most = 256;
    list: [most]ahead.Find = undefined,
    of: [most]About = undefined,
    n: usize = 0,
    high: bool,
    rules: ahead.Settings,
    /// The meters to the danger of the warning, while its place is on the way
    warned: ?f64 = null,
    /// The chart does not show that place.
    hidden: bool = false,
    /// The first gap is in the list.
    gap: bool = false,

    const About = struct { lon: f64, lat: f64, class: [8]u8 = @splat(0) };

    fn add(ctx: ?*anyopaque, found: [*c]const cc.tile57_way_find) callconv(.c) void {
        const self: *Finds = @ptrCast(@alignCast(ctx.?));
        const f = found.*;
        const kind: ahead.Kind = @fromBackingInt(f.kind);
        const class: []const u8 = if (f.cls_len > 0) f.cls[0..f.cls_len] else "";
        const find: ahead.Find = .{ .kind = kind, .along = f.along_m, .until = f.until_m, .value = f.value, .near = f.near_m, .fixed = ahead.fixed(class) };
        if (ahead.isGap(kind)) {
            // A gap can begin at the next tile and not at the rock itself.
            if (self.warned) |m| if (m >= f.along_m - gap_room and m <= f.until_m + gap_room) {
                self.hidden = true;
            };
            if (self.gap) return;
            self.gap = true;
        } else if (!ahead.Watch.counts(find, self.rules) or (kind == .overhead and !self.high)) return;
        if (self.n == most) return;
        self.list[self.n] = find;
        var about: About = .{ .lon = f.lon, .lat = f.lat };
        const len = @min(class.len, about.class.len);
        @memcpy(about.class[0..len], class[0..len]);
        self.of[self.n] = about;
        self.n += 1;
    }
};

/// How far from the end of a gap a danger can be and still be in it, in meters
const gap_room = 10;

/// So many looks without a position are no gap between two reports.
const lost_looks = 3;

/// So many looks without an answer of the chart, without a chart, or without a course are
/// no short wait: half a minute.
const dumb_looks = 15;

pub const Look = struct {
    vessels: *phost.store.Store,
    br: *Broker,
    chart: Chart,
    mu: lock.Lock = .{},
    settings: Settings = .{},
    watch: ahead.Watch = .{},
    leg: usize = 0,
    course: ahead.Course = .{},
    /// The danger of the alarm, as the last look had it
    last: struct { title: []const u8 = "", along: f64 = 0, place: phost.broker.alerts.Place = .{ .lon = 0, .lat = 0 } } = .{},
    /// For how many looks there was no position, no course, or no speed
    lost: u16 = 0,
    /// For how many looks the chart gave no answer
    dumb: u8 = 0,
    /// For how many looks the chart failed. One good look between them ends no count.
    fails: u8 = 0,
    /// For how many looks no chart had the water at the boat
    empty: u8 = 0,
    /// For how many looks there was a position, and no course or no speed
    halves: u8 = 0,
    /// How many looks in a row saw the way
    good: u8 = 0,
    /// The thread did not start, so nobody looks at all.
    dead: bool = false,
    /// The note that nobody looks ahead is up.
    blind: bool = false,
    up: bool = false,
    stopping: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    pub fn start(self: *Look) void {
        self.thread = std.Thread.spawn(.{}, run, .{self}) catch |e| {
            std.debug.print("look ahead: no thread: {s}\n", .{@errorName(e)});
            self.dead = true;
            return self.set(self.settings);
        };
    }

    pub fn stop(self: *Look) void {
        self.stopping.store(true, .release);
        if (self.thread) |th| th.join();
        self.thread = null;
    }

    pub fn set(self: *Look, s: Settings) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.settings = s;
        if (self.dead) if (s.on) self.note(no_thread) else self.sees(off);
    }

    fn run(self: *Look) void {
        while (true) {
            var ms: i64 = 0;
            while (ms < ahead.look_ms) : (ms += 100) {
                if (self.stopping.load(.acquire)) return;
                lock.sleepMs(100);
            }
            self.look(phost.broker.wallMs());
        }
    }

    /// One look, at the time `now`.
    pub fn look(self: *Look, now: i64) void {
        self.mu.lock();
        const s = self.settings;
        self.mu.unlock();
        if (!s.on or !(s.contour >= 0)) return self.none(off);
        const boat = switch (self.boatNow(now)) {
            .boat => |b| b,
            // A lost position has an alarm of its own.
            .nowhere => {
                self.lost +|= 1;
                if (self.lost >= lost_looks) self.unsure("No position now.", s.feet);
                return;
            },
            .half => |why| {
                self.good = 0;
                self.lost +|= 1;
                self.halves +|= 1;
                if (self.lost >= lost_looks) self.unsure(why, s.feet);
                if (self.halves >= dumb_looks) self.note(why);
                return;
            },
        };
        self.lost = 0;
        self.halves = 0;
        const rules: ahead.Settings = .{};
        // No route yet: the look goes along the course.
        var room: [64]ahead.Point = undefined;
        const way = ahead.findWay(boat, &.{}, &self.leg, &room, rules) orelse return self.none("The boat lies still now.");

        var points: [room.len]cc.tile57_way_point = undefined;
        for (way.points, points[0..way.points.len]) |p, *to| to.* = .{ .lon = p.lon, .lat = p.lat, .port_m = way.side, .starboard_m = way.side };
        const warned: ?f64 = if (self.up) ahead.alongTo(boat, way, .{ .lon = self.last.place.lon, .lat = self.last.place.lat }) else null;
        var finds: Finds = .{ .high = s.height != null, .rules = rules, .warned = warned };
        const vessel: cc.tile57_vessel = .{ .safety_contour_m = s.contour, .height_m = s.height orelse 0 };
        const cb: cc.tile57_way_cb = .{ .ctx = &finds, .find = Finds.add };
        const answer = self.chart.ask(self.chart.ctx, points[0..way.points.len], &vessel, &cb);
        if (answer == .failed) self.fails +|= 1;
        if (answer != .given) {
            self.good = 0;
            // The last answer stays for a while.
            self.dumb +|= 1;
            if (self.dumb >= dumb_looks) self.unsure("The chart gives no answer now.", s.feet);
            if (answer == .unread) self.note(unread);
            if (answer == .failed and self.fails >= dumb_looks) self.note("The chart gives no answer.");
            return;
        }
        self.dumb = 0;
        const anew = self.watch.look(boat, way, finds.list[0..finds.n], if (finds.hidden) warned else null, rules);
        // tile57 answers also where no chart is. That is no free way. Water with no survey
        // and water of a coarse chart are common, and the chart itself shows them.
        const none_here = self.watch.state.blind_kind == .no_chart and (self.watch.state.blind orelse gap_room) < gap_room;
        if (none_here) {
            self.good = 0;
            self.empty +|= 1;
        } else self.good +|= 1;
        // One good look between bad ones does not make the note blink.
        if (self.good >= 2) {
            self.fails = 0;
            self.empty = 0;
            self.sees("Lookout looks ahead again.");
        }
        // A warning that is up speaks for itself, and it can end in this look.
        defer if (none_here and self.empty >= dumb_looks) self.note(bare);
        const w = self.watch.state.warning orelse return self.end(over);
        var words: [160]u8 = undefined;
        if (self.watch.state.hidden) {
            self.last.along = w.along;
            return self.raise(unseen(&words, w, s.feet), false);
        }
        // A look that misses it for a moment changes no word and no place.
        const at = finds.of[w.find orelse return];
        self.last = .{ .title = title(w.kind, std.mem.sliceTo(&at.class, 0)), .along = w.along, .place = .{ .lon = at.lon, .lat = at.lat } };
        self.raise(body(&words, w, s.feet), anew);
    }

    fn raise(self: *Look, words: []const u8, anew: bool) void {
        self.up = true;
        self.br.hostAlarm(.{ .severity = .alarm, .key = key, .title = self.last.title, .body = words, .place = self.last.place }, anew);
    }

    /// Nobody knows whether the danger is still ahead. The alarm stays, and says why.
    /// When the boat or the chart is there again, the look goes on from here.
    fn unsure(self: *Look, why: []const u8, feet: bool) void {
        self.course = .{};
        if (!self.up) return self.watch.stop();
        var words: [160]u8 = undefined;
        var out: std.Io.Writer = .fixed(&words);
        out.print("{s} At the last one, it was ", .{why}) catch {};
        far(&out, self.last.along, feet) catch {};
        out.writeAll(" ahead.") catch {};
        self.raise(out.buffered(), false);
    }

    /// The note that nobody looks ahead. With no warning up, silence would look like a free
    /// way.
    fn note(self: *Look, why: []const u8) void {
        if (self.up) return;
        self.blind = true;
        self.br.hostAlarm(.{ .severity = .warning, .key = blind_key, .title = "Not looking ahead", .body = why }, false);
    }

    /// Ends the note that nobody looks ahead.
    fn sees(self: *Look, why: []const u8) void {
        if (!self.blind) return;
        self.blind = false;
        self.br.endHostAlarm(blind_key, why);
    }

    fn none(self: *Look, why: []const u8) void {
        self.sees(why);
        self.fails = 0;
        self.empty = 0;
        self.halves = 0;
        self.watch.stop();
        self.course = .{};
        self.end(why);
    }

    fn end(self: *Look, why: []const u8) void {
        if (!self.up) return;
        self.up = false;
        self.br.endHostAlarm(key, why);
    }

    /// `half` is a position with no course or no speed: a GPS that sends only GGA.
    const Now = union(enum) { boat: ahead.Boat, nowhere, half: []const u8 };

    fn boatNow(self: *Look, now: i64) Now {
        const at = self.vessels.readElected("navigation.position", now) orelse return .nowhere;
        if (at.stale or at.value != .position) return .nowhere;
        const speed = self.number("navigation.speedOverGround", now) orelse return .{ .half = no_speed };
        // A GPS sends no course for a boat that lies still.
        const course = self.number("navigation.courseOverGroundTrue", now) orelse if (speed < (ahead.Settings{}).least_speed) 0 else return .{ .half = no_course };
        return .{ .boat = .{ .lon = at.value.position.lon, .lat = at.value.position.lat, .speed = speed, .course = self.course.mean(course) } };
    }

    fn number(self: *Look, path: []const u8, now: i64) ?f64 {
        const r = self.vessels.readElected(path, now) orelse return null;
        return if (r.stale or r.value != .number) null else r.value.number;
    }
};

fn title(kind: ahead.Kind, class: []const u8) []const u8 {
    const names = [_]struct { []const u8, []const u8 }{
        .{ "UWTROC", "Rock ahead" },
        .{ "WRECKS", "Wreck ahead" },
        .{ "OBSTRN", "Obstruction ahead" },
        .{ "BRIDGE", "Low bridge ahead" },
        .{ "CBLOHD", "Low cable ahead" },
        .{ "LITVES", "Light vessel ahead" },
    };
    for (names) |n| if (std.mem.eql(u8, n[0], class)) return n[1];
    return switch (kind) {
        .shoal => "Shallow water ahead",
        .land => "Land ahead",
        .overhead => "Something low over the water ahead",
        .aid => "Beacon ahead",
        else => "Danger ahead",
    };
}

/// Such as "About 40 seconds, 120 m. The chart has 1.2 m of water there."
fn body(buf: []u8, w: ahead.Warning, feet: bool) []const u8 {
    var out: std.Io.Writer = .fixed(buf);
    write(&out, w, feet) catch {};
    return out.buffered();
}

/// The same while the chart does not show the place of the danger
fn unseen(buf: []u8, w: ahead.Warning, feet: bool) []const u8 {
    var out: std.Io.Writer = .fixed(buf);
    when(&out, w, feet) catch {};
    out.writeAll(" The chart does not show this place now.") catch {};
    return out.buffered();
}

fn when(out: *std.Io.Writer, w: ahead.Warning, feet: bool) !void {
    // Steps, so that the words do not change with each look.
    if (w.seconds < 95) {
        try out.print("About {d} seconds, ", .{@max(10, @round(w.seconds / 10) * 10)});
    } else try out.print("About {d} minutes, ", .{@round(w.seconds / 60)});
    try far(out, w.along, feet);
    try out.writeAll(".");
}

fn write(out: *std.Io.Writer, w: ahead.Warning, feet: bool) !void {
    try when(out, w, feet);
    const known = std.math.isFinite(w.value);
    const value = if (feet) w.value / 0.3048 else w.value;
    const unit = if (feet) "ft" else "m";
    switch (w.kind) {
        .danger, .shoal => if (!known) {
            try out.writeAll(" The chart does not say how deep it is.");
        } else if (value <= 0) {
            try out.writeAll(" It can be dry at low water.");
        } else try out.print(" The chart has {d:.1} {s} of water there.", .{ value, unit }),
        .overhead => if (known) {
            try out.print(" It is {d:.1} {s} over the water.", .{ value, unit });
        } else try out.writeAll(" The chart does not say how high it is."),
        else => {},
    }
}

/// Such as "120 m"
fn far(out: *std.Io.Writer, along: f64, feet: bool) !void {
    const m = if (feet) along / 0.3048 else along;
    const step: f64 = if (m < 95) 10 else 50;
    try out.print("{d} {s}", .{ @max(step, @round(m / step) * step), if (feet) "ft" else "m" });
}

// ---- tests ------------------------------------------------------------------

const t = std.testing;

test "the words of a danger ahead" {
    var buf: [160]u8 = undefined;
    try t.expectEqualStrings("About 40 seconds, 100 m. The chart has 1.2 m of water there.", body(&buf, .{ .kind = .danger, .along = 118, .seconds = 39, .value = 1.2 }, false));
    try t.expectEqualStrings("About 2 minutes, 1200 ft. It can be dry at low water.", body(&buf, .{ .kind = .shoal, .along = 360, .seconds = 119, .value = -0.5 }, true));
    try t.expectEqualStrings("About 10 seconds, 10 m.", body(&buf, .{ .kind = .land, .along = 3, .seconds = 1, .value = std.math.nan(f64) }, false));
    try t.expectEqualStrings("Rock ahead", title(.danger, "UWTROC"));
    try t.expectEqualStrings("Danger ahead", title(.object, "PILPNT"));
}

/// A chart with one rock, some meters to the east of 0, 0
const Rock = struct {
    east: f64 = 1000,
    works: bool = true,
    /// Only two buoys, as in a look that misses the rock
    misses: bool = false,
    /// The chart is closed, and did not fail.
    closed: bool = false,
    unread: bool = false,
    asked: usize = 0,
    contour: f64 = 0,

    fn ask(ctx: *anyopaque, points: []const cc.tile57_way_point, boat: *const cc.tile57_vessel, cb: *const cc.tile57_way_cb) Answer {
        const self: *Rock = @ptrCast(@alignCast(ctx));
        self.asked += 1;
        self.contour = boat.safety_contour_m;
        if (self.unread) return .unread;
        if (!self.works) return if (self.closed) .closed else .failed;
        const from = points[0].lon * 111_320;
        const to = points[points.len - 1].lon * 111_320;
        if (self.misses) {
            for ([_]f64{ 1, 2 }) |m| cb.find.?(cb.ctx, &.{ .kind = 6, .along_m = m, .until_m = m, .lon = 800.0 / 111_320.0, .cls = "BOYCAR", .cls_len = 6 });
            return .given;
        }
        if (self.east < @min(from, to) or self.east > @max(from, to)) return .given;
        for ([_]cc.tile57_way_find{
            .{ .kind = 6, .along_m = 1, .until_m = 1, .cls = "BOYLAT", .cls_len = 6 },
            .{ .kind = 5, .along_m = 2, .until_m = 2, .value = 9, .cls = "BRIDGE", .cls_len = 6 },
            .{ .kind = 3, .along_m = @abs(self.east - from), .until_m = @abs(self.east - from), .value = 0.8, .lon = self.east / 111_320, .lat = 0, .cls = "UWTROC", .cls_len = 6 },
        }) |f| cb.find.?(cb.ctx, &f);
        return .given;
    }
};

test "a rock ahead raises one alarm, and a boat that turns away ends it" {
    var vessels = try phost.store.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = phost.aisstore.AisStore.init(t.allocator);
    defer ais.deinit();
    var br = Broker.init(t.allocator, &vessels, &ais, .{});
    defer br.deinit();
    var rock: Rock = .{};
    var l: Look = .{ .vessels = &vessels, .br = &br, .chart = .{ .ctx = &rock, .ask = Rock.ask } };
    l.set(.{ .contour = 2 });

    const Sail = struct {
        l: *Look,
        now: i64 = 1_800_000_000_000,
        east: f64 = 0,

        fn go(x: *@This(), course: f64, looks: usize) !void {
            for (0..looks) |_| {
                x.now += ahead.look_ms;
                x.east += if (course == 90) 10 else -10;
                var buf: [96]u8 = undefined;
                try x.l.vessels.set("navigation.position", try std.fmt.bufPrint(&buf, "{{\"lat\":0,\"lon\":{d}}}", .{x.east / 111_320}), x.now, 2);
                try x.l.vessels.set("navigation.courseOverGroundTrue", if (course == 90) "90" else "270", x.now, 2);
                try x.l.vessels.set("navigation.speedOverGround", "5", x.now, 2);
                x.l.look(x.now);
            }
        }
    };
    var sail: Sail = .{ .l = &l };
    // 1000 m at 5 m/s: the warning comes 60 s before, that is at 700 m.
    try sail.go(90, 69);
    try t.expectEqual(0, br.alerts.items.len);
    try t.expectEqual(2, rock.contour);
    try sail.go(90, 5);
    try t.expectEqual(1, br.alerts.items.len);
    const a = &br.alerts.items[0];
    try t.expectEqualStrings("Rock ahead", a.title);
    try t.expectEqualStrings("About 50 seconds, 250 m. The chart has 0.8 m of water there.", a.body);
    const at = br.alertPlace(a.id, 0).?;
    try t.expectApproxEqAbs(1000, at.lon * 111_320, 0.1);

    // From Iris: a look that misses the rock and sees two buoys changes nothing.
    rock.misses = true;
    for (0..4) |_| {
        try sail.go(90, 1);
        try t.expectEqualStrings("Rock ahead", br.alerts.items[0].title);
        try t.expectApproxEqAbs(1000, br.alertPlace(br.alerts.items[0].id, 0).?.lon * 111_320, 0.1);
    }
    rock.misses = false;

    // Answered, it stays quiet for this rock.
    try t.expect(br.ackAlert(a.id));
    try sail.go(90, 5);
    try t.expect(br.alerts.items[0].acknowledged);
    // The charts open again, and the last answer stays.
    rock.works = false;
    try sail.go(90, 5);
    try t.expectEqual(1, br.alerts.items.len);
    rock.works = true;
    try sail.go(270, 10);
    try t.expectEqual(0, br.alerts.items.len);

    // Nobody answers the next one, so its words say that it is over.
    try sail.go(90, 20);
    try t.expectEqual(1, br.alerts.items.len);
    try sail.go(270, 10);
    try t.expectEqualStrings(over, br.alerts.items[0].body);

    // From Tess: the GPS goes silent, and then nobody knows whether the rock is ahead.
    sail.east = 750;
    try sail.go(90, 12);
    try t.expectEqualStrings("Rock ahead", br.alerts.items[0].title);
    for (0..10) |_| {
        sail.now += ahead.look_ms;
        l.look(sail.now);
    }
    try t.expect(br.alerts.items[0].ended_ms == null);
    try t.expect(std.mem.startsWith(u8, br.alerts.items[0].body, "No position now. At the last one, it was "));
    try sail.go(90, 2);
    try t.expect(std.mem.startsWith(u8, br.alerts.items[0].body, "About "));
    // The same for a chart that does not answer for long.
    rock.works = false;
    try sail.go(90, 16);
    try t.expect(std.mem.startsWith(u8, br.alerts.items[0].body, "The chart gives no answer now."));
    rock.works = true;
    sail.east = 750;
    try sail.go(90, 12);
    // The boat stops, and its GPS gives no course.
    sail.now += 10_000;
    var still: [96]u8 = undefined;
    try vessels.set("navigation.position", try std.fmt.bufPrint(&still, "{{\"lat\":0,\"lon\":{d}}}", .{sail.east / 111_320}), sail.now, 2);
    try vessels.set("navigation.speedOverGround", "0.1", sail.now, 2);
    l.look(sail.now);
    try t.expectEqualStrings("The boat lies still now.", br.alerts.items[0].body);

    // A person can switch it off, and then nobody asks the chart.
    sail.east = 500;
    l.set(.{ .contour = 2, .on = false });
    const asked = rock.asked;
    try sail.go(90, 20);
    try t.expectEqual(asked, rock.asked);
    try t.expect(br.alerts.items[0].ended_ms != null);
}

test "a chart that fails is no free way: one quiet note, until it answers" {
    var vessels = try phost.store.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = phost.aisstore.AisStore.init(t.allocator);
    defer ais.deinit();
    var br = Broker.init(t.allocator, &vessels, &ais, .{});
    defer br.deinit();
    var rock: Rock = .{ .works = false, .closed = true };
    var l: Look = .{ .vessels = &vessels, .br = &br, .chart = .{ .ctx = &rock, .ask = Rock.ask } };
    l.set(.{ .contour = 2 });
    const Steps = struct {
        fn go(look: *Look, now: *i64, n: usize) !void {
            for (0..n) |_| {
                now.* += ahead.look_ms;
                try look.vessels.set("navigation.position", "{\"lat\":0,\"lon\":0.01}", now.*, 2);
                try look.vessels.set("navigation.courseOverGroundTrue", "90", now.*, 2);
                try look.vessels.set("navigation.speedOverGround", "5", now.*, 2);
                look.look(now.*);
            }
        }
    };
    var now: i64 = 1_800_000_000_000;
    // With no chart open, the app has words of its own.
    try Steps.go(&l, &now, 40);
    try t.expectEqual(0, br.alerts.items.len);
    // One that fails for a moment is nothing yet.
    rock.closed = false;
    try Steps.go(&l, &now, 14);
    try t.expectEqual(0, br.alerts.items.len);
    try Steps.go(&l, &now, 1);
    try t.expectEqual(1, br.alerts.items.len);
    try t.expectEqualStrings("Not looking ahead", br.alerts.items[0].title);
    try t.expectEqual(.warning, br.alerts.items[0].severity);
    // Answered, it stays quiet while the chart fails.
    try t.expect(br.ackAlert(br.alerts.items[0].id));
    try Steps.go(&l, &now, 40);
    try t.expectEqual(1, br.alerts.items.len);
    try t.expect(br.alerts.items[0].acknowledged);
    // One good answer is not enough, so the note does not blink. After two it goes, and
    // the next failure is a new one.
    rock.works = true;
    try Steps.go(&l, &now, 1);
    try t.expectEqual(1, br.alerts.items.len);
    try Steps.go(&l, &now, 1);
    try t.expectEqual(0, br.alerts.items.len);
    rock.works = false;
    try Steps.go(&l, &now, 15);
    try t.expect(!br.alerts.items[0].acknowledged);
    l.set(.{ .contour = 2, .on = false });
    try Steps.go(&l, &now, 1);
    try t.expectEqualStrings(off, br.alerts.items[0].body);
    try t.expect(br.ackAlert(br.alerts.items[0].id));
    // From Tess and Cole: a chart that nobody can ask is known at once.
    l.set(.{ .contour = 2 });
    rock.unread = true;
    try Steps.go(&l, &now, 1);
    try t.expectEqualStrings(unread, br.alerts.items[0].body);
}

/// A chart for a boat that sails east from 0, 0 with 5 m/s: `buoys` buoys, then a rock at
/// 1000 m, or in its place a hole in the chart from the boat on.
const Crowd = struct {
    buoys: usize = 0,
    hole: bool = false,

    fn ask(ctx: *anyopaque, points: []const cc.tile57_way_point, _: *const cc.tile57_vessel, cb: *const cc.tile57_way_cb) Answer {
        const self: *Crowd = @ptrCast(@alignCast(ctx));
        const from = points[0].lon * 111_320;
        const to = points[points.len - 1].lon * 111_320;
        if (self.hole) {
            cb.find.?(cb.ctx, &.{ .kind = cc.TILE57_WAY_NO_CHART, .along_m = 0, .until_m = to - from, .value = std.math.nan(f64) });
            return .given;
        }
        for (0..self.buoys) |_| cb.find.?(cb.ctx, &.{ .kind = cc.TILE57_WAY_AID, .along_m = 1, .until_m = 1, .cls = "BOYLAT", .cls_len = 6 });
        if (from <= 1000 and to >= 1000) cb.find.?(cb.ctx, &.{ .kind = cc.TILE57_WAY_DANGER, .along_m = 1000 - from, .until_m = 1000 - from, .value = 0.8, .lon = 1000.0 / 111_320.0, .cls = "UWTROC", .cls_len = 6 });
        return .given;
    }

    fn sail(self: *Crowd, vessels: *phost.store.Store, l: *Look, first: usize, looks: usize) !void {
        l.chart = .{ .ctx = self, .ask = ask };
        for (first..first + looks) |i| {
            const now = 1_800_000_000_000 + @as(i64, @intCast(i)) * ahead.look_ms;
            var buf: [96]u8 = undefined;
            try vessels.set("navigation.position", try std.fmt.bufPrint(&buf, "{{\"lat\":0,\"lon\":{d}}}", .{@as(f64, @floatFromInt(i * 10)) / 111_320}), now, 2);
            try vessels.set("navigation.courseOverGroundTrue", "90", now, 2);
            try vessels.set("navigation.speedOverGround", "5", now, 2);
            l.look(now);
        }
    }
};

test "a hole in the chart does not say that the rock is gone" {
    var vessels = try phost.store.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = phost.aisstore.AisStore.init(t.allocator);
    defer ais.deinit();
    var br = Broker.init(t.allocator, &vessels, &ais, .{});
    defer br.deinit();
    var chart: Crowd = .{};
    var l: Look = .{ .vessels = &vessels, .br = &br, .chart = undefined };
    l.set(.{ .contour = 2 });
    try chart.sail(&vessels, &l, 0, 80);
    try t.expectEqualStrings("Rock ahead", br.alerts.items[0].title);
    try t.expect(br.alerts.items[0].ended_ms == null);
    chart.hole = true;
    try chart.sail(&vessels, &l, 80, 15);
    try t.expect(br.alerts.items[0].ended_ms == null);
    try t.expect(std.mem.indexOf(u8, br.alerts.items[0].body, over) == null);
}

test "in a hole of the chart the warning counts down, and ends when the boat turns away or is past" {
    for ([_]bool{ true, false }) |turns| {
        var vessels = try phost.store.Store.init(t.allocator);
        defer vessels.deinit();
        var ais = phost.aisstore.AisStore.init(t.allocator);
        defer ais.deinit();
        var br = Broker.init(t.allocator, &vessels, &ais, .{});
        defer br.deinit();
        var chart: Crowd = .{};
        var l: Look = .{ .vessels = &vessels, .br = &br, .chart = undefined };
        l.set(.{ .contour = 2 });
        try chart.sail(&vessels, &l, 0, 80);
        chart.hole = true;
        try chart.sail(&vessels, &l, 80, 11);
        const a = &br.alerts.items[0];
        try t.expectEqualStrings("Rock ahead", a.title);
        try t.expectEqualStrings("About 20 seconds, 100 m. The chart does not show this place now.", a.body);
        if (turns) {
            // It goes back to the west, and the way there is a hole too.
            for (0..12) |i| {
                const now = 1_800_000_000_000 + @as(i64, @intCast(91 + i)) * ahead.look_ms;
                var buf: [96]u8 = undefined;
                try vessels.set("navigation.position", try std.fmt.bufPrint(&buf, "{{\"lat\":0,\"lon\":{d}}}", .{(900 - @as(f64, @floatFromInt(i * 10))) / 111_320}), now, 2);
                try vessels.set("navigation.courseOverGroundTrue", "270", now, 2);
                try vessels.set("navigation.speedOverGround", "5", now, 2);
                l.look(now);
            }
        } else try chart.sail(&vessels, &l, 91, 16);
        try t.expectEqualStrings(over, br.alerts.items[0].body);
        try t.expect(br.alerts.items[0].ended_ms != null);
    }
}

test "many buoys before a rock do not hide it" {
    for ([_]usize{ 0, 255, 256, 2000 }) |buoys| {
        var vessels = try phost.store.Store.init(t.allocator);
        defer vessels.deinit();
        var ais = phost.aisstore.AisStore.init(t.allocator);
        defer ais.deinit();
        var br = Broker.init(t.allocator, &vessels, &ais, .{});
        defer br.deinit();
        var chart: Crowd = .{ .buoys = buoys };
        var l: Look = .{ .vessels = &vessels, .br = &br, .chart = undefined };
        l.set(.{ .contour = 2 });
        try chart.sail(&vessels, &l, 0, 80);
        errdefer std.debug.print("{d} buoys\n", .{buoys});
        try t.expectEqual(1, br.alerts.items.len);
    }
}

/// From Paige: a chart that gives one kind of answer, or a good one each `every` looks
const Holes = struct {
    kind: c_int = cc.TILE57_WAY_NO_CHART,
    from: f64 = 0,
    every: usize = 0,
    asked: usize = 0,

    fn ask(ctx: *anyopaque, _: []const cc.tile57_way_point, _: *const cc.tile57_vessel, cb: *const cc.tile57_way_cb) Answer {
        const self: *Holes = @ptrCast(@alignCast(ctx));
        self.asked += 1;
        if (self.every > 0) return if (self.asked % self.every == 0) .given else .failed;
        if (self.kind != 0) cb.find.?(cb.ctx, &.{ .kind = self.kind, .along_m = self.from, .until_m = 350, .value = std.math.nan(f64) });
        return .given;
    }
};

const Test = struct {
    vessels: phost.store.Store,
    ais: phost.aisstore.AisStore,
    br: Broker,
    holes: Holes = .{},
    l: Look,
    now: i64 = 1_800_000_000_000,

    fn init(self: *Test) !void {
        self.* = .{ .vessels = try .init(t.allocator), .ais = .init(t.allocator), .br = undefined, .l = undefined };
        self.br = .init(t.allocator, &self.vessels, &self.ais, .{});
        self.l = .{ .vessels = &self.vessels, .br = &self.br, .chart = .{ .ctx = &self.holes, .ask = Holes.ask } };
        self.l.set(.{ .contour = 2 });
    }

    fn deinit(self: *Test) void {
        self.br.deinit();
        self.ais.deinit();
        self.vessels.deinit();
    }

    fn go(self: *Test, looks: usize, course: ?[]const u8, speed: ?[]const u8) !void {
        for (0..looks) |_| {
            self.now += ahead.look_ms;
            try self.vessels.set("navigation.position", "{\"lat\":0,\"lon\":0.01}", self.now, 2);
            if (course) |c| try self.vessels.set("navigation.courseOverGroundTrue", c, self.now, 2);
            if (speed) |v| try self.vessels.set("navigation.speedOverGround", v, self.now, 2);
            self.l.look(self.now);
        }
    }

    /// The words of the one note, or "" when there is none
    fn says(self: *Test) ![]const u8 {
        if (self.br.alerts.items.len == 0) return "";
        try t.expectEqual(1, self.br.alerts.items.len);
        const a = &self.br.alerts.items[0];
        try t.expectEqualStrings("Not looking ahead", a.title);
        try t.expectEqual(.warning, a.severity);
        return a.body;
    }
};

test "water that no chart has is no free way: one quiet note, until a chart has it" {
    var x: Test = undefined;
    try x.init();
    defer x.deinit();
    try x.go(14, "90", "5");
    try t.expectEqualStrings("", try x.says());
    try x.go(1, "90", "5");
    try t.expectEqualStrings(bare, try x.says());
    // Answered, it stays quiet, and one look that sees something does not end it.
    try t.expect(x.br.ackAlert(x.br.alerts.items[0].id));
    try x.go(40, "90", "5");
    x.holes.kind = 0;
    try x.go(1, "90", "5");
    x.holes.kind = cc.TILE57_WAY_NO_CHART;
    try x.go(20, "90", "5");
    try t.expectEqual(1, x.br.alerts.items.len);
    try t.expect(x.br.alerts.items[0].acknowledged);
    x.holes.kind = 0;
    try x.go(2, "90", "5");
    try t.expectEqualStrings("", try x.says());
}

test "a chart that ends far ahead, water with no survey, and a coarse chart give no note" {
    for ([_]Holes{ .{ .from = 100 }, .{ .kind = cc.TILE57_WAY_NO_SURVEY }, .{ .kind = cc.TILE57_WAY_COARSE } }) |holes| {
        var x: Test = undefined;
        try x.init();
        defer x.deinit();
        x.holes = holes;
        try x.go(300, "90", "5");
        try t.expectEqualStrings("", try x.says());
    }
}

test "a chart that fails 14 times of 15 is one that fails" {
    var x: Test = undefined;
    try x.init();
    defer x.deinit();
    x.holes.every = 15;
    try x.go(40, "90", "5");
    try t.expectEqualStrings("The chart gives no answer.", try x.says());
}

test "a GPS with a position and no course or no speed: nobody looks ahead, and a note says so" {
    var x: Test = undefined;
    try x.init();
    defer x.deinit();
    x.holes.kind = 0;
    try x.go(14, null, "5");
    try t.expectEqualStrings("", try x.says());
    try x.go(1, null, "5");
    try t.expectEqualStrings(no_course, try x.says());
    try t.expectEqual(0, x.holes.asked);
    try x.go(2, "90", "5");
    try t.expect(x.br.alerts.items[0].ended_ms != null);
    try t.expect(x.br.ackAlert(x.br.alerts.items[0].id));
    // The speed of the last look is old by then.
    x.now += 60_000;
    try x.go(15, "90", null);
    try t.expectEqualStrings(no_speed, try x.says());
    // A boat that lies still has no course, and that is no fault.
    try x.go(1, null, "0.1");
    try t.expectEqualStrings("The boat lies still now.", x.br.alerts.items[0].body);
}

test "a warning that is up says why it does not know, and no note comes beside it" {
    var x: Test = undefined;
    try x.init();
    defer x.deinit();
    x.holes.kind = 0;
    var chart: Crowd = .{};
    try chart.sail(&x.vessels, &x.l, 0, 80);
    try t.expectEqualStrings("Rock ahead", x.br.alerts.items[0].title);
    x.now += 200_000;
    try x.go(40, null, "5");
    try t.expectEqual(1, x.br.alerts.items.len);
    try t.expect(std.mem.startsWith(u8, x.br.alerts.items[0].body, no_course));
}

test "a search that cannot start says so, and not when it is off" {
    var x: Test = undefined;
    try x.init();
    defer x.deinit();
    x.l.dead = true;
    x.l.set(.{ .contour = 2, .on = false });
    try t.expectEqualStrings("", try x.says());
    x.l.set(.{ .contour = 2 });
    try t.expectEqualStrings(no_thread, try x.says());
    x.l.set(.{ .contour = 2, .on = false });
    try t.expectEqualStrings(off, x.br.alerts.items[0].body);
}

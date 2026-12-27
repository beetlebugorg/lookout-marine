//! What a plugin's alert becomes once the host has it: a severity, the words,
//! and the acknowledgement the mariner owes it.
//!
//! The Broker owns the list and applies the raises; this file is the shape they
//! take, the wire they arrive on, and the order a shell reads them back in.
//!
//! An alarm is audible and a warning is visible, so the severity is the whole
//! difference between the two. It rides in on the payload, and a payload that
//! does not say reads as an alarm.

const std = @import("std");

const broker = @import("../broker.zig");
const pl = @import("plugins");
const caps = @import("caps.zig");
const testing = @import("testing.zig");

const vstore = @import("../store.zig");
const ais_store = @import("../aisstore.zig");

const Broker = broker.Broker;
const Plugin = broker.Plugin;
const Caps = caps.Caps;

/// Live alerts one plugin may hold. It is the number of ships that the plugin "ais"
/// follows, so each of them can have its alarm at the same time. Over the cap
/// `Broker.makeAlertRoomLocked` says which one gives way.
pub const max_alerts_per_plugin = 256;

/// Longest title and body kept. Longer is cut rather than refused, because
/// half a sentence still names the danger and a silent alarm names nothing.
pub const max_alert_title = 96;
pub const max_alert_body = 240;

/// Longest dedup key kept. A key is an identity a plugin makes up, so it needs
/// room for a name and a number and not for a sentence.
pub const max_alert_key = 64;

/// An ACKNOWLEDGED alert clears once this long has passed with nothing
/// happening to it. The condition returning after that raises a fresh alert
/// and sounds again, so a mariner who silenced one close pass still hears the
/// next.
///
/// An unacknowledged alert never clears on its own. An alarm ends when the
/// mariner ends it, not when it gets old.
pub const alert_clear_ms: i64 = 120_000;

/// How loud an alert is. The order is the loudness: a louder restatement of a
/// live alert takes back its acknowledgement.
pub const Severity = enum {
    notice,
    warning,
    alarm,

    pub fn name(self: Severity) []const u8 {
        return @tagName(self);
    }

    pub fn louderThan(self: Severity, other: Severity) bool {
        return @backingInt(self) > @backingInt(other);
    }
};

/// One alert the host is holding.
pub const Alert = struct {
    /// Registry index of the plugin that raised it. What `dropPlugin` matches.
    plugin: u32,
    /// Manifest id, borrowed from the plugin record like `Table.plugin_id`.
    plugin_id: []const u8,
    /// What an acknowledgement names. Never reused.
    id: u64,
    severity: Severity,
    /// What the plugin calls this alert, or empty when it named nothing. Not
    /// on the wire: the shell acknowledges an id, and this is the host's
    /// answer to which alert a raise is about.
    key: []u8,
    title: []u8,
    body: []u8,
    /// Wall clock, for the shell to show.
    raised_ms: i64,
    /// Monotonic, moved by every restatement and by the acknowledgement. The
    /// clear window above is measured on it.
    last_ms: i64,
    acknowledged: bool = false,
    /// The wall clock at which the plugin said that the condition is over, while
    /// nobody has answered yet. Null for a danger that is there. The mariner's
    /// answer then ends the alert at once. See `Broker.clearAlert`.
    ended_ms: ?i64 = null,
    /// Where the danger is, when it is no vessel: a rock ahead
    place: ?Place = null,

    /// True when `r` restates this alert rather than raising another one.
    ///
    /// A KEY IS AN IDENTITY, and a plugin that supplies one owns what counts
    /// as the same alert. The words are then free to move under it: a vessel
    /// whose name arrives after its first position report is the same danger
    /// under a new wording. With no key the words are all the host has, so the
    /// title and the body are the identity, and a body carrying a figure that
    /// moves raises a new alert every time it moves.
    pub fn restatedBy(self: Alert, r: Raised) bool {
        if (self.key.len > 0 or r.key.len > 0) return std.mem.eql(u8, self.key, r.key);
        return std.mem.eql(u8, self.title, r.title) and std.mem.eql(u8, self.body, r.body);
    }

    /// The vessel that the alert is about. A plugin keys an alert on what is in
    /// danger, so a key that ends in ":" and an MMSI names it.
    pub fn vessel(self: Alert) ?u32 {
        const at = std.mem.findScalarLast(u8, self.key, ':') orelse return null;
        return std.fmt.parseInt(u32, self.key[at + 1 ..], 10) catch null;
    }

    /// A small window has room for one alarm: first a person in distress, then the
    /// position of the boat, as no alarm about a ship comes without it, then all
    /// others.
    pub fn rank(self: Alert) u2 {
        if (self.vessel()) |mmsi| if (ais_store.isDistress(mmsi)) return 0;
        return if (self.plugin == broker.host_index and std.mem.eql(u8, self.key, broker.lost_fix.key)) 1 else 2;
    }
};

/// A place on the chart, in degrees
pub const Place = struct { lon: f64, lat: f64 };

pub fn freeAlert(alloc: std.mem.Allocator, a: Alert) void {
    alloc.free(a.key);
    alloc.free(a.title);
    alloc.free(a.body);
}

/// The order a shell reads them in: what is still unanswered first, then a danger
/// that is there before one that is over, then the loudest, then by `Alert.rank`, then the oldest. A mariner reads down from the
/// thing that needs doing now, and an alert already on screen does not move when
/// another of its kind arrives beneath it.
pub const Order = struct {
    alerts: []const Alert,

    pub fn less(self: Order, a: u32, b: u32) bool {
        const x = self.alerts[a];
        const y = self.alerts[b];
        if (x.acknowledged != y.acknowledged) return y.acknowledged;
        if ((x.ended_ms == null) != (y.ended_ms == null)) return x.ended_ms == null;
        if (x.severity != y.severity) return x.severity.louderThan(y.severity);
        if (x.rank() != y.rank()) return x.rank() < y.rank();
        return x.id < y.id;
    }
};

/// What one alert payload says.
///
/// The optional `key` is the identity: two raises from one plugin under the
/// same key are one alert. Without it the title and the body are the identity,
/// the title naming the condition and the body naming the instance of it. See
/// `Alert.restatedBy` and `Broker.raiseAlert`.
pub const Raised = struct {
    severity: Severity,
    key: []const u8,
    title: []const u8,
    body: []const u8,
    place: ?Place = null,

    /// Null for a payload with nothing in it. Anything else yields an alert: a
    /// payload with no title takes its body as one, and a payload with neither
    /// is shown as it arrived. A plugin that reached for an alarm is not
    /// silenced because its JSON was written by hand.
    pub fn parse(json: []const u8) ?Raised {
        const text = std.mem.trim(u8, json, " \t\r\n");
        if (text.len == 0) return null;
        var title = jsonStringField(text, "title") orelse "";
        var body = jsonStringField(text, "body") orelse "";
        if (title.len == 0) {
            title = body;
            body = "";
        }
        if (title.len == 0) title = text;
        return .{
            .severity = severityOf(text),
            .key = clip(jsonStringField(text, "key") orelse "", max_alert_key),
            .title = clip(title, max_alert_title),
            .body = clip(body, max_alert_body),
        };
    }
};

/// The key that a clear names, cut like the key of a raise, so a long one finds
/// the alert it raised. Null when it names none.
pub fn clearedKey(json: []const u8) ?[]const u8 {
    const key = clip(jsonStringField(json, "key") orelse return null, max_alert_key);
    return if (key.len == 0) null else key;
}

/// What a clear says that happened, for the one who was not there. Empty when it says
/// nothing, and the alert then keeps its words.
pub fn clearedBody(json: []const u8) []const u8 {
    return clip(jsonStringField(json, "body") orelse "", max_alert_body);
}

/// The severity a payload carries. Anything unrecognised, including a payload
/// with no severity at all, is an alarm: an unreadable severity is not a reason
/// to be quiet. `caution` is the other name the SDK offers for `notice`.
pub fn severityOf(json: []const u8) Severity {
    const sev = jsonStringField(json, "severity") orelse return .alarm;
    if (std.mem.eql(u8, sev, "notice") or std.mem.eql(u8, sev, "caution")) return .notice;
    if (std.mem.eql(u8, sev, "warning")) return .warning;
    return .alarm;
}

/// The string value of a top-level-ish `"key":"value"` pair, by scan rather
/// than by parse: this runs on every alert and the payload is the plugin's own
/// one-line JSON, not a document.
pub fn jsonStringField(json: []const u8, key: []const u8) ?[]const u8 {
    var quoted: [32]u8 = undefined;
    if (key.len + 2 > quoted.len) return null;
    quoted[0] = '"';
    @memcpy(quoted[1 .. 1 + key.len], key);
    quoted[1 + key.len] = '"';
    const at = std.mem.indexOf(u8, json, quoted[0 .. key.len + 2]) orelse return null;
    var i = at + key.len + 2;
    while (i < json.len and (json[i] == ' ' or json[i] == ':')) i += 1;
    if (i >= json.len or json[i] != '"') return null;
    i += 1;
    const end = std.mem.indexOfScalarPos(u8, json, i, '"') orelse return null;
    return json[i..end];
}

/// The first `limit` bytes, backed off to a codepoint boundary. A cut inside a
/// multi-byte character would put invalid UTF-8 on the wire, and the shell
/// parses that wire as JSON.
fn clip(s: []const u8, limit: usize) []const u8 {
    if (s.len <= limit) return s;
    var n = limit;
    while (n > 0 and s[n] & 0xC0 == 0x80) n -= 1;
    return s[0..n];
}

const t = std.testing;
const silentLog = testing.silentLog;

/// A broker with one plugin record, for the alert tests. The record is the
/// host's in the real thing; here it is a local the fixture lends out.
const AlertFixture = struct {
    vessels: *vstore.Store,
    ais: *ais_store.AisStore,
    broker: Broker,
    plugin: Plugin = undefined,

    fn init() !*AlertFixture {
        const a = t.allocator;
        const self = try a.create(AlertFixture);
        self.vessels = try a.create(vstore.Store);
        self.vessels.* = try vstore.Store.init(a);
        self.ais = try a.create(ais_store.AisStore);
        self.ais.* = ais_store.AisStore.init(a);
        self.broker = Broker.init(a, self.vessels, self.ais, .{});
        self.broker.setLog(null, silentLog);
        self.plugin = .{
            .broker = &self.broker,
            .index = 0,
            .id = "org.example.alarm",
            .source = 1,
            .caps = Caps.empty,
        };
        try self.broker.registerPlugin(&self.plugin);
        return self;
    }

    fn deinit(self: *AlertFixture) void {
        const a = t.allocator;
        self.broker.deinit();
        self.ais.deinit();
        self.vessels.deinit();
        a.destroy(self.ais);
        a.destroy(self.vessels);
        a.destroy(self);
    }

    fn raise(self: *AlertFixture, json: []const u8) void {
        _ = self.offer(json);
    }

    fn offer(self: *AlertFixture, json: []const u8) bool {
        return self.broker.raiseAlert(&self.plugin, json);
    }

    fn read(self: *AlertFixture, out: *std.ArrayList(u8)) !void {
        out.clearRetainingCapacity();
        try self.broker.alertsJson(out);
    }

    fn count(self: *AlertFixture) usize {
        self.broker.mu.lock();
        defer self.broker.mu.unlock();
        return self.broker.alerts.items.len;
    }

    /// The id of the one alert held, for an acknowledgement.
    fn onlyId(self: *AlertFixture) u64 {
        self.broker.mu.lock();
        defer self.broker.mu.unlock();
        return self.broker.alerts.items[0].id;
    }

    fn seq(self: *AlertFixture) u64 {
        self.broker.mu.lock();
        defer self.broker.mu.unlock();
        return self.broker.alerts_seq;
    }

    /// Age every alert past the clear window. The window is a wall-clock rule
    /// and a test is not going to wait two minutes for it.
    fn age(self: *AlertFixture) void {
        self.broker.mu.lock();
        defer self.broker.mu.unlock();
        for (self.broker.alerts.items) |*a| a.last_ms -= alert_clear_ms;
    }
};

const cpa_alarm = "{\"severity\":\"alarm\",\"title\":\"AIS CPA alarm\",\"body\":\"ANNE: CPA 124 m in 585 s\"}";
const cpa_alarm_other = "{\"severity\":\"alarm\",\"title\":\"AIS CPA alarm\",\"body\":\"BRAVO: CPA 90 m in 200 s\"}";

/// One vessel under its own key, said twice. The second says it a second
/// later, with figures that have moved and the name the target had not sent
/// when it was first heard.
const keyed_first = "{\"severity\":\"alarm\",\"key\":\"cpa:899000101\"," ++
    "\"title\":\"AIS CPA alarm\",\"body\":\"899000101: CPA 171 m in 600 s\"}";
const keyed_again = "{\"severity\":\"alarm\",\"key\":\"cpa:899000101\"," ++
    "\"title\":\"AIS CPA alarm\",\"body\":\"ANNE: CPA 170 m in 599 s\"}";
const keyed_other = "{\"severity\":\"alarm\",\"key\":\"cpa:899000102\"," ++
    "\"title\":\"AIS CPA alarm\",\"body\":\"BRAVO: CPA 90 m in 200 s\"}";

test "an alert reaches the shell, and the same condition restated does not stack" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    try t.expectEqualStrings("{\"seq\":0,\"alerts\":[]}", json.items);

    f.raise(cpa_alarm);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"plugin\":\"org.example.alarm\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"severity\":\"alarm\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"title\":\"AIS CPA alarm\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"body\":\"ANNE: CPA 124 m in 585 s\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":false") != null);

    // The same vessel, said again: one alert, and the sequence does not move,
    // so a shell polling it does not redraw.
    const before = f.seq();
    f.raise(cpa_alarm);
    f.raise(cpa_alarm);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expectEqual(before, f.seq());

    // Another vessel is another alarm. Two dangers are two decisions.
    f.raise(cpa_alarm_other);
    try t.expectEqual(@as(usize, 2), f.count());
    try t.expect(f.seq() > before);
}

test "acknowledging silences one alert and leaves the rest sounding" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(cpa_alarm);
    const first = f.onlyId();
    f.raise(cpa_alarm_other);

    try t.expect(f.broker.ackAlert(first));
    // An id nobody holds is not an acknowledgement.
    try t.expect(!f.broker.ackAlert(first + 1000));

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    // Both are still listed, and the one still unanswered is read first.
    try t.expectEqual(@as(usize, 2), f.count());
    const unacked = std.mem.indexOf(u8, json.items, "\"acknowledged\":false").?;
    const acked = std.mem.indexOf(u8, json.items, "\"acknowledged\":true").?;
    try t.expect(unacked < acked);
    try t.expect(std.mem.indexOf(u8, json.items, "BRAVO").? < std.mem.indexOf(u8, json.items, "ANNE").?);
}

// AN ALARM THE MARINER CANNOT SILENCE IS THE WORST BUG THIS FILE CAN HAVE.
// The words move while the danger stands still, and each new wording used to
// be a fresh alert with nobody's answer on it.
test "a keyed alert restated in different words keeps its acknowledgement" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();

    f.raise(keyed_first);
    const first = f.onlyId();
    try t.expect(f.broker.ackAlert(first));

    // The same vessel a second later. One alert, and it is the one the
    // mariner already answered, so nothing sounds.
    f.raise(keyed_again);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expectEqual(first, f.onlyId());

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":true") != null);
    // What the mariner reads is the last thing the plugin said.
    try t.expect(std.mem.indexOf(u8, json.items, "ANNE: CPA 170 m in 599 s") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "CPA 171 m") == null);
}

test "two keys are two alarms, and a key is not inferred for an unkeyed raise" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();

    f.raise(keyed_first);
    try t.expect(f.broker.ackAlert(f.onlyId()));

    // Another vessel closing is another decision. Its key is its own, so the
    // answer given to the first is not given to it.
    f.raise(keyed_other);
    try t.expectEqual(@as(usize, 2), f.count());
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":false") != null);

    // The same words with no key are a third alert. An identity a plugin gave
    // one alert is never guessed for another.
    f.raise("{\"severity\":\"alarm\",\"title\":\"AIS CPA alarm\"," ++
        "\"body\":\"899000101: CPA 171 m in 600 s\"}");
    try t.expectEqual(@as(usize, 3), f.count());
}

test "an acknowledged alert clears, and the condition returning sounds again" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(cpa_alarm);
    const first = f.onlyId();
    try t.expect(f.broker.ackAlert(first));

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);

    // Still held while it is fresh: the mariner can see what they silenced.
    try f.read(&json);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":true") != null);

    // Past the window it is gone, and the same words come back as a new alert
    // that nobody has answered.
    f.age();
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"alerts\":[]") != null);

    f.raise(cpa_alarm);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expect(f.onlyId() != first);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":false") != null);

    // An unacknowledged alarm never clears on its own.
    f.age();
    try f.read(&json);
    try t.expectEqual(@as(usize, 1), f.count());
}

test "a cleared alert that was answered goes, and the next raise sounds within the window" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(keyed_first);
    const first = f.onlyId();
    try t.expect(f.broker.ackAlert(first));

    const seq = f.seq();
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000101\"}");
    try t.expectEqual(@as(usize, 0), f.count());
    try t.expect(f.seq() != seq);

    f.raise(keyed_again);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expect(f.onlyId() != first);
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":false") != null);
}

test "a cleared alert that nobody answered stays until somebody does" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(keyed_first);
    const id = f.onlyId();
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000101\"}");
    try t.expectEqual(@as(usize, 1), f.count());

    // The condition comes back before the answer. It is the alert that still
    // sounds, so a condition that comes and goes does not fill the list.
    f.raise(keyed_again);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expectEqual(id, f.onlyId());

    // Over again, and now the answer. Nothing is left to hold, and the next
    // raise is a new alert.
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000101\"}");
    try t.expect(f.broker.ackAlert(id));
    try t.expectEqual(@as(usize, 0), f.count());
    f.raise(keyed_first);
    try t.expect(f.onlyId() != id);

    // Back before the answer, and the answer is to a danger that is there: the
    // alert is held, as it always was.
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000101\"}");
    f.raise(keyed_first);
    try t.expect(f.broker.ackAlert(f.onlyId()));
    try t.expectEqual(@as(usize, 1), f.count());
}

test "clearing ends one key of one plugin, and an unknown key is no error" {
    const f = try AlertFixture.init();
    defer f.deinit();
    var other = f.plugin;
    other.index = f.plugin.index + 1;
    f.raise(keyed_first);
    f.raise(keyed_other);
    _ = f.broker.raiseAlert(&other, keyed_first);
    for (f.broker.alerts.items) |*a| a.acknowledged = true;

    const seq = f.seq();
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:1\"}");
    f.broker.clearAlert(&f.plugin, "{}");
    f.broker.clearAlert(&f.plugin, "");
    try t.expectEqual(@as(usize, 3), f.count());
    try t.expectEqual(seq, f.seq());

    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000101\"}");
    try t.expectEqual(@as(usize, 2), f.count());
    try t.expectEqualStrings("cpa:899000102", f.broker.alerts.items[0].key);
    try t.expectEqual(other.index, f.broker.alerts.items[1].plugin);
}

test "an alert says where its vessel is, and one about no vessel says nothing" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise("{\"severity\":\"alarm\",\"key\":\"cpa:899000103\",\"title\":\"A\"}");
    f.raise("{\"severity\":\"alarm\",\"key\":\"anchor\",\"title\":\"B\"}");
    f.raise("{\"severity\":\"alarm\",\"title\":\"C\"}");
    const ids = [_]u64{ f.broker.alerts.items[0].id, f.broker.alerts.items[1].id, f.broker.alerts.items[2].id };
    // Nobody knows the vessel yet.
    for (ids) |id| try t.expect(f.broker.alertPlace(id, 0) == null);
    try f.ais.upsert(.{ .mmsi = 899000103, .lat = 1, .lon = 2, .ts_ms = 0 }, 1);
    const at = f.broker.alertPlace(ids[0], 73_000).?;
    try t.expectEqual([2]f64{ 2, 1 }, [2]f64{ at.lon, at.lat });
    try t.expectEqual(@as(i64, 73_000), at.age_ms);
    for ([_]u64{ ids[1], ids[2], 99 }) |id| try t.expect(f.broker.alertPlace(id, 0) == null);
}

test "a person in the water comes before the lost position, and that before a ship" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise("{\"severity\":\"alarm\",\"key\":\"cpa:899000103\",\"title\":\"ship\"}");
    _ = f.broker.hold(broker.host_index, broker.host_id, broker.lost_fix, true);
    f.raise("{\"severity\":\"alarm\",\"key\":\"cpa:972899001\",\"title\":\"person\"}");
    f.raise("{\"severity\":\"warning\",\"key\":\"cpa:972899002\",\"title\":\"less loud\"}");
    const read = try pl.Alerts.init(t.allocator);
    defer read.free();
    try f.broker.alertsRead(read);
    for ([_][]const u8{ "person", broker.lost_fix.title, "ship", "less loud" }, read.rows) |title, row| {
        try t.expectEqualStrings(title, std.mem.span(row.title));
    }
}

test "a long key clears what the same long key raised" {
    const f = try AlertFixture.init();
    defer f.deinit();
    const long: [max_alert_key + 9]u8 = comptime @splat('k');
    f.raise("{\"severity\":\"alarm\",\"key\":\"" ++ long ++ "\",\"title\":\"A\"}");
    try t.expect(f.broker.ackAlert(f.onlyId()));
    f.broker.clearAlert(&f.plugin, "{\"key\":\"" ++ long ++ "\"}");
    try t.expectEqual(@as(usize, 0), f.count());
}

test "a louder restatement takes back the acknowledgement" {
    const f = try AlertFixture.init();
    defer f.deinit();
    const words = "\"title\":\"Depth\",\"body\":\"3.1 m under the keel\"";
    f.raise("{\"severity\":\"warning\"," ++ words ++ "}");
    try t.expect(f.broker.ackAlert(f.onlyId()));

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);

    // The same words at the same level are the same condition, still answered.
    f.raise("{\"severity\":\"warning\"," ++ words ++ "}");
    try f.read(&json);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":true") != null);

    // Louder is news: one alert still, sounding again.
    f.raise("{\"severity\":\"alarm\"," ++ words ++ "}");
    try f.read(&json);
    try t.expectEqual(@as(usize, 1), f.count());
    try t.expect(std.mem.indexOf(u8, json.items, "\"severity\":\"alarm\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"acknowledged\":false") != null);
}

test "a payload the host cannot read still raises something" {
    const f = try AlertFixture.init();
    defer f.deinit();
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);

    // No severity is an alarm, and a body with no title is the title.
    f.raise("{\"body\":\"steering gear failure\"}");
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"severity\":\"alarm\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"title\":\"steering gear failure\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"body\":\"\"") != null);

    // Not JSON at all is shown as it arrived rather than dropped.
    f.raise("engine room fire");
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"title\":\"engine room fire\"") != null);

    // Nothing at all is nothing.
    f.raise("   ");
    try t.expectEqual(@as(usize, 2), f.count());
}

test "a long alert is cut on a character, and the wire stays parseable" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();

    var payload: std.ArrayList(u8) = .empty;
    defer payload.deinit(a);
    try payload.appendSlice(a, "{\"severity\":\"warning\",\"title\":\"");
    // Three bytes each, so a cut at the byte budget lands mid-character
    // unless it is backed off.
    for (0..max_alert_title) |_| try payload.appendSlice(a, "\u{00e5}");
    try payload.appendSlice(a, "\",\"body\":\"x\"}");
    f.raise(payload.items);

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    var parsed = try std.json.parseFromSlice(std.json.Value, a, json.items, .{});
    defer parsed.deinit();
    const title = parsed.value.object.get("alerts").?.array.items[0].object.get("title").?.string;
    try t.expect(title.len <= max_alert_title);
    try t.expect(std.unicode.utf8ValidateSlice(title));
}

test "a plugin cannot hold more live alerts than its budget" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();

    var payload: std.ArrayList(u8) = .empty;
    defer payload.deinit(a);
    for (0..max_alerts_per_plugin) |i| {
        payload.clearRetainingCapacity();
        try payload.print(a, "{{\"severity\":\"alarm\",\"title\":\"CPA\",\"body\":\"{d}\"}}", .{i});
        f.raise(payload.items);
    }
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());

    // One more, with every one of them unanswered: refused, and the alerts
    // already up are untouched. The plugin must know it, to try again.
    try t.expect(!f.offer("{\"severity\":\"alarm\",\"title\":\"CPA\",\"body\":\"over\"}"));
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(a);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"body\":\"over\"") == null);

    // An acknowledgement makes room: the oldest answered alert gives way to
    // the danger nobody has seen yet.
    var first: u64 = 0;
    {
        f.broker.mu.lock();
        first = f.broker.alerts.items[0].id;
        f.broker.mu.unlock();
    }
    try t.expect(f.broker.ackAlert(first));
    try t.expect(f.offer("{\"severity\":\"alarm\",\"title\":\"CPA\",\"body\":\"over\"}"));
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"body\":\"over\"") != null);
    try t.expect(std.mem.indexOf(u8, json.items, "\"body\":\"0\"") == null);
}

test "a person in the water has an alarm, also when nobody answered all others" {
    const f = try AlertFixture.init();
    defer f.deinit();
    var buf: [160]u8 = undefined;
    const ship = "{{\"severity\":\"alarm\",\"key\":\"cpa:{d}\",\"title\":\"CPA\",\"body\":\"{d}\"}}";
    for (0..max_alerts_per_plugin) |i| f.raise(try std.fmt.bufPrint(&buf, ship, .{ 899000000 + i, i }));
    const items = &f.broker.alerts.items;

    // One more ship: the danger of number 7 is over, so that one gives way.
    try t.expect(!f.offer("{\"severity\":\"alarm\",\"key\":\"cpa:899001000\",\"title\":\"CPA\"}"));
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000007\"}");
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"cpa:899001000\",\"title\":\"CPA\"}"));
    for (items.*) |a| try t.expect(!std.mem.eql(u8, a.key, "cpa:899000007"));

    // The person comes first, and the ship at the end of the list gives way.
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"distress:972000001\",\"title\":\"CPA\"}"));
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    for (items.*) |a| try t.expect(!std.mem.eql(u8, a.key, "cpa:899001000"));
    // A second person does not take the place of the first.
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"distress:972000002\",\"title\":\"CPA\"}"));
    var people: usize = 0;
    for (items.*) |a| people += @intFromBool(a.rank() == 0);
    try t.expectEqual(@as(usize, 2), people);

    // A warning is less than each of them.
    try t.expect(!f.offer("{\"severity\":\"warning\",\"key\":\"aton:899000400\",\"title\":\"A\"}"));
}

test "a ship that gave way to a person has its alarm again when there is room" {
    const f = try AlertFixture.init();
    defer f.deinit();
    var buf: [160]u8 = undefined;
    const ship = "{{\"severity\":\"alarm\",\"key\":\"cpa:{d}\",\"title\":\"CPA\",\"body\":\"{d}\"}}";
    for (0..max_alerts_per_plugin) |i| f.raise(try std.fmt.bufPrint(&buf, ship, .{ 899000000 + i, i }));
    const items = &f.broker.alerts.items;
    const last = "cpa:899000255";

    // Two persons, so two ships wait. The danger of one of them ends.
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"distress:972000001\",\"title\":\"A\"}"));
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"distress:972000002\",\"title\":\"A\"}"));
    try t.expectEqual(@as(usize, 2), f.broker.waiting.items.len);
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:899000254\"}");
    try t.expectEqual(@as(usize, 1), f.broker.waiting.items.len);
    // Said again, it is not refused, and it is still one.
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"" ++ last ++ "\",\"title\":\"CPA\"}"));
    try t.expectEqual(@as(usize, 1), f.broker.waiting.items.len);

    // The mariner answers one, so the ship is back, and it sounds as a new alarm.
    const newest = items.*[items.len - 1].id;
    try t.expect(f.broker.ackAlert(items.*[0].id));
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try f.read(&json);
    try t.expectEqual(@as(usize, 0), f.broker.waiting.items.len);
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    const back = items.*[items.len - 1];
    try t.expectEqualStrings(last, back.key);
    try t.expect(back.id > newest and !back.acknowledged and back.ended_ms == null);

    // A plugin that goes takes those that wait with it.
    try t.expect(f.offer("{\"severity\":\"alarm\",\"key\":\"distress:972000003\",\"title\":\"A\"}"));
    try t.expectEqual(@as(usize, 1), f.broker.waiting.items.len);
    f.broker.dropPlugin(0, 1000, .closed);
    try t.expectEqual(@as(usize, 0), f.broker.waiting.items.len);
}

test "a beacon that fell silent gives way only to another person" {
    const f = try AlertFixture.init();
    defer f.deinit();
    var buf: [160]u8 = undefined;
    const person = "{{\"severity\":\"alarm\",\"key\":\"distress:{d}\",\"title\":\"A\"}}";
    for (1..max_alerts_per_plugin) |i| f.raise(try std.fmt.bufPrint(&buf, person, .{972000000 + i}));
    f.raise("{\"severity\":\"alarm\",\"key\":\"cpa:899000001\",\"title\":\"CPA\"}");
    f.broker.clearAlert(&f.plugin, "{\"key\":\"distress:972000005\"}");
    const items = &f.broker.alerts.items;

    // No ship takes the place of the silent beacon.
    try t.expect(!f.offer("{\"severity\":\"alarm\",\"key\":\"cpa:899000002\",\"title\":\"CPA\"}"));
    // A person takes that of a ship first, and then that of the silent beacon.
    for ([_]usize{ 1, 0 }, 0..) |silent, i| {
        try t.expect(f.offer(try std.fmt.bufPrint(&buf, person, .{972000900 + i})));
        var n: usize = 0;
        for (items.*) |a| n += @intFromBool(std.mem.eql(u8, a.key, "distress:972000005"));
        try t.expectEqual(silent, n);
    }
    // All are persons in need now.
    try t.expect(!f.offer(try std.fmt.bufPrint(&buf, person, .{972000999})));
}

test "a clear can say what happened, and only a person who has not answered reads it" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();
    for ([_][]const u8{ "cpa:1", "cpa:2" }) |key| {
        var json: [128]u8 = undefined;
        f.raise(try std.fmt.bufPrint(&json, "{{\"severity\":\"alarm\",\"key\":\"{s}\",\"title\":\"CPA\",\"body\":\"it comes\"}}", .{key}));
    }
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:1\",\"body\":\"it came near\"}");
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:2\"}");
    // The first clear is the one that says what happened.
    f.broker.clearAlert(&f.plugin, "{\"key\":\"cpa:1\",\"body\":\"later words\"}");
    const out = try pl.Alerts.init(a);
    defer out.free();
    try f.broker.alertsRead(out);
    try t.expectEqual(@as(usize, 2), out.rows.len);
    for (out.rows) |row| {
        try t.expect(row.ended != 0);
        try t.expectEqualStrings("CPA", std.mem.span(row.title));
    }
    try t.expectEqualStrings("it came near", std.mem.span(out.rows[0].body));
    try t.expectEqualStrings("it comes", std.mem.span(out.rows[1].body));
}

test "an alarm says when its danger ended, and stands below a danger that is there" {
    const a = t.allocator;
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(keyed_first);
    f.raise(keyed_other);
    const items = &f.broker.alerts.items;
    const first = items.*[0].id;
    const out = try pl.Alerts.init(a);
    defer out.free();
    try f.broker.alertsRead(out);
    const before = out.seq;
    try t.expectEqual(first, out.rows[0].id);
    for (out.rows) |r| try t.expectEqual(@as(i64, 0), r.ended);

    // The shell reads again, or nobody sees it. Said two times, the first time counts.
    var clear: [96]u8 = undefined;
    const over = try std.fmt.bufPrint(&clear, "{{\"key\":\"{s}\"}}", .{items.*[0].key});
    f.broker.clearAlert(&f.plugin, over);
    const ended = items.*[0].ended_ms.?;
    items.*[0].ended_ms = ended - 5_000;
    f.broker.clearAlert(&f.plugin, over);
    try t.expectEqual(ended - 5_000, items.*[0].ended_ms.?);
    const after = try pl.Alerts.init(a);
    defer after.free();
    try f.broker.alertsRead(after);
    try t.expect(after.seq > before);
    try t.expectEqual(first, after.rows[1].id);
    try t.expectEqual(ended - 5_000, after.rows[1].ended);
    try t.expectEqual(@as(c_int, 0), after.rows[1].acknowledged);

    // The danger is back before the answer: the same alarm, and first again.
    f.raise(keyed_first);
    const back = try pl.Alerts.init(a);
    defer back.free();
    try f.broker.alertsRead(back);
    try t.expect(back.seq > after.seq);
    try t.expectEqual(first, back.rows[0].id);
    try t.expectEqual(@as(i64, 0), back.rows[0].ended);
}

// AN ORPHANED ALARM IS A LIE. Whatever raised it is no longer watching the
// condition, so it can never say the condition has passed.
test "a plugin that goes takes its alerts with it" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(cpa_alarm);
    f.broker.dropPlugin(0, 1000, .closed);

    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(t.allocator);
    try f.read(&json);
    try t.expect(std.mem.indexOf(u8, json.items, "\"alerts\":[]") != null);
}

test "a plugin that stops with every alarm unanswered still has the alarm of the host" {
    const f = try AlertFixture.init();
    defer f.deinit();
    for (0..max_alerts_per_plugin) |i| {
        var buf: [96]u8 = undefined;
        f.raise(try std.fmt.bufPrint(&buf, "{{\"severity\":\"alarm\",\"title\":\"CPA\",\"body\":\"{d}\"}}", .{i}));
    }
    f.broker.dropPlugin(0, 1000, .broke);
    try t.expectEqual(@as(usize, max_alerts_per_plugin), f.count());
    f.broker.alarmStopped(0, "AIS", true, .again);
    f.broker.alarmStopped(0, "AIS", true, .again);
    try t.expectEqual(@as(usize, max_alerts_per_plugin + 1), f.count());
}

test "revoking alerts.raise takes back what it raised" {
    const f = try AlertFixture.init();
    defer f.deinit();
    f.raise(cpa_alarm);
    try t.expectEqual(@as(usize, 1), f.count());

    // A capability the plugin still holds leaves the alert where it is.
    f.broker.withdraw(0, .overlay_draw, 1000);
    try t.expectEqual(@as(usize, 1), f.count());

    f.broker.withdraw(0, .alerts_raise, 1000);
    try t.expectEqual(@as(usize, 0), f.count());
}

test "the typed alerts say what the JSON says" {
    const a = t.allocator;
    const fx = try AlertFixture.init();
    defer fx.deinit();

    fx.raise(
        \\{"severity":"alarm","title":"AIS CPA alarm","body":"ANNE: CPA 124 m in 585 s"}
    );
    fx.raise(
        \\{"severity":"warning","title":"Depth","body":"3.1 m under the keel"}
    );

    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(a);
    try fx.read(&text);

    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const doc = try std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), text.items, .{});

    const read = try pl.Alerts.init(a);
    defer read.free();
    try fx.broker.alertsRead(read);

    try t.expectEqual(@as(u64, @intCast(doc.object.get("seq").?.integer)), read.seq);
    const list = doc.object.get("alerts").?.array;
    try t.expectEqual(list.items.len, read.rows.len);
    for (list.items, read.rows) |item, got| {
        const o = item.object;
        try t.expectEqual(@as(u64, @intCast(o.get("id").?.integer)), got.id);
        try t.expectEqualStrings(o.get("plugin").?.string, std.mem.span(got.plugin));
        try t.expectEqualStrings(o.get("title").?.string, std.mem.span(got.title));
        try t.expectEqualStrings(o.get("body").?.string, std.mem.span(got.body));
        try t.expectEqualStrings(o.get("severity").?.string, @tagName(got.severity));
        try t.expectEqual(o.get("acknowledged").?.bool, got.acknowledged != 0);
        try t.expectEqual(o.get("raised").?.integer, got.raised);
        try t.expectEqual(o.get("ended").?.integer, got.ended);
    }
}

test "the typed alerts keep the order the shell draws" {
    const a = t.allocator;
    const fx = try AlertFixture.init();
    defer fx.deinit();

    fx.raise(
        \\{"severity":"notice","title":"A","body":"a"}
    );
    fx.raise(
        \\{"severity":"alarm","title":"B","body":"b"}
    );
    fx.raise(
        \\{"severity":"warning","title":"C","body":"c"}
    );

    const read = try pl.Alerts.init(a);
    defer read.free();
    try fx.broker.alertsRead(read);

    // The loudest first among what nobody has answered.
    try t.expectEqual(@as(usize, 3), read.rows.len);
    try t.expectEqualStrings("B", std.mem.span(read.rows[0].title));
    try t.expectEqualStrings("C", std.mem.span(read.rows[1].title));
    try t.expectEqualStrings("A", std.mem.span(read.rows[2].title));
}

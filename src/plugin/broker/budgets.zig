//! What one plugin may take, and the record the host keeps of it.
//!
//! `Plugin` is the state a native reaches through the calling instance's user
//! data: its grants and the meter below.

const std = @import("std");

const broker = @import("../broker.zig");
const caps = @import("caps.zig");
const queue = @import("queue.zig");
const testing = @import("testing.zig");

const vstore = @import("../store.zig");

const Broker = broker.Broker;
const Caps = caps.Caps;
const Kind = caps.Kind;
const SourceId = vstore.SourceId;
const level_err = caps.level_err;
const level_warn = caps.level_warn;
const max_queued = queue.max_queued;
const monoMs = broker.monoMs;

// ---- the budget ------------------------------------------------------------
//
// It is metered per plugin, so a plugin that floods the wire costs its neighbours
// nothing. Each breach is said in the log.

/// Sustained bytes per second one plugin may hand the host to put on the wire.
///
/// The allowance is a bucket that refills at this rate and holds one second's
/// worth: a plugin that sends a 300 KB batch and then goes quiet is not
/// flooding, and one that sends 300 KB every 100 ms is. It counts what the
/// plugin ASKS to send. Bytes arriving are not metered — a plugin does not
/// choose how fast its gateway talks.
pub const default_wire_bytes_per_s: i64 = 1024 * 1024;

/// How often a breach that keeps happening is said again. The first one is
/// said at once; after that, once a minute, so a plugin being throttled for
/// flooding the log cannot flood the log with the news.
pub const budget_say_ms: i64 = 60_000;

/// The metered ceilings, per plugin. The shipped numbers are the defaults and
/// nothing in the app moves them.
///
/// They are settable because a HARNESS drives a plugin harder than any mariner
/// would: the host tests that count a fixture's log lines as proof its handler
/// ran to the end need a fixture that may log once per event, which is fifty a
/// second. The budgets themselves are proved by the tests that are about them.
pub const Budgets = struct {
    wire_bytes_per_s: i64 = default_wire_bytes_per_s,

    /// What may go out in one go. One second's worth.
    pub fn wireBurst(self: Budgets) i64 {
        return self.wire_bytes_per_s;
    }
};

/// A budget that a plugin can run into.
pub const Budget = enum { wire };

/// What a plugin has brought since the app started.
pub const Brought = struct { position: bool = false, ships: bool = false };

/// What a native needs to know about its caller. There is one per plugin.
pub const Plugin = struct {
    broker: *Broker,
    /// Index into the host's registry. Tags queued events.
    index: u32,
    /// Manifest id, e.g. "org.beetlebug.nmea0183". Borrowed from the host and
    /// used as the overlay namespace.
    id: []const u8,
    /// This plugin's provenance in the vessel and AIS stores, and the first id
    /// of the block the host reserved for it.
    source: SourceId,
    /// Ids in that block, `source` included. A plugin that declares a
    /// connection list gets one more for every row the list holds, so two
    /// gateways on one plugin are two sources the store arbitrates between
    /// instead of one slot they overwrite in turn.
    source_span: u32 = 1,
    caps: Caps,
    /// What the MANIFEST asked for, which `caps` is the granted subset of.
    /// Kept only so a refusal can say which of the two it is: a capability the
    /// plugin never asked for, or one the mariner switched off.
    asked: Caps = Caps.empty,
    /// The hostnames `http_fetch` may reach, from the manifest's `net.http`
    /// grant. Borrowed from the host's manifest, like `id`. Empty means the
    /// plugin may reach nothing, which is what an ungranted plugin has.
    http_hosts: []const []const u8 = &.{},
    /// The same for `ws_connect`, from the `net.ws` grant.
    ws_hosts: []const []const u8 = &.{},
    /// The addresses `tcp_connect` may dial, from the `net.tcp-client` grant.
    /// The `local` token stands for the boat's own network; see `isLocalHost`.
    tcp_addrs: []const []const u8 = &.{},
    /// The ports `udp_open` may bind, from the `net.udp` grant.
    udp_ports: []const u16 = &.{},
    /// False once the plugin has trapped or been shut down: natives from an
    /// in-flight call still work, but nothing new is delivered.
    enabled: bool = true,
    /// What it has brought since the app started, for the words of the alarm when
    /// it stops for good. A restart keeps this. Only the thread of the plugin
    /// writes and reads it.
    brought: Brought = .{},
    /// Wall clock, when the person last changed it or took a right from it, or null
    /// when it gave a position since. See `Broker.dropSwitchedOff`.
    fix_off_ms: ?i64 = null,
    /// Calls refused for want of a capability. The smoke test asserts on this.
    denied: u32 = 0,

    // -- the budgets ---------------------------------------------------------

    /// The budgets it has already been told about, so a breach that keeps happening is
    /// not said every time.
    budgets_seen: std.EnumSet(Budget) = std.EnumSet(Budget).empty,
    budget_said_ms: i64 = 0,
    /// Bytes left in the wire allowance, and when it was last topped up. A
    /// zero clock means untouched, and the first charge fills the bucket.
    wire_tokens: i64 = 0,
    wire_ms: i64 = 0,
    /// Sends refused over the wire allowance.
    wire_throttled: u64 = 0,

    /// The store source one published batch belongs to. `place` is a
    /// connection's place in the mariner's list, counting from one; zero is
    /// the plugin publishing as itself.
    ///
    /// The block is consecutive and the store elects in registration order, so
    /// a lower place outranks a higher one: the gateway at the top of the
    /// Connections list holds a path while its values are fresh, and the next
    /// one down takes over when they go stale. A place past the block is out
    /// of range and answers with the plugin's own id, so a numbering fault
    /// loses the provenance while the value still lands.
    pub fn sourceAt(self: *const Plugin, place: u32) SourceId {
        return if (place == 0 or place >= self.source_span) self.source else self.source + place;
    }

    /// Record a budget breach, and say it out loud. The first breach of a budget goes out at error level so no log
    /// filter can hide it; after that, once a minute.
    pub fn noteBudget(self: *Plugin, which: Budget, comptime fmt: []const u8, args: anytype) void {
        const first = !self.budgets_seen.contains(which);
        const now = monoMs();
        if (!first and now - self.budget_said_ms < budget_say_ms) return;
        self.budgets_seen.insert(which);
        self.budget_said_ms = now;
        self.broker.say(if (first) level_err else level_warn, self.id, fmt, args);
    }

    /// Charge `n` bytes to the wire allowance. False when it is spent, and the
    /// caller answers -1: this is the only place a send is refused for pace
    /// rather than for a grant, so it does not count as a denied call.
    pub fn chargeWire(self: *Plugin, call: []const u8, n: usize) bool {
        const b = self.broker.budgets;
        refill(&self.wire_tokens, &self.wire_ms, monoMs(), b.wire_bytes_per_s, b.wireBurst());
        const want: i64 = @intCast(n);
        if (want <= self.wire_tokens) {
            self.wire_tokens -= want;
            return true;
        }
        self.wire_throttled += 1;
        self.noteBudget(
            .wire,
            "throttled: {s} of {d} bytes is over the {d} KiB/s wire budget ({d} call{s} throttled)",
            .{ call, n, @divTrunc(b.wire_bytes_per_s, 1024), self.wire_throttled, plural(self.wire_throttled) },
        );
        return false;
    }
};

fn plural(n: u64) []const u8 {
    return if (n == 1) "" else "s";
}

/// A token bucket: `tokens` tops up at `per_s` a second, capped at `burst`.
/// A zero clock is a bucket nobody has drawn on yet, and it starts full.
///
/// `since` moves only by the time actually turned into tokens, never simply to
/// `now`. A caller arriving every few milliseconds would otherwise convert an
/// elapsed span too short to be worth a whole token, keep the remainder of
/// nothing, and never refill at all.
fn refill(tokens: *i64, since: *i64, now: i64, per_s: i64, burst: i64) void {
    if (since.* == 0) {
        since.* = now;
        tokens.* = burst;
        return;
    }
    const elapsed = now - since.*;
    if (elapsed <= 0) return;
    const gained = @divTrunc(elapsed * per_s, 1000);
    if (gained <= 0) return;
    tokens.* = @min(burst, tokens.* + gained);
    since.* += @divTrunc(gained * 1000, per_s);
}

const t = std.testing;
const Fixture = testing.Fixture;

test "the wire budget throttles at its ceiling and says so" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    var p = Plugin{ .broker = b, .index = 0, .id = "org.example.firehose", .source = 1, .caps = Caps.empty };
    // One second's worth goes out in a burst; the byte after it does not. The
    // bucket's clock is pinned AHEAD of now, so no elapsed time exists to
    // refill from and what is measured is the ceiling and not the wall clock.
    const frozen = monoMs() + 60_000;
    p.wire_ms = frozen;
    p.wire_tokens = b.budgets.wireBurst();
    const chunk: usize = 64 * 1024;
    const burst: usize = @intCast(b.budgets.wireBurst());
    var sent: usize = 0;
    while (sent < burst) : (sent += chunk) {
        try t.expect(p.chargeWire("tcp_send", chunk));
    }
    try t.expect(!p.chargeWire("tcp_send", chunk));
    try t.expectEqual(@as(u64, 1), p.wire_throttled);

    try t.expect(fx.sink.has("over the 1024 KiB/s wire budget"));
    // It is a pace refusal, not a grant refusal, so it does not count denied.
    try t.expectEqual(@as(u32, 0), p.denied);

    // A second of quiet buys the allowance back.
    p.wire_ms = monoMs() - 1000;
    try t.expect(p.chargeWire("tcp_send", chunk));
}

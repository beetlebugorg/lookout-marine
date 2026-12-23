//! How a sleeping frame loop starts again when a plugin has something new.
//!
//! With no wake function, the loop of a shell looks four times each second for
//! as long as a plugin runs (`shell/frame.zig`, `poll_ms`), because a plugin sends no
//! gesture. With one, the loop stops after `quiet_ms` with no news, and the
//! next news calls the function.
//!
//! The function is called once for each stop of the loop, not once for each
//! message: a boat sends tens of messages a second, and a loop that runs sees
//! them anyway.

const std = @import("std");
const Lock = @import("lock.zig").Lock;

pub const Fn = *const fn (user: ?*anyopaque) callconv(.c) void;

/// How long the loop looks on after the last news. A value of the vessel store
/// is stale after 5 s and own ship is carried forward for a time after its last
/// fix. Both are changes that come with no message, so the loop must still run
/// then.
pub const quiet_ms: i64 = 6_000;

pub const Wake = struct {
    /// Held during a call of `func`, so none runs after `set` returns.
    lock: Lock = .{},
    func: ?Fn = null,
    user: ?*anyopaque = null,
    asleep: std.atomic.Value(bool) = .init(false),
    news_ms: std.atomic.Value(i64) = .init(0),

    pub fn set(self: *Wake, func: ?Fn, user: ?*anyopaque) void {
        self.lock.lock();
        defer self.lock.unlock();
        self.func = func;
        self.user = user;
    }

    /// A plugin has something new. From any thread.
    pub fn news(self: *Wake, now_ms: i64) void {
        self.news_ms.store(now_ms, .seq_cst);
        if (!self.asleep.swap(false, .seq_cst)) return;
        self.lock.lock();
        defer self.lock.unlock();
        if (self.func) |f| f(self.user);
    }

    /// Before the loop decides if it stops. News from here on calls `func`,
    /// so none falls between the decision and the stop.
    pub fn deciding(self: *Wake) void {
        self.asleep.store(true, .seq_cst);
    }

    /// After the decision.
    pub fn decided(self: *Wake, stops: bool) void {
        if (!stops) self.asleep.store(false, .seq_cst);
    }

    /// If the loop must look for news on its own.
    pub fn mustPoll(self: *Wake, now_ms: i64) bool {
        self.lock.lock();
        defer self.lock.unlock();
        return self.func == null or now_ms - self.news_ms.load(.seq_cst) < quiet_ms;
    }
};

// ---- tests ---------------------------------------------------------------------

const t = std.testing;

fn count(user: ?*anyopaque) callconv(.c) void {
    const n: *u32 = @ptrCast(@alignCast(user.?));
    n.* += 1;
}

test "with no function the loop polls for as long as it did" {
    var w: Wake = .{};
    try t.expect(w.mustPoll(1_000_000));
    w.deciding();
    w.news(5);
}

test "news calls the function once for each stop of the loop" {
    var w: Wake = .{};
    var n: u32 = 0;
    w.set(count, &n);
    // The loop runs.
    w.news(1000);
    try t.expectEqual(0, n);
    // It decides to run on, and then to stop.
    w.deciding();
    w.decided(false);
    w.news(1001);
    try t.expectEqual(0, n);
    w.deciding();
    w.decided(true);
    w.news(9000);
    w.news(9001);
    try t.expectEqual(1, n);
    w.set(null, null);
    w.deciding();
    w.news(9002);
    try t.expectEqual(1, n);
}

test "news between the decision and the stop is not lost" {
    var w: Wake = .{};
    var n: u32 = 0;
    w.set(count, &n);
    w.deciding();
    w.news(1000);
    w.decided(true);
    try t.expectEqual(1, n);
}

test "the loop looks on until the last value is stale" {
    var w: Wake = .{};
    var n: u32 = 0;
    w.set(count, &n);
    w.news(10_000);
    try t.expect(w.mustPoll(10_000 + quiet_ms - 1));
    try t.expect(!w.mustPoll(10_000 + quiet_ms));
}

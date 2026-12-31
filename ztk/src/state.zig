//! The state of the chart after a frame: a copy that the main thread reads.
//!
//! The chart thread fills one `State` after each frame and gives it to
//! `Shared.put`. The main thread takes the last whole one with `Shared.get`.
//! The lock is held only for the copy, never during a frame, so a button never
//! waits for the graphics card.

const std = @import("std");
const ztcl = @import("ztcl");
const c = @import("c.zig");
const Event = @import("answer.zig").Event;
const Data = @import("answer.zig").Data;
const Pictures = @import("pictures.zig").State;

/// `follow` and `courseup`: off, on, or on and waiting for a position.
pub const Mode = enum { off, on, waiting };
pub const Status = enum { none, opening, open, failed };
/// `lookout_fix_state`
pub const Fix = enum { none, lost, live };

pub const max_pins = 64;
/// A place that a screen follows, in points of the chart widget.
pub const Pin = struct { id: u32 = 0, x: f32 = 0, y: f32 = 0 };

/// The paths of `boat value` that the chart thread reads after each frame.
pub const max_values = 128;
/// A number of the boat. `at` is the time of its last word, on the clock of the
/// chart thread in milliseconds, so its age grows with no new frame.
pub const Reading = struct { fix: Fix = .none, value: ?f64 = null, at: ?i64 = null };

/// The languages of the names on the charts, more than any chart has.
pub const max_languages = 16;

pub const State = struct {
    /// `opening` and `failed` tell of the last `open`. A chart that was there
    /// before it stays, so `ready` says if there is a chart at all.
    status: Status = .none,
    ready: bool = false,
    /// The count of the `open` that ended, well or not.
    opens: u32 = 0,
    /// The count of the cores that started. A new one has no plugin of the app in it, and
    /// more files in an open chart start none.
    cores: u32 = 0,
    reason: [160]u8 = @splat(0),
    reason_len: u8 = 0,
    building: bool = false,
    /// The producer withdrew the chart.
    withdrawn: bool = false,
    /// How many chart files did not open, or failed while they were drawn.
    refused: u32 = 0,
    /// How many chart files still open behind the picture
    waiting: u32 = 0,
    /// Another number when other files are refused or lack an update
    faults: u32 = 0,
    /// The colors of the picture, day, dusk, or night
    scheme: c_int = 0,
    view: c.View = .{},
    scale: f64 = 0,
    overscale: f64 = 1,
    /// The zoom at which a more detailed chart comes, or 0
    finer: f64 = 0,
    pins: [max_pins]Pin = @splat(.{}),
    pin_count: u8 = 0,
    follow: Mode = .off,
    courseup: Mode = .off,
    fix: Fix = .none,
    lon: f64 = 0,
    lat: f64 = 0,
    values: [max_values]Reading = @splat(.{}),
    /// Codes of three letters, with a 0 at the end
    languages: [max_languages][4]u8 = @splat(@splat(0)),
    language_count: u8 = 0,
    pictures: Pictures = .{},

    /// The events for the parts that are different in `b`.
    pub fn changes(a: *const State, b: *const State) Event.Set {
        var s: Event.Set = .{};
        s.LookoutView = !std.meta.eql(a.view, b.view) or a.scale != b.scale or a.overscale != b.overscale or a.finer != b.finer or
            a.pin_count != b.pin_count or !std.meta.eql(a.pins, b.pins) or a.ready != b.ready;
        s.LookoutFollow = a.follow != b.follow or a.courseup != b.courseup;
        s.LookoutChart = a.status != b.status or a.opens != b.opens or a.ready != b.ready or a.building != b.building or a.withdrawn != b.withdrawn or a.refused != b.refused or a.faults != b.faults or a.waiting != b.waiting or
            a.language_count != b.language_count or !std.meta.eql(a.languages, b.languages) or
            !std.mem.eql(u8, a.reasonText(), b.reasonText());
        s.LookoutMariner = a.scheme != b.scheme;
        s.LookoutRaster = !std.meta.eql(a.pictures, b.pictures);
        s.LookoutBoat = a.fix != b.fix or a.lon != b.lon or a.lat != b.lat;
        // A word that says the same again is no event: only its age changed.
        for (a.values, b.values) |x, y| {
            if (x.fix != y.fix or x.value != y.value) s.LookoutBoat = true;
        }
        return s;
    }

    pub fn reasonText(s: *const State) []const u8 {
        return s.reason[0..s.reason_len];
    }

    pub fn setReason(s: *State, text: []const u8) void {
        var n = @min(text.len, s.reason.len);
        // Not in the middle of a character.
        while (n > 0 and n < text.len and text[n] & 0xc0 == 0x80) n -= 1;
        @memcpy(s.reason[0..n], text[0..n]);
        s.reason_len = @intCast(n);
    }
};

/// A list that the chart thread changes and the main thread reads, such as the
/// value of `alert list`: an alarm must not wait for a question.
pub const List = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    lock: std.Io.Mutex = .init,
    arena: std.heap.ArenaAllocator.State = .{},
    list: []const Data = &.{},

    /// Takes `arena`, which has `list`. A pointer, because a copy that is made
    /// before the list is ready does not know the last memory of the arena.
    pub fn put(s: *List, arena: *std.heap.ArenaAllocator, list: []const Data) void {
        var old: std.heap.ArenaAllocator = undefined;
        {
            s.lock.lockUncancelable(s.io);
            defer s.lock.unlock(s.io);
            old = s.arena.promote(s.gpa);
            s.arena = arena.state;
            s.list = list;
        }
        old.deinit();
    }

    pub fn value(s: *List, it: *ztcl.Interp) ztcl.Error!ztcl.Value {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        return (Data{ .list = s.list }).value(it);
    }

    /// Frees the list. An empty one takes its place.
    pub fn deinit(s: *List) void {
        var none: std.heap.ArenaAllocator = .init(s.gpa);
        s.put(&none, &.{});
    }
};

pub const Shared = struct {
    io: std.Io,
    lock: std.Io.Mutex = .init,
    state: State = .{},

    pub fn put(s: *Shared, new: *const State) void {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        s.state = new.*;
    }

    pub fn get(s: *Shared) State {
        s.lock.lockUncancelable(s.io);
        defer s.lock.unlock(s.io);
        return s.state;
    }
};

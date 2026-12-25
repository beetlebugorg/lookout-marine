//! What the core has for the plugins that this app runs: the events of their connections,
//! and the ships. The chart thread puts it here, and the main thread takes it with
//! `lookout::guest`.

const std = @import("std");
const ztcl = @import("ztcl");
const c = @import("c.zig");
const Value = ztcl.Value;

pub const Guests = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    lock: std.Io.Mutex = .init,
    // Under `lock`:
    events: std.ArrayList(Event) = .empty,
    bytes: usize = 0,
    ships: std.ArrayList(c.Ship) = .empty,
    /// When the list of ships was made, on the clock of the app
    at: std.Io.Timestamp = .zero,
    /// Somebody asked for the ships, so the chart thread reads them.
    asked: std.atomic.Value(bool) = .init(false),
    /// Only the chart thread: the number of the list that is here
    seq: ?u64 = null,

    const Event = struct { id: []const u8, handle: i64, kind: c.GuestEvent.Kind, status: c_int, data: []const u8 };
    /// With more the core keeps the rest, and reads no more from the network.
    const most_events = 256;
    const most_bytes = 1 << 20;

    pub fn deinit(g: *Guests) void {
        for (g.events.items) |e| g.free(e);
        g.events.clearAndFree(g.gpa);
        g.ships.clearAndFree(g.gpa);
        g.bytes = 0;
    }

    fn free(g: *Guests, e: Event) void {
        g.gpa.free(e.id);
        g.gpa.free(e.data);
    }

    /// Takes what is new from the core, and says if there is something. Only the chart
    /// thread.
    pub fn read(g: *Guests, api: *const c.Api, h: *c.Handle) bool {
        g.lock.lockUncancelable(g.io);
        defer g.lock.unlock(g.io);
        var new = false;
        while (g.events.items.len < most_events and g.bytes < most_bytes) {
            var e: c.GuestEvent = undefined;
            if (api.guest_next(h, &e) == 0) break;
            g.add(e) catch break;
            new = true;
        }
        return new;
    }

    fn add(g: *Guests, e: c.GuestEvent) !void {
        try g.events.ensureUnusedCapacity(g.gpa, 1);
        const id = try g.gpa.dupe(u8, e.id[0..e.id_len]);
        errdefer g.gpa.free(id);
        const data = try g.gpa.dupe(u8, e.data[0..e.len]);
        g.events.appendAssumeCapacity(.{ .id = id, .handle = e.handle, .kind = e.kind, .status = e.status, .data = data });
        g.bytes += data.len;
    }

    /// All events as `{ID HANDLE KIND STATUS BYTES}`. Only the main thread.
    pub fn take(g: *Guests, it: *ztcl.Interp) ztcl.Error!Value {
        const a = it.alloc();
        g.lock.lockUncancelable(g.io);
        defer g.lock.unlock(g.io);
        const out = try a.alloc(Value, g.events.items.len);
        for (g.events.items, out) |e, *o| {
            const words = try a.alloc(Value, 5);
            words[0..5].* = .{
                .{ .str = try a.dupe(u8, e.id) },
                .{ .int = e.handle },
                .{ .str = switch (e.kind) {
                    .opened => "opened",
                    .data => "data",
                    .closed, _ => "closed",
                } },
                .{ .int = e.status },
                try ztcl.value.newBytes(a, try a.dupe(u8, e.data)),
            };
            o.* = try ztcl.value.newList(a, words);
        }
        for (g.events.items) |e| g.free(e);
        g.events.clearRetainingCapacity();
        g.bytes = 0;
        return ztcl.value.newList(a, out);
    }

    /// Reads the ships when they changed, and says if they did. Only the chart thread.
    pub fn readShips(g: *Guests, api: *const c.Api, h: *c.Handle) bool {
        if (!g.asked.load(.acquire)) return false;
        var seq: u64 = 0;
        const n = api.ships(h, null, 0, &seq);
        if (g.seq == seq) return false;
        g.lock.lockUncancelable(g.io);
        defer g.lock.unlock(g.io);
        g.ships.resize(g.gpa, n) catch return false;
        // One can go between the two calls.
        const has = api.ships(h, g.ships.items.ptr, n, &seq);
        g.ships.items.len = @min(n, has);
        g.at = .now(g.io, .awake);
        g.seq = seq;
        return true;
    }

    /// The ships of a chart that closed are gone.
    pub fn forget(g: *Guests) void {
        g.lock.lockUncancelable(g.io);
        defer g.lock.unlock(g.io);
        g.ships.clearRetainingCapacity();
        g.seq = null;
    }

    /// `{FIELDS NAMES}`: 13 numbers for each ship in the order of `ship-field`, and the
    /// name of each MMSI that has one. Only the main thread.
    pub fn shipsValue(g: *Guests, it: *ztcl.Interp) ztcl.Error!Value {
        const a = it.alloc();
        g.asked.store(true, .release);
        g.lock.lockUncancelable(g.io);
        defer g.lock.unlock(g.io);
        const since = @as(f64, @floatFromInt(g.at.durationTo(.now(g.io, .awake)).toMilliseconds())) / 1000;
        var numbers: std.ArrayList(Value) = .empty;
        var names: std.ArrayList(Value) = .empty;
        for (g.ships.items) |s| {
            try numbers.appendSlice(a, &.{
                .{ .int = s.mmsi },                    .{ .double = s.lat },                .{ .double = s.lon },
                .{ .double = s.speed },                .{ .double = s.course },             .{ .double = s.heading },
                .{ .double = s.age + since },          .{ .int = s.kind },                  .{ .int = s.aid },
                .{ .int = s.virtual_aid },             .{ .int = s.off_place },             .{ .int = s.distress },
                .{ .int = s.@"test" },
            });
            if (s.name_len > 0) try names.appendSlice(a, &.{ .{ .int = s.mmsi }, .{ .str = try a.dupe(u8, s.name[0..@min(s.name_len, s.name.len)]) } });
        }
        const out = try a.alloc(Value, 2);
        out[0] = try ztcl.value.newList(a, numbers.items);
        out[1] = try ztcl.value.newList(a, names.items);
        return ztcl.value.newList(a, out);
    }
};

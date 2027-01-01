//! The connections that a person keeps in a list of the settings: the gateways of a boat,
//! or the servers of Signal K. It dials them, tries again, and says how each one goes.
//! The plugin reads the bytes.
//!
//!   const Links = lookout.Links(struct {
//!       pub const list = "connections";                 // the key in the manifest
//!       pub const State = struct { line: Line = .{} };  // what the plugin keeps for each
//!       pub fn data(link: *Links.Link, bytes: []const u8) void { ... link.count(1); }
//!   });
//!   export fn work_init() void { Links.start(); }
//!
//! These may be there too:
//!
//!   address: []const []const u8    the fields that say where it is, `host` and `port`. A
//!                                  change of one of them dials again. `enabled` always does.
//!   dial(link, callback) Handle    dials in another way than with TCP to these two
//!   opened(link), closed(link)
//!   gone(link)                     the person switched it off, changed its address, or
//!                                  removed it. `state` goes after this.
//!   changed(link)                  the person changed a field, or the list began
//!   note(link) []const u8          words after the rate
//!   beat()                         every 2 seconds, after the state of each one
//!   counts: []const u8             what `link.count` counts, "msg"
//!   none: []const u8               the words for an empty list
//!
//! A connection stays as it is when the person changes another one, or its name. The ID of
//! an item is the source for `publish` too, and the app takes values in the order of the list.

const std = @import("std");
const boat = @import("boat.zig");

/// The app allows this many in one list.
const most = 8;
/// After the end of a connection, and between two looks at all of them
const again_s = 2.0;
/// A source that loses its power closes nothing. A GPS sends each second and a ship of
/// class B every 30, so after this long the connection is dead.
const silent_s = 30.0;

pub fn Links(comptime P: type) type {
    return struct {
        const address: []const []const u8 = if (@hasDecl(P, "address")) P.address else &.{ "host", "port" };
        const noun = if (@hasDecl(P, "counts")) P.counts else "msg";

        pub const Link = struct {
            state: P.State = .{},
            /// Off, or with no address: nobody dials it.
            on: bool = false,
            up: bool = false,

            used: bool = false,
            seen: bool = false,
            name: Text = .{},
            where: Text = .{},
            handle: boat.Handle = .none,
            retry: boat.Handle = .none,
            failures: u32 = 0,
            heard: f64 = 0,
            counted: u32 = 0,

            /// The ID of its item, which is its source for `publish` too
            pub fn id(l: *const Link) []const u8 {
                return l.name.get();
            }
            /// A field of its item
            pub fn field(l: *const Link, key: []const u8, out: []u8) []u8 {
                var room: [128]u8 = undefined;
                return boat.setting(std.fmt.bufPrint(&room, P.list ++ "/{s}/{s}", .{ l.id(), key }) catch return out[0..0], out);
            }
            pub fn send(l: *const Link, bytes: []const u8) bool {
                return l.up and boat.send(l.handle, bytes);
            }
            /// `n` more messages came.
            pub fn count(l: *Link, n: u32) void {
                l.counted += n;
            }
            /// Ends it, and dials again after 2 seconds.
            pub fn drop(l: *Link) void {
                hang(l);
                ended(l);
            }
        };

        var links: [most]Link = @splat(.{});
        var piece: [65536]u8 = undefined;

        /// Dials the connections of the person, from now on.
        pub fn start() void {
            _ = boat.settingsWatch(settings);
            _ = boat.timer(again_s, true, beat);
            settings();
        }

        /// The connections that there are, in no order
        pub fn all(out: *[most]*Link) []*Link {
            var n: usize = 0;
            for (&links) |*l| if (l.used) {
                out[n] = l;
                n += 1;
            };
            return out[0..n];
        }

        fn settings() void {
            for (&links) |*l| l.seen = false;
            var list: [most * 64]u8 = undefined;
            var items: @import("lookout.zig").Words = .{ .rest = boat.settingItems(P.list, &list) };
            while (items.next()) |id| {
                const l = find(id) orelse continue;
                l.seen = true;
                var text: [300]u8 = undefined;
                var where: Text = .{};
                var known = true;
                for (address) |key| {
                    const v = std.mem.trim(u8, l.field(key, &text), " \t");
                    if (v.len == 0) known = false;
                    where.add(v);
                    where.add("\n");
                }
                const on = known and !std.mem.eql(u8, l.field("enabled", &text), "0");
                const same = l.on == on and std.mem.eql(u8, l.where.get(), where.get());
                l.on = on;
                l.where = where;
                if (!same) {
                    hang(l);
                    leave(l);
                    l.failures = 0;
                    l.state = .{};
                }
                if (@hasDecl(P, "changed")) P.changed(l);
                if (same) continue;
                if (on) dial(l) else tell(l, .waiting, if (known) "It is off" else "It has no address");
            }
            for (&links) |*l| if (l.used and !l.seen) {
                hang(l);
                leave(l);
                l.* = .{};
            };
            summary();
        }

        fn leave(l: *Link) void {
            if (@hasDecl(P, "gone")) P.gone(l);
        }

        fn find(id: []const u8) ?*Link {
            for (&links) |*l| if (l.used and std.mem.eql(u8, l.id(), id)) return l;
            for (&links) |*l| if (!l.used) {
                l.* = .{ .used = true };
                l.name.add(id);
                return l;
            };
            return null;
        }

        fn dial(l: *Link) void {
            const c = calls[at(l)].event;
            if (@hasDecl(P, "dial")) l.handle = P.dial(l, c) else {
                var host: [256]u8 = undefined;
                var port: [16]u8 = undefined;
                l.handle = boat.tcp(l.field("host", &host), std.fmt.parseInt(i32, l.field("port", &port), 10) catch 0, c);
            }
            if (l.handle == .none) ended(l);
        }

        fn hang(l: *Link) void {
            if (l.handle != .none) boat.end(l.handle);
            if (l.retry != .none) boat.end(l.retry);
            const was = l.up;
            l.handle = .none;
            l.retry = .none;
            l.up = false;
            if (was and @hasDecl(P, "closed")) P.closed(l);
        }

        /// It has no connection, and tries again after a moment.
        fn ended(l: *Link) void {
            l.failures +|= 1;
            // Three times is six seconds with no answer.
            tell(l, if (l.failures < 3) .waiting else .stopped, "");
            l.retry = boat.timer(again_s, false, calls[at(l)].dials);
        }

        /// A callback has no argument, so each place in the list has two of its own.
        const Calls = struct { event: boat.Callback, dials: boat.Callback };
        const calls: [most]Calls = blk: {
            var c: [most]Calls = undefined;
            for (&c, 0..) |*x, n| x.* = .{ .event = Of(n).event, .dials = Of(n).dials };
            break :blk c;
        };
        fn Of(comptime n: usize) type {
            return struct {
                fn event() void {
                    const l = &links[n];
                    switch (boat.eventNet()) {
                        .opened => {
                            l.up = true;
                            l.failures = 0;
                            l.heard = boat.clock();
                            l.counted = 0;
                            tell(l, .running, "");
                            if (@hasDecl(P, "opened")) P.opened(l);
                        },
                        .data => {
                            l.heard = boat.clock();
                            P.data(l, boat.eventData(&piece));
                        },
                        .closed => {
                            l.handle = .none;
                            hang(l);
                            ended(l);
                        },
                    }
                }
                fn dials() void {
                    links[n].retry = .none;
                    dial(&links[n]);
                }
            };
        }
        fn at(l: *const Link) usize {
            return @divExact(@intFromPtr(l) - @intFromPtr(&links), @sizeOf(Link));
        }

        fn beat() void {
            summary();
            if (@hasDecl(P, "beat")) P.beat();
        }

        /// The state of each connection, and of all of them
        fn summary() void {
            var text: [200]u8 = undefined;
            var ups: u32 = 0;
            var used: u32 = 0;
            var rate: u32 = 0;
            for (&links) |*l| {
                if (!l.used) continue;
                used += 1;
                if (!l.up) continue;
                if (boat.clock() - l.heard > silent_s) {
                    l.drop();
                    continue;
                }
                ups += 1;
                // Rounded up: one ship in two seconds is not nothing.
                const each: u32 = @intFromFloat(@ceil(@as(f64, @floatFromInt(l.counted)) / again_s));
                rate += each;
                l.counted = 0;
                const note = if (@hasDecl(P, "note")) P.note(l) else "";
                const more = if (note.len > 0) ", " else "";
                // Two empty rounds are not a gap: the source stopped. The app looks for these words.
                tell(l, .running, (if (boat.clock() - l.heard >= 2 * again_s)
                    std.fmt.bufPrint(&text, "no data{s}{s}", .{ more, note })
                else
                    std.fmt.bufPrint(&text, "{d} {s}/s{s}{s}", .{ each, noun, more, note })) catch "");
            }
            if (used == 0) return boat.status("main", .waiting, if (@hasDecl(P, "none")) P.none else "It has no connection");
            boat.status("main", if (ups > 0) .running else .waiting, std.fmt.bufPrint(&text, "{d} of {d} connected, {d} {s}/s", .{ ups, used, rate, noun }) catch "");
        }

        fn tell(l: *const Link, s: boat.State, text: []const u8) void {
            boat.status(l.id(), s, text);
        }
    };
}

/// A short text with room of its own
const Text = struct {
    bytes: [320]u8 = undefined,
    len: usize = 0,

    fn get(t: *const Text) []const u8 {
        return t.bytes[0..t.len];
    }
    fn add(t: *Text, more: []const u8) void {
        const n = @min(more.len, t.bytes.len - t.len);
        @memcpy(t.bytes[t.len..][0..n], more[0..n]);
        t.len += n;
    }
};

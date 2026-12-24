//! The way to the network. The core opens no connection: it asks for a file
//! with a function, and this sends the words on to the script (`app/net.tcl`).

const std = @import("std");
const answer = @import("answer.zig");
const Data = answer.Data;
const Allocator = std.mem.Allocator;

pub const Loader = struct {
    /// Owned. Only the chart thread writes it.
    command: []const u8 = "",

    pub fn set(l: *Loader, gpa: Allocator, command: []const u8) Allocator.Error!void {
        const new = try gpa.dupe(u8, command);
        gpa.free(l.command);
        l.command = new;
    }

    pub fn deinit(l: *Loader, gpa: Allocator) void {
        gpa.free(l.command);
        l.command = "";
    }

    /// Runs `CMD ok {words}` on the main thread. The core can call this with its
    /// lock held.
    pub fn tell(l: *const Loader, answers: *answer.Answers, words: []const Data) Allocator.Error!void {
        const q = try answers.ask(l.command);
        const a = q.arena.allocator();
        const out = copy(a, words) catch return answers.fail(q, "out of memory");
        answers.ok(q, .{ .list = out });
    }

    fn copy(a: Allocator, words: []const Data) Allocator.Error![]const Data {
        const out = try a.dupe(Data, words);
        for (out) |*w| if (w.* == .text) {
            w.* = .{ .text = try a.dupe(u8, w.text) };
        };
        return out;
    }
};

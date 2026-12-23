//! The frame loop's C ABI (see include/lookout-shell.h).
//!
//! lookout_tick_anim, lookout_animating and lookout_needs_redraw stay for the
//! shells that have not adopted this.

const std = @import("std");
const owned = @import("owned");

const capi = @import("../capi.zig");
const frame = @import("../shell/frame.zig");

const lookout = capi.lookout;
const locked = capi.locked;

pub const lookout_frame_verdict = frame.Verdict;

/// What a shell should do next. See lookout-shell.h.
pub const lookout_frame = extern struct {
    verdict: lookout_frame_verdict,
    wait_ms: c_int,
    /// 1 while a background tessellation is filling in, for the loader pill.
    building: c_int,
};

/// One tick. See lookout-shell.h.
export fn lookout_frame_next(h: ?*lookout, out: ?*lookout_frame) void {
    const dst = out orelse return;
    owned.fill(lookout_frame, dst, .{ .verdict = .idle, .wait_ms = 0, .building = 0 });
    const l = locked(h);
    defer l.apiUnlock();
    const step = l.frameStep();
    owned.fill(lookout_frame, dst, .{
        .verdict = step.verdict,
        .wait_ms = step.wait_ms,
        .building = @intFromBool(l.isBuilding()),
    });
}

/// Who to call when a plugin has something new and the loop has stopped. Does
/// not take the api lock: a frame can hold it. See lookout-shell.h.
export fn lookout_set_wake(h: ?*lookout, wake: ?*const fn (user: ?*anyopaque) callconv(.c) void, user: ?*anyopaque) void {
    if (h == null) return;
    capi.cast(h).wake.set(wake, user);
}

/// Start the loop again after a change the shell made itself.
export fn lookout_frame_kick(h: ?*lookout) void {
    const l = locked(h);
    defer l.apiUnlock();
    l.frameKick();
}

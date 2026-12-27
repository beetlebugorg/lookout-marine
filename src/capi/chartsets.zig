//! The installed sets' C ABI (see include/lookout-library.h).
//!
//! No chart handle: the sets exist before anything is open, and the first-run
//! page is drawn from them.

const std = @import("std");

const capi = @import("../capi.zig");
const sets = @import("../chartsets.zig");
const root = @import("../root.zig"); // the inventory the scan asks through
const settings = @import("../settings.zig");
const library = @import("../library.zig");
const bakejob = @import("../bakejob.zig");

const gpa = capi.gpa;
const capi_io = capi.capi_io;

pub const lookout_chart_sets = sets.Sets;
pub const lookout_chart_set = sets.Set;

fn count(out_n: ?*usize, n: usize) void {
    if (out_n) |p| p.* = n;
}

fn span(p: ?[*:0]const u8) []const u8 {
    return if (p) |s| std.mem.span(s) else "";
}

/// Load the saved list and start the background scans. See
/// lookout-library.h.
export fn lookout_chart_sets_open(
    store: ?*settings.Store,
    prepared_root: ?[*:0]const u8,
) ?*lookout_chart_sets {
    const s = store orelse return null;
    return sets.Sets.open(gpa, capi_io, s, span(prepared_root), root.inventory) catch null;
}

export fn lookout_chart_sets_close(s: ?*lookout_chart_sets) void {
    if (s) |x| x.close();
}

/// 1 since the last poll, then clears. A background scan landing raises it.
export fn lookout_chart_sets_changed(s: ?*lookout_chart_sets) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.takeChanged());
}

/// The list, in the order added. Borrowed until the next call that changes it.
export fn lookout_chart_sets_all(s: ?*lookout_chart_sets, out_n: ?*usize) ?[*]const *const lookout_chart_set {
    const x = s orelse {
        count(out_n, 0);
        return null;
    };
    const rows = x.all();
    count(out_n, rows.len);
    if (rows.len == 0) return null;
    return rows.ptr;
}

/// Every file one set holds. See lookout-library.h.
export fn lookout_chart_set_files(
    s: ?*lookout_chart_sets,
    path: ?[*:0]const u8,
    out_n: ?*usize,
) ?[*]const *const library.File {
    const x = s orelse {
        count(out_n, 0);
        return null;
    };
    const list = x.files(span(path));
    count(out_n, list.len);
    if (list.len == 0) return null;
    return list.ptr;
}

export fn lookout_chart_sets_add(s: ?*lookout_chart_sets, path: ?[*:0]const u8) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.add(span(path)));
}

/// Read a folder again, after a bake wrote into the prepared root.
export fn lookout_chart_sets_rescan(s: ?*lookout_chart_sets, path: ?[*:0]const u8) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.rescan(span(path)));
}

/// Draw the cells of an office from their own files. See lookout-library.h.
export fn lookout_chart_sets_set_from_files(s: ?*lookout_chart_sets, on: c_int) void {
    if (s) |x| x.setFromFiles(on != 0);
}

export fn lookout_chart_sets_from_files(s: ?*lookout_chart_sets) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.fromFiles());
}

export fn lookout_chart_sets_remove(s: ?*lookout_chart_sets, path: ?[*:0]const u8) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.remove(span(path)));
}

export fn lookout_chart_sets_set_on(s: ?*lookout_chart_sets, path: ?[*:0]const u8, on: c_int) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.setOn(span(path), on != 0));
}

export fn lookout_chart_sets_is_on(s: ?*lookout_chart_sets, path: ?[*:0]const u8) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.isOn(span(path)));
}

export fn lookout_chart_sets_set_managed(s: ?*lookout_chart_sets, path: ?[*:0]const u8, managed: c_int) c_int {
    const x = s orelse return 0;
    return @intFromBool(x.setManaged(span(path), managed != 0));
}

/// The charts to open. Borrowed until the next call that changes the list.
export fn lookout_chart_sets_compose(s: ?*lookout_chart_sets, out_n: ?*usize) ?[*]const [*:0]const u8 {
    const x = s orelse {
        count(out_n, 0);
        return null;
    };
    const paths = x.compose();
    count(out_n, paths.len);
    if (paths.len == 0) return null;
    return paths.ptr;
}

/// Four numbers for each chart of the list above. See lookout-library.h.
export fn lookout_chart_sets_compose_boxes(s: ?*lookout_chart_sets, out_n: ?*usize) ?[*]const f64 {
    const x = s orelse {
        count(out_n, 0);
        return null;
    };
    const boxes = x.composeBoxes();
    count(out_n, boxes.len);
    if (boxes.len == 0) return null;
    return &boxes[0];
}

/// The files one set still has to prepare. See lookout-library.h.
export fn lookout_chart_set_to_prepare(
    s: ?*lookout_chart_sets,
    path: ?[*:0]const u8,
    out_n: ?*usize,
) ?[*]const *const library.File {
    const x = s orelse {
        count(out_n, 0);
        return null;
    };
    const list = x.toPrepare(span(path));
    count(out_n, list.len);
    if (list.len == 0) return null;
    return list.ptr;
}

/// Record that the mariner stopped a set's prepare.
export fn lookout_chart_sets_note_cancel(s: ?*lookout_chart_sets, path: ?[*:0]const u8) void {
    const x = s orelse return;
    x.noteCancel(span(path));
}

/// Record how a bake of one set ended. 0 while the bake runs. See
/// lookout-library.h.
export fn lookout_chart_sets_note_bake(
    s: ?*lookout_chart_sets,
    path: ?[*:0]const u8,
    b: ?*const bakejob.Job,
) c_int {
    const x = s orelse return 0;
    const job = b orelse return 0;
    if (job.isRunning()) return 0;
    const finished = job.poll().ok != 0 and !job.cancelled.load(.acquire);
    x.noteBake(span(path), job.ins, finished);
    return 1;
}

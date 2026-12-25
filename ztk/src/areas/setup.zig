//! `lookout::setup`: whether a person went through the first start. The steps are
//! in `app/setup/`. The flow of the core (`lookout_setup_*`) asks again at each
//! start with no chart, and this app asks one time.

const ztcl = @import("ztcl");
const c_api = @import("../c.zig");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;

pub const run = command.area("setup", .{ .done = done });

/// Only the main thread.
var is_done = false;

/// Reads the settings of the last time, before the chart thread starts.
pub fn recall(ch: *Chart) void {
    is_done = if (ch.store) |s| ch.api.store_flag(s, c_api.store_setup, "done", 0) != 0 else false;
}

/// 1 after `done 1`, also at the next start.
fn done(c: command.Call) ztcl.Error!ztcl.Value {
    try c.count(0, 1, "?bool?");
    if (c.args.len == 1) {
        const new = try c.boolean(0);
        if (new != is_done) try command.app.chart.keep(save, new);
        is_done = new;
    }
    return .{ .int = @intFromBool(is_done) };
}

fn save(x: *Chart, new: bool) void {
    const store = x.store orelse return;
    x.api.store_set_flag(store, c_api.store_setup, "done", @intFromBool(new));
    x.api.store_flush(store);
}

//! `lookout::alert`: the alerts of the plugins. The list is state, because an
//! alarm must not wait for a question.

const ztcl = @import("ztcl");
const command = @import("../command.zig");
const Chart = @import("../chart.zig").Chart;
const Call = command.Call;
const Result = ztcl.Error!ztcl.Value;

pub const run = command.area("alert", .{ .list = list, .ack = ack });

fn list(c: Call) Result {
    try c.count(0, 0, "");
    return command.app.chart.alerts.value(c.it);
}

fn ack(c: Call) Result {
    try c.count(1, 1, "id");
    try command.app.chart.act(ackJob, try c.whole(0));
    return .empty;
}

// ---- Jobs, on the chart thread -------------------------------------------------

fn ackJob(x: *Chart, id: i64) void {
    // The alert can be over by now. Then there is nothing to do.
    if (x.h) |h| _ = x.api.alert_ack(h, @bitCast(id));
}

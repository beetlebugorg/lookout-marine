//! The sound output for `ztcl::audio`, as the program of ztk has it. The alarm
//! uses it (`app/alarm/banner.tcl`). With no sound card the command gives an
//! error, and the banner says so.

const std = @import("std");
const ztcl = @import("ztcl");

const output = if (ztcl.alsa.supported) ztcl.alsa else if (ztcl.wasapi.supported) ztcl.wasapi else if (ztcl.coreaudio.supported) ztcl.coreaudio else void;
var host: if (output == void) void else output.HostOutput = undefined;

/// The bit of the capability, for `Interp.allow`.
pub const capability = @backingInt(ztcl.interp.Capability.audio);

pub fn open(it: *ztcl.Interp, gpa: std.mem.Allocator) void {
    if (output == void) return;
    host = .{ .gpa = gpa };
    var table: ztcl.device.Host = it.hosts.device orelse .{};
    host.fill(&table);
    it.hosts.device = table;
}

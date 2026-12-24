//! The search on the network of the boat for `ztcl::device services`, with the
//! service of the system: Bonjour on macOS and iOS, and Avahi on Linux. ztcl has
//! none for Windows and Android yet, so there the command gives an error.
//! `app/boat/nearby.tcl` uses it.

const ztcl = @import("ztcl");

/// The bit of the capability, for `Interp.allow`.
pub const capability = @backingInt(ztcl.interp.Capability.device);

/// All that a script may look for. A plugin asks for one of these in its
/// manifest. iOS needs the same list as `NSBonjourServices` of the Info.plist.
const types = [_][]const u8{ "_signalk-ws._tcp", "_nmea-0183._tcp" };

pub fn open(it: *ztcl.Interp) void {
    var table: ztcl.device.Host = it.hosts.device orelse .{};
    ztcl.dnssd_darwin.fill(&table);
    ztcl.dnssd_avahi.fill(&table);
    it.hosts.device = table;
    it.hosts.services_allow = &types;
}

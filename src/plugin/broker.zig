//! What the core does for the plugins that the app runs: their rights, their alerts, and
//! the one I/O thread that owns their sockets.
//!
//! WHERE THE PARTS ARE. This file holds the `Broker` itself: the state every
//! plugin shares, the I/O thread, and the calls the natives make on it.
//! `broker/` holds the rest, each part with its own tests.
//!
//!   caps.zig           event kinds, log levels and the capability vocabulary
//!   budgets.zig        the per-plugin record and what it may take
//!   queue.zig          the per-plugin event FIFO
//!   fix.zig            when the position of the boat is lost
//!   shallow.zig        when there is too little water below the boat
//!   sockets.zig        what the I/O thread keeps per socket
//!   http.zig           an HTTP fetch in flight
//!   ws.zig             a WebSocket in flight
//!   storage.zig        per-plugin key-value storage
//!   registry_json.zig  the JSON the host writes and reads
//!   natives.zig        the calls a plugin makes, each checked against its rights
//!   testing.zig        the fixtures those parts share in their tests
//!
//! GRANTS. A call that the plugin has no right to returns -1 and is logged.
//!
//! THREADS.
//!   * the thread of the app that calls a native, with the lock of the core held. Each
//!     plugin has its OWN FIFO here, so one that does not read loses only its own events;
//!   * this file's I/O thread: poll on the plugin sockets, and a tick of 100 ms. It only
//!     ever ENQUEUES events, so no plugin can hold it up;
//!   * a short-lived resolver thread per TCP connection, which runs getaddrinfo
//!     and hands the socket back. It touches nothing else.
//!
//! LOCK ORDER, outermost first:
//!   1. `mu`: the per-plugin queues, the connection list and the plugin records. Code
//!      holding it may take the locks below it; nothing below it ever takes `mu`.
//!   2. the vessel store's and the AIS store's own locks.
//! Two sinks sit outside that ladder. The LOG sink is a leaf: it may be called
//! with `mu` held (an overflow drop is reported from inside the queue) and must
//! never take a broker lock. The OVERLAY sink is called with NO broker lock
//! held, because the overlay store is also the renderer's.
//!
//! THE TICK calls `Store.refresh` FIRST: a position that grows old produces no write, so
//! without the tick nobody would hear that it is lost.

const std = @import("std");
const builtin = @import("builtin");
const vstore = @import("store.zig");
const ais_store = @import("aisstore.zig");
const net = @import("net.zig");
const webio = @import("webio.zig");

const guest = @import("guest.zig");
const caps = @import("broker/caps.zig");
pub const alerts = @import("broker/alerts.zig");
const budgets = @import("broker/budgets.zig");
const queue = @import("broker/queue.zig");
const fix = @import("broker/fix.zig");
pub const shallow = @import("broker/shallow.zig");
const setclock = @import("setclock.zig");
const stack = @import("stack.zig");
const sockets = @import("broker/sockets.zig");
const http = @import("broker/http.zig");
// `ws` names a local in the handle test below, so this one is suffixed.
const ws_mod = @import("broker/ws.zig");
const storage = @import("broker/storage.zig");
const registry_json = @import("broker/registry_json.zig");
const pl = @import("plugins");
const natives = @import("broker/natives.zig");
const testing = @import("broker/testing.zig");

comptime {
    // A Zig test build collects a file's tests only when the file is analysed,
    // and reaching a type through a re-export does not analyse the file it came
    // from. These references do, so every part's tests run wherever this one's
    // do.
    _ = caps;
    _ = alerts;
    _ = budgets;
    _ = queue;
    _ = fix;
    _ = sockets;
    _ = http;
    _ = ws_mod;
    _ = storage;
    _ = registry_json;
    _ = natives;
    _ = guest;
}

const win = net.win;
const Addr = net.Addr;
const max_addrs = net.max_addrs;
const io = std.Io.Threaded.global_single_threaded.io();

pub const Lock = vstore.Lock;
pub const SourceId = vstore.SourceId;

// ---- what the parts hold ----------------------------------------------------
//
// The plugin layer reaches all of this as `broker.<name>`, whichever part of
// broker/ it lives in.

pub const Kind = caps.Kind;
pub const level_debug = caps.level_debug;
pub const level_info = caps.level_info;
pub const level_warn = caps.level_warn;
pub const level_err = caps.level_err;
pub const LogFn = caps.LogFn;
pub const Cap = caps.Cap;
pub const Caps = caps.Caps;

pub const max_alerts_per_plugin = alerts.max_alerts_per_plugin;
pub const max_alert_title = alerts.max_alert_title;
pub const max_alert_body = alerts.max_alert_body;
pub const alert_clear_ms = alerts.alert_clear_ms;
pub const Severity = alerts.Severity;
pub const Alert = alerts.Alert;

pub const default_wire_bytes_per_s = budgets.default_wire_bytes_per_s;
pub const budget_say_ms = budgets.budget_say_ms;
pub const Budgets = budgets.Budgets;
pub const Budget = budgets.Budget;
pub const Plugin = budgets.Plugin;

/// Why a plugin goes: it broke, or somebody closed it.
pub const Gone = enum { broke, closed };

/// What happens after a plugin stopped with a fault.
pub const Stopped = enum {
    /// It starts again by itself in some seconds.
    again,
    /// Its tries are over, and a person can start it on the page Plugins.
    by_hand,
    /// The same, in an app with no such page.
    relaunch,

    fn words(s: Stopped) []const u8 {
        return switch (s) {
            .again => "It starts again by itself.",
            .by_hand => "Start it on the page Plugins.",
            .relaunch => "Start Lookout again.",
        };
    }
};

/// The key of the alarm that says that a plugin has stopped.
const stopped_key = "lookout:stopped";

pub const Event = queue.Event;

pub const tick_ms = sockets.tick_ms;

pub const udp_max_datagram = sockets.udp_max_datagram;

pub const http_max_inflight = http.http_max_inflight;
pub const http_max_inflight_each = http.http_max_inflight_each;
pub const http_max_body = http.http_max_body;

pub const storage_max_key = storage.storage_max_key;
pub const storage_max_value = storage.storage_max_value;
pub const storage_max_keys = storage.storage_max_keys;
pub const storage_max_total = storage.storage_max_total;

pub const local_token = natives.local_token;
pub const ais_reports = natives.ais_reports;
pub const ais_silent_ms = natives.ais_silent_ms;
pub const isLocalHost = natives.isLocalHost;

// The parts the Broker itself works in, which stay inside the plugin layer.
const defaultLog = caps.defaultLog;
const Queue = queue.Queue;
const max_queued = queue.max_queued;
const max_plugins = queue.max_plugins;
const pause_reads_at = queue.pause_reads_at;
const ConnState = sockets.ConnState;
const Conn = sockets.Conn;
const Udp = sockets.Udp;
const Owner = sockets.Owner;
const read_chunk = sockets.read_chunk;
const resolver_stack_bytes = sockets.resolver_stack_bytes;
const Fetch = http.Fetch;
const FetchRequest = http.FetchRequest;
const fetchMain = http.fetchMain;
const Ws = ws_mod.Ws;
const wsMain = ws_mod.wsMain;
const ws_max_queued_frames = ws_mod.ws_max_queued_frames;
const ws_max_queued_bytes = ws_mod.ws_max_queued_bytes;
const KvStore = storage.KvStore;
const defaultStorageDir = storage.defaultStorageDir;
const printableKey = storage.printableKey;
const baseName = storage.baseName;
const AlertOrder = alerts.Order;

const freeAlert = alerts.freeAlert;
const jsonInt = registry_json.jsonInt;
const jsonNum = registry_json.jsonNum;
const writeJsonString = registry_json.writeJsonString;

// ---- the overlay -----------------------------------------------------------

/// How the drawings of a plugin that ends go away. `src/overlay.zig` lives one directory
/// up, which the module of the tests, rooted at src/plugin/, cannot import.
pub const OverlaySink = struct {
    ctx: ?*anyopaque = null,
    removeFn: ?*const fn (ctx: ?*anyopaque, source: []const u8) void = null,

    pub fn remove(self: OverlaySink, source: []const u8) void {
        const f = self.removeFn orelse return;
        f(self.ctx, source);
    }
};

/// Native stack for a fetch or a WebSocket thread. Larger than a resolver's:
/// TLS puts four record buffers of about 16 KiB each on the heap but keeps
/// working state on the stack, and the certificate chain walk is recursive.
const worker_stack_bytes: usize = 1024 * 1024;

/// How long `stop` waits for the worker threads before it says so. They are
/// detached and call back into the broker, so the wait itself is not optional;
/// the line exists because a dead nameserver makes it a long one.
const worker_wait_warn_ms: u32 = 1000;

// ---- the broker ------------------------------------------------------------

/// Who raises an alarm that no plugin raised.
pub const host_index: u32 = std.math.maxInt(u32);
pub const host_id = "lookout";

const position_path = "navigation.position";

/// A connection that a person switches off can still bring a position for this long.
const still_sends_ms: i64 = 2_000;

const depth_path = "environment.depth.belowTransducer";
const depth_key = "lookout:depth";

pub const lost_fix: alerts.Raised = .{
    .severity = .alarm,
    .key = "lookout:position",
    .title = "No position",
    .body = "Lookout does not know where the boat is, and cannot warn of a collision.",
};

/// What the alarm says when the position is back and nobody has answered yet.
const found_fix: alerts.Raised = .{
    .severity = .alarm,
    .key = lost_fix.key,
    .title = "The position was lost",
    .body = "It is back now. In between, Lookout could not warn of a collision.",
};

pub const Broker = struct {
    alloc: std.mem.Allocator,
    vessels: *vstore.Store,
    ais: *ais_store.AisStore,
    overlay: OverlaySink,
    /// Told after a plugin changed something that a shell can show, so a
    /// frame loop that stopped starts again. Set before the first plugin
    /// starts. Called from any thread, with no lock of the broker held.
    news_ctx: ?*anyopaque = null,
    news_fn: ?*const fn (ctx: ?*anyopaque) void = null,
    log_ctx: ?*anyopaque = null,
    log_fn: LogFn = defaultLog,
    /// The metered ceilings every plugin lives inside. The shipped numbers
    /// unless a harness moves them; see `Budgets`.
    budgets: Budgets = .{},

    mu: Lock = .{},
    /// One FIFO per plugin, indexed by the host's registry index.
    queues: std.ArrayList(Queue) = .empty,

    plugins: std.ArrayList(*Plugin) = .empty,
    conns: std.ArrayList(Conn) = .empty,
    udps: std.ArrayList(Udp) = .empty,
    /// Fetches and WebSockets in flight, each owned by its own thread and
    /// listed here only so `dropPlugin` and `stop` can reach it.
    fetches: std.ArrayList(*Fetch) = .empty,
    wss: std.ArrayList(*Ws) = .empty,
    /// One key-value store per plugin, loaded from disk on first use.
    kv: std.ArrayList(KvStore) = .empty,
    /// Every alert raised and not yet cleared. A shell polls `alerts_seq` and
    /// re-reads the list when it moves.
    alerts: std.ArrayList(Alert) = .empty,
    /// The alerts that gave way to a more urgent one, and that nobody has answered.
    /// They come back as soon as there is room. See `makeAlertRoomLocked`.
    waiting: std.ArrayList(Alert) = .empty,
    alerts_seq: u64 = 0,
    next_alert_id: u64 = 1,
    /// Watches the position of the boat, for the alarm of `watchFix`.
    fix_watch: fix.Watch = .{},
    /// Watches the sounder, for the alarm of `watchDepth`.
    depth_watch: shallow.Watch = .{},
    /// The draft of the boat, or null while no shell has said it.
    boat: ?shallow.Boat = null,
    /// The unit of the words
    feet: bool = false,
    /// Sees when somebody sets the clock of the computer.
    set_clock: setclock.SetClock = .{},
    /// Where the per-plugin key-value files live, or null when no writable
    /// place could be found — in which case storage works and is forgotten at
    /// shutdown.
    storage_dir: ?[]u8 = null,
    storage_dir_resolved: bool = false,
    /// ONE counter for every handle a plugin holds: connections, UDP ports,
    /// fetches, WebSockets and files. A plugin can therefore never confuse two
    /// of its own handles, and a log line naming a number names one thing.
    next_id: i64 = 1,

    io_thread: ?std.Thread = null,
    stopping: std.atomic.Value(bool) = .init(false),
    /// Detached worker threads still running: name lookups, fetches and
    /// WebSockets. `stop` waits for it to reach zero, because every one of them
    /// calls back into this broker and it must outlive them.
    workers: std.atomic.Value(u32) = .init(0),
    /// Fetches running now, against `http_max_inflight`.
    fetching: u32 = 0,
    /// Self-pipe: a call of a plugin writes one byte so the
    /// I/O thread leaves poll at once instead of finishing its current wait.
    /// A pipe on POSIX, a loopback socket pair on Windows (see net.wakePair).
    wake: [2]net.Socket = .{ net.invalid, net.invalid },

    next_tick: i64 = 0,
    /// Grant refusals across all plugins.
    denied: u32 = 0,

    pub fn init(
        alloc: std.mem.Allocator,
        vessels: *vstore.Store,
        ais: *ais_store.AisStore,
        overlay: OverlaySink,
    ) Broker {
        return .{ .alloc = alloc, .vessels = vessels, .ais = ais, .overlay = overlay };
    }

    /// Stops the I/O thread if it is running, then releases everything the
    /// broker owns. Plugin records belong to the host and are not freed here.
    pub fn deinit(self: *Broker) void {
        self.stop();
        for (self.queues.items) |*q| {
            for (q.items.items[q.head..]) |e| self.alloc.free(e.payload);
            q.items.deinit(self.alloc);
        }
        self.queues.deinit(self.alloc);
        for (self.conns.items) |*c| {
            if (net.valid(c.fd)) net.close(c.fd);
            c.out.deinit(self.alloc);
            self.alloc.free(c.host);
        }
        self.conns.deinit(self.alloc);
        for (self.udps.items) |u| {
            if (net.valid(u.fd)) net.close(u.fd);
        }
        self.udps.deinit(self.alloc);
        // `stop` waited for every worker, so these two lists are empty; the
        // deinit is here so a broker that never started still frees them.
        self.fetches.deinit(self.alloc);
        self.wss.deinit(self.alloc);
        for (self.kv.items) |*store| store.deinit(self.alloc);
        self.kv.deinit(self.alloc);
        for (self.alerts.items) |a| freeAlert(self.alloc, a);
        self.alerts.deinit(self.alloc);
        for (self.waiting.items) |a| freeAlert(self.alloc, a);
        self.waiting.deinit(self.alloc);
        if (self.storage_dir) |d| self.alloc.free(d);
        self.plugins.deinit(self.alloc);
        self.* = undefined;
    }

    pub fn setLog(self: *Broker, ctx: ?*anyopaque, f: LogFn) void {
        self.log_ctx = ctx;
        self.log_fn = f;
    }

    /// Log one formatted line. Truncated at 512 bytes rather than allocated:
    /// a log line is never load-bearing and this runs on the I/O thread too.
    pub fn say(self: *Broker, level: u32, who: []const u8, comptime fmt: []const u8, args: anytype) void {
        var buf: [512]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, fmt, args) catch buf[0..];
        self.log_fn(self.log_ctx, level, who, msg);
    }

    pub fn registerPlugin(self: *Broker, p: *Plugin) !void {
        self.mu.lock();
        defer self.mu.unlock();
        _ = try self.queueForLocked(p.index);
        try self.plugins.append(self.alloc, p);
    }

    /// Forget a plugin that never finished loading. Its queue stays (indices
    /// are reused by the next load attempt) but is emptied, so a half-started
    /// plugin leaves no events and no dangling record behind.
    pub fn removePlugin(self: *Broker, p: *Plugin) void {
        // One that broke before left the last place of the boat.
        defer self.clearVesselSources(p.source, p.source_span, wallMs());
        self.mu.lock();
        defer self.mu.unlock();
        for (self.plugins.items, 0..) |q, i| {
            if (q == p) {
                _ = self.plugins.orderedRemove(i);
                break;
            }
        }
        self.clearQueueLocked(p.index);
        self.dropAlertsLocked(p.index, false);
        self.forgetFixLocked(p.source, p.source_span);
    }

    /// The first number from `from` on that no plugin has.
    pub fn freeIndex(self: *Broker, from: u32) ?u32 {
        self.mu.lock();
        defer self.mu.unlock();
        for (from..max_plugins) |i| if (self.pluginAtLocked(@intCast(i)) == null) return @intCast(i);
        return null;
    }

    /// The right that a connection of this plugin belongs to, or null when it has none
    /// with this handle.
    pub fn kindOf(self: *Broker, plugin: u32, id: i64) ?Cap {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.conns.items) |c| if (c.id == id and c.plugin == plugin) return .net_tcp_client;
        for (self.udps.items) |u| if (u.id == id and u.plugin == plugin) return .net_udp;
        return if (self.wsForLocked(plugin, id) != null) .net_ws else null;
    }

    // -- the queues ----------------------------------------------------------

    /// This plugin's queue, created on first use.
    fn queueForLocked(self: *Broker, plugin: u32) !*Queue {
        if (plugin >= max_plugins) return error.TooManyPlugins;
        while (self.queues.items.len <= plugin) {
            try self.queues.append(self.alloc, .{});
        }
        return &self.queues.items[plugin];
    }

    /// Enqueue one event for one plugin, copying `payload`. Over the cap the
    /// event is dropped and counted against THAT plugin: the queues are
    /// separate, so a plugin that stops consuming loses only its own events.
    ///
    /// SHUTDOWN ignores the cap. It is the one event a plugin must receive to
    /// close its sockets and stop drawing, and dropping it because the plugin
    /// was already in trouble is exactly backwards.
    pub fn push(self: *Broker, plugin: u32, kind: u32, handle: u64, payload: []const u8) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            _ = self.pushLocked(plugin, kind, handle, payload);
        }
        // Nobody waits at the queue of a guest: the loop of the app reads it.
        self.tellNews();
    }

    /// False when the event was dropped rather than queued.
    fn pushLocked(self: *Broker, plugin: u32, kind: u32, handle: u64, payload: []const u8) bool {
        return self.pushLockedJoined(plugin, kind, handle, payload, "");
    }

    /// `pushLocked` for a payload in two pieces: an envelope and its bytes.
    /// Joining them where the queue makes its own copy means the caller never
    /// builds one, and a publish with no listeners allocates nothing.
    fn pushLockedJoined(self: *Broker, plugin: u32, kind: u32, handle: u64, head: []const u8, body: []const u8) bool {
        const q = self.queueForLocked(plugin) catch return false;
        if (q.depth() >= max_queued) {
            self.dropLocked(q, plugin, kind);
            return false;
        }
        const owned = self.alloc.alloc(u8, head.len + body.len) catch {
            self.dropLocked(q, plugin, kind);
            return false;
        };
        @memcpy(owned[0..head.len], head);
        @memcpy(owned[head.len..], body);
        q.items.append(self.alloc, .{
            .plugin = plugin,
            .kind = kind,
            .handle = handle,
            .payload = owned,
        }) catch {
            self.alloc.free(owned);
            self.dropLocked(q, plugin, kind);
            return false;
        };
        return true;
    }

    /// A dropped event, counted and — for the first one, and then rarely —
    /// said out loud. A silent drop is a plugin that quietly misses fixes.
    fn dropLocked(self: *Broker, q: *Queue, plugin: u32, kind: u32) void {
        q.dropped += 1;
        if (q.dropped != 1 and q.dropped % 1000 != 0) return;
        const id = self.idOfLocked(plugin);
        self.say(level_warn, id, "queue full at {d} events: dropped event {d} ({d} dropped so far)", .{ max_queued, kind, q.dropped });
    }

    fn pluginAtLocked(self: *Broker, plugin: u32) ?*Plugin {
        for (self.plugins.items) |p| {
            if (p.index == plugin) return p;
        }
        return null;
    }

    fn idOfLocked(self: *Broker, plugin: u32) []const u8 {
        const p = self.pluginAtLocked(plugin) orelse return "host";
        return p.id;
    }

    /// The next event for one plugin, or null. The caller owns the payload and
    /// frees it with `freeEvent`.
    pub fn popFor(self: *Broker, plugin: u32) ?Event {
        self.mu.lock();
        defer self.mu.unlock();
        if (plugin >= self.queues.items.len) return null;
        const q = &self.queues.items[plugin];
        if (q.head >= q.items.items.len) {
            if (q.head > 0) {
                q.items.clearRetainingCapacity();
                q.head = 0;
            }
            return null;
        }
        const e = q.items.items[q.head];
        q.head += 1;
        if (q.head > 64 and q.head * 2 > q.items.items.len) {
            const rest = q.items.items.len - q.head;
            std.mem.copyForwards(Event, q.items.items[0..rest], q.items.items[q.head..]);
            q.items.shrinkRetainingCapacity(rest);
            q.head = 0;
        }
        return e;
    }

    pub fn freeEvent(self: *Broker, e: Event) void {
        self.alloc.free(e.payload);
    }

    fn clearQueueLocked(self: *Broker, plugin: u32) void {
        if (plugin >= self.queues.items.len) return;
        const q = &self.queues.items[plugin];
        for (q.items.items[q.head..]) |e| self.alloc.free(e.payload);
        q.items.clearRetainingCapacity();
        q.head = 0;
    }

    /// Events waiting across every plugin.
    pub fn queued(self: *Broker) usize {
        self.mu.lock();
        defer self.mu.unlock();
        var n: usize = 0;
        for (self.queues.items) |*q| n += q.depth();
        return n;
    }

    pub fn queuedFor(self: *Broker, plugin: u32) usize {
        self.mu.lock();
        defer self.mu.unlock();
        if (plugin >= self.queues.items.len) return 0;
        return self.queues.items[plugin].depth();
    }

    /// Events this plugin lost to a full queue.
    pub fn droppedFor(self: *Broker, plugin: u32) u64 {
        self.mu.lock();
        defer self.mu.unlock();
        if (plugin >= self.queues.items.len) return 0;
        return self.queues.items[plugin].dropped;
    }

    // -- disabling a plugin --------------------------------------------------

    /// Everything a trapped, refused or shut-down plugin must leave behind:
    /// its queued events, its sockets, its overlay objects and its
    /// store contributions. Called by the host; safe to call twice.
    pub fn dropPlugin(self: *Broker, index: u32, now_ms: i64, why: Gone) void {
        var id: []const u8 = "";
        var source: SourceId = 0;
        var span: u32 = 1;
        {
            self.mu.lock();
            defer self.mu.unlock();

            for (self.plugins.items) |p| {
                if (p.index != index) continue;
                p.enabled = false;
                id = p.id;
                source = p.source;
                span = p.source_span;
            }

            // Queued events for a plugin that will never run them again.
            self.clearQueueLocked(index);

            // Marked and shut down, never closed here: the I/O thread may be
            // between its locked lookup and a recv on the copied fd, and a
            // descriptor number closed now can be reused before that recv —
            // which would hand this plugin's queue another connection's
            // bytes. Shutdown unblocks the recv; the I/O thread's reap does
            // the close, the same division the Fetch and Ws paths use.
            for (self.conns.items) |*c| {
                if (c.plugin != index or c.closing) continue;
                c.closing = true;
                if (net.valid(c.fd)) net.shutdownBoth(c.fd);
            }
            for (self.udps.items) |*u| {
                if (u.plugin != index or u.closing) continue;
                u.closing = true;
                if (net.valid(u.fd)) net.shutdownBoth(u.fd);
            }
            self.wakeIo();
            // A fetch and a WebSocket are owned by their own threads, so they
            // are told to stop rather than freed here. Each unwinds, finds
            // itself cancelled and delivers nothing.
            for (self.fetches.items) |f| {
                if (f.plugin == index) f.cancelLocked();
            }
            for (self.wss.items) |w| {
                if (w.plugin == index) w.cancelLocked();
            }
            // What it stored stays on disk. A plugin that traps and is loaded
            // again next time must find its settings where it left them.
            self.dropKvLocked(index);
            // Its alerts go too: nothing is left watching the condition. But an
            // alarm that nobody answered stays through a crash. The plugin
            // broke, and nobody knows if the anchor holds. It goes with the
            // answer of the mariner, and a raise after the restart is the same
            // alarm again.
            self.dropAlertsLocked(index, why == .broke);
        }
        if (id.len > 0) self.overlay.remove(id);
        // The last place of the boat stays through a crash too, and grows old: the
        // chart shows it as an open hull. A person who closes the plugin takes it away.
        if (why == .broke) {
            for (0..span) |k| self.vessels.clearSourceBut(source + @as(SourceId, @intCast(k)), position_path, now_ms);
        } else self.clearVesselSources(source, span, now_ms);
        self.clearAisSources(source, span);
        self.tellNews();
    }

    pub fn tellNews(self: *Broker) void {
        if (self.news_fn) |f| f(self.news_ctx);
    }

    /// True while an alert is up. One that nobody repeats goes away after
    /// `alert_clear_ms`, with no message, so a loop must look for that.
    pub fn alertsUp(self: *Broker) bool {
        self.mu.lock();
        defer self.mu.unlock();
        return self.alerts.items.len > 0;
    }

    /// Drop the values every id in a plugin's block published. The whole block
    /// goes, not the first id alone: a plugin holds one source per connection,
    /// so clearing only its own would leave each gateway's last value on the
    /// chart looking live.
    ///
    /// Its last place takes the older ones of other plugins with it: see `clearPath`.
    fn clearVesselSources(self: *Broker, base: SourceId, span: u32, now_ms: i64) void {
        for (0..span) |k| self.vessels.clearPath(position_path, base + @as(SourceId, @intCast(k)), now_ms);
        for (0..span) |k| self.vessels.clearSource(base + @as(SourceId, @intCast(k)), now_ms);
    }

    /// The same for the AIS targets each id in the block last updated.
    fn clearAisSources(self: *Broker, base: SourceId, span: u32) void {
        for (0..span) |k| _ = self.ais.clearSource(base + @as(SourceId, @intCast(k))) catch {};
    }

    // -- alerts ---------------------------------------------------------------

    /// Take one alert from a plugin, deduplicated.
    ///
    /// ONE CONDITION IS ONE ALERT, and what tells two apart is the plugin and
    /// the identity of the alert. A payload carrying a `key` says that
    /// identity outright, so two vessels closing are two alarms and one vessel
    /// restated is one however the words come out. A payload with no key falls
    /// back to its title and body. `Alert.restatedBy` holds the rule.
    ///
    /// A restatement updates the alert in place, words and all, and leaves the
    /// acknowledgement where it is: silence is the mariner's decision and a
    /// plugin saying the same thing again does not take it back. A LOUDER
    /// restatement does take it back, because a warning that has become an
    /// alarm is news.
    ///
    /// False when nothing holds the alert, so the plugin can try it again.
    ///
    /// The caller has already checked the capability, and logs the line.
    pub fn raiseAlert(self: *Broker, p: *Plugin, json: []const u8) bool {
        return self.raise(p, json, false);
    }

    fn raise(self: *Broker, p: *Plugin, json: []const u8, by_host: bool) bool {
        const raised = alerts.Raised.parse(json) orelse return false;
        return self.hold(p.index, p.id, raised, by_host);
    }

    pub fn hold(self: *Broker, index: u32, id: []const u8, raised: alerts.Raised, by_host: bool) bool {
        self.mu.lock();
        defer self.mu.unlock();
        const now = monoMs();
        self.clearAlertsLocked(now);

        for (self.alerts.items) |*a| {
            if (a.plugin != index) continue;
            if (!a.restatedBy(raised)) continue;
            a.last_ms = now;
            a.place = raised.place;
            var news = self.setAlertWordsLocked(a, raised) or a.ended_ms != null;
            a.ended_ms = null;
            if (raised.severity.louderThan(a.severity)) {
                a.severity = raised.severity;
                a.acknowledged = false;
                news = true;
            }
            if (news) self.alerts_seq += 1;
            return true;
        }
        // The host has one alarm for each plugin, and it has room above the cap:
        // a plugin can stop with all its alarms unanswered.
        if (!self.makeAlertRoomLocked(index, raised) and !by_host) {
            // It gave way before, and it comes back by itself.
            for (self.waiting.items) |a| if (a.plugin == index and a.restatedBy(raised)) return true;
            self.say(level_warn, id, "alert refused: {d} unacknowledged alert(s) already raised", .{max_alerts_per_plugin});
            return false;
        }
        for (self.waiting.items, 0..) |a, i| {
            if (a.plugin != index or !a.restatedBy(raised)) continue;
            freeAlert(self.alloc, self.waiting.orderedRemove(i));
            break;
        }
        const key = self.alloc.dupe(u8, raised.key) catch return false;
        const title = self.alloc.dupe(u8, raised.title) catch {
            self.alloc.free(key);
            return false;
        };
        const body = self.alloc.dupe(u8, raised.body) catch {
            self.alloc.free(key);
            self.alloc.free(title);
            return false;
        };
        self.alerts.append(self.alloc, .{
            .plugin = index,
            .place = raised.place,
            .plugin_id = id,
            .id = self.next_alert_id,
            .severity = raised.severity,
            .key = key,
            .title = title,
            .body = body,
            .raised_ms = wallMs(),
            .last_ms = now,
        }) catch {
            self.alloc.free(key);
            self.alloc.free(title);
            self.alloc.free(body);
            return false;
        };
        self.next_alert_id += 1;
        self.alerts_seq += 1;
        return true;
    }

    /// The plugin says that the condition under a key is over.
    ///
    /// An alert that was answered goes at once, so the next raise with this key
    /// is a new one and sounds, also inside `alert_clear_ms`.
    ///
    /// AN ALERT THAT NOBODY ANSWERED STAYS, and it still sounds. An alarm ends
    /// when the mariner ends it: one who was below must learn that the anchor
    /// dragged, also when the boat is back in its circle. The answer then takes
    /// it away at once. A raise before the answer is the same alert again, so a
    /// condition that comes and goes does not fill the list.
    ///
    /// A key that nothing holds is no error: the mariner's answer can be older
    /// than the end of the condition.
    pub fn clearAlert(self: *Broker, p: *Plugin, json: []const u8) void {
        const key = alerts.clearedKey(json) orelse return;
        self.mu.lock();
        defer self.mu.unlock();
        self.endAlertLocked(p.index, key, alerts.clearedBody(json));
    }

    fn endAlertLocked(self: *Broker, index: u32, key: []const u8, body: []const u8) void {
        for (self.alerts.items, 0..) |*a, i| {
            if (a.plugin != index or !std.mem.eql(u8, a.key, key)) continue;
            if (a.acknowledged) return self.removeAlertLocked(i);
            if (a.ended_ms != null) return;
            if (body.len > 0) _ = self.setAlertWordsLocked(a, .{ .severity = a.severity, .key = a.key, .title = a.title, .body = body });
            a.ended_ms = wallMs();
            self.alerts_seq += 1;
            return;
        }
        for (self.waiting.items, 0..) |a, i| {
            if (a.plugin != index or !std.mem.eql(u8, a.key, key)) continue;
            freeAlert(self.alloc, self.waiting.orderedRemove(i));
            return;
        }
    }

    fn removeAlertLocked(self: *Broker, i: usize) void {
        freeAlert(self.alloc, self.alerts.orderedRemove(i));
        self.alerts_seq += 1;
    }

    /// The alarm of the host itself, for a plugin that does not run any more. It
    /// sounds when the plugin could raise alarms, or brought the position or a
    /// ship: a mariner who hears nothing believes that nothing is near. One that
    /// only draws, or never had anything to say, makes no sound. The alarm goes
    /// like each alert: after an acknowledgement, or when the plugin is there again.
    pub fn alarmStopped(self: *Broker, index: u32, name: []const u8, alarms: bool, then: Stopped) void {
        const p = blk: {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.plugins.items) |p| if (p.index == index) break :blk p;
            return;
        };
        // What a person switched off is not missing.
        const missing: budgets.Brought = .{
            .position = p.brought.position and p.caps.contains(.vessel_publish),
            .ships = p.brought.ships and p.caps.contains(.ais_publish),
        };
        if (!alarms and !missing.position and !missing.ships) return;
        var json: std.ArrayList(u8) = .empty;
        defer json.deinit(self.alloc);
        self.writeStopped(&json, name, missing, alarms, then) catch return;
        _ = self.raise(p, json.items, true);
        // One that starts again can come back with no position, and then "No position"
        // must still come.
        if (then != .again) self.replaceLostFix(p);
        self.tellNews();
    }

    /// The plugin runs again. Who did not answer yet reads that it is over.
    pub fn endStopped(self: *Broker, index: u32) void {
        self.mu.lock();
        self.endAlertLocked(index, stopped_key, "It runs again.");
        self.mu.unlock();
        self.tellNews();
    }

    // -- the position ---------------------------------------------------------

    /// The alarm of the host for a position that was there and is lost. See
    /// `broker/fix.zig` for when that is so.
    fn watchFix(self: *Broker, mono_ms: i64, steady_ms: i64, wall_ms: i64) void {
        const r = self.vessels.readElected(position_path, wall_ms);
        if (r) |v| self.dropSwitchedOff(v, wall_ms);
        const source: ?SourceId = if (r) |v| (if (v.stale or v.value != .position) null else v.source) else null;
        const told = blk: {
            self.mu.lock();
            defer self.mu.unlock();
            const w = self.fix_watch.step(source, mono_ms, steady_ms);
            if (w == .back) {
                for (self.alerts.items) |*a| {
                    if (a.plugin != host_index or !std.mem.eql(u8, a.key, lost_fix.key)) continue;
                    if (self.setAlertWordsLocked(a, found_fix)) self.alerts_seq += 1;
                }
                self.endAlertLocked(host_index, lost_fix.key, "");
            }
            break :blk w;
        };
        if (told == .nothing) return;
        if (told == .lost) _ = self.hold(host_index, host_id, lost_fix, true);
        self.tellNews();
    }

    /// What the boat needs below it, for the alarm of `watchDepth`. Null switches it off.
    pub fn setBoat(self: *Broker, boat: ?shallow.Boat) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.boat = boat;
    }

    pub fn setFeet(self: *Broker, feet: bool) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.feet = feet;
    }

    /// The alarm of the host for shallow water, from the sounder. See
    /// `broker/shallow.zig` for when that is so.
    fn watchDepth(self: *Broker, mono_ms: i64, wall_ms: i64) void {
        const r = self.vessels.readElected(depth_path, wall_ms);
        const reading: ?f64 = if (r) |v| (if (v.stale or v.value != .number) null else v.value.number) else null;
        var words: [160]u8 = undefined;
        const raised: ?alerts.Raised = blk: {
            self.mu.lock();
            defer self.mu.unlock();
            const was = self.depth_watch.level;
            if (!self.depth_watch.step(self.boat, reading, if (r) |v| v.ts_ms else 0, mono_ms)) return;
            const level = self.depth_watch.level;
            if (level == .enough) {
                self.endAlertLocked(host_index, depth_key, if (self.depth_watch.lost)
                    std.fmt.bufPrint(&words, "The sounder gives nothing any more. The last depth was {d:.1} {s}.", if (self.feet) .{ self.depth_watch.depth / 0.3048, "ft" } else .{ self.depth_watch.depth, "m" }) catch ""
                else
                    "The water below the sounder is deep enough again.");
                break :blk null;
            }
            // It got worse, so the answer to the first alarm does not count.
            if (was == .shallow and level == .touch) for (self.alerts.items) |*a| {
                if (a.plugin == host_index and std.mem.eql(u8, a.key, depth_key)) a.acknowledged = false;
            };
            const b = self.boat.?;
            const unit = if (self.feet) "ft" else "m";
            const in: f64 = if (self.feet) 1.0 / 0.3048 else 1;
            const depth = self.depth_watch.depth * in;
            break :blk .{
                .severity = .alarm,
                .key = depth_key,
                .title = "Shallow water",
                .body = (if (self.depth_watch.old)
                    std.fmt.bufPrint(&words, "The sounder gives no depth now. The last one was {d:.1} {s}.", .{ depth, unit })
                else if (!b.known)
                    std.fmt.bufPrint(&words, "{d:.1} {s} below the sounder. Lookout counts with a draft of {d:.1} {s}. Set the draft of your boat in Settings.", .{ depth, unit, b.draft * in, unit })
                else if (level == .touch)
                    std.fmt.bufPrint(&words, "{d:.1} {s} below the sounder. The draft of your boat is {d:.1} {s}.", .{ depth, unit, b.draft * in, unit })
                else
                    std.fmt.bufPrint(&words, "{d:.1} {s} below the sounder. Your boat needs {d:.1} {s}.", .{ depth, unit, (b.draft + b.clearance) * in, unit })) catch "The boat needs more water.",
            };
        };
        if (raised) |a| _ = self.hold(host_index, host_id, a, true);
        self.tellNews();
    }

    /// Raises an alarm of the host, or gives a new wording to the one with this key. With
    /// `anew`, it is another danger than the one that somebody answered, so it sounds.
    pub fn hostAlarm(self: *Broker, raised: alerts.Raised, anew: bool) void {
        if (anew) {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.alerts.items) |*a| if (a.plugin == host_index and a.restatedBy(raised) and a.acknowledged) {
                a.acknowledged = false;
                self.alerts_seq += 1;
            };
        }
        _ = self.hold(host_index, host_id, raised, true);
        self.tellNews();
    }

    /// Ends an alarm of the host. One that nobody answered stays, with these words.
    pub fn endHostAlarm(self: *Broker, key: []const u8, body: []const u8) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            self.endAlertLocked(host_index, key, body);
        }
        self.tellNews();
    }

    /// A lost position stays in the store, and the chart shows the last place of the
    /// boat. When a person switched off what gave it, nothing is lost, so it goes.
    fn dropSwitchedOff(self: *Broker, at: vstore.PathValue, wall_ms: i64) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            const p = for (self.plugins.items) |p| {
                if (at.source >= p.source and at.source - p.source < p.source_span) break p;
            } else return;
            const off = p.fix_off_ms orelse return;
            // It gave a position again, so it was a change and not the end. What
            // was still on its way at the change does not count.
            if (at.ts_ms - off >= still_sends_ms) p.fix_off_ms = null;
            if (!at.stale or p.fix_off_ms == null) return;
        }
        self.vessels.clearPath(position_path, at.source, wall_ms);
    }

    /// The plugin that gave the position has stopped for good, and its own alarm
    /// says that the position is missing. "No position" came some seconds before,
    /// during the tries to start it again, so it goes, answered or not.
    fn replaceLostFix(self: *Broker, p: *const Plugin) void {
        self.mu.lock();
        defer self.mu.unlock();
        if (!self.fix_watch.forget(p.source, p.source_span, monoMs())) return;
        for (self.alerts.items, 0..) |a, i| {
            if (a.plugin == host_index and std.mem.eql(u8, a.key, lost_fix.key)) return self.removeAlertLocked(i);
        }
    }

    /// The person changed this plugin, so its position can end with no alarm.
    pub fn forgetFix(self: *Broker, index: u32) void {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.plugins.items) |p| {
            if (p.index != index) continue;
            p.fix_off_ms = wallMs();
            return self.forgetFixLocked(p.source, p.source_span);
        }
    }

    fn forgetFixLocked(self: *Broker, source: SourceId, span: u32) void {
        if (self.fix_watch.forget(source, span, monoMs())) self.endAlertLocked(host_index, lost_fix.key, "");
    }

    fn writeStopped(self: *Broker, json: *std.ArrayList(u8), name: []const u8, brought: budgets.Brought, alarms: bool, then: Stopped) !void {
        const title = try std.fmt.allocPrint(self.alloc, "{s} has stopped", .{name});
        defer self.alloc.free(title);
        const missing = if (brought.position and brought.ships)
            "The position and the ships from it are missing now. "
        else if (brought.position)
            "The position from it is missing now. "
        else if (brought.ships)
            "The ships from it are missing now. "
        else
            "";
        try json.appendSlice(self.alloc, "{\"severity\":\"alarm\",\"key\":\"" ++ stopped_key ++ "\",\"title\":");
        try writeJsonString(json, self.alloc, title);
        try json.print(self.alloc, ",\"body\":\"{s}{s}{s}\"}}", .{
            missing, if (alarms) "Its alarms do not work now. " else "", then.words(),
        });
    }

    /// Put the restated words on an alert already up. True when they are not
    /// what it was already saying, so the caller moves the sequence and the
    /// shell re-reads. An allocation that fails leaves the older words in
    /// place: words a few seconds out of date still name the danger.
    fn setAlertWordsLocked(self: *Broker, a: *Alert, raised: alerts.Raised) bool {
        if (std.mem.eql(u8, a.title, raised.title) and std.mem.eql(u8, a.body, raised.body)) return false;
        const title = self.alloc.dupe(u8, raised.title) catch return false;
        const body = self.alloc.dupe(u8, raised.body) catch {
            self.alloc.free(title);
            return false;
        };
        self.alloc.free(a.title);
        self.alloc.free(a.body);
        a.title = title;
        a.body = body;
        return true;
    }

    /// Silence one alert. What an acknowledgement names is one alert and not a
    /// class of condition: a mariner who has seen the vessel crossing ahead has
    /// not seen the one coming up astern, and one control for both would hide
    /// the second. True when an alert holds that id.
    pub fn ackAlert(self: *Broker, id: u64) bool {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.alerts.items, 0..) |*a, i| {
            if (a.id != id) continue;
            if (a.ended_ms != null) {
                self.removeAlertLocked(i);
                return true;
            }
            if (!a.acknowledged) {
                a.acknowledged = true;
                a.last_ms = monoMs();
                self.alerts_seq += 1;
            }
            return true;
        }
        return false;
    }

    /// Where the vessel is that an alert is about and how old that report is, or null
    /// when it is about none or nobody knows.
    pub fn alertPlace(self: *Broker, id: u64, now_ms: i64) ?struct { lon: f64, lat: f64, age_ms: i64 } {
        const mmsi = blk: {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.alerts.items) |a| {
                if (a.id != id) continue;
                if (a.place) |p| return .{ .lon = p.lon, .lat = p.lat, .age_ms = 0 };
                break :blk a.vessel() orelse return null;
            }
            return null;
        };
        const v = self.ais.get(mmsi) orelse return null;
        return .{ .lon = v.lon orelse return null, .lat = v.lat orelse return null, .age_ms = @max(0, v.ageMs(now_ms)) };
    }

    /// Every live alert, most urgent first, in the order of `alerts.Order`.
    pub fn alertsJson(self: *Broker, out: *std.ArrayList(u8)) !void {
        self.mu.lock();
        defer self.mu.unlock();
        self.clearAlertsLocked(monoMs());
        const alloc = self.alloc;

        const order = try alloc.alloc(u32, self.alerts.items.len);
        defer alloc.free(order);
        for (order, 0..) |*x, i| x.* = @intCast(i);
        std.mem.sort(u32, order, AlertOrder{ .alerts = self.alerts.items }, AlertOrder.less);

        try out.print(alloc, "{{\"seq\":{d},\"alerts\":[", .{self.alerts_seq});
        for (order, 0..) |idx, n| {
            const a = self.alerts.items[idx];
            if (n > 0) try out.append(alloc, ',');
            try out.print(alloc, "{{\"id\":{d},\"plugin\":", .{a.id});
            try writeJsonString(out, alloc, a.plugin_id);
            try out.print(alloc, ",\"severity\":\"{s}\",\"title\":", .{a.severity.name()});
            try writeJsonString(out, alloc, a.title);
            try out.appendSlice(alloc, ",\"body\":");
            try writeJsonString(out, alloc, a.body);
            try out.print(alloc, ",\"raised\":{d},\"ended\":{d},\"acknowledged\":{s}}}", .{
                a.raised_ms,
                a.ended_ms orelse 0,
                if (a.acknowledged) "true" else "false",
            });
        }
        try out.appendSlice(alloc, "]}");
    }

    /// Every alert raised and not yet cleared, as typed rows. The order is the
    /// one `alertsJson` writes, and both read the same list, so a field added
    /// to one and left out of the other fails the test in host_smoke.
    pub fn alertsRead(self: *Broker, out: *pl.Alerts) !void {
        self.mu.lock();
        defer self.mu.unlock();
        self.clearAlertsLocked(monoMs());
        const a = out.alloc();

        const order = try a.alloc(u32, self.alerts.items.len);
        for (order, 0..) |*x, i| x.* = @intCast(i);
        std.mem.sort(u32, order, AlertOrder{ .alerts = self.alerts.items }, AlertOrder.less);

        const recs = try a.alloc(pl.AlertRec, order.len);
        for (order, recs) |idx, *rec| {
            const src = self.alerts.items[idx];
            rec.* = .{ .alert = .{
                .id = src.id,
                .plugin = try pl.str(a, src.plugin_id),
                .title = try pl.str(a, src.title),
                .body = try pl.str(a, src.body),
                .severity = switch (src.severity) {
                    .notice => .notice,
                    .warning => .warning,
                    .alarm => .alarm,
                },
                .acknowledged = @intFromBool(src.acknowledged),
                .raised = src.raised_ms,
                .ended = src.ended_ms orelse 0,
            } };
        }
        out.rows = try pl.published(pl.AlertRec, "alert", a, recs);
        out.seq = self.alerts_seq;
    }

    /// Retire the alerts nobody is keeping alive. An ACKNOWLEDGED alert with
    /// nothing happening to it for `alert_clear_ms` is a condition that has
    /// passed, so the same condition returning raises a fresh alert and sounds
    /// again. An unacknowledged one never retires here: an alarm ends when the
    /// mariner ends it, not when it gets old.
    fn clearAlertsLocked(self: *Broker, now_ms: i64) void {
        var i: usize = 0;
        while (i < self.alerts.items.len) {
            const a = self.alerts.items[i];
            if (!a.acknowledged or now_ms - a.last_ms < alert_clear_ms) {
                i += 1;
                continue;
            }
            _ = self.alerts.orderedRemove(i);
            freeAlert(self.alloc, a);
            self.alerts_seq += 1;
        }
        self.returnAlertsLocked();
    }

    /// Bring back the alerts that gave way, the oldest first, while there is room.
    /// Each is a new one, so it sounds again.
    fn returnAlertsLocked(self: *Broker) void {
        var i: usize = 0;
        while (i < self.waiting.items.len) {
            var a = self.waiting.items[i];
            const as_raised = alerts.Raised{ .severity = a.severity, .key = a.key, .title = a.title, .body = a.body };
            if (!self.makeAlertRoomLocked(a.plugin, as_raised)) {
                i += 1;
                continue;
            }
            self.alerts.ensureUnusedCapacity(self.alloc, 1) catch return;
            _ = self.waiting.orderedRemove(i);
            a.id = self.next_alert_id;
            a.last_ms = monoMs();
            self.alerts.appendAssumeCapacity(a);
            self.next_alert_id += 1;
            self.alerts_seq += 1;
        }
    }

    /// Room for `raised`, one more of this plugin's alerts. At the cap one gives way:
    /// the oldest that the mariner has answered, then the oldest whose danger is over,
    /// then the last in the list when `raised` is more urgent than that. So a person in
    /// the water always has an alarm. False when there is none of these: the raise is
    /// refused rather than quietly dropping an alarm still sounding.
    ///
    /// The last in the list waits, and comes back (`returnAlertsLocked`). A beacon that
    /// fell silent can be a person that the sea covers, so it gives way only to
    /// another person.
    fn makeAlertRoomLocked(self: *Broker, index: u32, raised: alerts.Raised) bool {
        const all = self.alerts.items;
        var live: usize = 0;
        var answered: ?usize = null;
        var over: ?usize = null;
        var silent: ?usize = null;
        var last: ?usize = null;
        for (all, 0..) |a, i| {
            if (a.plugin != index) continue;
            live += 1;
            if (a.acknowledged) {
                if (answered == null or a.id < all[answered.?].id) answered = i;
            } else if (a.ended_ms != null) {
                const oldest = if (a.rank() == 0) &silent else &over;
                if (oldest.* == null or a.id < all[oldest.*.?].id) oldest.* = i;
            } else {
                const order = AlertOrder{ .alerts = all };
                if (last == null or order.less(@intCast(last.?), @intCast(i))) last = i;
            }
        }
        if (live < max_alerts_per_plugin) return true;
        if (answered orelse over) |i| {
            self.removeAlertLocked(i);
            return true;
        }
        const new = alerts.Alert{
            .plugin = index,
            .plugin_id = "",
            .id = 0,
            .severity = raised.severity,
            .key = @constCast(raised.key),
            .title = "",
            .body = "",
            .raised_ms = 0,
            .last_ms = 0,
        };
        if (last) |i| {
            const least = all[i];
            const first = if (new.severity != least.severity) new.severity.louderThan(least.severity) else new.rank() < least.rank();
            if (first) {
                self.waitLocked(i);
                return true;
            }
        }
        if (new.rank() != 0) return false;
        self.removeAlertLocked(silent orelse return false);
        return true;
    }

    /// Take an alert out of the list, to come back when there is room. A plugin has
    /// as many of these as it can have alerts.
    fn waitLocked(self: *Broker, i: usize) void {
        const index = self.alerts.items[i].plugin;
        var n: usize = 0;
        for (self.waiting.items) |a| n += @intFromBool(a.plugin == index);
        if (n >= max_alerts_per_plugin) return self.removeAlertLocked(i);
        self.waiting.ensureUnusedCapacity(self.alloc, 1) catch return self.removeAlertLocked(i);
        self.waiting.appendAssumeCapacity(self.alerts.orderedRemove(i));
        self.alerts_seq += 1;
    }

    fn dropAlertsLocked(self: *Broker, index: u32, keep_unanswered: bool) void {
        var i: usize = 0;
        while (i < self.alerts.items.len) {
            const a = self.alerts.items[i];
            const kept = keep_unanswered and a.severity == .alarm and !a.acknowledged;
            if (a.plugin != index or kept) {
                i += 1;
                continue;
            }
            const gone = self.alerts.orderedRemove(i);
            freeAlert(self.alloc, gone);
            self.alerts_seq += 1;
        }
        i = 0;
        while (i < self.waiting.items.len) {
            const a = self.waiting.items[i];
            if (a.plugin != index or (keep_unanswered and a.severity == .alarm)) {
                i += 1;
                continue;
            }
            freeAlert(self.alloc, self.waiting.orderedRemove(i));
        }
    }

    // -- tables ---------------------------------------------------------------

    // -- sockets, as the natives use them ------------------------------------

    /// Register a connection and hand back its id at once. The resolve and the
    /// connect happen on the I/O thread, so a plugin never blocks mid-event on
    /// a name lookup or a slow handshake; the outcome arrives as
    /// TCP_CONNECTED or TCP_CLOSED.
    pub fn openConn(self: *Broker, plugin: u32, hostname: []const u8, port: u16) i64 {
        if (hostname.len == 0 or hostname.len > 255) return -1;
        const owned = self.alloc.dupe(u8, hostname) catch return -1;
        self.mu.lock();
        const id = self.next_id;
        self.next_id += 1;
        self.conns.append(self.alloc, .{
            .id = id,
            .plugin = plugin,
            .state = .resolving,
            .host = owned,
            .port = port,
        }) catch {
            self.mu.unlock();
            self.alloc.free(owned);
            return -1;
        };
        self.mu.unlock();
        self.wakeIo();
        return id;
    }

    /// Queue bytes for the I/O thread to write. Returns how many were taken,
    /// or -1 for an unknown connection or one belonging to another plugin.
    pub fn sendConn(self: *Broker, plugin: u32, id: i64, data: []const u8) i32 {
        self.mu.lock();
        defer self.mu.unlock();
        const idx = self.connIndexLocked(id) orelse return -1;
        const c = &self.conns.items[idx];
        if (c.plugin != plugin or c.closing) return -1;
        c.out.appendSlice(self.alloc, data) catch return -1;
        self.wakeIo();
        return @intCast(data.len);
    }

    /// Mark a connection for close. The I/O thread reaps it without a
    /// TCP_CLOSED event: the plugin asked, so it already knows.
    pub fn requestClose(self: *Broker, plugin: u32, id: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        const idx = self.connIndexLocked(id) orelse return;
        if (self.conns.items[idx].plugin != plugin) return;
        self.conns.items[idx].closing = true;
        self.wakeIo();
    }

    // -- the I/O thread ------------------------------------------------------

    pub fn start(self: *Broker) !void {
        if (self.io_thread != null) return;
        try net.wakePair(&self.wake);
        self.next_tick = monoMs() + tick_ms;
        self.stopping.store(false, .release);
        self.io_thread = try std.Thread.spawn(.{}, ioMain, .{self});
    }

    pub fn stop(self: *Broker) void {
        const th = self.io_thread orelse {
            // A broker that was never started can still have workers: a native
            // run during `lk_start` reaches this file before the I/O thread
            // exists.
            self.stopWorkers();
            self.awaitWorkers();
            return;
        };
        self.stopping.store(true, .release);
        self.wakeIo();
        th.join();
        self.io_thread = null;
        // The workers write into this broker and are detached, so they have to
        // be gone before anything it owns is. The wake pipe stays open until
        // they are: the last thing each does is write to it.
        self.stopWorkers();
        self.awaitWorkers();
        for (self.wake) |fd| if (net.valid(fd)) net.close(fd);
        self.wake = .{ net.invalid, net.invalid };
    }

    fn awaitWorkers(self: *Broker) void {
        const warn_at = monoMs() + worker_wait_warn_ms;
        var said = false;
        while (self.workers.load(.acquire) > 0) {
            if (!said and monoMs() >= warn_at) {
                said = true;
                self.say(level_warn, "host", "waiting for {d} network worker(s) to finish", .{self.workers.load(.acquire)});
            }
            sleepMs(2);
        }
    }

    /// Tell every fetch and every WebSocket to give up, and shut down their
    /// sockets so a thread parked in a blocking read returns at once instead of
    /// waiting out its 20 s timeout. The threads free themselves; nothing here
    /// joins one, because a peer that stopped answering must not be able to
    /// hold the application open.
    fn stopWorkers(self: *Broker) void {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.fetches.items) |f| f.cancelLocked();
        for (self.wss.items) |w| w.cancelLocked();
    }

    pub fn wakeIo(self: *Broker) void {
        if (!net.valid(self.wake[1])) return;
        const one = [_]u8{0};
        _ = net.send(self.wake[1], &one);
    }

    fn ioMain(self: *Broker) void {
        var fds: std.ArrayList(net.pollfd) = .empty;
        defer fds.deinit(self.alloc);
        // Parallel to `fds` after the wake pipe: which socket each slot is.
        var owners: std.ArrayList(Owner) = .empty;
        defer owners.deinit(self.alloc);

        while (!self.stopping.load(.acquire)) {
            self.startPending();
            const timeout = self.buildPollSet(&fds, &owners);
            const n = net.poll(fds.items, timeout);
            if (n > 0) {
                if (fds.items[0].revents != 0) net.drainWake(self.wake[0]);
                self.serviceSockets(fds.items[1..], owners.items);
            }
            if (net.poll_misses_connect_error) self.checkConnecting();
            self.tick();
        }
    }

    /// One pending connect, handed to a resolver thread.
    const Resolve = struct {
        br: *Broker,
        id: i64,
        plugin: u32,
        port: u16,
        host_len: usize,
        host: [256]u8,
    };

    /// Hand anything tcp_connect queued to a resolver thread of its own.
    ///
    /// getaddrinfo BLOCKS — on a dead nameserver for seconds — and this used to
    /// run inline here, which meant one plugin's bad hostname stopped every
    /// other plugin's socket reads for the duration. A
    /// connect is rare (a reconnect loop is one every two seconds at worst), so
    /// a thread per attempt is the cheap answer at this scale; a resolver pool
    /// is the answer at a larger one.
    fn startPending(self: *Broker) void {
        while (true) {
            var id: i64 = 0;
            var plugin: u32 = 0;
            var port: u16 = 0;
            var host_buf: [256]u8 = undefined;
            var host_len: usize = 0;
            {
                self.mu.lock();
                defer self.mu.unlock();
                const c = for (self.conns.items) |*c| {
                    if (c.state == .resolving and !c.closing) break c;
                } else return;
                id = c.id;
                plugin = c.plugin;
                port = c.port;
                host_len = @min(c.host.len, host_buf.len);
                @memcpy(host_buf[0..host_len], c.host[0..host_len]);
                // Claim it before unlocking so the next pass does not retry it.
                c.state = .connecting;
            }

            const req = self.alloc.create(Resolve) catch {
                self.finishConn(id, plugin, null);
                continue;
            };
            req.* = .{ .br = self, .id = id, .plugin = plugin, .port = port, .host_len = host_len, .host = undefined };
            @memcpy(req.host[0..host_len], host_buf[0..host_len]);

            // Counted before the spawn: `stop` waits on this, and the thread
            // may finish before spawn even returns.
            _ = self.workers.fetchAdd(1, .acq_rel);
            const th = std.Thread.spawn(.{ .stack_size = stack.size(resolver_stack_bytes) }, resolveMain, .{req}) catch |e| {
                _ = self.workers.fetchSub(1, .acq_rel);
                self.alloc.destroy(req);
                self.say(level_warn, "host", "no thread to resolve a connect: {s}", .{@errorName(e)});
                self.finishConn(id, plugin, null);
                continue;
            };
            th.detach();
        }
    }

    /// Resolve one hostname and start the connect, off the I/O thread. The
    /// socket comes back mid-handshake and the I/O thread finishes it on
    /// POLLOUT, exactly as before.
    fn resolveMain(req: *Resolve) void {
        const self = req.br;
        const host = req.host[0..req.host_len];
        const fd: ?net.Socket = net.dial(host, req.port) catch |e| blk: {
            self.say(level_warn, "host", "tcp connect to {s}:{d} failed: {s}", .{ host, req.port, @errorName(e) });
            break :blk null;
        };
        self.finishConn(req.id, req.plugin, fd);
        // The poll set has no slot for a socket that did not exist when it was
        // built, so say so rather than waiting out the tick.
        self.wakeIo();
        self.alloc.destroy(req);
        _ = self.workers.fetchSub(1, .acq_rel);
    }

    /// Attach the socket to its connection, or report the failure as a close.
    fn finishConn(self: *Broker, id: i64, plugin: u32, fd: ?net.Socket) void {
        var gone = false;
        {
            self.mu.lock();
            defer self.mu.unlock();
            const idx = self.connIndexLocked(id) orelse {
                if (fd) |f| net.close(f);
                return;
            };
            if (fd) |f| {
                self.conns.items[idx].fd = f;
                return;
            }
            var c = self.conns.orderedRemove(idx);
            c.out.deinit(self.alloc);
            self.alloc.free(c.host);
            gone = true;
        }
        if (gone) self.push(plugin, Kind.tcp_closed, @bitCast(id), "");
    }

    fn connIndexLocked(self: *Broker, id: i64) ?usize {
        for (self.conns.items, 0..) |c, i| if (c.id == id) return i;
        return null;
    }

    /// Poll set: the wake pipe first, then one slot per connection with a
    /// socket. Returns the timeout in ms — the time to
    /// the next tick, so an idle host wakes 10 times a second.
    ///
    /// BACKPRESSURE lives here. A plugin whose queue is near full has POLL.IN
    /// left off its sockets, so its data backs up in the kernel receive buffer
    /// and from there onto the peer, and the host stops allocating events it
    /// cannot deliver. Only that plugin's sockets go quiet; a slow AIS plugin
    /// does not stop the NMEA feed. On POSIX errors and hangups still arrive,
    /// because poll reports those whether they were asked for or not; the loop
    /// below says what Windows does instead.
    fn buildPollSet(self: *Broker, fds: *std.ArrayList(net.pollfd), owners: *std.ArrayList(Owner)) i32 {
        self.mu.lock();
        defer self.mu.unlock();

        fds.clearRetainingCapacity();
        owners.clearRetainingCapacity();
        fds.append(self.alloc, .{ .fd = self.wake[0], .events = net.POLL.IN, .revents = 0 }) catch {};
        for (self.conns.items) |*c| {
            if (!net.valid(c.fd) or c.closing) continue;
            var events: i16 = 0;
            if (!self.pausedLocked(c.plugin)) events |= net.POLL.IN;
            if (c.state == .connecting or c.out.items.len > 0) events |= net.POLL.OUT;
            // A paused socket with nothing to write asks for nothing. WSAPoll
            // rejects such an entry, so Windows leaves it out and picks the
            // error up on the pass after the plugin drains.
            if (events == 0 and net.poll_needs_events) continue;
            fds.append(self.alloc, .{ .fd = c.fd, .events = events, .revents = 0 }) catch break;
            owners.append(self.alloc, .{ .id = c.id, .udp = false }) catch break;
        }
        // A UDP port has nothing to connect and nothing queued to write, so it
        // only ever asks to read — and the same backpressure rule applies: a
        // plugin behind on its queue stops being handed datagrams, which the
        // kernel then drops at the socket instead of the host dropping them at
        // a full queue.
        for (self.udps.items) |*u| {
            if (!net.valid(u.fd) or u.closing) continue;
            if (self.pausedLocked(u.plugin)) continue;
            fds.append(self.alloc, .{ .fd = u.fd, .events = net.POLL.IN, .revents = 0 }) catch break;
            owners.append(self.alloc, .{ .id = u.id, .udp = true }) catch break;
        }

        const now = monoMs();
        const wait = self.next_tick - now;
        return @intCast(std.math.clamp(wait, 0, tick_ms));
    }

    /// Whether this plugin's sockets are being read, with the state change
    /// logged once each way so a stalled plugin is visible rather than merely
    /// slow.
    fn pausedLocked(self: *Broker, plugin: u32) bool {
        if (plugin >= self.queues.items.len) return false;
        const q = &self.queues.items[plugin];
        const want = q.depth() >= pause_reads_at;
        if (want != q.paused) {
            q.paused = want;
            const id = self.idOfLocked(plugin);
            if (want) {
                self.say(level_warn, id, "queue at {d} events: pausing this plugin's socket reads", .{q.depth()});
            } else {
                self.say(level_info, id, "queue drained to {d} events: reading again", .{q.depth()});
            }
        }
        return want;
    }

    fn serviceSockets(self: *Broker, fds: []net.pollfd, owners: []const Owner) void {
        for (fds, 0..) |pfd, i| {
            if (i >= owners.len) break;
            if (pfd.revents == 0) continue;
            if (owners[i].udp) {
                self.serviceUdp(owners[i].id);
                continue;
            }
            self.serviceOne(owners[i].id, pfd.revents);
        }
        self.reapClosing();
    }

    fn serviceOne(self: *Broker, id: i64, revents: i16) void {
        var plugin: u32 = 0;
        var fd: net.Socket = net.invalid;
        var state: ConnState = .open;
        {
            self.mu.lock();
            defer self.mu.unlock();
            const idx = self.connIndexLocked(id) orelse return;
            const c = &self.conns.items[idx];
            if (c.closing) return;
            plugin = c.plugin;
            fd = c.fd;
            state = c.state;
        }

        if (state == .connecting) {
            const err = net.soError(fd);
            if (err != 0 or (revents & (net.POLL.ERR | net.POLL.HUP | net.POLL.NVAL)) != 0) {
                self.closeConn(id, plugin, true);
                return;
            }
            {
                self.mu.lock();
                defer self.mu.unlock();
                const idx = self.connIndexLocked(id) orelse return;
                self.conns.items[idx].state = .open;
            }
            self.push(plugin, Kind.tcp_connected, @bitCast(id), "");
            return;
        }

        if ((revents & net.POLL.OUT) != 0) self.flushConn(id);

        if ((revents & net.POLL.IN) != 0) {
            var buf: [read_chunk]u8 = undefined;
            const n = net.recv(fd, &buf);
            if (n > 0) {
                self.push(plugin, Kind.tcp_data, @bitCast(id), buf[0..@intCast(n)]);
            } else if (n == 0) {
                self.closeConn(id, plugin, true);
                return;
            } else if (!net.retryable()) {
                self.closeConn(id, plugin, true);
                return;
            }
        }
        if ((revents & (net.POLL.ERR | net.POLL.HUP | net.POLL.NVAL)) != 0) {
            self.closeConn(id, plugin, true);
        }
    }

    /// Ask every connecting socket whether it has failed. Windows only:
    /// WSAPoll never reports a failed non-blocking connect — no POLLERR, no
    /// POLLHUP — so without this a refused connect would sit in `connecting`
    /// for ever. SO_ERROR does report it. The cap is a pass limit, not a
    /// total: a connect left over is checked on the next pass, 100 ms later.
    fn checkConnecting(self: *Broker) void {
        var ids: [16]i64 = undefined;
        var socks: [16]net.Socket = undefined;
        var plugins: [16]u32 = undefined;
        var n: usize = 0;
        {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.conns.items) |*c| {
                if (c.state != .connecting or c.closing or !net.valid(c.fd)) continue;
                if (n == ids.len) break;
                ids[n] = c.id;
                socks[n] = c.fd;
                plugins[n] = c.plugin;
                n += 1;
            }
        }
        for (0..n) |i| {
            if (net.soError(socks[i]) != 0) self.closeConn(ids[i], plugins[i], true);
        }
    }

    fn flushConn(self: *Broker, id: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        const idx = self.connIndexLocked(id) orelse return;
        const c = &self.conns.items[idx];
        while (c.out.items.len > 0) {
            const n = net.send(c.fd, c.out.items);
            if (n <= 0) return;
            const wrote: usize = @intCast(n);
            std.mem.copyForwards(u8, c.out.items[0 .. c.out.items.len - wrote], c.out.items[wrote..]);
            c.out.shrinkRetainingCapacity(c.out.items.len - wrote);
        }
    }

    /// Take a connection down. `notify` sends TCP_CLOSED — true when the peer
    /// or an error ended it, false when the plugin asked for the close.
    fn closeConn(self: *Broker, id: i64, plugin: u32, notify: bool) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            const idx = self.connIndexLocked(id) orelse return;
            var c = self.conns.orderedRemove(idx);
            if (net.valid(c.fd)) net.close(c.fd);
            c.out.deinit(self.alloc);
            self.alloc.free(c.host);
        }
        if (notify) self.push(plugin, Kind.tcp_closed, @bitCast(id), "");
    }

    /// Sockets tcp_close, udp_close or a plugin drop marked. Done outside the
    /// poll walk so a close cannot invalidate the slot being serviced, and
    /// ONLY here for conns and udps: this thread is the one that reads them,
    /// so a close here can never race its own recv.
    fn reapClosing(self: *Broker) void {
        while (true) {
            var id: i64 = 0;
            {
                self.mu.lock();
                defer self.mu.unlock();
                const c = for (self.conns.items) |*c| {
                    if (c.closing) break c;
                } else break;
                id = c.id;
            }
            self.closeConn(id, 0, false);
        }
        self.mu.lock();
        defer self.mu.unlock();
        var i: usize = 0;
        while (i < self.udps.items.len) {
            if (!self.udps.items[i].closing) {
                i += 1;
                continue;
            }
            // Under mu, like closeConn: sendUdp holds mu across its send, so
            // the descriptor cannot be closed and reused mid-send.
            const u = self.udps.orderedRemove(i);
            if (net.valid(u.fd)) net.close(u.fd);
        }
    }

    // -- UDP, as the natives use it ------------------------------------------

    /// Bind a UDP port and hand back its id. There is no connect and no
    /// handshake, so unlike `openConn` this either works now or fails now.
    pub fn openUdp(self: *Broker, plugin: u32, port: u16) i64 {
        const fd = net.udpBind(port) catch |e| {
            self.say(level_warn, self.idOf(plugin), "udp_open {d}: {s}", .{ port, @errorName(e) });
            return -1;
        };
        const bound = net.udpPort(fd);
        self.mu.lock();
        const id = self.next_id;
        self.next_id += 1;
        self.udps.append(self.alloc, .{ .id = id, .plugin = plugin, .fd = fd, .port = bound }) catch {
            self.mu.unlock();
            net.close(fd);
            return -1;
        };
        self.mu.unlock();
        self.wakeIo();
        return id;
    }

    /// Send one datagram. `host` must be an IP LITERAL: a name would need a
    /// resolver, and this runs on the thread of the app, which must not wait. 255.255.255.255 works,
    /// which is what NMEA over UDP uses.
    pub fn sendUdp(self: *Broker, plugin: u32, id: i64, data: []const u8, host: []const u8, port: u16) i32 {
        if (data.len > udp_max_datagram) return -1;
        var addrs: [max_addrs]Addr = undefined;
        const n = net.resolveNumeric(host, port, &addrs) catch {
            self.say(level_warn, self.idOf(plugin), "udp_send: {s} is not an IP address", .{host});
            return -1;
        };
        self.mu.lock();
        var fd: net.Socket = net.invalid;
        for (self.udps.items) |u| {
            if (u.id == id and u.plugin == plugin and !u.closing) fd = u.fd;
        }
        if (!net.valid(fd)) {
            self.mu.unlock();
            return -1;
        }
        // Sent under mu: the send does not block, and the reap closes UDP
        // descriptors under mu, so this one cannot be closed and reused
        // between the lookup and the sendto.
        const wrote = net.udpSendTo(fd, data, &addrs[0]);
        self.mu.unlock();
        if (wrote < 0) return -1;
        _ = n;
        return @intCast(wrote);
    }

    /// Close a UDP port the plugin opened. Marked here, closed by the I/O
    /// thread's reap — a close on this thread races the recvfrom the I/O
    /// thread may be inside. No event: the plugin asked, so it already knows.
    pub fn closeUdp(self: *Broker, plugin: u32, id: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        for (self.udps.items) |*u| {
            if (u.id != id or u.plugin != plugin or u.closing) continue;
            u.closing = true;
            if (net.valid(u.fd)) net.shutdownBoth(u.fd);
            self.wakeIo();
            return;
        }
    }

    /// One datagram off one bound port, on the I/O thread.
    ///
    /// The buffer is one byte over the cap so an oversize datagram is visible:
    /// recvfrom truncates silently, and a plugin handed the first 8192 bytes of
    /// a 9 KB NMEA burst would parse a corrupt sentence and never know.
    fn serviceUdp(self: *Broker, id: i64) void {
        var fd: net.Socket = net.invalid;
        var plugin: u32 = 0;
        {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.udps.items) |u| {
                if (u.id == id and !u.closing) {
                    fd = u.fd;
                    plugin = u.plugin;
                }
            }
        }
        if (!net.valid(fd)) return;

        var buf: [udp_max_datagram + 1]u8 = undefined;
        while (true) {
            const n = net.udpRecv(fd, &buf);
            if (n < 0) return;
            if (n > udp_max_datagram) {
                self.say(level_warn, self.idOf(plugin), "udp: dropped a datagram over {d} bytes", .{udp_max_datagram});
                continue;
            }
            self.push(plugin, Kind.udp_data, @bitCast(id), buf[0..@intCast(n)]);
            // One pass reads what is queued; the poll loop comes back for more.
            return;
        }
    }

    pub fn idOf(self: *Broker, plugin: u32) []const u8 {
        self.mu.lock();
        defer self.mu.unlock();
        return self.idOfLocked(plugin);
    }

    // -- HTTP, as the natives use it -----------------------------------------

    /// True when there is room for one more fetch of this plugin. The caller holds `mu`.
    pub fn mayFetchLocked(self: *Broker, plugin: u32) bool {
        var own: u32 = 0;
        for (self.fetches.items) |f| own += @intFromBool(f.plugin == plugin);
        return own < http_max_inflight_each and self.fetching < http_max_inflight;
    }

    /// Start a fetch on a thread of its own and hand back its id. Everything
    /// slow — the name lookup, the TLS handshake, the body — happens there, so
    /// neither the app nor the I/O thread waits for a
    /// server.
    pub fn startFetch(self: *Broker, plugin: u32, req: FetchRequest) i64 {
        const f = self.alloc.create(Fetch) catch return -1;
        f.* = .{ .br = self, .id = 0, .plugin = plugin, .req = req };

        self.mu.lock();
        if (!self.mayFetchLocked(plugin)) {
            self.mu.unlock();
            self.say(level_warn, self.idOf(plugin), "http_fetch refused: {d} at once for one plugin, {d} for all", .{ http_max_inflight_each, http_max_inflight });
            f.req.deinit(self.alloc);
            self.alloc.destroy(f);
            return -1;
        }
        const id = self.next_id;
        self.next_id += 1;
        f.id = id;
        self.fetches.append(self.alloc, f) catch {
            self.mu.unlock();
            f.req.deinit(self.alloc);
            self.alloc.destroy(f);
            return -1;
        };
        self.fetching += 1;
        self.mu.unlock();

        _ = self.workers.fetchAdd(1, .acq_rel);
        const th = std.Thread.spawn(.{ .stack_size = stack.size(worker_stack_bytes) }, fetchMain, .{f}) catch |e| {
            _ = self.workers.fetchSub(1, .acq_rel);
            self.say(level_warn, self.idOf(plugin), "http_fetch: no thread: {s}", .{@errorName(e)});
            self.retireFetch(f);
            return -1;
        };
        th.detach();
        return id;
    }

    /// Take a fetch out of the list and free it. Called by its own thread, and
    /// by `startFetch` when the thread could not be made.
    pub fn retireFetch(self: *Broker, f: *Fetch) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.fetches.items, 0..) |item, i| {
                if (item == f) {
                    _ = self.fetches.orderedRemove(i);
                    break;
                }
            }
            if (self.fetching > 0) self.fetching -= 1;
        }
        f.req.deinit(self.alloc);
        self.alloc.destroy(f);
    }

    // -- WebSocket, as the natives use it -------------------------------------

    /// Open a WebSocket on a thread of its own and hand back its id. The
    /// handshake happens there; the plugin hears WS_OPEN or WS_CLOSED.
    pub fn openWs(self: *Broker, plugin: u32, url: []u8, protocols: []u8) i64 {
        const w = self.alloc.create(Ws) catch {
            self.alloc.free(url);
            self.alloc.free(protocols);
            return -1;
        };
        w.* = .{ .br = self, .id = 0, .plugin = plugin, .url = url, .protocols = protocols };
        // Without the pair every send, close and shutdown waits out the full
        // ws_poll_ms; the poll timeout stays as the fallback when a host has
        // no descriptors to spare.
        net.wakePair(&w.wake) catch {};

        self.mu.lock();
        const id = self.next_id;
        self.next_id += 1;
        w.id = id;
        self.wss.append(self.alloc, w) catch {
            self.mu.unlock();
            w.free(self.alloc);
            return -1;
        };
        self.mu.unlock();

        _ = self.workers.fetchAdd(1, .acq_rel);
        const th = std.Thread.spawn(.{ .stack_size = stack.size(worker_stack_bytes) }, wsMain, .{w}) catch |e| {
            _ = self.workers.fetchSub(1, .acq_rel);
            self.say(level_warn, self.idOf(plugin), "ws_connect: no thread: {s}", .{@errorName(e)});
            self.retireWs(w);
            return -1;
        };
        th.detach();
        return id;
    }

    /// Queue one text message for a WebSocket's own thread to write. The write
    /// itself never happens here: a TLS record must be produced by one thread
    /// at a time, and the app must not wait for it.
    pub fn sendWs(self: *Broker, plugin: u32, id: i64, text: []const u8) i32 {
        if (text.len > webio.max_message) return -1;
        const owned = self.alloc.dupe(u8, text) catch return -1;
        self.mu.lock();
        const w = self.wsForLocked(plugin, id) orelse {
            self.mu.unlock();
            self.alloc.free(owned);
            return -1;
        };
        if (w.out.items.len >= ws_max_queued_frames or w.out_bytes + owned.len > ws_max_queued_bytes) {
            self.mu.unlock();
            self.alloc.free(owned);
            return -1;
        }
        w.out.append(self.alloc, owned) catch {
            self.mu.unlock();
            self.alloc.free(owned);
            return -1;
        };
        w.out_bytes += owned.len;
        w.wakeLocked();
        self.mu.unlock();
        return @intCast(text.len);
    }

    /// Ask a WebSocket to close. Its thread sends the close frame and answers
    /// with WS_CLOSED, so a plugin sees the same event whoever started it.
    pub fn closeWs(self: *Broker, plugin: u32, id: i64) void {
        self.mu.lock();
        defer self.mu.unlock();
        const w = self.wsForLocked(plugin, id) orelse return;
        w.closing = true;
        w.wakeLocked();
    }

    fn wsForLocked(self: *Broker, plugin: u32, id: i64) ?*Ws {
        for (self.wss.items) |w| {
            if (w.id == id and w.plugin == plugin and !w.cancelled) return w;
        }
        return null;
    }

    pub fn retireWs(self: *Broker, w: *Ws) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            for (self.wss.items, 0..) |item, i| {
                if (item == w) {
                    _ = self.wss.orderedRemove(i);
                    break;
                }
            }
        }
        w.free(self.alloc);
    }

    // -- storage --------------------------------------------------------------

    /// Point the per-plugin key-value files at a directory the application
    /// owns. Call before `start`. Without it the broker finds the platform's
    /// own place for data that must survive; if there is none, storage still
    /// works and is forgotten at shutdown.
    ///
    /// This is DATA, not cache. `lookout_set_cache_dir` names a directory the
    /// operating system may purge, and a plugin's saved settings must not live
    /// where a low-disk sweep can take them.
    pub fn setStorageDir(self: *Broker, path: []const u8) void {
        self.mu.lock();
        defer self.mu.unlock();
        if (self.storage_dir) |d| self.alloc.free(d);
        self.storage_dir = self.alloc.dupe(u8, path) catch null;
        self.storage_dir_resolved = true;
    }

    /// The directory in force, resolved once. Null when nothing writable was
    /// found, which is said out loud the first time a plugin stores anything.
    fn storageDirLocked(self: *Broker) ?[]const u8 {
        if (!self.storage_dir_resolved) {
            self.storage_dir_resolved = true;
            self.storage_dir = defaultStorageDir(self.alloc);
            if (self.storage_dir == null) {
                self.say(level_warn, "host", "no writable data directory: plugin storage is memory only", .{});
            }
        }
        return self.storage_dir;
    }

    /// This plugin's store, loaded from its file the first time it is asked
    /// for. A file that will not parse is logged and treated as empty rather
    /// than refused: a plugin that cannot start because its saved state is
    /// corrupt is worse than one that starts with none.
    fn kvForLocked(self: *Broker, plugin: u32) ?*KvStore {
        for (self.kv.items) |*store| {
            if (store.plugin == plugin) return store;
        }
        const id = self.idOfLocked(plugin);
        self.kv.append(self.alloc, .{ .plugin = plugin, .id = id }) catch return null;
        const store = &self.kv.items[self.kv.items.len - 1];
        const dir = self.storageDirLocked() orelse return store;
        store.load(self.alloc, dir) catch |e| {
            self.say(level_warn, id, "storage: {s}.json not read: {s}", .{ id, @errorName(e) });
        };
        return store;
    }

    /// The size of the value under `key`, or -1 when there is none. `out` is
    /// written only when the value FITS: the two-call pattern is to ask with a
    /// zero-length buffer, then ask again with one the right size.
    pub fn storageGet(self: *Broker, plugin: u32, key: []const u8, out: []u8) i32 {
        if (key.len == 0 or key.len > storage_max_key) return -1;
        self.mu.lock();
        defer self.mu.unlock();
        const store = self.kvForLocked(plugin) orelse return -1;
        const value = store.get(key) orelse return -1;
        if (value.len <= out.len) @memcpy(out[0..value.len], value);
        return @intCast(value.len);
    }

    /// All that a plugin stored: the sizes of a key and its value as two numbers of 32
    /// bits, then both, and so on. The result is the size, and `out` has it when it fits.
    pub fn storageAll(self: *Broker, plugin: u32, out: []u8) i64 {
        self.mu.lock();
        defer self.mu.unlock();
        const store = self.kvForLocked(plugin) orelse return -1;
        const size = store.bytes + 8 * store.entries.items.len;
        if (size > out.len) return @intCast(size);
        var w = std.Io.Writer.fixed(out);
        for (store.entries.items) |e| {
            w.writeInt(u32, @intCast(e.key.len), .little) catch unreachable;
            w.writeInt(u32, @intCast(e.value.len), .little) catch unreachable;
            w.writeAll(e.key) catch unreachable;
            w.writeAll(e.value) catch unreachable;
        }
        return @intCast(size);
    }

    /// Write `value` under `key`, or delete the key when `value` is empty.
    /// Returns 0, or -1 when a cap is in the way.
    pub fn storagePut(self: *Broker, plugin: u32, key: []const u8, value: []const u8) i32 {
        if (key.len == 0 or key.len > storage_max_key or !printableKey(key)) return -1;
        if (value.len > storage_max_value) return -1;
        self.mu.lock();
        defer self.mu.unlock();
        const store = self.kvForLocked(plugin) orelse return -1;
        store.put(self.alloc, key, value) catch |e| {
            self.say(level_warn, store.id, "storage_put {s}: {s}", .{ key, @errorName(e) });
            return -1;
        };
        const dir = self.storageDirLocked() orelse return 0;
        // Write through. A put is a mariner changing something, not a data
        // stream, so the cost is a few hundred microseconds a few times an
        // hour, and nothing is lost if the application is killed.
        store.save(self.alloc, dir) catch |e| {
            self.say(level_warn, store.id, "storage: {s}.json not written: {s}", .{ store.id, @errorName(e) });
            return -1;
        };
        return 0;
    }

    /// Forget a plugin's in-memory store. The FILE stays: a plugin that
    /// trapped must find its settings again next time it loads.
    fn dropKvLocked(self: *Broker, plugin: u32) void {
        for (self.kv.items, 0..) |*store, i| {
            if (store.plugin != plugin) continue;
            store.deinit(self.alloc);
            _ = self.kv.orderedRemove(i);
            return;
        }
    }

    // -- files ----------------------------------------------------------------

    // -- the tick ------------------------------------------------------------

    fn tick(self: *Broker) void {
        const mono = monoMs();
        if (mono < self.next_tick) return;
        self.next_tick = mono + tick_ms;
        const steady = steadyMs();
        const now = wallMs();

        self.ageStores(mono, steady, now);
        _ = self.ais.evict(now) catch {};
    }

    /// What the time does to the position and the other values.
    pub fn ageStores(self: *Broker, mono: i64, steady: i64, now: i64) void {
        const by = self.set_clock.look(now, steady);
        if (by != 0) {
            self.vessels.clockSet(by, now);
            self.ais.clockSet(by, now);
            self.mu.lock();
            defer self.mu.unlock();
            for (self.plugins.items) |p| if (p.fix_off_ms) |*off| {
                off.* += by;
            };
        }
        // FIRST: a value that grows old produces no write.
        _ = self.vessels.refresh(now);
        self.watchFix(mono, steady, now);
        self.watchDepth(mono, now);
    }
};

// ---- the clock ---------------------------------------------------------------

/// Wall clock, milliseconds since the epoch: what a `ts` on the wire means and
/// what the stores are stamped with. Zig 0.16 dropped std.time.milliTimestamp,
/// so this reads the platform clock directly.
///
/// src/clock.zig holds the same read for the core. The plugin host is rooted as
/// its own module by several test targets, so it cannot import a file above
/// src/plugin; merging the two costs a module dependency in every one of those
/// targets.
pub fn wallMs() i64 {
    if (comptime builtin.os.tag == .windows) {
        // FILETIME counts 100 ns ticks from 1601-01-01. 11644473600 seconds
        // separate that epoch from the Unix one.
        var ft: [2]u32 = .{ 0, 0 };
        win.GetSystemTimeAsFileTime(&ft);
        const ticks = (@as(u64, ft[1]) << 32) | ft[0];
        return @intCast(@divTrunc(ticks, 10_000) -% 11_644_473_600_000);
    } else {
        var ts: std.c.timespec = undefined;
        if (std.c.clock_gettime(.REALTIME, &ts) != 0) return 0;
        return @as(i64, ts.sec) * 1000 + @divTrunc(@as(i64, ts.nsec), 1_000_000);
    }
}

/// Monotonic milliseconds: the pace of the tick, which must not
/// jump when the clock is set.
pub fn monoMs() i64 {
    if (comptime builtin.os.tag == .windows) {
        // The performance counter is the monotonic clock on Windows.
        // GetTickCount64 is monotonic too but steps by the 10-16 ms timer
        // tick, which is coarse against the tick. The 128-bit
        // multiply keeps a counter of years from overflowing.
        var freq: i64 = 0;
        var now: i64 = 0;
        if (win.QueryPerformanceFrequency(&freq) == 0 or freq == 0) return wallMs();
        _ = win.QueryPerformanceCounter(&now);
        return @intCast(@divTrunc(@as(i128, now) * 1000, freq));
    } else {
        var ts: std.c.timespec = undefined;
        if (std.c.clock_gettime(.MONOTONIC, &ts) != 0) return wallMs();
        return @as(i64, ts.sec) * 1000 + @divTrunc(@as(i64, ts.nsec), 1_000_000);
    }
}

/// Monotonic milliseconds that also count the sleep of the computer. The monotonic
/// clock of Linux stands still in it, and the one of each other system does not.
pub fn steadyMs() i64 {
    if (comptime builtin.os.tag != .linux) return monoMs();
    var ts: std.c.timespec = undefined;
    if (std.c.clock_gettime(.BOOTTIME, &ts) != 0) return monoMs();
    return @as(i64, ts.sec) * 1000 + @divTrunc(@as(i64, ts.nsec), 1_000_000);
}

/// A kernel sleep. Zig 0.16's std.Thread.sleep wants an Io this layer does not
/// take; the same externs the rest of the core uses (src/lock.zig).
pub fn sleepMs(ms: u32) void {
    if (comptime builtin.os.tag == .windows) {
        win.Sleep(ms);
    } else {
        const p = struct {
            extern "c" fn usleep(usec: u32) c_int;
        };
        _ = p.usleep(ms * 1000);
    }
}

const t = std.testing;
const Fixture = testing.Fixture;
const removeScratch = testing.removeScratch;
const scratchDir = testing.scratchDir;

test "dropping a plugin takes its queued events and its store contributions" {
    var vessels = try vstore.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = ais_store.AisStore.init(t.allocator);
    defer ais.deinit();
    var b = Broker.init(t.allocator, &vessels, &ais, .{});
    defer b.deinit();

    // Three ids: the plugin's own and one for each of two connections. What it
    // published under any of them is its contribution, so all three go.
    var p = Plugin{
        .broker = &b,
        .index = 1,
        .id = "org.beetlebug.gone",
        .source = 1,
        .source_span = 3,
        .caps = Caps.empty,
    };
    try b.registerPlugin(&p);
    for ([_]SourceId{ 1, 2, 3 }) |sid| {
        try vessels.registerSource(sid);
        try vessels.set("navigation.position", "{\"lat\":1,\"lon\":2}", 0, sid);
        try ais.upsert(.{ .mmsi = 5 + sid, .lat = 1, .lon = 2, .ts_ms = 0 }, sid);
    }

    b.push(0, Kind.tcp_data, 1, "");
    b.push(1, Kind.tcp_data, 2, "");
    b.push(0, Kind.tcp_data, 3, "");
    b.dropPlugin(1, 100, .closed);

    try t.expect(!p.enabled);
    try t.expectEqual(@as(usize, 2), b.queued());
    try t.expectEqual(@as(usize, 0), b.queuedFor(1));
    const a = b.popFor(0).?;
    b.freeEvent(a);
    const c = b.popFor(0).?;
    defer b.freeEvent(c);
    try t.expectEqual(@as(u64, 1), a.handle);
    try t.expectEqual(@as(u64, 3), c.handle);
    try t.expect(vessels.readElected("navigation.position", 100) == null);
    try t.expectEqual(@as(usize, 0), ais.count());
}

test "a lost position is one alarm of the host, which ends when the position is back" {
    var vessels = try vstore.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = ais_store.AisStore.init(t.allocator);
    defer ais.deinit();
    var b = Broker.init(t.allocator, &vessels, &ais, .{});
    defer b.deinit();
    var p = Plugin{ .broker = &b, .index = 0, .id = "org.beetlebug.gps", .source = 1, .source_span = 3, .caps = Caps.empty };
    try b.registerPlugin(&p);

    const Feed = struct {
        b: *Broker,
        mono: i64,
        wall: i64,

        /// Seconds as the fanout runs them. A `value` comes each second.
        fn go(f: *@This(), value: ?[]const u8, s: usize) !void {
            for (0..s * 10) |i| {
                f.mono += 100;
                f.wall += 100;
                if (value) |v| if (i % 10 == 0) try f.b.vessels.set("navigation.position", v, f.wall, 2);
                f.b.watchFix(f.mono, f.mono, f.wall);
            }
        }
    };
    var f = Feed{ .b = &b, .mono = monoMs(), .wall = wallMs() };
    const here = "{\"lat\":1,\"lon\":2}";

    try f.go(null, 60);
    try f.go(here, 20);
    try t.expectEqual(@as(usize, 0), b.alerts.items.len);

    // The receiver still speaks, and says that it has no position.
    try f.go("null", 120);
    try t.expectEqual(@as(usize, 1), b.alerts.items.len);
    try t.expectEqual(alerts.Severity.alarm, b.alerts.items[0].severity);
    try t.expectEqualStrings("No position", b.alerts.items[0].title);

    // Answered, it stays answered while the position is away, and goes when it is back.
    try t.expect(b.ackAlert(b.alerts.items[0].id));
    try f.go(null, 120);
    try t.expectEqual(@as(usize, 1), b.alerts.items.len);
    try t.expect(b.alerts.items[0].acknowledged);
    try f.go(here, 40);
    try t.expectEqual(@as(usize, 0), b.alerts.items.len);

    // Nobody answers. The position is back, so the alarm stays and does not say that
    // it is away. When it is lost again, the same alarm says that.
    try f.go(null, 40);
    try f.go(here, 40);
    try t.expectEqual(@as(usize, 1), b.alerts.items.len);
    try t.expectEqualStrings("The position was lost", b.alerts.items[0].title);
    try t.expect(!b.alerts.items[0].acknowledged);
    try f.go(null, 40);
    try t.expectEqual(@as(usize, 1), b.alerts.items.len);
    try t.expectEqualStrings("No position", b.alerts.items[0].title);
    try f.go(here, 40);
    try t.expect(b.ackAlert(b.alerts.items[0].id));
    try t.expectEqual(@as(usize, 0), b.alerts.items.len);

    // The person takes the right to give a position away.
    b.clearVesselSources(1, 3, f.wall);
    b.forgetFix(0);
    try f.go(null, 120);
    try t.expectEqual(@as(usize, 0), b.alerts.items.len);
}

test "a plugin that stops for good leaves one alarm, also when the position was lost before" {
    var vessels = try vstore.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = ais_store.AisStore.init(t.allocator);
    defer ais.deinit();
    var b = Broker.init(t.allocator, &vessels, &ais, .{});
    defer b.deinit();
    var gives = Caps.empty;
    gives.insert(.vessel_publish);
    var p = Plugin{ .broker = &b, .index = 0, .id = "org.beetlebug.gps", .source = 1, .source_span = 3, .caps = gives };
    p.brought.position = true;
    try b.registerPlugin(&p);

    const mono = monoMs();
    const wall = wallMs();
    try vessels.set("navigation.position", "{\"lat\":1,\"lon\":2}", wall, 2);
    b.watchFix(mono, mono, wall);
    b.dropPlugin(0, wall, .broke);
    // It runs again after a second, and it gives no position any more.
    b.alarmStopped(0, "GPS", false, .again);
    b.endStopped(0);
    var ms: i64 = 0;
    while (ms <= 36_000) : (ms += 100) b.watchFix(mono + ms, mono + ms, wall + ms);
    try t.expectEqual(@as(usize, 2), b.alerts.items.len);
    try t.expectEqualStrings("It runs again.", b.alerts.items[0].body);
    try t.expectEqualStrings("No position", b.alerts.items[1].title);

    b.alarmStopped(0, "GPS", false, .by_hand);
    try t.expectEqual(@as(usize, 1), b.alerts.items.len);
    try t.expectEqualStrings("GPS has stopped", b.alerts.items[0].title);
}

test "shallow water below the boat raises an alarm" {
    var vessels = try vstore.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = ais_store.AisStore.init(t.allocator);
    defer ais.deinit();
    var b = Broker.init(t.allocator, &vessels, &ais, .{});
    defer b.deinit();

    const Feed = struct {
        b: *Broker,
        mono: i64,
        wall: i64,

        fn go(f: *@This(), value: []const u8, s: usize) !void {
            for (0..s * 10) |i| {
                f.mono += 100;
                f.wall += 100;
                if (i % 10 == 0) try f.b.vessels.set(depth_path, value, f.wall, 2);
                f.b.watchDepth(f.mono, f.wall);
            }
        }
    };
    var f = Feed{ .b = &b, .mono = monoMs(), .wall = wallMs() };

    // Nobody said what the boat needs.
    try f.go("1.5", 60);
    try t.expectEqual(0, b.alerts.items.len);

    b.setBoat(.{ .draft = 1.7, .clearance = 0.6 });
    try f.go("4.2", 20);
    try t.expectEqual(0, b.alerts.items.len);
    try f.go("2.0", 10);
    try t.expectEqual(1, b.alerts.items.len);
    try t.expectEqual(alerts.Severity.alarm, b.alerts.items[0].severity);
    try t.expectEqualStrings("Shallow water", b.alerts.items[0].title);
    try t.expectEqualStrings("2.0 m below the sounder. Your boat needs 2.3 m.", b.alerts.items[0].body);

    // Answered, it stays answered at the same depth, and sounds again when it gets worse.
    try t.expect(b.ackAlert(b.alerts.items[0].id));
    try f.go("2.0", 60);
    try t.expect(b.alerts.items[0].acknowledged);
    b.setFeet(true);
    try f.go("1.5", 10);
    try t.expectEqual(1, b.alerts.items.len);
    try t.expect(!b.alerts.items[0].acknowledged);
    try t.expectEqualStrings("4.9 ft below the sounder. The draft of your boat is 5.6 ft.", b.alerts.items[0].body);

    // The draft is not from the person, so it is not the one of their boat.
    b.setFeet(false);
    b.setBoat(.{ .draft = 1.7, .clearance = 0.6, .known = false });
    try f.go("1.5", 15);
    try t.expectEqualStrings("1.5 m below the sounder. Lookout counts with a draft of 1.7 m. Set the draft of your boat in Settings.", b.alerts.items[0].body);

    // The sounder loses the bottom.
    try f.go("0", 30);
    try t.expectEqualStrings("The sounder gives no depth now. The last one was 1.5 m.", b.alerts.items[0].body);

    // Nobody answered the second one, so it stays with other words.
    try f.go("8", 30);
    try t.expectEqual(1, b.alerts.items.len);
    try t.expect(b.alerts.items[0].ended_ms != null);
    try t.expectEqualStrings("The water below the sounder is deep enough again.", b.alerts.items[0].body);

    // Somebody pulls the plug of the sounder, and nobody knows if the water is deep.
    try f.go("1.5", 10);
    for (0..700) |_| {
        f.mono += 100;
        f.wall += 100;
        b.watchDepth(f.mono, f.wall);
    }
    try t.expect(b.alerts.items[0].ended_ms != null);
    try t.expectEqualStrings("The sounder gives nothing any more. The last depth was 1.5 m.", b.alerts.items[0].body);
}

test "the last place of the boat stays, until a person switches off what gave it" {
    var vessels = try vstore.Store.init(t.allocator);
    defer vessels.deinit();
    var ais = ais_store.AisStore.init(t.allocator);
    defer ais.deinit();
    var b = Broker.init(t.allocator, &vessels, &ais, .{});
    defer b.deinit();
    var p = Plugin{ .broker = &b, .index = 0, .id = "org.beetlebug.gps", .source = 1, .source_span = 3, .caps = Caps.empty };
    try b.registerPlugin(&p);
    const mono = monoMs();
    const wall = wallMs();
    const here = "{\"lat\":1,\"lon\":2}";

    // The plugin breaks. Its speed goes at once, and the place grows old.
    try vessels.set(position_path, here, wall, 2);
    try vessels.set("navigation.speedOverGround", "3", wall, 2);
    b.dropPlugin(0, wall, .broke);
    try t.expect(vessels.readElected("navigation.speedOverGround", wall) == null);
    b.watchFix(mono + 60_000, mono + 60_000, wall + 60_000);
    try t.expect(vessels.readElected(position_path, wall + 60_000).?.stale);

    // The person changes the plugin, and it gives a position again: a later loss
    // is a true one.
    b.forgetFix(0);
    try vessels.set(position_path, here, wall + 80_000, 2);
    b.watchFix(mono + 80_000, mono + 80_000, wall + 80_000);
    b.watchFix(mono + 140_000, mono + 140_000, wall + 140_000);
    try t.expect(vessels.readElected(position_path, wall + 140_000).?.stale);

    // The person switches it off, at the time of this test.
    b.forgetFix(0);
    p.fix_off_ms = wall + 140_000;
    b.watchFix(mono + 140_100, mono + 140_100, wall + 140_100);
    try t.expect(vessels.readElected(position_path, wall + 140_100) == null);

    // A plugin that broke, and that the person then removes.
    try vessels.set(position_path, here, wall + 150_000, 2);
    b.dropPlugin(0, wall + 150_000, .broke);
    try t.expect(vessels.readElected(position_path, wall + 150_000) != null);
    b.removePlugin(&p);
    try t.expect(vessels.readElected(position_path, wall + 150_000) == null);
}

test "the place of a source that was silent before does not come back" {
    const Off = enum { switched, closed };
    for ([_]Off{ .switched, .closed }) |off| {
        var vessels = try vstore.Store.init(t.allocator);
        defer vessels.deinit();
        var ais = ais_store.AisStore.init(t.allocator);
        defer ais.deinit();
        var b = Broker.init(t.allocator, &vessels, &ais, .{});
        defer b.deinit();
        var gps = Plugin{ .broker = &b, .index = 0, .id = "org.beetlebug.gps", .source = 1, .source_span = 3, .caps = Caps.empty };
        var other = Plugin{ .broker = &b, .index = 1, .id = "org.beetlebug.net", .source = 4, .source_span = 3, .caps = Caps.empty };
        try b.registerPlugin(&gps);
        try b.registerPlugin(&other);
        const mono = monoMs();
        const wall = wallMs();
        const hours = 4 * 3_600_000;

        // The GPS falls silent. The other goes on for hours, until a person ends it.
        try vessels.set(position_path, "{\"lat\":1,\"lon\":2}", wall, 2);
        try vessels.set(position_path, "{\"lat\":3,\"lon\":4}", wall + hours, 5);
        b.watchFix(mono + hours, mono + hours, wall + hours);
        switch (off) {
            .switched => {
                b.forgetFix(1);
                other.fix_off_ms = wall + hours;
                b.watchFix(mono + hours + 60_000, mono + hours + 60_000, wall + hours + 60_000);
            },
            .closed => b.dropPlugin(1, wall + hours + 60_000, .closed),
        }
        try t.expect(vessels.readElected(position_path, wall + hours + 60_000) == null);

        // One that still gives a position stays.
        try vessels.set(position_path, "{\"lat\":1,\"lon\":2}", wall + 2 * hours, 2);
        try vessels.set(position_path, "{\"lat\":3,\"lon\":4}", wall + 2 * hours + 1, 5);
        vessels.clearPath(position_path, 5, wall + 2 * hours + 1);
        try t.expectEqual(@as(vstore.SourceId, 2), vessels.readElected(position_path, wall + 2 * hours + 1).?.source);
    }
}

/// The UDP ports that are open once the I/O thread had time to close the ones
/// that are marked. `closeUdp` and a drop only mark them.
pub fn udpsLeft(b: *Broker) usize {
    const until = monoMs() + 2_000;
    while (true) {
        b.mu.lock();
        const n = b.udps.items.len;
        b.mu.unlock();
        if (n == 0 or monoMs() >= until) return n;
        sleepMs(2);
    }
}

test "dropping a plugin closes its UDP ports" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;
    // The I/O thread closes the ports, as in the app.
    try b.start();
    var p = Plugin{ .broker = b, .index = 0, .id = "org.beetlebug.gone", .source = 1, .caps = Caps.empty };
    try b.registerPlugin(&p);

    try t.expect(b.openUdp(0, 0) > 0);
    b.dropPlugin(0, 0, .closed);
    try t.expectEqual(@as(usize, 0), udpsLeft(b));
}

test "each handle a plugin holds is a different number" {
    const a = t.allocator;
    const fx = try Fixture.init(a);
    defer fx.deinit(a);
    const b = &fx.br;

    // Connections, UDP ports, WebSockets and files come out of ONE counter, so
    // a plugin can never be handed the same number twice and a log line naming
    // a handle names one thing.
    const conn = b.openConn(0, "127.0.0.1", 10110);
    const udp = b.openUdp(0, 0);
    const ws = b.openWs(0, try a.dupe(u8, "ws://127.0.0.1:9/x"), try a.dupe(u8, ""));
    try t.expect(conn > 0 and udp > 0 and ws > 0);
    try t.expect(conn != udp and udp != ws and conn != ws);
}

test "no clock brings a lost position back, and none puts off its alarm" {
    const Case = struct { at_ms: i64, by_ms: i64 };
    for ([_]Case{
        .{ .at_ms = 0, .by_ms = 0 },
        .{ .at_ms = 9_000, .by_ms = -15_000 },
        // Before it was old one time
        .{ .at_ms = 4_000, .by_ms = -8_000 },
        .{ .at_ms = 4_000, .by_ms = -3 * 3_600_000 },
        // A Pi with no clock of its own gets the time from the net.
        .{ .at_ms = 20_000, .by_ms = 200 * 24 * 3_600_000 },
        .{ .at_ms = 3_000, .by_ms = 60_000 },
    }) |case| {
        var vessels = try vstore.Store.init(t.allocator);
        defer vessels.deinit();
        var ais = ais_store.AisStore.init(t.allocator);
        defer ais.deinit();
        var b = Broker.init(t.allocator, &vessels, &ais, .{});
        defer b.deinit();
        var p = Plugin{ .broker = &b, .index = 0, .id = "org.beetlebug.gps", .source = 1, .source_span = 3, .caps = Caps.empty };
        try b.registerPlugin(&p);
        const mono = monoMs();
        var wall = wallMs();
        try vessels.set(position_path, "{\"lat\":1,\"lon\":2}", wall, 2);
        try ais.upsert(.{ .mmsi = 899000001, .lat = 1, .lon = 2, .ts_ms = wall, .now_ms = wall }, 2);

        var ms: i64 = 0;
        while (ms <= 60_000) : (ms += 100) {
            if (ms == case.at_ms) wall += case.by_ms;
            b.ageStores(mono + ms, mono + ms, wall + ms);
            _ = try ais.evict(wall + ms);
            const r = vessels.readElected(position_path, wall + ms).?;
            try t.expectEqual(ms > vstore.default_staleness_ms, r.stale);
            try t.expectEqual(@as(usize, if (ms >= vstore.default_staleness_ms + fix.lost_ms) 1 else 0), b.alerts.items.len);
        }
        try t.expectEqual(@as(usize, 1), ais.count());

        // One new report is enough.
        try vessels.set(position_path, "{\"lat\":1,\"lon\":2}", wall + ms, 2);
        b.ageStores(mono + ms, mono + ms, wall + ms);
        try t.expect(!vessels.readElected(position_path, wall + ms).?.stale);
    }
}

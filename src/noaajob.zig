//! Downloading NOAA's charts: the catalog, the plan, and the transfer.
//!
//! The core decides which cells a region needs (src/noaa.zig), asks the shell
//! for each url, and writes the exchange-set zips into a staging directory.
//! The shell fetches bytes. What a download writes is then baked into the
//! chart sets' prepared root through `Baker` (see Handle.stepPrepare). No
//! socket opens here, for the reason chart links give: one fetcher serves the
//! whole app, and the shell owns it.
//!
//! A district arrives as one zip where NOAA publishes one, so a region costs a
//! handful of requests rather than a thousand. Those zips run to a couple of
//! hundred megabytes, so a body is written to its part file as it arrives
//! (lookout_http_respond_chunk) and never held whole.
//!
//! Request ids have bit 63 set, apart from the ids chartlinks issues.

const std = @import("std");
const owned = @import("owned");
const noaa = @import("noaa.zig");
const clinks = @import("chartlinks.zig");
const lock = @import("lock.zig");
const Lock = lock.Lock;
const clock = @import("clock.zig");
const httpgather = @import("httpgather.zig");
const cachedir = @import("cachedir.zig");
const atomicfile = @import("atomicfile.zig");
const chartstore = @import("chartstore.zig");
const chartsets = @import("chartsets.zig");
const settings = @import("settings.zig");
const bake = @import("shell/bake.zig");
const trash = @import("trash.zig");
const encunpack = @import("encunpack.zig");
const diskroom = @import("diskroom.zig");

/// Set on every request id this service issues.
pub const id_mark: u64 = @as(u64, 1) << 63;

/// How many cell zips transfer at once. NOAA serves a public archive, and a
/// mariner on a marina uplink gains little past four.
pub const MAX_INFLIGHT = 4;

/// The same for the charts that load by themselves. Nobody waits for a whole
/// water then, and NOAA has many boats to answer.
pub const LOOK_INFLIGHT = 2;

/// The most charts of one run of these. What arrived is prepared after each run,
/// so a person who goes on moving the chart still gets what came.
pub const LOOK_BATCH = 12;

/// A cell zip larger than this is not the file we asked for. The catalog has
/// a limit of its own, noaa.max_catalog_bytes.
pub const MAX_ZIP_BYTES: u64 = 64 << 20;

/// The same guard for a district bundle. NOAA's largest is Alaska, measured at
/// 222.7 MB on 2026-09-12; the room above that is for the districts growing.
pub const MAX_BUNDLE_BYTES: u64 = 512 << 20;

/// What the service is doing.
pub const Phase = enum(u8) {
    idle = 0,
    /// One request out for ENCProdCat.xml.
    reading_catalog = 1,
    /// A catalog is loaded and a selection can be priced.
    ready = 2,
    downloading = 3,
};

/// How the last download ended, or that it is still running.
pub const Outcome = enum(u8) {
    /// No download has started on this service.
    none = 0,
    running = 1,
    /// The plan ran to its end and at least one chart arrived. Some may have
    /// failed; `failed` counts them.
    finished = 2,
    /// Every chart the order named is already installed, or an update found
    /// no reissue. No request went out.
    empty = 3,
    /// Stopped by a cancel, by a new download, or by clearing the fetcher.
    cancelled = 4,
    /// The plan ran to its end with no chart arriving, or hit an error.
    failed = 5,
    /// The order ended before any transfer: no catalog, no fetcher, or no
    /// download directory.
    refused = 6,
};

/// Called when a response is queued for adopt. From any thread, possibly
/// inside the shell's own call to respond.
pub const WakeFn = *const fn (user: ?*anyopaque) callconv(.c) void;

/// One cell to fetch. The slices point into the catalog arena.
const Job = struct {
    /// What the answer is written as while it is unpacked. Owned, because a
    /// bundle's name is built rather than read out of the catalog.
    name: []const u8,
    /// Owned, for the same reason.
    url: []const u8,
    bytes: u64,
    /// How many of the picked cells this transfer brings. One for a cell, a
    /// district's worth for a bundle, so the count a mariner watches stays a
    /// count of charts.
    cells: u32 = 1,
    /// The district a bundle covers, 0 for a single cell. A bundle NOAA has
    /// moved answers 404, and the cells it stood for are asked for instead.
    district: u8 = 0,
    /// A new edition of a chart that is here. The old one draws until then.
    renews: bool = false,
    /// It is on this device, unpacked.
    came: bool = false,
    /// What the signed list says of this file. Null for one that comes from NOAA.
    proof: ?Proof = null,
    tries: u8 = 0,
};

const Proof = struct { hash: chartstore.Hash, want: encunpack.Want };

/// The list is one file at NOAA, and a head and an index in a store.
const Kind = enum { catalog, head, index, cell };

const Req = struct {
    id: u64,
    kind: Kind,
    /// Index into `plan` for a cell request.
    job: usize = 0,
};

const Answer = struct {
    id: u64,
    /// The catalog's bytes. A cell's bytes are unpacked on the fetch thread
    /// and do not reach here.
    bytes: []u8,
    status: c_int,
    /// A cell zip that was unpacked into the staging directory, and its size.
    stored: bool = false,
    size: usize = 0,
    /// The charts of it that were damaged or lacked an update. The ones on the disk stayed.
    stayed: encunpack.Stayed = .{},
    /// Set when the unpack failed, for the error adopt reports.
    write_failed: bool = false,
    /// Set when it is not what the signed list says.
    unproven: bool = false,
};

/// One outstanding transfer, written to disk as it arrives.
///
/// A district bundle runs to a couple of hundred megabytes, which no phone can
/// hold in memory alongside the copy the shell made and the copy the core
/// would make. So the body goes to `<dest>/<name>.zip.part` a piece at a time
/// and the file is what gets unpacked.
const Stage = struct {
    id: u64,
    name: []u8,
    /// Opened on the first piece of the body, closed on the last.
    file: ?std.Io.File = null,
    /// What has been written so far.
    size: u64 = 0,
    /// What the transfer may reach before it is not the file we asked for.
    limit: u64 = MAX_ZIP_BYTES,
    /// Set when a piece would not write or the body ran past the limit. The
    /// rest is dropped and the answer reports a failure.
    broken: bool = false,
    /// The directory the part file is in, set when the file is created. A
    /// later download sets a new `stage_dest`, and this file stays here.
    dest: []u8 = &.{},
    proof: ?Proof = null,
    hash: std.crypto.hash.sha2.Sha256 = .init(.{}),
    /// All of it came, and it is not the file that the list names.
    unproven: bool = false,
};

/// One transfer on disk, waiting to be unpacked. The unpack thread owns the
/// name and the directory once it is queued.
const Pending = struct {
    id: u64,
    name: []u8,
    /// The directory the transfer was staged in.
    dest: []u8,
    size: u64,
    status: c_int,
    want: ?encunpack.Want,
};

/// One unpack thread and the transfers queued for it. Each download starts
/// its own, so a stopped thread drops only its own queue, and a new download
/// does not wait for it to end.
const Unpacker = struct {
    thread: std.Thread = undefined,
    /// Guarded by `Service.unpack_mu`.
    q: std.ArrayList(Pending) = .empty,
    stop: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    /// Set by the thread as it returns, so adopt can join it without waiting.
    exited: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    /// The cells this download leaves alone, sorted, copied from `held` when
    /// the thread starts. A bundle holds every cell in its district, and the
    /// ones already held are neither deleted nor extracted. Empty when the
    /// download fetches held cells as well.
    skip: [][]u8 = &.{},
};

/// A transfer that ended, and what it brought.
const Landed = struct { id: u64, size: u64 };

/// One bin of removed charts and the thread deleting it.
const Remover = struct {
    thread: std.Thread = undefined,
    /// Owned.
    bin: []u8,
    total: std.atomic.Value(u32) = .init(0),
    done: std.atomic.Value(u32) = .init(0),
    /// Set at close. The thread stops after the directory it is on, and the
    /// launch sweep deletes the rest.
    stop: std.atomic.Value(bool) = .init(false),
    exited: std.atomic.Value(bool) = .init(false),
};

/// The snapshot a shell renders. Plain data, copied out under the api lock.
pub const State = extern struct {
    phase: u8 = 0,
    /// 1 once a catalog is loaded.
    have_catalog: u8 = 0,
    /// NOAA's validity date for the loaded catalog, "20250903".
    date: [16]u8 = @splat(0),
    /// Unix seconds of the last catalog read that succeeded. 0 for never.
    checked_at: i64 = 0,
    /// Cells in the catalog.
    catalog_cells: u32 = 0,
    /// The current download.
    total: u32 = 0,
    done: u32 = 0,
    failed: u32 = 0,
    bytes_total: u64 = 0,
    bytes_done: u64 = 0,
    /// What went wrong, or an empty string.
    err: [256]u8 = @splat(0),
    /// An Outcome.
    outcome: u8 = 0,
    /// Counts the downloads ordered on this service. The first is 1.
    run: u32 = 0,
    /// 1 when ordering again can clear the cause of a failed or refused
    /// download.
    retry: u8 = 0,
    /// 1 while charts an apply took out of the library are being deleted.
    removing: u8 = 0,
    /// The directories being deleted, and how many are gone.
    remove_done: u32 = 0,
    remove_total: u32 = 0,
    /// 1 while the managed set's prepare runs, after a download or to finish
    /// one an earlier launch left.
    preparing: u8 = 0,
    /// The files the prepare has been through, of `to_prepare`. Both stay at
    /// their last values once it ends, until the next run or prepare.
    prepared: u32 = 0,
    to_prepare: u32 = 0,
    /// The same by usage band: band_done[0] is band 1.
    band_done: [6]u32 = @splat(0),
    band_total: [6]u32 = @splat(0),
    /// 1 while an update check waits on its catalog read.
    update_checking: u8 = 0,
    /// Unix seconds of the last update check recorded, or 0.
    update_checked_at: i64 = 0,
    /// Why the last catalog read failed, or an empty string. `err` is the
    /// download's.
    catalog_error: [256]u8 = @splat(0),
    /// About how many seconds the prepare still takes, or -1.
    prepare_left_s: i32 = -1,
    /// A Looking: what the charts that load by themselves do.
    look: u8 = 0,
    /// The charts that the view shows better with and that do not draw yet.
    look_missing: u32 = 0,
    /// The seconds until the next try after a fault, or 0.
    look_wait_s: u32 = 0,
    /// 1 when the download numbered `run` started by itself.
    look_run: u8 = 0,
    /// A Source: where the list and the charts come from.
    store: u8 = 0,
    /// When that store last looked at NOAA, in unix seconds. 0 for never.
    store_looked_at: i64 = 0,
    /// The name of the chart, when the download has only one. Else empty.
    chart: [16]u8 = @splat(0),
};

/// What the charts that load by themselves do, for State.look.
pub const Looking = enum(u8) {
    /// Nobody asked for them.
    off = 0,
    /// Nothing is left to get.
    done = 1,
    getting = 2,
    /// The network does not answer. `look_wait_s` says when the next try is.
    network = 3,
    /// This device could not store a chart: most often it has no room.
    store = 4,
    /// NOAA answers, and gives nothing.
    refused = 5,
    /// A person stopped it. The next view goes on.
    stopped = 6,
    /// This device has little room left, so nothing loads by itself.
    full = 7,
};

/// Where the charts come from, for State.store.
pub const Source = enum(u8) { noaa = 0, store = 1, tests = 2 };

pub const LookView = struct { looking: Looking = .off, missing: u32 = 0, again_at: i64 = 0 };

/// The update check, as the snapshot reads it. The Handle writes it under
/// the api lock.
pub const CheckView = struct {
    checking: bool = false,
    checked_at: i64 = 0,
};

/// How often the update check runs. The values are LOOKOUT_NOAA_CHECK_*.
pub const Cadence = enum(c_int) { never = 0, startup = 1, daily = 2 };

/// The prepare's counts, as the snapshot reads them. Handle.stepPrepare
/// writes them under the api lock.
pub const PrepView = struct {
    preparing: bool = false,
    prepared: u32 = 0,
    to_prepare: u32 = 0,
    band_done: [6]u32 = @splat(0),
    band_total: [6]u32 = @splat(0),
    left_s: i32 = -1,
};

/// The catalog, the plan, and the transfer.
pub const Service = struct {
    alloc: std.mem.Allocator,

    get: ?clinks.HttpGetFn = null,
    cancel: ?clinks.HttpCancelFn = null,
    /// Called after each response is queued, so a shell with no frame loop
    /// running knows to adopt it. Null for a shell that adopts every frame.
    wake: ?WakeFn = null,
    /// Tells the unpacker how well a chart that came reads. src/capi/noaa.zig sets the
    /// one of src/bakejob.zig, which this file cannot import.
    reader: ?encunpack.Reader = null,
    /// The same for the edition of a chart that came.
    editions: ?encunpack.Editions = null,
    /// Where the charts come from. Null for NOAA itself.
    store: ?chartstore.Store = null,
    /// Its root key is for tests, so the app says that and is no release.
    store_is_test: bool = false,
    /// Where the list of the store stays, or "" for the folder of what the core fetched.
    /// Not owned.
    kept_dir: []const u8 = "",
    /// The last good head of the store, and the one whose index is on its way.
    head: ?[chartstore.head_size]u8 = null,
    head_next: ?[chartstore.head_size]u8 = null,
    /// The names of the charts that a run of this store asked for, kept beside the list. One
    /// that is ordered and not here did not load when it is in this list, and else it is new.
    tried: std.StringHashMapUnmanaged(void) = .empty,
    user: ?*anyopaque = null,

    cat: ?noaa.Catalog = null,
    /// The cells of each district's region in `cat`, by
    /// `noaa.selectRegions`. The picker asks after every region each time
    /// the state changes, and during a bake it changes with each chart. One
    /// selection compares thousands of cells with each other, and a phone
    /// spent most of a core on them while its chart waited for frames.
    regions: [256]?[]u32 = @splat(null),
    /// The cells of the catalog `regions` came from.
    regions_of: ?[*]const noaa.Cell = null,
    checked_at: i64 = 0,
    /// Counts the catalog reads from the network that succeeded. 0 while the
    /// catalog in hand is the cached one, which can predate a reissue.
    fresh_reads: u32 = 0,
    err: []u8 = &.{},
    /// Why the last catalog read failed, apart from any download's error.
    catalog_err: []u8 = &.{},
    phase: Phase = .idle,
    /// A catalog read is out. Held apart from `phase`, because a read can run
    /// beside a download and the download's end is read off the phase.
    catalog_inflight: bool = false,
    /// What the server calls the catalog in `cat`: its `ETag`, in the letters of
    /// the shell. The next request carries it, and a list that did not change
    /// has no body then. Empty when nobody said it.
    mark: Mark = .{},
    /// The mark of the answer that is on its way, and its request. Any thread
    /// writes it, under `inbox_mu`.
    mark_in: Mark = .{},
    mark_id: u64 = 0,
    /// Raised when the snapshot needs publishing.
    changed: bool = false,

    /// The download's number, and how it ended.
    run: u32 = 0,
    outcome: Outcome = .none,
    /// Ordering again can clear the cause: the catalog was missing, or a
    /// transfer failed on the network.
    retry: bool = false,
    /// A transfer of this run failed on the connection, not on the server's
    /// word that the file is gone or on this disk.
    unreached: bool = false,
    /// Set by the Handle when it prepares what a download writes. A run that
    /// wrote a cell then ends when the prepare does.
    prepares: bool = false,
    /// How the transfers of a run that waits on its prepare ended: finished,
    /// or cancelled. Null when no run waits.
    transfers_end: ?Outcome = null,
    /// The prepare's counts, for the snapshot.
    prep: PrepView = .{},
    /// The update check, for the snapshot.
    check: CheckView = .{},

    next_req: u64 = 1,
    reqs: std.ArrayList(Req) = .empty,

    plan: std.ArrayList(Job) = .empty,
    next_job: usize = 0,
    /// The jobs that the store refused, for later, and the requests that it allows now
    later: std.ArrayList(usize) = .empty,
    asks: f64 = asks_at_once,
    asks_at: i64 = 0,
    quiet_until: i64 = 0,
    inflight: usize = 0,
    done: u32 = 0,
    failed: u32 = 0,
    bytes_done: u64 = 0,
    bytes_total: u64 = 0,
    /// The furthest share of the bytes a snapshot of this run gave, as
    /// `most_bytes` of `most_total`. See forward.
    most_bytes: u64 = 0,
    most_total: u64 = 0,
    dest: []u8 = &.{},
    /// The districts the download is fetching, so an apply can stop one whose
    /// water was given back. `run_update` marks an update, which fetches by
    /// cell.
    run_districts: [noaa.regions.len]u8 = @splat(0),
    run_district_n: usize = 0,
    run_update: bool = false,
    /// The run started by itself, for a view. It is an update too: it fetches by
    /// cell, and no district.
    run_look: bool = false,
    /// Why the last chart of this run did not come.
    fault: Looking = .off,
    /// The charts that load by themselves, for the snapshot.
    look: LookView = .{},
    /// The names that NOAA says it does not have. Owned. Asking again does not
    /// help before the next catalog.
    absent: std.ArrayList([]const u8) = .empty,

    /// The threads deleting what applies took out of the library. Joined by
    /// adopt once each ends.
    removers: std.ArrayList(*Remover) = .empty,

    /// The staging directory and the cell behind each outstanding request, as
    /// the fetch threads read them.
    ///
    /// A second lock, and not the api lock. Unpacking a cell is file work.
    /// Doing it where adopt runs held the api lock for the length of the
    /// download, the shell's poll blocked on that lock, and the count sat at
    /// 1 of 829 while the disk filled.
    stage_mu: Lock = .{},
    stage_dest: []u8 = &.{},
    stage: std.ArrayList(Stage) = .empty,
    /// The transfers that have ended and whose answer adopt has not taken.
    /// A bundle unpacks for seconds, and its charts count all that time.
    landed: std.ArrayList(Landed) = .empty,

    /// The cells this device already holds, sorted by name, so picking water
    /// that is already downloaded fetches what is missing from it. The Handle
    /// reads them off the chart sets.
    held: std.ArrayList([]u8) = .empty,

    /// Cells fetched and not yet written, and the thread that writes them.
    ///
    /// A thread of its own, because writing a cell is file work of a few
    /// milliseconds. On the frame loop it held the api lock and the window
    /// stopped repainting. On the fetch thread it held the shell's fetch
    /// lock, which the frame loop needs to start the next transfer. Under
    /// both, the count sat at 1 of 829 while the disk filled.
    unpack_mu: Lock = .{},
    /// The current download's unpack thread.
    unpacker: ?*Unpacker = null,
    /// Stopped threads that adopt has not joined yet.
    reap: std.ArrayList(*Unpacker) = .empty,
    /// Held while one transfer is unpacked. A stopped thread may still be on
    /// its last transfer when the next download's thread starts, and both
    /// can write the same directory.
    unpack_work: Lock = .{},

    /// The snapshot a shell reads, and the lock that guards it.
    ///
    /// A lock of its own, held for one struct copy. The api lock is
    /// os_unfair_lock and the frame loop reclaims it the instant it drops it,
    /// so a poll on the main thread blocked for the whole download and the
    /// count read 0 of 829 until it ended.
    pub_mu: Lock = .{},
    pub_state: State = .{},
    /// Set when a publish stores a state that differs from the one before,
    /// and cleared by takeChanged. Guarded by pub_mu.
    pub_changed: bool = false,

    /// Whether this download was asked to fetch water already held. Kept for
    /// the bundle fallback, which plans the same cells a second time.
    again: bool = false,

    /// Set by a piece of a transfer, and cleared by the adopt that publishes
    /// the bytes it brought.
    progress: std.atomic.Value(bool) = .init(false),
    /// When a piece last woke the shell, in monotonic milliseconds. Pieces
    /// arrive on several fetch threads at once.
    progress_woke_ms: std.atomic.Value(i64) = .init(0),

    /// Answers from the shell's fetch threads, guarded by inbox_mu alone.
    inbox_mu: Lock = .{},
    inbox: std.ArrayList(Answer) = .empty,
    inbox_len: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),

    /// The catalog, held until it is whole. Everything else this service
    /// fetches goes to disk as it arrives.
    gather: httpgather.Gather = undefined,

    pub fn init(alloc: std.mem.Allocator) Service {
        return .{
            .alloc = alloc,
            .gather = httpgather.Gather.init(alloc, noaa.max_catalog_bytes),
        };
    }

    pub fn deinit(self: *Service) void {
        for (self.held.items) |n| self.alloc.free(n);
        self.held.deinit(self.alloc);
        self.cancelAll();
        // After cancelAll, which clears it.
        self.gather.deinit();
        self.stopUnpacker();
        self.stopRemovers();
        self.reap.deinit(self.alloc);
        self.freeStr(&self.stage_dest);
        self.stage.deinit(self.alloc);
        self.dropRegions();
        self.landed.deinit(self.alloc);
        if (self.cat) |*c| c.deinit();
        self.cat = null;
        self.freeStr(&self.err);
        self.freeStr(&self.catalog_err);
        if (self.dest.len != 0) self.alloc.free(self.dest);
        self.dest = &.{};
        self.freePlan();
        self.plan.deinit(self.alloc);
        self.later.deinit(self.alloc);
        self.forgetAbsent();
        self.absent.deinit(self.alloc);
        var tried = self.tried.keyIterator();
        while (tried.next()) |k| self.alloc.free(k.*);
        self.tried.deinit(self.alloc);
        self.reqs.deinit(self.alloc);
        for (self.inbox.items) |a| self.alloc.free(a.bytes);
        self.inbox.deinit(self.alloc);
    }

    fn freeStr(self: *Service, s: *[]u8) void {
        if (s.len != 0) self.alloc.free(s.*);
        s.* = &.{};
    }

    fn setErr(self: *Service, msg: []const u8) void {
        self.freeStr(&self.err);
        self.err = self.alloc.dupe(u8, msg) catch &.{};
        self.changed = true;
    }

    fn setCatalogErr(self: *Service, msg: []const u8) void {
        self.freeStr(&self.catalog_err);
        self.catalog_err = self.alloc.dupe(u8, msg) catch &.{};
        self.changed = true;
    }

    // ---- the shell's fetcher ----------------------------------------------

    pub fn setProvider(self: *Service, get: ?clinks.HttpGetFn, cancel: ?clinks.HttpCancelFn, wake: ?WakeFn, user: ?*anyopaque) void {
        self.get = get;
        self.cancel = cancel;
        self.wake = wake;
        self.user = user;
        if (get == null) self.cancelAll();
    }

    /// Hand one url to the shell. Returns the request id, or 0 when no
    /// fetcher is set or the request could not be recorded.
    /// Record which cell an outstanding request fetches, for the fetch
    /// thread.
    fn stageCell(self: *Service, id: u64, job: *const Job) void {
        const own = self.alloc.dupe(u8, job.name) catch return;
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        self.stage.append(self.alloc, .{
            .id = id,
            .name = own,
            .limit = if (job.proof != null) job.bytes else if (job.district == 0) MAX_ZIP_BYTES else MAX_BUNDLE_BYTES,
            .proof = job.proof,
        }) catch self.alloc.free(own);
    }

    /// Write one piece of a transfer to its part file. Returns false for a
    /// request that is not a staged transfer.
    ///
    /// Under stage_mu for the write: four fetch threads run at once, the disk
    /// serializes them anyway, and holding the lock keeps the entry from
    /// moving under a thread mid-write.
    fn appendStaged(self: *Service, id: u64, bytes: []const u8, status: c_int) bool {
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        var at: ?usize = null;
        for (self.stage.items, 0..) |st, i| {
            if (st.id == id) at = i;
        }
        const st = &self.stage.items[at orelse return false];
        if (st.broken) return true;
        if (status < 200 or status >= 300) {
            st.broken = true;
            return true;
        }
        if (bytes.len == 0) return true;
        if (st.size + bytes.len > st.limit) {
            st.broken = true;
            st.unproven = st.proof != null;
            return true;
        }
        if (st.proof != null) st.hash.update(bytes);
        const io = std.Io.Threaded.global_single_threaded.io();
        if (st.file == null) {
            if (self.stage_dest.len == 0) {
                st.broken = true;
                return true;
            }
            var buf: [512]u8 = undefined;
            const path = std.fmt.bufPrint(&buf, "{s}/{s}.zip.part", .{ self.stage_dest, st.name }) catch {
                st.broken = true;
                return true;
            };
            st.dest = self.alloc.dupe(u8, self.stage_dest) catch {
                st.broken = true;
                return true;
            };
            st.file = std.Io.Dir.cwd().createFile(io, path, .{}) catch {
                st.broken = true;
                return true;
            };
        }
        st.file.?.writeStreamingAll(io, bytes) catch {
            st.broken = true;
            return true;
        };
        st.size += bytes.len;
        return true;
    }

    /// Close a finished transfer and take what it came to. The caller owns the
    /// name and frees it.
    fn takeStaged(self: *Service, id: u64) ?Stage {
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        for (self.stage.items, 0..) |st, i| {
            if (st.id != id) continue;
            var taken = self.stage.swapRemove(i);
            if (taken.file) |f| {
                f.close(std.Io.Threaded.global_single_threaded.io());
                taken.file = null;
            }
            if (!taken.broken) self.landed.append(self.alloc, .{ .id = id, .size = taken.size }) catch {};
            return taken;
        }
        return null;
    }

    /// Where the fetch threads unpack. Set when the download starts, before
    /// any request goes out.
    fn setStageDest(self: *Service, dest: []const u8) void {
        const own = self.alloc.dupe(u8, dest) catch return;
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        if (self.stage_dest.len != 0) self.alloc.free(self.stage_dest);
        self.stage_dest = own;
    }

    /// Forget a transfer that landed, now that its answer counts.
    fn unland(self: *Service, id: u64) void {
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        for (self.landed.items, 0..) |l, i| {
            if (l.id != id) continue;
            _ = self.landed.swapRemove(i);
            return;
        }
    }

    fn clearStage(self: *Service) void {
        const io = std.Io.Threaded.global_single_threaded.io();
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        for (self.stage.items) |st| {
            if (st.file) |f| f.close(io);
            self.alloc.free(st.name);
            if (st.dest.len != 0) self.alloc.free(st.dest);
        }
        self.stage.clearRetainingCapacity();
        self.landed.clearRetainingCapacity();
    }

    fn issue(self: *Service, url: []const u8, kind: Kind, job: usize) u64 {
        const get = self.get orelse return 0;
        const z = self.alloc.dupeSentinel(u8, url, 0) catch return 0;
        defer self.alloc.free(z);
        const id = self.next_req | id_mark;
        self.next_req += 1;
        self.reqs.append(self.alloc, .{ .id = id, .kind = kind, .job = job }) catch return 0;
        if (kind != .cell and !self.gather.begin(id)) {
            _ = self.reqs.pop();
            return 0;
        }
        if (kind == .cell) {
            self.stageCell(id, &self.plan.items[job]);
        }
        // The api lock is held. The shell starts the fetch and returns. It may
        // respond before this call ends, and respond only enqueues, so that
        // ordering is safe.
        get(self.user, id, z.ptr, 0);
        return id;
    }

    fn retire(self: *Service, id: u64) ?Req {
        for (self.reqs.items, 0..) |r, i| {
            if (r.id == id) return self.reqs.swapRemove(i);
        }
        return null;
    }

    /// Drop every outstanding request and tell the shell it may stop.
    pub fn cancelAll(self: *Service) void {
        if (self.cancel) |c| {
            for (self.reqs.items) |r| c(self.user, r.id);
        }
        self.reqs.clearRetainingCapacity();
        self.gather.clear();
        self.clearStage();
        self.inflight = 0;
        self.catalog_inflight = false;
        if (self.phase == .downloading) {
            // What arrived before the stop is prepared, and the run ends
            // cancelled when that does.
            if (self.prepares and self.done > 0) self.transfers_end = .cancelled else self.outcome = .cancelled;
        }
        if (self.phase == .downloading or self.phase == .reading_catalog) {
            self.phase = if (self.cat != null) .ready else .idle;
            self.changed = true;
        }
    }

    // ---- the catalog ------------------------------------------------------

    pub const Mark = struct {
        buf: [256]u8 = undefined,
        len: usize = 0,

        /// Only letters that a URL can have in its fragment, or nothing.
        fn of(text: []const u8) Mark {
            var m: Mark = .{};
            if (text.len > m.buf.len) return m;
            for (text) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "-._~%", c) == null) return m;
            @memcpy(m.buf[0..text.len], text);
            m.len = text.len;
            return m;
        }

        fn str(m: *const Mark) []const u8 {
            return m.buf[0..m.len];
        }
    };

    /// The mark of the answer to `req_id`, before its last piece.
    pub fn respondMark(self: *Service, req_id: u64, text: []const u8) void {
        self.inbox_mu.lock();
        defer self.inbox_mu.unlock();
        self.mark_in = .of(text);
        self.mark_id = req_id;
    }

    /// What the cached catalog is called, under cachedir.fetchedDir.
    const catalog_file = "ENCProdCat.xml";
    /// The mark of that file, beside it. It goes before a new list is written
    /// and comes after it, so no list has the mark of another one. It begins
    /// with the length of its list: a list that a lost power cut short has no
    /// mark, and comes again whole.
    const mark_end = ".mark";

    /// The catalog's path in the cache, or null when no cache root resolves.
    /// Owned by `alloc`.
    fn catalogCachePath(self: *Service) ?[]u8 {
        const dir = cachedir.fetchedDir(self.alloc) orelse return null;
        defer self.alloc.free(dir);
        return std.fmt.allocPrint(self.alloc, "{s}/{s}", .{ dir, catalog_file }) catch null;
    }

    /// Store the catalog just parsed, so the next run has one before it has a
    /// network.
    ///
    /// Writes through a temporary and a rename, as every other write here
    /// does. A machine that loses power mid-write keeps the catalog it already
    /// had.
    fn cacheCatalog(self: *Service, bytes: []const u8) void {
        const path = self.catalogCachePath() orelse return;
        defer self.alloc.free(path);
        const tmp = std.fmt.allocPrint(self.alloc, "{s}.new", .{path}) catch return;
        defer self.alloc.free(tmp);

        const mark = std.fmt.allocPrint(self.alloc, "{s}" ++ mark_end, .{path}) catch return;
        defer self.alloc.free(mark);

        const io = std.Io.Threaded.global_single_threaded.io();
        const cwd = std.Io.Dir.cwd();
        cwd.deleteFile(io, mark) catch |e| if (e != error.FileNotFound) return;
        cwd.writeFile(io, .{ .sub_path = tmp, .data = bytes }) catch return;
        cwd.rename(tmp, cwd, path, io) catch {
            cwd.deleteFile(io, tmp) catch {};
            return;
        };
        if (self.mark.len == 0) return;
        var buf: [280]u8 = undefined;
        cwd.writeFile(io, .{ .sub_path = mark, .data = std.fmt.bufPrint(&buf, "{d} {s}", .{ bytes.len, self.mark.str() }) catch return }) catch {};
    }

    /// Load the catalog this device last read from the disk.
    ///
    /// This is what lets a mariner price and remove water with no network.
    /// Every region control requires a catalog, and the picker is the only
    /// route into a downloaded set. An old catalog still names the cells the
    /// device holds. It can be wrong only about water not yet downloaded, and
    /// the network read that follows corrects that.
    ///
    /// `checked_at` comes from the file's mtime, so the picker reports when
    /// the catalog was read.
    fn loadCachedCatalog(self: *Service) void {
        if (self.cat != null) return;
        if (self.store != null) return self.loadCachedIndex();
        const path = self.catalogCachePath() orelse return;
        defer self.alloc.free(path);

        const io = std.Io.Threaded.global_single_threaded.io();
        const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, self.alloc, .limited(noaa.max_catalog_bytes)) catch return;
        defer self.alloc.free(bytes);

        var parsed = noaa.parse(self.alloc, bytes) catch return;
        if (parsed.cells.len == 0) {
            parsed.deinit();
            return;
        }
        self.dropRegions();
        self.cat = parsed;
        self.checked_at = cachedFileSeconds(io, path);
        self.mark = self.cachedMark(io, path, bytes.len);
        self.phase = .ready;
        self.changed = true;
    }

    /// The mark of the list at `path`, which has `len` bytes. Empty when nobody
    /// wrote one, or when it is the mark of a list of another length.
    fn cachedMark(self: *Service, io: std.Io, path: []const u8, len: usize) Mark {
        const file = std.fmt.allocPrint(self.alloc, "{s}" ++ mark_end, .{path}) catch return .{};
        defer self.alloc.free(file);
        var buf: [280]u8 = undefined;
        const text = std.Io.Dir.cwd().readFile(io, file, &buf) catch return .{};
        const size, const mark = std.mem.cutScalar(u8, text, ' ') orelse return .{};
        const written = std.fmt.parseInt(usize, size, 10) catch return .{};
        return if (written == len) .of(mark) else .{};
    }

    /// When a cached file was last written, in unix seconds. 0 when unknown,
    /// which the picker shows as never checked.
    fn cachedFileSeconds(io: std.Io, path: []const u8) i64 {
        const f = std.Io.Dir.cwd().openFile(io, path, .{}) catch return 0;
        defer f.close(io);
        const st = f.stat(io) catch return 0;
        return @intCast(@divFloor(st.mtime.nanoseconds, std.time.ns_per_s));
    }

    /// Read NOAA's product catalog. One request is outstanding at a time.
    ///
    /// A read during a download leaves the phase at downloading. Every shell
    /// reads the download's end off the phase, so a read that moved it ended
    /// the download there and stranded the rest of the plan.
    pub fn refresh(self: *Service) void {
        if (self.catalog_inflight) return;
        // Load the cached catalog first, so the picker works while the read
        // below is in flight and after it fails.
        self.loadCachedCatalog();
        if (self.get == null) {
            self.setCatalogErr("no network provider");
            return;
        }
        self.freeStr(&self.catalog_err);
        if (self.phase != .downloading) self.phase = .reading_catalog;
        self.catalog_inflight = true;
        self.changed = true;
        if (self.store) |s| {
            var room: [512]u8 = undefined;
            const at = std.fmt.bufPrint(&room, "{s}/head", .{s.base}) catch "";
            if (self.issue(at, .head, 0) == 0) self.noList("could not start the catalog request");
            return;
        }
        // A fragment stays on this side of the network, so a shell that knows
        // nothing of it asks for the whole list.
        var buf: [noaa.catalog_url.len + 1 + 256 + 1]u8 = undefined;
        const url: [:0]const u8 = if (self.cat != null and self.mark.len != 0)
            std.fmt.bufPrintSentinel(&buf, "{s}#{s}", .{ noaa.catalog_url, self.mark.str() }, 0) catch unreachable
        else
            noaa.catalog_url;
        if (self.issue(url, .catalog, 0) == 0) {
            self.catalogEnded();
            self.setCatalogErr("could not start the catalog request");
        }
    }

    /// End the catalog read, whether or not it succeeded.
    fn catalogEnded(self: *Service) void {
        self.catalog_inflight = false;
        if (self.phase != .downloading) self.phase = if (self.cat != null) .ready else .idle;
        self.changed = true;
    }

    pub fn haveCatalog(self: *const Service) bool {
        return self.cat != null;
    }

    /// What downloading these regions costs. Returns a zero cost when no
    /// catalog is loaded.
    pub fn costOf(self: *Service, districts: []const u8) noaa.Cost {
        const cat = &(self.cat orelse return .{});
        if (districts.len == 1) {
            const picked = self.regionOf(cat, districts[0]) catch return .{};
            return noaa.cost(cat, picked, self.held.items);
        }
        const picked = noaa.selectRegions(self.alloc, cat, districts) catch return .{};
        defer self.alloc.free(picked);
        return noaa.cost(cat, picked, self.held.items);
    }

    /// The cells of one district's region in `cat`, selected once for each
    /// catalog. Owned by the service: valid until the catalog changes.
    pub fn regionOf(self: *Service, cat: *const noaa.Catalog, district: u8) ![]const u32 {
        if (self.regions_of != cat.cells.ptr) self.dropRegions();
        if (self.regions[district]) |picked| return picked;
        const picked = try noaa.selectRegions(self.alloc, cat, &.{district});
        self.regions[district] = picked;
        self.regions_of = cat.cells.ptr;
        return picked;
    }

    /// Before the catalog changes or goes.
    fn dropRegions(self: *Service) void {
        for (&self.regions) |*r| if (r.*) |picked| {
            self.alloc.free(picked);
            r.* = null;
        };
        self.regions_of = null;
    }

    /// The dataset names of every cell covering these regions, in catalog
    /// order. Borrowed from the catalog, so valid until the next read.
    ///
    /// A removal needs the names, because regions overlap: NOAA files a cell
    /// under one district that covers another's water, and the cells to
    /// delete are the unpicked regions' minus every region still picked.
    pub fn cellsOf(self: *Service, districts: []const u8, out: *std.ArrayList([]const u8)) void {
        const cat = &(self.cat orelse return);
        const picked = noaa.selectRegions(self.alloc, cat, districts) catch return;
        defer self.alloc.free(picked);
        for (picked) |i| {
            if (i >= cat.cells.len) continue;
            out.append(self.alloc, cat.cells[i].name) catch return;
        }
    }

    /// Replace the list of cells this device holds. Sorted here, so the
    /// caller hands them over in whatever order it walked its folders.
    pub fn setHeld(self: *Service, names: []const []const u8) void {
        for (self.held.items) |n| self.alloc.free(n);
        self.held.clearRetainingCapacity();
        for (names) |n| {
            if (n.len == 0) continue;
            const copy = self.alloc.dupe(u8, n) catch continue;
            self.held.append(self.alloc, copy) catch {
                self.alloc.free(copy);
                break;
            };
        }
        std.mem.sort([]u8, self.held.items, {}, struct {
            fn lt(_: void, a: []u8, b: []u8) bool {
                return std.mem.order(u8, a, b) == .lt;
            }
        }.lt);
        self.changed = true;
    }

    // ---- the download -----------------------------------------------------

    /// Download every cell covering these regions into `dest`.
    ///
    /// Replaces any download already running. `dest` is created if it does not
    /// exist, and each cell is written there as <NAME>.zip for the shell to
    /// bake as one directory.
    /// `again` fetches the cells this device already holds as well, so a
    /// mariner can repair or refresh water they have.
    /// How many charts the plan brings. That is what a mariner counts, and a
    /// bundle is one transfer and a district's worth of charts.
    fn planCells(self: *const Service) u32 {
        var n: u32 = 0;
        for (self.plan.items) |j| n += j.cells;
        return n;
    }

    /// Free the strings a plan owns. The catalog may go before the plan does.
    fn freePlan(self: *Service) void {
        for (self.plan.items) |j| {
            self.alloc.free(j.name);
            self.alloc.free(j.url);
        }
        self.plan.clearRetainingCapacity();
        self.later.clearRetainingCapacity();
    }

    /// Take one transfer onto the plan, copying the strings it needs.
    fn planAppend(self: *Service, name: []const u8, url: []const u8, bytes: u64, cells: u32, district: u8) void {
        const n = self.alloc.dupe(u8, name) catch return;
        const u = self.alloc.dupe(u8, url) catch {
            self.alloc.free(n);
            return;
        };
        self.plan.append(self.alloc, .{
            .name = n,
            .url = u,
            .bytes = bytes,
            .cells = cells,
            .district = district,
        }) catch {
            self.alloc.free(n);
            self.alloc.free(u);
            return;
        };
        self.bytes_total += bytes;
    }

    /// Take the file of one cell onto the plan.
    fn planCell(self: *Service, c: *const noaa.Cell) void {
        const before = self.plan.items.len;
        self.planAppend(c.name, c.zip_url, c.zip_bytes, 1, 0);
        const hash = c.zip_hash orelse return;
        if (self.plan.items.len == before) return;
        self.plan.items[before].proof = .{
            .hash = hash,
            .want = .{
                .room = c.name[0..8].*, // the check of the index says so
                .edition = .{ .edition = c.edition, .update = c.update },
                .hash = hash,
                .root = if (self.store) |s| s.root else @splat(0),
            },
        };
    }

    /// Number a new download and mark it running.
    fn beginRun(self: *Service) void {
        self.run +%= 1;
        self.outcome = .running;
        self.retry = false;
        self.unreached = false;
        self.run_look = false;
        self.fault = .off;
        self.transfers_end = null;
        // Each kind of download begins its bar at nothing.
        self.most_bytes = 0;
        self.most_total = 0;
        if (!self.prep.preparing) self.prep = .{};
        self.changed = true;
    }

    /// End the current download with `outcome`, and state why.
    fn endRun(self: *Service, outcome: Outcome, why: []const u8) void {
        if (why.len != 0) self.setErr(why);
        self.outcome = outcome;
        self.changed = true;
    }

    /// End an order before it starts. A download already running goes on
    /// and keeps its number.
    fn refuse(self: *Service, outcome: Outcome, why: []const u8, retry: bool) void {
        if (self.phase == .downloading) {
            self.setErr(why);
            return;
        }
        self.beginRun();
        self.retry = retry;
        self.endRun(outcome, why);
    }

    pub fn start(self: *Service, districts: []const u8, dest: []const u8, again: bool) void {
        const cat = &(self.cat orelse return self.refuse(.refused, "no catalog yet", true));
        if (self.get == null) return self.refuse(.refused, "no network provider", false);

        self.cancelAll();
        self.beginRun();
        self.freePlan();
        self.again = again;
        self.run_update = false;
        self.run_district_n = @min(districts.len, self.run_districts.len);
        @memcpy(self.run_districts[0..self.run_district_n], districts[0..self.run_district_n]);
        self.next_job = 0;
        self.done = 0;
        self.failed = 0;
        self.bytes_done = 0;
        self.bytes_total = 0;
        self.freeStr(&self.err);

        // A district arrives as one zip where it can. NOAA serves a public
        // archive, and a region holds hundreds of cells: asking for each one
        // is hundreds of requests for water a single bundle already answers.
        const fetches = noaa.planFetches(self.alloc, cat, districts, self.held.items, again) catch
            return self.endRun(.failed, "out of memory planning the download");
        defer self.alloc.free(fetches);

        var url_buf: [256]u8 = undefined;
        var name_buf: [64]u8 = undefined;
        for (fetches) |t| {
            if (t.cell) |i| {
                const c = cat.cells[i];
                self.planCell(&c);
                continue;
            }
            const url = noaa.bundleUrl(&url_buf, t.district) catch continue;
            const name = std.fmt.bufPrint(&name_buf, "{d:0>2}CGD_ENCs", .{t.district}) catch continue;
            self.planAppend(name, url, t.bytes, t.cells, t.district);
        }
        if (self.plan.items.len == 0)
            return self.endRun(.empty, "every chart for those regions is already installed");
        self.noteTried();
        if (!self.stageAt(dest)) return;
        self.startUnpacker(!again);

        self.phase = .downloading;
        self.changed = true;
        self.pump();
    }

    /// Download the cells NOAA has reissued since these were installed.
    pub fn startUpdate(self: *Service, installed: []const noaa.Installed, dest: []const u8) void {
        self.startUpdateAnd(installed, &.{}, dest);
    }

    /// And the charts `more`, by index into the catalog, that are not here yet.
    pub fn startUpdateAnd(self: *Service, installed: []const noaa.Installed, more: []const u32, dest: []const u8) void {
        const cat = &(self.cat orelse return self.refuse(.refused, "no catalog yet", true));
        if (self.get == null) return self.refuse(.refused, "no network provider", false);
        const stale = noaa.outdated(self.alloc, cat, installed) catch
            return self.refuse(.failed, "out of memory checking editions", false);
        defer self.alloc.free(stale);

        self.cancelAll();
        self.beginRun();
        self.freePlan();
        self.run_update = true;
        self.run_district_n = 0;
        self.next_job = 0;
        self.done = 0;
        self.failed = 0;
        self.bytes_done = 0;
        self.bytes_total = 0;
        self.freeStr(&self.err);

        // Cell by cell, whatever the count. A reissue is a handful of cells
        // scattered across the country, and no bundle is the shape of that.
        for (stale) |i| {
            const c = cat.find(installed[i].name) orelse continue;
            if (c.zip_url.len == 0) continue;
            self.planCell(c);
        }
        for (more) |i| self.planCell(&cat.cells[i]);
        if (self.plan.items.len == 0) {
            self.phase = .ready;
            return self.endRun(.empty, "");
        }
        self.noteTried();
        if (!self.stageAt(dest)) return;
        self.startUnpacker(false);

        self.phase = .downloading;
        self.changed = true;
        self.pump();
    }

    /// Download the charts of `picks`, by index into the catalog, for a view.
    pub fn startLook(self: *Service, picks: []const Pick, dest: []const u8) void {
        if (self.get == null or self.cat == null or picks.len == 0) return;
        self.cancelAll();
        self.beginRun();
        self.freePlan();
        self.run_look = true;
        self.run_update = true;
        self.run_district_n = 0;
        self.next_job = 0;
        self.done = 0;
        self.failed = 0;
        self.bytes_done = 0;
        self.bytes_total = 0;
        self.freeStr(&self.err);
        self.planLook(picks);
        if (!self.stageAt(dest)) {
            self.fault = .store;
            return;
        }
        // A new edition writes over the chart that is here.
        self.startUnpacker(false);
        self.phase = .downloading;
        self.changed = true;
        self.pump();
    }

    /// What a look asks for: a chart of the catalog, and whether an old edition of
    /// it is here.
    pub const Pick = struct { cell: u32, renews: bool = false };

    /// The room that must be left stays for the other apps, and for the marks and
    /// tracks of a voyage.
    const room_to_leave = 512 * 1024 * 1024;
    /// A chart takes two times its ZIP when it is here and ready, and the ZIP is
    /// there too for a moment.
    const room_of_zip = 3;

    /// The room that the next run of a look needs.
    fn lookNeeds(self: *const Service, picks: []const Pick) u64 {
        var bytes: u64 = 0;
        if (self.cat) |*cat| for (picks[0..@min(picks.len, LOOK_BATCH)]) |p| {
            bytes += cat.cells[p.cell].zip_bytes;
        };
        return room_to_leave + bytes * room_of_zip;
    }

    /// Put `picks` in the place of what still waits. What is on its way or here
    /// stays, and the run gets no longer than LOOK_BATCH.
    fn planLook(self: *Service, picks: []const Pick) void {
        const cat = &(self.cat orelse return);
        while (self.plan.items.len > self.next_job) {
            const j = self.plan.pop().?;
            self.bytes_total -|= j.bytes;
            self.alloc.free(j.name);
            self.alloc.free(j.url);
        }
        pick: for (picks) |p| {
            if (self.plan.items.len >= LOOK_BATCH) return;
            const c = cat.cells[p.cell];
            for (self.plan.items) |j| if (std.mem.eql(u8, j.name, c.name)) continue :pick;
            const before = self.plan.items.len;
            self.planCell(&c);
            if (self.plan.items.len > before) self.plan.items[before].renews = p.renews;
        }
        self.changed = true;
    }

    fn isAbsent(self: *const Service, name: []const u8) bool {
        for (self.absent.items) |n| if (std.mem.eql(u8, n, name)) return true;
        return false;
    }

    fn forgetAbsent(self: *Service) void {
        for (self.absent.items) |n| self.alloc.free(n);
        self.absent.clearRetainingCapacity();
    }

    /// Why the chart of `job` did not come.
    fn noteFault(self: *Service, job: usize, a: Answer) void {
        // A file that is gone says nothing about the others.
        if (!a.write_failed and (a.unproven or a.status == 404 or a.status == 410)) return self.noteAbsent(self.plan.items[job].name);
        self.fault = if (a.write_failed) .store else if (a.status < 400) .network else .refused;
    }

    fn noteAbsent(self: *Service, name: []const u8) void {
        if (!self.run_look or self.isAbsent(name)) return;
        const own = self.alloc.dupe(u8, name) catch return;
        self.absent.append(self.alloc, own) catch self.alloc.free(own);
    }

    /// Take the charts of a look that came and are still not here, or not in
    /// their new edition, as ones that NOAA does not have. The look would load
    /// them again and again.
    fn cameInVain(self: *Service, picks: []const Pick) bool {
        if (!self.run_look or self.outcome == .running) return false;
        const cat = &(self.cat orelse return false);
        const before = self.absent.items.len;
        for (picks) |p| for (self.plan.items) |j| {
            if (j.came and std.mem.eql(u8, j.name, cat.cells[p.cell].name)) self.noteAbsent(j.name);
        };
        return self.absent.items.len != before;
    }

    /// Fill the transfer budget from the plan.
    fn pump(self: *Service) void {
        const most: usize = if (self.run_look) LOOK_INFLIGHT else MAX_INFLIGHT;
        while (self.inflight < most and (self.next_job < self.plan.items.len or self.later.items.len > 0)) {
            if (!self.mayAsk()) break;
            const i = self.later.pop() orelse next: {
                self.next_job += 1;
                break :next self.next_job - 1;
            };
            if (self.issue(self.plan.items[i].url, .cell, i) == 0) {
                self.failed += self.plan.items[i].cells;
                self.fault = .network;
                continue;
            }
            self.inflight += 1;
        }
        if (self.inflight == 0 and self.next_job >= self.plan.items.len and self.later.items.len == 0 and self.phase == .downloading) {
            self.phase = .ready;
            if (self.prepares and self.done > 0) {
                // The run ends once what arrived is prepared.
                self.transfers_end = .finished;
                self.changed = true;
            } else self.endRun(if (self.done > 0) .finished else .failed, "");
        }
    }

    /// A store refuses an address that asks for more than 2,000 files in five minutes.
    /// This many at once, and then so many in a second, stay below that.
    const asks_at_once = 700;
    const asks_a_second = 4;
    /// After a refusal nothing goes out for this long.
    const pause_ms = 60_000;
    /// The refusals that a file can have before it counts as failed. The store counts for
    /// five minutes, and each device behind one address has a part of that.
    const most_tries = 15;

    /// Takes one of the requests that a store allows now. True for NOAA, which has no limit
    /// that we know.
    fn mayAsk(self: *Service) bool {
        if (self.store == null) return true;
        const now = clock.ticksMs();
        if (now < self.quiet_until) return false;
        const gained = @as(f64, @floatFromInt(@max(0, now - self.asks_at))) / 1000 * asks_a_second;
        self.asks = @min(asks_at_once, self.asks + gained);
        self.asks_at = now;
        if (self.asks < 1) return false;
        self.asks -= 1;
        return true;
    }

    /// True when the store refused `job` because of too many requests, and it comes later. A
    /// look has a wait of its own.
    fn putOff(self: *Service, job: usize, a: Answer) bool {
        if (self.store == null or self.run_look or (a.status != 403 and a.status != 429)) return false;
        const t = &self.plan.items[job];
        if (t.tries >= most_tries) return false;
        self.later.append(self.alloc, job) catch return false;
        t.tries += 1;
        self.asks = 0;
        self.quiet_until = clock.ticksMs() + pause_ms;
        self.asks_at = self.quiet_until;
        return true;
    }

    /// Create `dest` and point the fetch threads at it. Ends the run and
    /// returns false when it cannot.
    fn stageAt(self: *Service, dest: []const u8) bool {
        self.freeStr(&self.dest);
        self.dest = self.alloc.dupe(u8, dest) catch {
            self.endRun(.failed, "out of memory");
            return false;
        };
        encunpack.makeDir(dest) catch {
            self.endRun(.refused, "could not create the download directory");
            return false;
        };
        self.setStageDest(dest);
        return true;
    }

    // ---- answers ----------------------------------------------------------

    /// Take one answer from a fetch thread. Does not hold the api lock.
    pub fn respond(self: *Service, req_id: u64, bytes: []const u8, status: c_int) void {
        self.respondChunk(req_id, bytes, status, true);
    }

    /// Take one piece of an answer. Pieces for one request arrive on one
    /// thread in order, with `done` set on the last; a shell holding the whole
    /// body calls this once.
    ///
    /// A transfer goes straight to its part file as it arrives, so a district
    /// bundle never sits in memory. The catalog is parsed whole, under the api
    /// lock, so its pieces are gathered instead.
    pub fn respondChunk(self: *Service, req_id: u64, bytes: []const u8, status: c_int, done: bool) void {
        if (self.appendStaged(req_id, bytes, status)) {
            if (!done) return self.noteProgress(bytes.len);
            self.finishStaged(req_id, status);
            return;
        }

        const whole = self.gather.take(req_id, bytes, status, done) orelse return;
        self.post(.{ .id = req_id, .bytes = whole.bytes, .status = whole.status });
    }

    /// The shortest gap between two wakes for bytes arriving.
    pub const progress_every_ms: i64 = 250;

    /// Mark the byte count moved, and wake the shell at most four times a
    /// second for it. The piece that ends a transfer wakes it through post.
    fn noteProgress(self: *Service, len: usize) void {
        if (len == 0) return;
        self.progress.store(true, .release);
        const w = self.wake orelse return;
        const now = clock.ticksMs();
        const last = self.progress_woke_ms.load(.acquire);
        if (now - last < progress_every_ms) return;
        if (self.progress_woke_ms.cmpxchgStrong(last, now, .acq_rel, .acquire) != null) return;
        w(self.user);
    }

    /// Close a finished transfer and hand it to the unpack thread.
    ///
    /// Unpacking runs off the api lock: adopt holds it, and file work there
    /// blocked the shell's poll for the length of the download.
    fn finishStaged(self: *Service, req_id: u64, status: c_int) void {
        var st = self.takeStaged(req_id) orelse return;
        const whole = !st.broken and st.size != 0 and status >= 200 and status < 300;
        // Nothing opens the file before this.
        if (whole) if (st.proof) |p| {
            if (st.size == st.limit) st.unproven = !std.mem.eql(u8, &st.hash.finalResult(), &p.hash) else st.broken = true;
        };
        const ok = whole and !st.unproven and !st.broken;
        const want = if (st.proof) |p| p.want else null;
        if (ok and st.dest.len != 0 and self.queueUnpack(req_id, st.name, st.dest, st.size, status, want)) return;
        dropPart(st.dest, st.name);
        self.alloc.free(st.name);
        if (st.dest.len != 0) self.alloc.free(st.dest);
        self.post(.{ .id = req_id, .bytes = &.{}, .status = if (st.broken and status >= 200 and status < 300) 0 else status, .unproven = st.unproven });
    }

    /// Remove the part file of a transfer that will not be unpacked.
    /// Unpack the part file a transfer wrote under `dest`, then delete it.
    fn unpackPart(self: *const Service, job: *const Pending, skip: []const []const u8) !encunpack.Stayed {
        defer dropPart(job.dest, job.name);
        var buf: [512]u8 = undefined;
        const zip = try std.fmt.bufPrint(&buf, "{s}/{s}.zip.part", .{ job.dest, job.name });
        const want = if (job.want) |*w| w else return encunpack.unpack(self.alloc, zip, job.dest, skip, self.reader);
        // With nobody who can read a chart, nobody can say that this is the right one.
        const reader = self.reader orelse return error.WrongChart;
        return encunpack.unpackWanted(self.alloc, zip, job.dest, want, reader, self.editions orelse return error.WrongChart);
    }

    fn dropPart(dest: []const u8, name: []const u8) void {
        if (dest.len == 0) return;
        var buf: [512]u8 = undefined;
        const path = std.fmt.bufPrint(&buf, "{s}/{s}.zip.part", .{ dest, name }) catch return;
        std.Io.Dir.cwd().deleteFile(std.Io.Threaded.global_single_threaded.io(), path) catch {};
    }

    /// Queue one answer for the next adopt.
    fn post(self: *Service, a: Answer) void {
        {
            self.inbox_mu.lock();
            defer self.inbox_mu.unlock();
            self.inbox.append(self.alloc, a) catch {
                if (a.bytes.len != 0) self.alloc.free(a.bytes);
                return;
            };
            self.inbox_len.store(self.inbox.items.len, .release);
        }
        if (self.wake) |w| w(self.user);
    }

    /// Hand a written transfer to the unpack thread. Owns `name` and `dest`
    /// on success. Returns false when no thread runs, when it is stopping, or
    /// when the queue could not be grown, and the caller then posts the
    /// answer itself.
    fn queueUnpack(self: *Service, id: u64, name: []u8, dest: []u8, size: u64, status: c_int, want: ?encunpack.Want) bool {
        self.unpack_mu.lock();
        defer self.unpack_mu.unlock();
        const u = self.unpacker orelse return false;
        if (u.stop.load(.acquire)) return false;
        u.q.append(self.alloc, .{
            .id = id,
            .name = name,
            .dest = dest,
            .size = size,
            .status = status,
            .want = want,
        }) catch return false;
        return true;
    }

    /// The longest an idle unpack thread sleeps between looks at its queue.
    const unpack_idle_max_ms = 50;

    /// The unpack thread. Writes one cell at a time and posts an answer for
    /// each.
    ///
    /// The stop flag is read before each transfer, so a stopped thread ends
    /// after the transfer it is on. What is still queued is dropped and its
    /// part files deleted.
    ///
    /// Zig 0.16 has no semaphore outside an Io, so an empty queue is polled
    /// with a backoff: 1 ms, doubling to 50 ms while the queue stays empty,
    /// and back to 1 ms after each transfer.
    fn unpackMain(self: *Service, u: *Unpacker) void {
        var idle_ms: u32 = 1;
        while (true) {
            const next: ?Pending = blk: {
                self.unpack_mu.lock();
                defer self.unpack_mu.unlock();
                if (u.stop.load(.acquire)) break;
                if (u.q.items.len == 0) break :blk null;
                break :blk u.q.orderedRemove(0);
            };
            const job = next orelse {
                lock.sleepMs(idle_ms);
                idle_ms = @min(idle_ms * 2, unpack_idle_max_ms);
                continue;
            };
            idle_ms = 1;
            self.unpackOne(u, job);
        }
        self.dropQueue(u);
        u.exited.store(true, .release);
    }

    /// Unpack one transfer and post its answer. A transfer whose thread was
    /// stopped while it waited for `unpack_work` is dropped.
    fn unpackOne(self: *Service, u: *Unpacker, job: Pending) void {
        defer self.alloc.free(job.name);
        defer self.alloc.free(job.dest);
        self.unpack_work.lock();
        defer self.unpack_work.unlock();
        if (u.stop.load(.acquire)) {
            dropPart(job.dest, job.name);
            return;
        }
        var a: Answer = .{ .id = job.id, .bytes = &.{}, .status = job.status };
        if (self.unpackPart(&job, u.skip)) |stayed| {
            a.stored = true;
            a.stayed = stayed;
            a.size = @intCast(job.size);
        } else |e| {
            a.unproven = e == error.WrongChart;
            a.write_failed = !a.unproven;
        }
        self.post(a);
    }

    /// Drop every transfer still queued for `u` and delete its part file.
    fn dropQueue(self: *Service, u: *Unpacker) void {
        var q: std.ArrayList(Pending) = .empty;
        {
            self.unpack_mu.lock();
            defer self.unpack_mu.unlock();
            q = u.q;
            u.q = .empty;
        }
        defer q.deinit(self.alloc);
        for (q.items) |job| {
            dropPart(job.dest, job.name);
            self.alloc.free(job.name);
            self.alloc.free(job.dest);
        }
    }

    /// Start an unpack thread for a download.
    ///
    /// Called under the api lock, so the thread from the last download is
    /// stopped and left for adopt to join. It ends after the transfer it is
    /// on, and `unpack_work` keeps that transfer from running beside the new
    /// thread's first.
    ///
    /// `skip_held` leaves the cells in `held` as they are on disk.
    fn startUnpacker(self: *Service, skip_held: bool) void {
        self.retireUnpacker();
        const u = self.alloc.create(Unpacker) catch return;
        u.* = .{};
        if (skip_held) u.skip = self.copyHeld() catch {
            self.alloc.destroy(u);
            return;
        };
        u.thread = std.Thread.spawn(.{}, unpackMain, .{ self, u }) catch {
            self.freeUnpacker(u);
            return;
        };
        self.unpack_mu.lock();
        defer self.unpack_mu.unlock();
        self.unpacker = u;
    }

    /// Stop the current thread and move it to `reap`. Joins it here only
    /// when `reap` cannot grow.
    fn retireUnpacker(self: *Service) void {
        const u = blk: {
            self.unpack_mu.lock();
            defer self.unpack_mu.unlock();
            const u = self.unpacker orelse return;
            u.stop.store(true, .release);
            self.unpacker = null;
            break :blk u;
        };
        self.reap.append(self.alloc, u) catch self.joinUnpacker(u);
    }

    /// Join a stopped thread and free it.
    fn joinUnpacker(self: *Service, u: *Unpacker) void {
        u.thread.join();
        self.dropQueue(u);
        self.freeUnpacker(u);
    }

    fn freeUnpacker(self: *Service, u: *Unpacker) void {
        for (u.skip) |n| self.alloc.free(n);
        self.alloc.free(u.skip);
        self.alloc.destroy(u);
    }

    /// A copy of `held`, for a thread to read while the api side replaces it.
    fn copyHeld(self: *Service) ![][]u8 {
        const out = try self.alloc.alloc([]u8, self.held.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |c| self.alloc.free(c);
            self.alloc.free(out);
        }
        for (self.held.items) |h| {
            out[n] = try self.alloc.dupe(u8, h);
            n += 1;
        }
        return out;
    }

    /// Stop every thread and wait for each. For deinit.
    fn stopUnpacker(self: *Service) void {
        self.retireUnpacker();
        for (self.reap.items) |u| {
            u.stop.store(true, .release);
            self.joinUnpacker(u);
        }
        self.reap.clearRetainingCapacity();
    }

    /// Join the stopped threads that have returned, and stop the current one
    /// once no download runs.
    fn idleUnpacker(self: *Service) void {
        var i: usize = 0;
        while (i < self.reap.items.len) {
            const u = self.reap.items[i];
            if (!u.exited.load(.acquire)) {
                i += 1;
                continue;
            }
            _ = self.reap.swapRemove(i);
            self.joinUnpacker(u);
        }
        if (self.phase == .downloading) return;
        const u = self.unpacker orelse return;
        u.stop.store(true, .release);
        if (!u.exited.load(.acquire)) return;
        {
            self.unpack_mu.lock();
            defer self.unpack_mu.unlock();
            self.unpacker = null;
        }
        self.joinUnpacker(u);
    }

    /// True while an unpack thread is alive or not yet joined.
    pub fn unpackerRunning(self: *const Service) bool {
        return self.unpacker != null or self.reap.items.len != 0;
    }

    /// True while an answer waits to be adopted.
    pub fn pending(self: *const Service) bool {
        return self.inbox_len.load(.acquire) != 0;
    }

    /// Adopt every queued answer. Called from the frame loop under the api
    /// lock.
    pub fn adopt(self: *Service) void {
        const moved = self.progress.swap(false, .acq_rel);
        if (!self.pending()) {
            // A store that wants fewer requests can take more by now.
            if (self.store != null and self.phase == .downloading) self.pump();
            // No answer arrived. The api side may still have changed the
            // state since the last frame, and bytes may have arrived.
            self.idleUnpacker();
            self.idleRemovers();
            if (self.changed or moved) self.publish();
            return;
        }
        while (true) {
            var a: Answer = undefined;
            {
                self.inbox_mu.lock();
                defer self.inbox_mu.unlock();
                if (self.inbox.items.len == 0) break;
                a = self.inbox.items[0];
                const left = self.inbox.items.len - 1;
                std.mem.copyForwards(Answer, self.inbox.items[0..left], self.inbox.items[1..]);
                self.inbox.shrinkRetainingCapacity(left);
                self.inbox_len.store(left, .release);
            }
            defer if (a.bytes.len != 0) self.alloc.free(a.bytes);
            if (self.retire(a.id)) |req| switch (req.kind) {
                .catalog => self.tookCatalog(a),
                .head => self.tookHead(a),
                .index => self.tookIndex(a),
                .cell => {
                    self.inflight -= 1;
                    self.unland(a.id);
                    if (!self.putOff(req.job, a)) self.tookCell(req.job, a);
                },
            };
        }
        if (self.phase == .downloading) self.pump();
        self.idleUnpacker();
        self.idleRemovers();
        self.publish();
    }

    fn tookCatalog(self: *Service, a: Answer) void {
        // The list here is the one of NOAA.
        if (a.status == 304 and self.cat != null) {
            self.readNow();
            const path = self.catalogCachePath() orelse return;
            defer self.alloc.free(path);
            const io = std.Io.Threaded.global_single_threaded.io();
            const f = std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write }) catch return;
            defer f.close(io);
            // The date of the file says when the list was read.
            f.setTimestamps(io, .{ .modify_timestamp = .now }) catch {};
            return;
        }
        if (a.status < 200 or a.status >= 300 or a.bytes.len == 0) {
            self.catalogEnded();
            self.setCatalogErr("could not read NOAA's chart catalog");
            return;
        }
        var parsed = noaa.parse(self.alloc, a.bytes) catch {
            self.catalogEnded();
            self.setCatalogErr("NOAA's chart catalog did not parse");
            return;
        };
        if (parsed.cells.len == 0) {
            parsed.deinit();
            self.catalogEnded();
            self.setCatalogErr("NOAA's chart catalog listed no cells");
            return;
        }
        // A running download's plan owns copies of its names and urls, so the
        // old catalog can be freed.
        self.dropRegions();
        if (self.cat) |*old| old.deinit();
        self.cat = parsed;
        self.mark = mark: {
            self.inbox_mu.lock();
            defer self.inbox_mu.unlock();
            break :mark if (self.mark_id == a.id) self.mark_in else .{};
        };
        self.readNow();
        self.cacheCatalog(a.bytes);
    }

    // ---- the signed list of a store ----------------------------------------

    const list_file = "chart-store.list";

    fn noList(self: *Service, why: []const u8) void {
        self.head_next = null;
        self.catalogEnded();
        self.setCatalogErr(why);
    }

    fn tookHead(self: *Service, a: Answer) void {
        const s = self.store orelse return;
        if (a.status < 200 or a.status >= 300 or a.bytes.len == 0) return self.noList("could not read the list of charts");
        const known = if (self.head) |*h| h else null;
        const head = chartstore.Head.read(a.bytes, s.root, s.floor, known) catch |e| return self.noList(switch (e) {
            error.TooOld => "the list of charts that came is older than the one here",
            else => "the list of charts that came is not signed as it must be",
        });
        const bytes = a.bytes[0..chartstore.head_size].*;
        if (known) |k| if (self.cat != null and std.mem.eql(u8, k[48..80], &head.index_hash)) {
            // Nothing is new, and this says when the store looked. When the disk has another
            // index, as it was full the last time, the index comes once more.
            var at: i64 = 0;
            const old: []u8 = self.readList(&at) orelse &.{};
            defer self.alloc.free(old);
            if (old.len > 0 and std.mem.eql(u8, old[48..80], &head.index_hash)) {
                self.head = bytes;
                self.writeList(&bytes, old[chartstore.head_size..]);
                return self.readNow();
            }
        };
        var room: [512]u8 = undefined;
        const url = chartstore.indexUrl(&room, s.base, &head) catch return self.noList("could not start the catalog request");
        self.head_next = bytes;
        if (self.issue(url, .index, 0) == 0) self.noList("could not start the catalog request");
    }

    fn tookIndex(self: *Service, a: Answer) void {
        const s = self.store orelse return;
        const bytes = self.head_next orelse return self.noList("could not read the list of charts");
        if (a.status < 200 or a.status >= 300) return self.noList("could not read the list of charts");
        const known = if (self.head) |*h| h else null;
        const head = chartstore.Head.read(&bytes, s.root, s.floor, known) catch return self.noList("the list of charts that came is not signed as it must be");
        const parsed = chartstore.readIndex(self.alloc, a.bytes, &head, s.base) catch return self.noList("the list of charts that came is not the signed one");
        self.dropRegions();
        if (self.cat) |*old| old.deinit();
        self.cat = parsed;
        self.head = bytes;
        self.head_next = null;
        self.writeList(&bytes, a.bytes);
        self.readNow();
    }

    /// The last list of the store that this device checked. It is checked again, as a file
    /// on a disk can change.
    fn loadCachedIndex(self: *Service) void {
        const s = self.store orelse return;
        var at: i64 = 0;
        const bytes = self.readList(&at) orelse return;
        defer self.alloc.free(bytes);
        const head = chartstore.Head.read(bytes[0..chartstore.head_size], s.root, s.floor, null) catch return;
        // Its version counts from here on, also when the index after it is damaged.
        self.head = bytes[0..chartstore.head_size].*;
        const dir = self.listDir() orelse return;
        defer self.alloc.free(dir);
        const io = std.Io.Threaded.global_single_threaded.io();
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const tried_path = std.fmt.bufPrint(&buf, "{s}/" ++ tried_file, .{dir}) catch return;
        if (std.Io.Dir.cwd().readFileAlloc(io, tried_path, self.alloc, .limited(1024 * 1024))) |text| {
            defer self.alloc.free(text);
            var lines = std.mem.tokenizeScalar(u8, text, '\n');
            while (lines.next()) |l| self.addTried(l);
        } else |_| {}
        const parsed = chartstore.readIndex(self.alloc, bytes[chartstore.head_size..], &head, s.base) catch return;
        self.dropRegions();
        self.cat = parsed;
        self.checked_at = at;
        self.phase = .ready;
        self.changed = true;
    }

    /// The folder of the list. It says which charts nobody may draw, so it is no cache: a
    /// system can empty that one at any time. Owned by the caller.
    fn listDir(self: *Service) ?[]u8 {
        if (self.kept_dir.len == 0) return cachedir.fetchedDir(self.alloc);
        std.Io.Dir.cwd().createDirPath(std.Io.Threaded.global_single_threaded.io(), self.kept_dir) catch return null;
        return self.alloc.dupe(u8, self.kept_dir) catch null;
    }

    fn writeKept(self: *Service, name: []const u8, bytes: []const u8) void {
        const dir = self.listDir() orelse return;
        defer self.alloc.free(dir);
        var a: [std.fs.max_path_bytes]u8 = undefined;
        var b: [std.fs.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&a, "{s}/{s}", .{ dir, name }) catch return;
        const new = std.fmt.bufPrint(&b, "{s}.new", .{path}) catch return;
        atomicfile.writeSyncRename(std.Io.Threaded.global_single_threaded.io(), new, path, bytes) catch {};
    }

    /// The head and the index that it names are one file. A lost power leaves the old two or
    /// the new two, and never one of each.
    fn writeList(self: *Service, head: *const [chartstore.head_size]u8, index: []const u8) void {
        const all = std.mem.concat(self.alloc, u8, &.{ head, index }) catch return;
        defer self.alloc.free(all);
        self.writeKept(list_file, all);
    }

    /// The bytes of that file, or none. Owned by the caller.
    fn readList(self: *Service, at: *i64) ?[]u8 {
        const dir = self.listDir() orelse return null;
        defer self.alloc.free(dir);
        const io = std.Io.Threaded.global_single_threaded.io();
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&buf, "{s}/" ++ list_file, .{dir}) catch return null;
        at.* = cachedFileSeconds(io, path);
        const all = std.Io.Dir.cwd().readFileAlloc(io, path, self.alloc, .limited(chartstore.head_size + chartstore.most_index + 1)) catch return null;
        if (all.len >= chartstore.head_size) return all;
        self.alloc.free(all);
        return null;
    }

    const tried_file = "chart-store.tried";

    /// The charts of the plan count as asked for from now on, also after a new start.
    fn noteTried(self: *Service) void {
        if (self.store == null) return;
        for (self.plan.items) |j| self.addTried(j.name);
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(self.alloc);
        var it = self.tried.keyIterator();
        while (it.next()) |k| text.print(self.alloc, "{s}\n", .{k.*}) catch return;
        self.writeKept(tried_file, text.items);
    }

    fn addTried(self: *Service, name: []const u8) void {
        if (name.len == 0 or self.tried.contains(name)) return;
        const own = self.alloc.dupe(u8, name) catch return;
        self.tried.put(self.alloc, own, {}) catch self.alloc.free(own);
    }

    /// When the store last looked at NOAA, by its signed head.
    fn storeLooked(self: *const Service) i64 {
        const h = if (self.head) |*h| h else return 0;
        return std.math.lossyCast(i64, std.mem.readInt(u64, h[24..32], .little));
    }

    /// The list in `cat` is the one of NOAA at this moment.
    fn readNow(self: *Service) void {
        self.forgetAbsent();
        self.checked_at = @divFloor(clock.wallMs(), 1000);
        self.fresh_reads +%= 1;
        self.catalogEnded();
    }

    fn tookCell(self: *Service, job: usize, a: Answer) void {
        if (job >= self.plan.items.len) return;
        if (!a.stored) {
            if (!a.write_failed and !a.unproven and self.expandBundle(job)) return;
            // Count every cell in the transfer, as `done` does, so done plus
            // failed reaches the total.
            self.failed += self.plan.items[job].cells;
            self.noteFault(job, a);
            if (a.write_failed) self.setErr("could not write a downloaded chart") else if (a.unproven) {
                var words: [128]u8 = undefined;
                self.setErr(std.fmt.bufPrint(&words, "{s} is not the chart that the list names, so nothing changed", .{self.plan.items[job].name}) catch "");
                self.changed = true;
                return;
            } else self.retry = true;
            // A server that says the file is not there will say so again.
            // Anything else is a connection, and may be back later.
            if (!a.write_failed and (a.status < 400 or a.status >= 500)) self.unreached = true;
            self.changed = true;
            return;
        }
        self.plan.items[job].came = true;
        const lacked = @min(a.stayed.n, self.plan.items[job].cells);
        self.done += self.plan.items[job].cells - lacked;
        self.failed += lacked;
        if (lacked > 0) {
            var words: [128]u8 = undefined;
            self.setErr(std.fmt.bufPrint(&words, "{s} came damaged or without an update, so the one you have stays", .{a.stayed.name()}) catch "");
        }
        self.bytes_done += a.size;
        self.changed = true;
    }

    /// A bundle NOAA did not serve, asked for cell by cell instead.
    ///
    /// The bundle url is a convention of the download site rather than
    /// something the catalog states, so a district NOAA renames or retires
    /// answers 404. Every cell it stood for is still published under its own
    /// url, and the download goes on with the requests the bundle was there to
    /// save. Returns false for anything that is not a bundle, and for a
    /// district whose cells are all in hand.
    fn expandBundle(self: *Service, job: usize) bool {
        const district = self.plan.items[job].district;
        if (district == 0) return false;
        const cat = &(self.cat orelse return false);
        const before = self.plan.items.len;
        for (cat.cells) |c| {
            if (!c.isIn(district) or c.zip_url.len == 0) continue;
            if (!self.again and noaa.isHeld(self.held.items, c.name)) continue;
            self.planCell(&c);
        }
        if (self.plan.items.len == before) return false;
        // The bundle's share of the counters goes with it, or the cells it
        // stood for are counted twice.
        const t = &self.plan.items[job];
        self.bytes_total -= @min(self.bytes_total, t.bytes);
        t.cells = 0;
        t.district = 0;
        self.changed = true;
        return true;
    }

    // ---- removing ---------------------------------------------------------

    /// True when the download running fetches a district outside `keep`, or
    /// is an update.
    pub fn runReaches(self: *const Service, keep: []const u8) bool {
        if (self.phase != .downloading) return false;
        if (self.run_update) return true;
        for (self.run_districts[0..self.run_district_n]) |d| {
            if (std.mem.indexOfScalar(u8, keep, d) == null) return true;
        }
        return false;
    }

    /// Stop the download and its unpack thread. The thread ends after the
    /// transfer it is on, which it unpacks holding `unpack_work`.
    pub fn stopRun(self: *Service) void {
        self.cancelAll();
        self.retireUnpacker();
    }

    /// Delete `bin` on a thread of its own, reporting through the snapshot.
    /// Takes ownership of `bin`. Deletes it here when no thread starts.
    pub fn startRemover(self: *Service, bin: []u8, total: u32) void {
        const r = self.alloc.create(Remover) catch {
            deleteNow(bin);
            self.alloc.free(bin);
            return;
        };
        r.* = .{ .bin = bin };
        r.total.store(total, .release);
        self.removers.append(self.alloc, r) catch {
            deleteNow(bin);
            self.freeRemover(r);
            return;
        };
        r.thread = std.Thread.spawn(.{}, removerMain, .{ self, r }) catch {
            _ = self.removers.pop();
            deleteNow(bin);
            self.freeRemover(r);
            return;
        };
        self.changed = true;
    }

    fn deleteNow(path: []const u8) void {
        std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), path) catch {};
    }

    /// Delete a bin one entry at a time, counting each. Each entry is a
    /// chart's directory, or a whole set's.
    fn removerMain(self: *Service, r: *Remover) void {
        defer {
            r.exited.store(true, .release);
            self.progress.store(true, .release);
            if (self.wake) |w| w(self.user);
        }
        const io = std.Io.Threaded.global_single_threaded.io();
        const names = trash.childDirs(self.alloc, r.bin) catch &.{};
        defer {
            for (names) |n| self.alloc.free(n);
            self.alloc.free(names);
        }
        if (names.len != 0) r.total.store(@intCast(names.len), .release);
        var d = std.Io.Dir.cwd().openDir(io, r.bin, .{}) catch return;
        defer d.close(io);
        for (names) |n| {
            if (r.stop.load(.acquire)) return;
            d.deleteTree(io, n) catch {};
            _ = r.done.fetchAdd(1, .acq_rel);
            self.noteProgress(1);
        }
        deleteNow(r.bin);
    }

    fn freeRemover(self: *Service, r: *Remover) void {
        self.alloc.free(r.bin);
        self.alloc.destroy(r);
    }

    /// Join the removers that have ended.
    fn idleRemovers(self: *Service) void {
        var i: usize = 0;
        while (i < self.removers.items.len) {
            const r = self.removers.items[i];
            if (!r.exited.load(.acquire)) {
                i += 1;
                continue;
            }
            _ = self.removers.swapRemove(i);
            r.thread.join();
            self.freeRemover(r);
            self.changed = true;
        }
    }

    /// Stop every remover and wait for each. For deinit.
    fn stopRemovers(self: *Service) void {
        for (self.removers.items) |r| r.stop.store(true, .release);
        for (self.removers.items) |r| {
            r.thread.join();
            self.freeRemover(r);
        }
        self.removers.deinit(self.alloc);
    }

    // ---- the snapshot -----------------------------------------------------

    /// Copy the state where a shell can read it without the api lock. Called
    /// from the api side, the only side that changes it.
    pub fn publish(self: *Service) void {
        const s = self.snapshot();
        self.pub_mu.lock();
        defer self.pub_mu.unlock();
        if (std.meta.eql(s, self.pub_state)) return;
        self.pub_state = s;
        self.pub_changed = true;
    }

    /// True when a publish has changed the state since the last call. Safe
    /// from any thread.
    pub fn takeChanged(self: *Service) bool {
        self.pub_mu.lock();
        defer self.pub_mu.unlock();
        const was = self.pub_changed;
        self.pub_changed = false;
        return was;
    }

    /// The last published state. Safe from any thread.
    pub fn published(self: *Service) State {
        self.pub_mu.lock();
        defer self.pub_mu.unlock();
        return self.pub_state;
    }

    /// What the transfers in flight have brought so far, and those that wait
    /// for their unpack.
    ///
    /// Bytes are exact: they are what has been written to the part files. The
    /// chart count is the share of each transfer's bytes that has landed,
    /// because a district bundle is one transfer worth hundreds of charts and
    /// the count otherwise stood at zero for the whole download and then
    /// jumped to the district in one step.
    fn inFlight(self: *Service) struct { cells: u32, bytes: u64 } {
        self.stage_mu.lock();
        defer self.stage_mu.unlock();
        var cells: u64 = 0;
        var bytes: u64 = 0;
        for (self.stage.items) |st| {
            if (st.broken or st.size == 0) continue;
            bytes += st.size;
            cells += self.cellShare(st.id, st.size);
        }
        for (self.landed.items) |l| {
            bytes += l.size;
            cells += self.cellShare(l.id, l.size);
        }
        return .{ .cells = std.math.cast(u32, cells) orelse 0, .bytes = bytes };
    }

    /// The charts that `size` bytes of a transfer stand for. One cell rounds
    /// to nothing, and a transfer with no stated size has no share to take.
    fn cellShare(self: *const Service, id: u64, size: u64) u64 {
        const t = self.plan.items[self.jobOf(id) orelse return 0];
        if (t.cells <= 1 or t.bytes == 0) return 0;
        return (@min(size, t.bytes) * t.cells) / t.bytes;
    }

    /// The bytes to state for `now` of bytes_total, so that a bar only moves
    /// forward. A transfer that breaks takes its bytes back, and a bundle
    /// asked for chart by chart changes the total. The bar then waits at the
    /// share it had until the download passes it.
    fn forward(self: *Service, now: u64) u64 {
        const total = self.bytes_total;
        var give = now;
        if (self.most_total != 0) {
            const held = std.math.divCeil(u128, @as(u128, self.most_bytes) * total, self.most_total) catch unreachable;
            give = @max(give, std.math.cast(u64, held) orelse give);
        }
        self.most_bytes = give;
        self.most_total = total;
        return give;
    }

    /// Which plan entry a request is fetching, for the counts above.
    fn jobOf(self: *const Service, id: u64) ?usize {
        for (self.reqs.items) |r| {
            if (r.id == id and r.kind == .cell and r.job < self.plan.items.len) return r.job;
        }
        return null;
    }

    pub fn snapshot(self: *Service) State {
        const live = self.inFlight();
        const total = self.planCells();
        var s = State{
            .phase = @backingInt(self.phase),
            .have_catalog = if (self.cat != null) 1 else 0,
            .checked_at = self.checked_at,
            .total = total,
            .done = @min(self.done + live.cells, total),
            .failed = self.failed,
            .bytes_total = self.bytes_total,
            .bytes_done = self.forward(self.bytes_done + live.bytes),
            .outcome = @backingInt(self.outcome),
            .run = self.run,
            .retry = @intFromBool(self.retry),
            .preparing = @intFromBool(self.prep.preparing),
            .prepared = self.prep.prepared,
            .to_prepare = self.prep.to_prepare,
            .band_done = self.prep.band_done,
            .band_total = self.prep.band_total,
            .prepare_left_s = if (self.prep.preparing) self.prep.left_s else -1,
            .look = @backingInt(self.look.looking),
            .look_missing = self.look.missing,
            .look_wait_s = std.math.lossyCast(u32, @divFloor(@max(0, self.look.again_at - clock.ticksMs()) + 999, 1000)),
            .look_run = @intFromBool(self.run_look),
            .update_checking = @intFromBool(self.check.checking),
            .update_checked_at = self.check.checked_at,
            .store = @backingInt(if (self.store == null) Source.noaa else if (self.store_is_test) Source.tests else Source.store),
            .store_looked_at = self.storeLooked(),
        };
        for (self.removers.items) |r| {
            s.removing = 1;
            s.remove_done +|= r.done.load(.acquire);
            s.remove_total +|= r.total.load(.acquire);
        }
        if (self.cat) |*c| {
            s.catalog_cells = @intCast(c.cells.len);
            copyZ(&s.date, c.date);
        }
        if (self.plan.items.len == 1 and self.plan.items[0].cells == 1 and self.plan.items[0].district == 0) copyZ(&s.chart, self.plan.items[0].name);
        copyZ(&s.err, self.err);
        copyZ(&s.catalog_error, self.catalog_err);
        self.changed = false;
        return s;
    }
};

/// What one region covers and how much of it the managed sets hold.
pub const RegionInfo = extern struct {
    cells: u32 = 0,
    held: u32 = 0,
    bytes: u64 = 0,
    held_bytes: u64 = 0,
    all_held: u8 = 0,
    recorded: u8 = 0,
    on_its_way: u8 = 0,
    ordered: u8 = 0,
    newer: u32 = 0,
    waiting: u32 = 0,
    older_engine: u32 = 0,
    ahead: u32 = 0,
    unknown: u32 = 0,
    same_at: i64 = 0,
};

/// Which charts `Handle.namesOf` names.
pub const NamesOf = enum(c_int) {
    /// Here, and the newest of the store, while NOAA has a newer one
    behind = 0,
    /// In the list of the store, which has no file of it, and not here
    absent = 1,
    /// In a water that a person ordered, and not here though the store has it
    unloaded = 2,
    /// Here, and NOAA cancelled them. They draw no more.
    cancelled = 3,
};

/// The name of a chart, with a zero at its end.
pub const Name = extern struct {
    text: [12]u8,

    fn put(out: []Name, n: *usize, name: []const u8) void {
        if (n.* < out.len) {
            out[n.*] = .{ .text = @splat(0) };
            const len = @min(name.len, out[n.*].text.len - 1);
            @memcpy(out[n.*].text[0..len], name[0..len]);
        }
        n.* += 1;
    }
};

/// Where a chart that draws came from.
pub const Origin = extern struct {
    /// The dataset name, with a zero at its end
    name: [64]u8 = @splat(0),
    edition: u32 = 0,
    update: u32 = 0,
    /// When this device compared the file with the signed list, in seconds since 1970, or 0
    checked_at: i64 = 0,
    /// The hash on that list. All zero with `checked` 0.
    hash: [32]u8 = @splat(0),
    /// 1 for a chart that the app loaded, 0 for one that a person added
    managed: u8 = 0,
    /// 1 when the file was the one on the list that the key of this build signed
    checked: u8 = 0,
    newer: Newer = .unknown,
    /// What the list of NOAA says of a chart with this name. The day is that of the
    /// edition here, and empty when the list has another one.
    issued: [12]u8 = @splat(0),
    scale: u32 = 0,
    title: [128]u8 = @splat(0),
    /// When this device loaded it, in seconds since 1970. 0 for the chart of a person.
    loaded_at: i64 = 0,

    pub const Newer = enum(u8) {
        /// No list of this device names it, or nobody asked yet.
        unknown = 0,
        none = 1,
        /// There is a newer one to load.
        here = 2,
        /// NOAA has a newer one, and the store does not have it yet.
        behind = 3,
    };

    fn put(to: []u8, text: []const u8) void {
        var n = @min(to.len - 1, text.len);
        // No half of a letter at the end
        while (n > 0 and n < text.len and text[n] & 0xc0 == 0x80) n -= 1;
        @memcpy(to[0..n], text[0..n]);
    }
};

/// One box of a region's coverage, in degrees.
pub const Box = extern struct {
    west: f64,
    south: f64,
    east: f64,
    north: f64,
};

/// A place that a view would show better with a chart that does not draw yet. It is
/// lookout-library.h's lookout_noaa_missing. A box over the 180th meridian has
/// an east above 180.
pub const Missing = extern struct {
    box: Box,
    scale: u32,
    /// 1 while it is on its way, 0 when it cannot come now.
    on_its_way: u8,
};

/// The bake a prepare runs through. src/capi/noaa.zig sets src/bakejob.zig's,
/// and the tests here set a fake. This file cannot import bakejob, which
/// takes tile57.h, because it is a test root of its own.
pub const Baker = struct {
    /// Start a bake that owns every string from here, as bakejob.Job.start
    /// does, calling `wake` as the count moves and when it ends. Null when it
    /// does not start, and the strings are freed.
    start: *const fn (
        alloc: std.mem.Allocator,
        source: [:0]u8,
        ins: [][:0]u8,
        outs: [][:0]u8,
        cells: usize,
        sheets: usize,
        lifts: usize,
        archive: bool,
        wake: ?WakeFn,
        user: ?*anyopaque,
    ) ?*anyopaque,
    poll: *const fn (job: *anyopaque) BakeState,
    /// Stop at the next chart boundary.
    cancel: *const fn (job: *anyopaque) void,
    /// The paths the bake was given, for chartsets.Sets.noteBake.
    ins: *const fn (job: *anyopaque) []const [:0]const u8,
    /// Join the bake and free it. Cancel first, or this waits for it.
    free: *const fn (job: *anyopaque) void,
};

/// One read of a bake.
pub const BakeState = struct {
    done: u32 = 0,
    /// The charts written. Set when the bake ends.
    baked: u32 = 0,
    ok: bool = true,
    running: bool = false,
    /// About how many seconds are left, or -1.
    left_s: i32 = -1,
    /// Why a phase stopped, NUL-terminated.
    why: [256]u8 = @splat(0),
};

/// The prepare of one managed set. It has three steps, each driven from
/// adopt: wait for a scan of the set, bake what the scan lists to prepare,
/// and wait for the scan that reads the bake's output.
const Prep = struct {
    stage: Step = .none,
    /// The set. Owned.
    path: []u8 = &.{},
    /// The scan to wait for is numbered above this.
    after: u64 = 0,
    job: ?*anyopaque = null,
    /// The usage band of each file handed to the bake, in the order it runs.
    bands: []u8 = &.{},
    /// The run whose end waits on this prepare. `for_run` is false for a
    /// prepare an earlier launch left.
    for_run: bool = false,
    run: u32 = 0,
    /// The mariner stopped it, or its set went.
    stopped: bool = false,
    /// How the bake ended.
    baked: u32 = 0,
    ok: bool = true,
    why: [256]u8 = @splat(0),

    const Step = enum { none, scan_in, baking, scan_out };
};

/// A service and the lock that serializes calls into it.
///
/// lookout_noaa is one of these. Every method except respondChunk and poll
/// locks `mu`, and the shell's fetcher is called with it held.
pub const Handle = struct {
    mu: Lock = .{},
    svc: Service,
    /// Borrowed from the shell, which keeps both open for the life of the
    /// handle. Either may be null. The held cells and their editions are read
    /// off the sets. With none, no cell is held.
    store: ?*settings.Store = null,
    sets: ?*chartsets.Sets = null,
    /// The generation of the sets that `svc.held` was read in. The picker
    /// asks after every region at each change of the state, and during a
    /// bake the state changes with each chart, far more often than the sets.
    held_gen: ?u64 = null,
    /// What `heldCharts` gave in the generation `charts_gen`, for
    /// `regionState`. Owned by the handle.
    charts: []chartsets.Sets.Held = &.{},
    charts_gen: ?u64 = null,
    /// What `managedEditions` gave in the generation `editions_gen`, for
    /// `outdated` and `withdrawn`, which the picker also asks at each
    /// change of the state. Owned by the handle.
    editions: []chartsets.Sets.Held = &.{},
    editions_gen: ?u64 = null,

    /// An update check is waiting on the catalog read that started with
    /// `check_reads` fresh reads behind it.
    check_pending: bool = false,
    check_reads: u32 = 0,
    /// A check has been recorded since the handle opened. The startup
    /// cadence checks once per launch.
    checked_run: bool = false,
    /// The last check and the cadence, for a handle with no store.
    last_check: i64 = 0,
    cadence_mem: Cadence = .daily,
    /// The least charts of a catalog that can say a chart is withdrawn.
    least_listed: usize = noaa.least_listed,
    /// The hash of the signed list whose cancelled charts the sets know
    cancelled_of: ?[32]u8 = null,
    /// The cached catalog was read for `outdated`, one time.
    cache_read: bool = false,

    /// The regions the mariner asked for, a bit per entry of noaa.regions.
    /// Null before any is recorded. Read from the store on first use.
    record: ?u64 = null,
    record_read: bool = false,

    /// The download on the disk's record (unfinished_key), or null: a mask of
    /// noaa.regions, 0 for an update.
    unfinished: ?u64 = null,
    /// A download an earlier process left, waiting for a scan of `path` and a
    /// catalog. Owned.
    left: ?struct { mask: u64, path: []u8, after: u64 } = null,

    /// The bake a prepare runs through. With none, no prepare runs, and a run
    /// ends when its transfers do.
    baker: ?Baker = null,
    prep: Prep = .{},
    /// A cancel that arrived after a run's transfers ended and before its
    /// prepare began. The prepare starts stopped.
    stop_next: bool = false,
    /// Bakes stopped for a new download. adopt frees each once it ends.
    retired: std.ArrayList(*anyopaque) = .empty,
    /// Raised by the sets when a scan ends or a set is removed, and read by
    /// adopt.
    scans_moved: std.atomic.Value(bool) = .init(false),
    following: bool = false,

    /// The view that charts load for by themselves, or null: then none do.
    look_at: ?struct { view: noaa.View, dest: []u8 } = null,
    /// Something changed that the view's charts depend on.
    look_due: bool = false,
    /// A person stopped it. The next view goes on.
    look_stopped: bool = false,
    /// Until then the look asks for no new list, after one that did not come.
    look_list_at: i64 = 0,
    /// The count of catalog reads at the last step.
    look_catalog: u32 = 0,
    /// The run of the last look, until its end was read.
    look_run: ?u32 = null,
    /// The faults in a row, and the tick before which nothing is asked.
    look_faults: u5 = 0,
    look_again_at: i64 = 0,
    /// A catalog read of the look is out, with this many reads behind it.
    look_reads: ?u32 = null,
    /// The charts that the view lacks, for lookMissing.
    look_lacks: std.ArrayList(Missing) = .empty,
    looks_mem: bool = false,
    /// How much room a folder has. A test gives its own answer.
    room: *const fn ([]const u8) ?u64 = diskroom.free,
    /// How many charts these are. One with two panels has two boxes.
    look_seen: u32 = 0,

    pub fn init(alloc: std.mem.Allocator) Handle {
        return .{ .svc = Service.init(alloc) };
    }

    pub fn deinit(self: *Handle) void {
        if (self.following) if (self.sets) |sets| sets.followScans(null);
        self.following = false;
        self.dropPrepare(true);
        if (self.baker) |b| for (self.retired.items) |j| {
            b.cancel(j);
            b.free(j);
        };
        self.retired.deinit(self.svc.alloc);
        // The record of an unfinished download stays, for the next process.
        self.dropLeft();
        self.dropLook();
        self.look_lacks.deinit(self.svc.alloc);
        chartsets.Sets.freeHeld(self.svc.alloc, self.charts);
        chartsets.Sets.freeHeld(self.svc.alloc, self.editions);
        self.svc.deinit();
    }

    /// Follow the sets' scans, so a prepare waiting on one continues when it
    /// ends, and a managed set's prepare an earlier launch left is finished.
    /// Call once the handle is at the address it keeps.
    pub fn follow(self: *Handle) void {
        const sets = self.sets orelse return;
        {
            self.mu.lock();
            defer self.mu.unlock();
            // Before the first chart draws, and also with no network.
            if (self.svc.store != null) _ = self.checkedCatalog();
            // The app asks where its charts come from before anything else is published.
            self.svc.publish();
        }
        sets.followScans(.{ .call = scanMoved, .ctx = self });
        self.following = true;
        self.scans_moved.store(true, .release);
    }

    /// The sets' call, under their lock. Posts and returns.
    fn scanMoved(ctx: *anyopaque) void {
        const self: *Handle = @ptrCast(@alignCast(ctx));
        self.scans_moved.store(true, .release);
        if (self.svc.wake) |w| w(self.svc.user);
    }

    pub fn setProvider(self: *Handle, get: ?clinks.HttpGetFn, stop: ?clinks.HttpCancelFn, wake: ?WakeFn, user: ?*anyopaque) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.svc.setProvider(get, stop, wake, user);
        self.noteCheck();
        self.svc.publish();
        // A scan that ended before the fetcher was set has woken no one.
        if (wake) |w| if (self.scans_moved.load(.acquire)) w(user);
    }

    /// One piece of a response. No lock: see Service.respondChunk.
    pub fn respondChunk(self: *Handle, req_id: u64, bytes: []const u8, status: c_int, done: bool) void {
        self.svc.respondChunk(req_id, bytes, status, done);
    }

    pub fn respondMark(self: *Handle, req_id: u64, text: []const u8) void {
        self.svc.respondMark(req_id, text);
    }

    /// Adopt the responses that arrived and publish what changed.
    pub fn adopt(self: *Handle) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.svc.adopt();
        self.tellCancelled();
        self.stepLeft();
        self.settleUnfinished();
        if (self.scans_moved.load(.acquire)) self.look_due = true;
        self.stepPrepare();
        self.settleCheck();
        self.stepLook();
        if (self.svc.changed) self.svc.publish();
    }

    /// Adopt, then report whether the published state changed since the
    /// last call.
    pub fn changed(self: *Handle) bool {
        self.adopt();
        return self.svc.takeChanged();
    }

    /// The last published state. No lock beyond the snapshot's own.
    pub fn poll(self: *Handle) State {
        return self.svc.published();
    }

    /// The last published state, written to a shell's struct with its padding
    /// zeroed. A null handle writes the default state.
    pub fn read(self: ?*Handle, out: *State) void {
        owned.fill(State, out, if (self) |h| h.poll() else .{});
    }

    pub fn refresh(self: *Handle) void {
        self.mu.lock();
        defer self.mu.unlock();
        const reads = self.svc.fresh_reads;
        self.svc.refresh();
        // A person who asks looks for new editions too, so it counts as a look.
        if (!self.check_pending and self.svc.catalog_inflight and self.holdsCharts()) {
            self.check_pending = true;
            self.check_reads = reads;
            self.noteCheck();
        }
        self.svc.publish();
    }

    /// Null when no catalog is loaded.
    pub fn cost(self: *Handle, districts: []const u8) ?noaa.Cost {
        self.mu.lock();
        defer self.mu.unlock();
        if (!self.svc.haveCatalog()) return null;
        self.syncHeld();
        return self.svc.costOf(districts);
    }

    /// Read the held cells off the sets. Called with `mu` held.
    fn syncHeld(self: *Handle) void {
        const sets = self.sets orelse {
            self.held_gen = null;
            return self.svc.setHeld(&.{});
        };
        const gen = sets.generation();
        if (self.held_gen == gen) return;
        const alloc = self.svc.alloc;
        const cells = sets.heldCells(alloc, .names) catch return;
        defer chartsets.Sets.freeHeld(alloc, cells);
        const names = alloc.alloc([]const u8, cells.len) catch return;
        defer alloc.free(names);
        for (cells, names) |c, *n| n.* = c.name;
        self.svc.setHeld(names);
        // A copy that ran out of memory reads again at the next call.
        self.held_gen = if (self.svc.held.items.len == names.len) gen else null;
    }

    /// The managed sets' cells that state an edition, for the update check.
    /// Empty without sets. Free with chartsets.Sets.freeHeld.
    fn managedEditions(self: *Handle) ![]chartsets.Sets.Held {
        const sets = self.sets orelse return self.svc.alloc.alloc(chartsets.Sets.Held, 0);
        return sets.heldCells(self.svc.alloc, .editions);
    }

    /// `managedEditions`, read again only when the sets changed. Owned by
    /// the handle: valid until the next call.
    fn editionsNow(self: *Handle) ![]const chartsets.Sets.Held {
        const sets = self.sets orelse return &.{};
        const gen = sets.generation();
        if (self.editions_gen == gen) return self.editions;
        const fresh = try sets.heldCells(self.svc.alloc, .editions);
        chartsets.Sets.freeHeld(self.svc.alloc, self.editions);
        self.editions = fresh;
        self.editions_gen = gen;
        return fresh;
    }

    /// The boxes of the finest coarse band a region has. Writes at most `cap`
    /// and returns how many there are.
    pub fn regionCoverage(self: *Handle, region_id: []const u8, out: ?[*]Box, cap: usize) usize {
        self.mu.lock();
        defer self.mu.unlock();
        const cat = &(self.svc.cat orelse return 0);
        const region = noaa.regionById(region_id) orelse return 0;
        // The finest of the coarse bands this district has. Band 3 is coastal
        // and hugs the shore; band 1 is an ocean basin and blots out the
        // coastline it is meant to describe. The Great Lakes have no band 3,
        // so the choice is made per district rather than fixed.
        var band: u8 = 0;
        for ([_]u8{ 3, 2, 1 }) |b| {
            for (cat.cells) |c| {
                if (c.isIn(region.district) and c.band == b and c.box.known) {
                    band = b;
                    break;
                }
            }
            if (band != 0) break;
        }
        if (band == 0) return 0;

        var n: usize = 0;
        for (cat.cells) |c| {
            if (!c.isIn(region.district) or !c.box.known) continue;
            if (c.band != band) continue;
            if (out) |o| {
                if (n < cap) o[n] = .{
                    .west = c.box.start,
                    .south = c.box.south,
                    .east = c.box.start + c.box.width,
                    .north = c.box.north,
                };
            }
            n += 1;
        }
        return n;
    }

    pub fn download(self: *Handle, districts: []const u8, dest: []const u8, again: bool) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.dropLeft();
        const add = maskOf(districts);
        if (add != 0) self.writeRecord((self.readRecord() orelse 0) | add);
        self.syncHeld();
        self.startRun(districts, dest, again);
        self.svc.publish();
    }

    // ---- the record and the pick ------------------------------------------

    /// The store key for the record: the region ids, comma separated. Text
    /// rather than a list, because the store clears a key set to an empty
    /// list, and an empty record differs from none.
    pub const record_key = "noaa-picked";
    /// The keys the shells kept the record under before the core did. Each
    /// is a list of ids and a flag set once the list was written.
    const old_records = [_][2][]const u8{
        .{ "noaa-regions", "noaa-regions-kept" },
        .{ "noaa_regions", "noaa_regions_kept" },
    };

    /// The record, read once. An old key is copied to the new one on the
    /// first read. The first is deleted after. The second stays, because a
    /// shell that has not moved to the core's record still reads it.
    fn readRecord(self: *Handle) ?u64 {
        if (self.record_read) return self.record;
        self.record_read = true;
        const st = self.store orelse return null;
        const g = settings.group_chartsets;
        if (st.text(g, record_key)) |t| {
            self.record = maskOfIds(t);
            return self.record;
        }
        for (old_records, 0..) |k, i| {
            if (!st.has(g, k[0]) and !st.flag(g, k[1], false)) continue;
            var m: u64 = 0;
            for (st.list(g, k[0])) |id| m |= maskOfIds(id);
            self.writeRecord(m);
            if (i == 0) {
                st.remove(g, k[0]);
                st.remove(g, k[1]);
                st.flush();
            }
            return m;
        }
        return null;
    }

    fn writeRecord(self: *Handle, mask: u64) void {
        self.record = mask;
        self.record_read = true;
        const st = self.store orelse return;
        var buf: [ids_max]u8 = undefined;
        st.setText(settings.group_chartsets, record_key, idsOf(mask, &buf));
        st.flush();
    }

    /// The managed sets' charts that draw now. Free with
    /// chartsets.Sets.freeHeld.
    fn heldCharts(self: *Handle) ![]chartsets.Sets.Held {
        const sets = self.sets orelse return self.svc.alloc.alloc(chartsets.Sets.Held, 0);
        return sets.heldCells(self.svc.alloc, .charts);
    }

    /// `heldCharts`, read again only when the sets changed. Owned by the
    /// handle: valid until the next call.
    fn chartsNow(self: *Handle) ![]const chartsets.Sets.Held {
        const sets = self.sets orelse return &.{};
        const gen = sets.generation();
        if (self.charts_gen == gen) return self.charts;
        const fresh = try sets.heldCells(self.svc.alloc, .charts);
        chartsets.Sets.freeHeld(self.svc.alloc, self.charts);
        self.charts = fresh;
        self.charts_gen = gen;
        return fresh;
    }

    const Holding = struct {
        cells: u32 = 0,
        held: u32 = 0,
        held_bytes: u64 = 0,
        /// Of `held`: NOAA has a newer one, the newer one is here and does not
        /// draw yet, an older engine made it, it is newer than the list of NOAA, and
        /// nobody can compare it.
        newer: u32 = 0,
        waiting: u32 = 0,
        older_engine: u32 = 0,
        ahead: u32 = 0,
        unknown: u32 = 0,

        /// True when each chart that is here is the one of the list of NOAA.
        fn same(h: Holding) bool {
            return h.held != 0 and h.newer + h.waiting + h.older_engine + h.ahead + h.unknown == 0;
        }
    };

    /// How much of one district's water `charts` holds.
    fn holding(self: *Handle, cat: *const noaa.Catalog, district: u8, charts: []const chartsets.Sets.Held) Holding {
        const picked = self.svc.regionOf(cat, district) catch return .{};
        var h: Holding = .{};
        for (picked) |i| {
            const c = cat.cells[i];
            const at = heldIndex(charts, c.name) orelse {
                // One with no file cannot come, so a water is whole without it.
                if (c.zip_url.len != 0) h.cells += 1;
                continue;
            };
            const have = charts[at];
            h.cells += 1;
            h.held += 1;
            h.held_bytes += c.zip_bytes;
            if (have.edition == 0 or c.edition == 0) {
                h.unknown += 1;
            } else if (isNewer(c, have)) {
                h.newer += 1;
            } else if (have.stale) {
                h.waiting += 1;
            } else if (have.outdated) {
                h.older_engine += 1;
            } else if (have.edition != c.edition or have.update != c.update) h.ahead += 1;
        }
        return h;
    }

    /// The regions the picker ticks: the recorded ones the managed sets hold
    /// whole. With no record, every region held whole, so a library
    /// downloaded before the record existed opens ticked.
    fn recordedMask(self: *Handle, cat: *const noaa.Catalog, charts: []const chartsets.Sets.Held) u64 {
        const rec = self.readRecord();
        var m: u64 = 0;
        for (noaa.regions, 0..) |r, i| {
            if (rec) |x| if (x & bit(i) == 0) continue;
            const h = self.holding(cat, r.district, charts);
            if (h.cells != 0 and h.held == h.cells) m |= bit(i);
        }
        return m;
    }

    /// One region's cells and how many the managed sets hold. Null before a
    /// catalog is read, or for an id no region has.
    pub fn regionState(self: *Handle, region_id: []const u8) ?RegionInfo {
        self.mu.lock();
        defer self.mu.unlock();
        const cat = &(self.svc.cat orelse return null);
        const at = regionIndex(region_id) orelse return null;
        const district = noaa.regions[at].district;
        self.syncHeld();
        const charts = self.chartsNow() catch return null;
        const h = self.holding(cat, district, charts);
        const whole = h.cells != 0 and h.held == h.cells;
        // A list that is cut off can miss a chart of this water.
        const same = cat.whole and h.same();
        const rec = self.readRecord();
        return .{
            .cells = h.cells,
            .held = h.held,
            .bytes = self.svc.costOf(&.{district}).bytes,
            .held_bytes = h.held_bytes,
            .all_held = @intFromBool(whole),
            .recorded = @intFromBool(whole and (rec == null or rec.? & bit(at) != 0)),
            .on_its_way = @intFromBool(self.unfinishedOnDisk() & bit(at) != 0),
            .ordered = @intFromBool((rec orelse 0) & bit(at) != 0),
            .newer = h.newer,
            .waiting = h.waiting,
            .older_engine = h.older_engine,
            .ahead = h.ahead,
            .unknown = h.unknown,
            .same_at = if (same) self.svc.checked_at else 0,
        };
    }

    /// Make the managed download at `dest` hold the water in `districts`.
    ///
    /// The pick is recorded. A download fetching water no longer picked is
    /// stopped. The cells of the regions given back that no picked region
    /// covers are deleted, source and prepared. An empty pick deletes the
    /// whole download and removes its set from the list. What the pick lacks
    /// is downloaded, and all of it with `again`.
    ///
    /// Returns how many directories left the library.
    pub fn apply(self: *Handle, districts: []const u8, dest: []const u8, again: bool) u32 {
        self.mu.lock();
        defer self.mu.unlock();
        defer self.svc.publish();
        const alloc = self.svc.alloc;
        self.dropLeft();
        // A download the pick keeps goes on, and so does its record.
        defer if (self.svc.phase != .downloading) self.noteUnfinished(null);
        self.syncHeld();

        const picked = maskOf(districts);
        var prior: u64 = 0;
        if (self.svc.cat) |*cat| {
            if (self.heldCharts()) |charts| {
                defer chartsets.Sets.freeHeld(alloc, charts);
                prior = self.recordedMask(cat, charts);
            } else |_| {}
        }
        self.writeRecord(picked);

        var doomed: std.ArrayList([]const u8) = .empty;
        defer doomed.deinit(alloc);
        if (picked != 0) self.cellsToRemove(prior & ~picked, districts, &doomed);

        // The unpack thread of a stopped download may still be writing a
        // cell. Holding `unpack_work` over the renames waits for it.
        const stopped = self.svc.runReaches(districts) and (picked == 0 or !self.svc.run_update or doomed.items.len != 0);
        if (stopped) self.svc.stopRun();
        // A bake reading the cells about to go is stopped and waited for.
        if (picked == 0 or doomed.items.len != 0) self.dropPrepare(true);
        // An empty pick deletes whatever the stopped run brought.
        if (picked == 0) if (self.svc.transfers_end) |_| {
            self.svc.transfers_end = null;
            self.svc.endRun(.cancelled, "");
        };

        var moved: u32 = 0;
        if (picked == 0) {
            moved = self.removeWhole(dest, stopped);
        } else if (doomed.items.len != 0) {
            moved = self.removeCells(dest, doomed.items, stopped);
        }

        if (picked != 0 and (again or self.svc.costOf(districts).cells != 0))
            self.startRun(districts, dest, again);
        return moved;
    }

    /// The regions an apply of `districts` gives back, as a mask of
    /// noaa.regions: those recorded as held that the pick leaves out. An
    /// empty pick gives back every one recorded.
    pub fn givesBack(self: *Handle, districts: []const u8) u64 {
        self.mu.lock();
        defer self.mu.unlock();
        self.syncHeld();
        const cat = &(self.svc.cat orelse return 0);
        const charts = self.heldCharts() catch return 0;
        defer chartsets.Sets.freeHeld(self.svc.alloc, charts);
        return self.recordedMask(cat, charts) & ~maskOf(districts);
    }

    /// The cells of the regions in `gone` that no region in `keep` covers.
    /// Borrowed from the catalog.
    fn cellsToRemove(self: *Handle, gone: u64, keep: []const u8, out: *std.ArrayList([]const u8)) void {
        if (gone == 0) return;
        const alloc = self.svc.alloc;
        var buf: [noaa.regions.len]u8 = undefined;
        var names: std.ArrayList([]const u8) = .empty;
        defer names.deinit(alloc);
        self.svc.cellsOf(districtsOf(gone, &buf), &names);
        var kept: std.ArrayList([]const u8) = .empty;
        defer kept.deinit(alloc);
        self.svc.cellsOf(keep, &kept);
        for (names.items) |n| {
            for (kept.items) |k| {
                if (std.mem.eql(u8, n, k)) break;
            } else out.append(alloc, n) catch return;
        }
    }

    /// True when `dest` is this service's to delete from: a managed set, or
    /// the directory it last downloaded into.
    fn owns(self: *Handle, dest: []const u8) bool {
        if (dest.len == 0) return false;
        if (std.mem.eql(u8, self.svc.dest, dest)) return true;
        const sets = self.sets orelse return false;
        return sets.isManaged(dest);
    }

    /// Where the charts prepared from `dest` are, or null. The caller frees
    /// it.
    fn preparedDir(self: *Handle, dest: []const u8) ?[]u8 {
        const sets = self.sets orelse return null;
        if (sets.prepared_root.len == 0) return null;
        return std.fs.path.join(self.svc.alloc, &.{ sets.prepared_root, bake.preparedName(dest) }) catch null;
    }

    /// Delete the download and what was prepared from it, and take its set
    /// off the list.
    fn removeWhole(self: *Handle, dest: []const u8, wait: bool) u32 {
        if (!self.owns(dest)) return 0;
        const alloc = self.svc.alloc;
        var targets: std.ArrayList([]const u8) = .empty;
        defer targets.deinit(alloc);
        const prepared = self.preparedDir(dest);
        defer if (prepared) |p| alloc.free(p);
        if (prepared) |p| if (trash.isDir(p)) targets.append(alloc, p) catch {};
        if (trash.isDir(dest)) targets.append(alloc, dest) catch {};
        const moved = self.trashAll(dest, targets.items, wait);
        if (self.sets) |sets| {
            _ = sets.remove(dest);
            sets.noteChanged();
        }
        return moved;
    }

    /// Delete these cells from the download at `dest`, both where each was
    /// unpacked and where it was prepared, and read the set again.
    fn removeCells(self: *Handle, dest: []const u8, names: []const []const u8, wait: bool) u32 {
        if (!self.owns(dest)) return 0;
        const alloc = self.svc.alloc;
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();

        // An exchange set unpacks under its own ENC_ROOT, so a cell is a
        // level down. Both levels are read.
        var parents: std.ArrayList([]const u8) = .empty;
        parents.append(a, dest) catch return 0;
        const kids = trash.childDirs(a, dest) catch &.{};
        for (kids) |k| parents.append(a, std.fs.path.join(a, &.{ dest, k }) catch continue) catch {};
        const prepared = self.preparedDir(dest);
        defer if (prepared) |p| alloc.free(p);

        var targets: std.ArrayList([]const u8) = .empty;
        for (names) |n| {
            if (prepared) |p| {
                const dir = std.fs.path.join(a, &.{ p, n }) catch continue;
                if (trash.isDir(dir)) targets.append(a, dir) catch {};
            }
            for (parents.items) |parent| {
                const dir = std.fs.path.join(a, &.{ parent, n }) catch continue;
                if (trash.isDir(dir)) targets.append(a, dir) catch {};
            }
        }
        const moved = self.trashAll(dest, targets.items, wait);
        if (moved != 0) if (self.sets) |sets| {
            _ = sets.rescan(dest);
        };
        return moved;
    }

    /// Rename each target into one new bin and delete the bin behind. The
    /// bin goes in the prepared root, or beside `dest` with none. A target
    /// that does not rename, as across volumes, is deleted where it is.
    /// Returns how many targets left the library.
    fn trashAll(self: *Handle, dest: []const u8, targets: []const []const u8, wait: bool) u32 {
        if (targets.len == 0) return 0;
        const alloc = self.svc.alloc;
        const root = blk: {
            if (self.sets) |sets| if (sets.prepared_root.len != 0) break :blk sets.prepared_root;
            break :blk std.fs.path.dirname(dest) orelse ".";
        };
        const bin: ?[]u8 = trash.makeBin(alloc, root, clock.wallMs()) catch null;
        if (wait) self.svc.unpack_work.lock();
        defer if (wait) self.svc.unpack_work.unlock();
        var moved: u32 = 0;
        var binned: u32 = 0;
        for (targets, 0..) |t, i| {
            if (bin) |b| if (trash.move(b, i, t)) {
                moved += 1;
                binned += 1;
                continue;
            };
            std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), t) catch continue;
            moved += 1;
        }
        if (bin) |b| {
            if (binned != 0) {
                self.svc.startRemover(b, binned);
            } else {
                Service.deleteNow(b);
                alloc.free(b);
            }
        }
        return moved;
    }

    /// How many of the managed sets' cells the catalog has reissued. After a
    /// restart it is the count of the cached catalog, when the last check found
    /// one: that catalog can miss a newer reissue, and never names one too many.
    pub fn outdated(self: *Handle) u32 {
        self.mu.lock();
        defer self.mu.unlock();
        return if (self.checkedCatalog()) self.reissued() else 0;
    }

    /// How many of the managed sets' cells NOAA has withdrawn, on the terms of
    /// `outdated`.
    /// A signed list names the charts that NOAA cancelled, and a downloaded copy of one
    /// draws no more. Called with `mu` held.
    fn tellCancelled(self: *Handle) void {
        if (self.svc.store == null) return;
        const cat = &(self.svc.cat orelse return);
        const hash = (self.svc.head orelse return)[48..80];
        if (self.cancelled_of) |*of| if (std.mem.eql(u8, of, hash)) return;
        self.cancelled_of = hash.*;
        if (self.sets) |sets| sets.setCancelled(cat.cancelled);
    }

    /// The bytes of the files that `update` loads
    pub fn updateSize(self: *Handle) u64 {
        self.mu.lock();
        defer self.mu.unlock();
        if (!self.checkedCatalog()) return 0;
        const cat = &(self.svc.cat orelse return 0);
        const held = self.editionsNow() catch return 0;
        var n: u64 = 0;
        for (cat.cells) |c| {
            const i = heldIndex(held, c.name) orelse continue;
            if (isNewer(c, held[i])) n += c.zip_bytes;
        }
        const more = self.added(cat) catch return n;
        defer self.svc.alloc.free(more);
        for (more) |i| n += cat.cells[i].zip_bytes;
        return n;
    }

    /// The charts of the ordered waters that the store has and this device does not, as
    /// indexes into `cat`. None while work runs or a folder is read, as they can still come.
    /// Owned by the caller. Called with `mu` held.
    fn lacking(self: *Handle, cat: *const noaa.Catalog) ![]u32 {
        const alloc = self.svc.alloc;
        const sets = self.sets orelse return &.{};
        if (self.svc.store == null or self.svc.phase == .downloading or self.svc.outcome == .running) return &.{};
        if (!sets.quiet() or self.unfinishedOnDisk() != 0) return &.{};
        var room: [noaa.regions.len]u8 = undefined;
        const districts = districtsOf(self.readRecord() orelse return &.{}, &room);
        self.syncHeld();
        const picked = try noaa.selectRegions(alloc, cat, districts);
        defer alloc.free(picked);
        var out: std.ArrayList(u32) = .empty;
        errdefer out.deinit(alloc);
        for (picked) |i| {
            const c = cat.cells[i];
            if (c.zip_url.len != 0 and !noaa.isHeld(self.svc.held.items, c.name)) try out.append(alloc, i);
        }
        return out.toOwnedSlice(alloc);
    }

    /// Of these, the ones that no run asked for. NOAA made them after the order, and they come
    /// with the updates.
    fn added(self: *Handle, cat: *const noaa.Catalog) ![]u32 {
        const all = try self.lacking(cat);
        defer self.svc.alloc.free(all);
        var n: usize = 0;
        for (all) |i| if (!self.svc.tried.contains(cat.cells[i].name)) {
            all[n] = i;
            n += 1;
        };
        return self.svc.alloc.dupe(u32, all[0..n]);
    }

    /// The names of the charts of `of`, in the order of the catalog: as many as `out` has
    /// room for. Returns how many there are. None without a store, whose list names them.
    pub fn namesOf(self: *Handle, of: NamesOf, region_id: []const u8, out: []Name) usize {
        self.mu.lock();
        defer self.mu.unlock();
        if (self.svc.store == null or !self.checkedCatalog()) return 0;
        const cat = &(self.svc.cat orelse return 0);
        var n: usize = 0;
        switch (of) {
            .behind => {
                const held = self.editionsNow() catch return 0;
                for (cat.cells) |c| {
                    if (!c.newer) continue;
                    const i = heldIndex(held, c.name) orelse continue;
                    if (!isNewer(c, held[i])) Name.put(out, &n, c.name);
                }
            },
            .absent => {
                const region = noaa.regionById(region_id) orelse return 0;
                self.syncHeld();
                for (self.svc.regionOf(cat, region.district) catch return 0) |i| {
                    const c = cat.cells[i];
                    if (c.zip_url.len == 0 and !noaa.isHeld(self.svc.held.items, c.name)) Name.put(out, &n, c.name);
                }
            },
            .cancelled => {
                const held = self.editionsNow() catch return 0;
                for (cat.cancelled) |name| if (heldIndex(held, name) != null) Name.put(out, &n, name);
            },
            .unloaded => {
                const picked = self.lacking(cat) catch return 0;
                defer self.svc.alloc.free(picked);
                for (picked) |i| if (self.svc.tried.contains(cat.cells[i].name)) Name.put(out, &n, cat.cells[i].name);
            },
        }
        return n;
    }

    /// Where the chart at `path` came from, a path of the list that the sets compose. Null
    /// when it is not on that list.
    pub fn origin(self: *Handle, path: []const u8) ?Origin {
        self.mu.lock();
        defer self.mu.unlock();
        const alloc = self.svc.alloc;
        const d = ((self.sets orelse return null).drawn(alloc, path) catch return null) orelse return null;
        defer d.free(alloc);
        var o: Origin = .{ .edition = d.edition, .update = d.update, .managed = @intFromBool(d.managed) };
        Origin.put(&o.name, d.name);
        // It can read the kept list, so it comes first.
        const asked = self.checkedCatalog();
        if (self.svc.cat) |*cat| for (cat.cells) |c| {
            if (!std.mem.eql(u8, c.name, d.name)) continue;
            Origin.put(&o.title, c.title);
            o.scale = c.scale;
            // A chart that states no edition cannot be compared.
            if (d.edition == 0) break;
            if (c.edition == d.edition and c.update == d.update) Origin.put(&o.issued, c.issued);
            if (asked) {
                const later = c.edition > d.edition or (c.edition == d.edition and c.update > d.update);
                o.newer = if (later) .here else if (c.newer) .behind else .none;
            }
            break;
        };
        if (d.managed and d.source.len > 0) {
            const io = std.Io.Threaded.global_single_threaded.io();
            if (std.Io.Dir.cwd().statFile(io, d.source, .{})) |s| o.loaded_at = @intCast(@divFloor(s.mtime.nanoseconds, std.time.ns_per_s)) else |_| {}
        }
        const store = self.svc.store orelse return o;
        if (!d.managed or d.source.len == 0) return o;
        const proof = encunpack.Origin.read(d.source) orelse return o;
        // A build with a key for tests leaves its charts to the next build.
        if (!std.mem.eql(u8, &proof.root, &store.root)) return o;
        if (proof.edition.edition != d.edition or proof.edition.update != d.update) return o;
        o.checked = 1;
        o.checked_at = proof.at;
        o.loaded_at = proof.at;
        o.hash = proof.hash;
        return o;
    }

    pub fn withdrawn(self: *Handle) u32 {
        self.mu.lock();
        defer self.mu.unlock();
        return if (self.checkedCatalog()) self.unlisted() else 0;
    }

    /// True when a check found something in the catalog that is here, now or
    /// in the process before. Called with `mu` held.
    fn checkedCatalog(self: *Handle) bool {
        if (self.svc.fresh_reads != 0) return true;
        // A signed list says when it was made, so the page can count by an old one.
        if (self.svc.store != null) {
            if (!self.cache_read) self.svc.loadCachedCatalog();
            self.cache_read = true;
            self.tellCancelled();
            return self.svc.cat != null;
        }
        const st = self.store orelse return false;
        if (st.number(settings.group_chartsets, found_key, 0) == 0) return false;
        if (!self.cache_read) self.svc.loadCachedCatalog();
        self.cache_read = true;
        return true;
    }

    /// `withdrawn` with `mu` held and the catalog there.
    fn unlisted(self: *Handle) u32 {
        const cat = &(self.svc.cat orelse return 0);
        const held = self.editionsNow() catch return 0;
        return noaa.withdrawn(cat, held, self.least_listed);
    }

    /// `outdated` with `mu` held and the catalog there.
    fn reissued(self: *Handle) u32 {
        const cat = &(self.svc.cat orelse return 0);
        const held = self.editionsNow() catch return 0;
        // Both lists are keyed by name. The catalog is walked once, and each
        // name is looked up in the sorted list the sets returned.
        var n: u32 = 0;
        for (cat.cells) |c| {
            const i = heldIndex(held, c.name) orelse continue;
            if (isNewer(c, held[i])) n += 1;
        }
        const more = self.added(cat) catch return n;
        defer self.svc.alloc.free(more);
        n += @intCast(more.len);
        return n;
    }

    /// Download the reissues of the managed sets' cells into `dest`.
    pub fn update(self: *Handle, dest: []const u8) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.dropLeft();
        self.startUpdate(dest);
        self.svc.publish();
    }

    fn startUpdate(self: *Handle, dest: []const u8) void {
        const alloc = self.svc.alloc;
        const held = self.managedEditions() catch return;
        defer chartsets.Sets.freeHeld(alloc, held);
        const list = alloc.alloc(noaa.Installed, held.len) catch return;
        defer alloc.free(list);
        for (held, list) |h, *o| o.* = .{ .name = h.name, .edition = h.edition, .update = h.update };
        self.svc.prepares = self.canPrepare();
        const before = self.svc.run;
        const more: []const u32 = if (self.svc.cat) |*cat| self.added(cat) catch &.{} else &.{};
        defer alloc.free(more);
        self.svc.startUpdateAnd(list, more, dest);
        self.replacedPrepare(before);
        if (self.svc.phase == .downloading) self.noteUnfinished(0);
    }

    pub const looks_key = "noaa-looks";

    /// Did a person say that the charts of a view load by themselves? It is kept,
    /// and off as long as nobody said it.
    pub fn looks(self: *Handle) bool {
        const st = self.store orelse return self.looks_mem;
        return std.mem.eql(u8, st.text(settings.group_chartsets, looks_key) orelse return false, "on");
    }

    pub fn setLooks(self: *Handle, on: bool) void {
        {
            self.mu.lock();
            defer self.mu.unlock();
            self.looks_mem = on;
            if (self.store) |st| st.setText(settings.group_chartsets, looks_key, if (on) "on" else "off");
        }
        if (!on) self.lookOff();
    }

    pub const cadence_key = "noaa-update-check";
    pub const checked_key = "noaa-update-checked";
    /// How many charts the last check found, new and withdrawn. The next process counts again only
    /// when it is not 0, as the count reads the whole cached catalog.
    pub const found_key = "noaa-update-found";
    const day_s: i64 = 24 * 60 * 60;

    /// How often the update check runs: the store's "noaa-update-check",
    /// daily when unset.
    pub fn cadence(self: *Handle) Cadence {
        const st = self.store orelse return self.cadence_mem;
        const v = st.text(settings.group_chartsets, cadence_key) orelse return .daily;
        if (std.mem.eql(u8, v, "never")) return .never;
        if (std.mem.eql(u8, v, "startup")) return .startup;
        return .daily;
    }

    pub fn setCadence(self: *Handle, c: Cadence) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.cadence_mem = c;
        const st = self.store orelse return;
        st.setText(settings.group_chartsets, cadence_key, @tagName(c));
    }

    /// Start an update check when the cadence calls for one, and return true
    /// while one is running or has just been recorded. The count is
    /// outdated once the catalog read ends.
    ///
    /// A check needs a catalog read from the network. One read within the
    /// day is used as it is, and otherwise a read starts here. The check is
    /// recorded only when that read succeeds, so a failed read leaves it due.
    /// With no managed cell that states an edition there is no check to make,
    /// and no request goes out.
    pub fn updateDue(self: *Handle, now_s: i64) bool {
        self.mu.lock();
        defer self.mu.unlock();
        defer {
            self.noteCheck();
            self.svc.publish();
        }
        const c = self.cadence();
        if (c == .never) return false;
        const startup = c == .startup;

        if (!self.holdsCharts()) return false;

        if (self.check_pending) return true;
        const due = if (startup) !self.checked_run else now_s - self.lastCheck() >= day_s;
        if (!due) return false;

        if (self.svc.fresh_reads != 0 and !self.svc.catalog_inflight and
            (startup or now_s - self.svc.checked_at < day_s))
        {
            self.recordCheck(self.svc.checked_at);
            return true;
        }
        self.check_pending = true;
        self.check_reads = self.svc.fresh_reads;
        self.svc.refresh();
        self.settleCheck();
        return true;
    }

    /// Whether this service has charts here that can have a new edition. Called
    /// with `mu` held.
    fn holdsCharts(self: *Handle) bool {
        const held = self.managedEditions() catch return false;
        defer chartsets.Sets.freeHeld(self.svc.alloc, held);
        return held.len != 0;
    }

    /// Copy the check's state where the snapshot reads it. Called with `mu`
    /// held.
    fn noteCheck(self: *Handle) void {
        self.svc.check = .{ .checking = self.check_pending, .checked_at = self.lastCheck() };
    }

    /// End a pending check once its catalog read has ended, and record it
    /// when the read succeeded. Called with `mu` held.
    fn settleCheck(self: *Handle) void {
        if (!self.check_pending or self.svc.catalog_inflight) return;
        self.check_pending = false;
        if (self.svc.fresh_reads != self.check_reads) self.recordCheck(self.svc.checked_at);
        self.noteCheck();
        self.svc.changed = true;
    }

    fn lastCheck(self: *Handle) i64 {
        const st = self.store orelse return self.last_check;
        const v = st.number(settings.group_chartsets, checked_key, 0);
        if (!std.math.isFinite(v)) return 0;
        return std.math.lossyCast(i64, v);
    }

    fn recordCheck(self: *Handle, at: i64) void {
        self.checked_run = true;
        self.last_check = at;
        const st = self.store orelse return;
        st.setNumber(settings.group_chartsets, checked_key, @floatFromInt(at));
        st.setNumber(settings.group_chartsets, found_key, @floatFromInt(self.reissued() + self.unlisted()));
    }

    /// Stop the download and the prepare. What arrived before a stop in the
    /// transfer is still prepared. A stop in the prepare is recorded on the
    /// set, so it does not resume on its own.
    pub fn cancel(self: *Handle) void {
        self.mu.lock();
        defer self.mu.unlock();
        const ended = self.svc.phase != .downloading and self.svc.transfers_end != null;
        self.look_stopped = true;
        self.dropLeft();
        self.svc.cancelAll();
        self.noteUnfinished(null);
        switch (self.prep.stage) {
            .none => if (ended) {
                self.svc.transfers_end = .cancelled;
                self.stop_next = true;
            },
            .scan_in => self.prep.stopped = true,
            .baking => {
                self.prep.stopped = true;
                if (self.baker) |b| if (self.prep.job) |j| b.cancel(j);
            },
            // The bake has ended. Its charts are read back as they are.
            .scan_out => {},
        }
        self.svc.publish();
    }

    // ---- charts that load by themselves -----------------------------------

    /// Get the charts that `view` needs into `dest`, and go on until all are
    /// here. A new view takes the place of the last one. A download that a person
    /// ordered goes first.
    ///
    /// With an empty `dest` nothing loads by itself, and nothing asks the network:
    /// lookMissing says what the view lacks, by the list that is on this device.
    /// Without a call, and after lookOff, it says nothing.
    pub fn look(self: *Handle, view: noaa.View, dest: []const u8) void {
        self.mu.lock();
        defer self.mu.unlock();
        const own = self.svc.alloc.dupe(u8, dest) catch return;
        if (dest.len == 0) self.endLook();
        if (self.look_at) |l| self.svc.alloc.free(l.dest);
        self.look_at = .{ .view = view, .dest = own };
        self.look_stopped = false;
        self.look_due = true;
        self.stepLook();
        self.svc.publish();
    }

    /// Get nothing by itself any more. What arrived is still prepared.
    pub fn lookOff(self: *Handle) void {
        self.mu.lock();
        defer self.mu.unlock();
        self.endLook();
        self.svc.publish();
    }

    fn endLook(self: *Handle) void {
        self.dropLook();
        if (self.svc.run_look and self.svc.phase == .downloading) self.svc.cancelAll();
    }

    /// The charts that the view lacks. Writes at most out.len and returns how many
    /// there are.
    pub fn lookMissing(self: *Handle, out: []Missing) usize {
        self.mu.lock();
        defer self.mu.unlock();
        const n = @min(out.len, self.look_lacks.items.len);
        @memcpy(out[0..n], self.look_lacks.items[0..n]);
        return self.look_lacks.items.len;
    }

    fn dropLook(self: *Handle) void {
        if (self.look_at) |l| self.svc.alloc.free(l.dest);
        self.look_at = null;
        self.look_run = null;
        self.look_reads = null;
        self.look_faults = 0;
        self.look_again_at = 0;
        self.look_lacks.clearRetainingCapacity();
        self.look_seen = 0;
        self.svc.look = .{};
        self.svc.changed = true;
    }

    /// Move the look on. Called with `mu` held, after everything else of adopt.
    fn stepLook(self: *Handle) void {
        const at = self.look_at orelse return;
        const svc = &self.svc;
        const now = clock.ticksMs();
        self.readLookEnd(now);
        if (svc.look.again_at != 0 and now >= self.look_again_at) self.look_due = true;
        if (svc.fresh_reads != self.look_catalog) self.look_due = true;
        self.look_catalog = svc.fresh_reads;
        if (!self.look_due) return;
        // With a scan out, the sets do not say yet what is here, and the look
        // would load it again. The end of the scan comes back to this.
        if (self.sets) |s| if (!s.quiet()) return;
        if (at.dest.len == 0) {
            self.look_due = false;
            svc.loadCachedCatalog();
            if (svc.cat != null) svc.alloc.free(self.lookPicks(at.view) catch return);
            return self.noteLook(now);
        }
        if (svc.cat == null and !self.lookCatalog(now)) return self.noteLook(now);
        self.look_due = false;
        // The old list serves until a new one is here.
        const wall = @divFloor(clock.wallMs(), 1000);
        if (svc.checked_at != 0 and wall - svc.checked_at >= day_s and now >= self.look_list_at and !svc.catalog_inflight) {
            self.look_list_at = now + 60 * 60 * 1000;
            svc.refresh();
        }

        var picks = self.lookPicks(at.view) catch return;
        defer svc.alloc.free(picks);
        if (self.prep.stage == .none and svc.cameInVain(picks)) {
            const less = self.lookPicks(at.view) catch return;
            svc.alloc.free(picks);
            picks = less;
        }
        defer self.noteLook(now);
        if (svc.phase == .downloading) {
            if (svc.run_look and !self.look_stopped) {
                svc.planLook(picks);
                svc.pump();
            }
            return;
        }
        if (picks.len == 0 or now < self.look_again_at or self.look_stopped) return;
        // Each of these ends in an adopt, and the look goes on there.
        if (svc.catalog_inflight or svc.transfers_end != null or self.prep.stage != .none or
            self.left != null or self.retired.items.len != 0)
        {
            self.look_due = true;
            return;
        }
        // What loads by itself never takes the last room of a device. A person who
        // orders charts decides that alone.
        if (self.room(at.dest)) |room| if (room < svc.lookNeeds(picks)) return self.lookFault(.full, now);
        svc.prepares = self.canPrepare();
        const before = svc.run;
        svc.startLook(picks, at.dest);
        if (svc.run != before) self.look_run = svc.run;
        self.replacedPrepare(before);
        self.readLookEnd(now);
    }

    /// Read a catalog for the look: the one on this device, or a new one.
    fn lookCatalog(self: *Handle, now: i64) bool {
        const svc = &self.svc;
        svc.loadCachedCatalog();
        if (svc.cat != null) return true;
        if (svc.catalog_inflight) return false;
        if (self.look_reads != null) {
            self.look_reads = null;
            self.lookFault(.network, now);
        }
        if (now < self.look_again_at) return false;
        svc.refresh();
        if (svc.catalog_inflight) self.look_reads = svc.fresh_reads else self.lookFault(.network, now);
        return false;
    }

    /// Wait before the next try: 30 seconds, and two times as long after each
    /// fault, up to an hour.
    fn lookFault(self: *Handle, why: Looking, now: i64) void {
        self.look_faults = @min(self.look_faults + 1, 8);
        const wait: i64 = @min(@as(i64, 15_000) << self.look_faults, 60 * 60 * 1000);
        self.look_again_at = now + wait;
        self.svc.look.looking = why;
        self.svc.changed = true;
    }

    /// Read how the last run of the look ended, one time.
    fn readLookEnd(self: *Handle, now: i64) void {
        const run = self.look_run orelse return;
        const svc = &self.svc;
        if (svc.run == run and svc.phase == .downloading) return;
        self.look_run = null;
        self.look_due = true;
        // A person ordered another download, and it took the place of this one.
        if (svc.run != run) return;
        if (svc.fault != .off) return self.lookFault(svc.fault, now);
        self.look_faults = 0;
        self.look_again_at = 0;
    }

    /// What to get for `view`: the charts that it lacks, then new editions of
    /// charts that are here, the ones of the view first, then the overview of the
    /// other waters. Fills look_lacks on the way. Called with `mu` held.
    fn lookPicks(self: *Handle, view: noaa.View) ![]Service.Pick {
        const alloc = self.svc.alloc;
        const svc = &self.svc;
        const cat = &svc.cat.?;
        self.syncHeld();
        // A chart that came with this run is on the disk and does not draw before
        // it is prepared.
        var draws: std.ArrayList([]const u8) = .empty;
        defer draws.deinit(alloc);
        const fresh = svc.run_look and svc.outcome == .running;
        held: for (svc.held.items) |h| {
            if (fresh) for (svc.plan.items) |j| if (!j.renews and std.mem.eql(u8, j.name, h)) continue :held;
            try draws.append(alloc, h);
        }

        var out: std.ArrayList(Service.Pick) = .empty;
        errdefer out.deinit(alloc);
        const want = try noaa.wanted(alloc, cat, view, draws.items);
        defer alloc.free(want.charts);
        self.look_lacks.clearRetainingCapacity();
        self.look_seen = @intCast(want.seen);
        for (want.charts[0..want.seen]) |i| {
            const c = &cat.cells[i];
            const absent = svc.isAbsent(c.name);
            for (c.boxes()) |b| {
                if (!b.overlaps(view.box)) continue;
                const west = @mod(b.start + 180, 360) - 180;
                try self.look_lacks.append(alloc, .{
                    .box = .{ .west = west, .south = b.south, .east = west + b.width, .north = b.north },
                    .scale = c.scale,
                    .on_its_way = @intFromBool(!absent),
                });
            }
            if (!absent and !noaa.isHeld(svc.held.items, c.name)) try out.append(alloc, .{ .cell = i });
        }
        const old = try self.managedEditions();
        defer chartsets.Sets.freeHeld(alloc, old);
        // A boat sails on the ones of the view, and most of all on the one in the
        // middle.
        const first = out.items.len;
        var near = first;
        for (cat.cells, 0..) |*c, i| {
            if (c.zip_url.len == 0) continue;
            const h = old[heldIndex(old, c.name) orelse continue];
            const newer = c.edition > h.edition or (c.edition == h.edition and c.update > h.update);
            if (!newer or svc.isAbsent(c.name)) continue;
            const pick: Service.Pick = .{ .cell = @intCast(i), .renews = true };
            if (!c.touches(view.box)) {
                try out.append(alloc, pick);
                continue;
            }
            try out.insert(alloc, near, pick);
            near += 1;
        }
        std.mem.sort(Service.Pick, out.items[first..near], .{ cat, view }, struct {
            fn before(x: struct { *const noaa.Catalog, noaa.View }, a: Service.Pick, b: Service.Pick) bool {
                return x[1].away(x[0].cells[a.cell].box) < x[1].away(x[0].cells[b.cell].box);
            }
        }.before);
        // The charts of the world take the longest to prepare, so the view has a
        // run of its own, and nobody waits for them.
        if (near > 0) out.shrinkRetainingCapacity(near) else for (want.charts[want.seen..]) |i| {
            const name = cat.cells[i].name;
            if (!svc.isAbsent(name) and !noaa.isHeld(svc.held.items, name)) try out.append(alloc, .{ .cell = i });
        }
        return out.toOwnedSlice(alloc);
    }

    /// Say in the snapshot what the look does.
    fn noteLook(self: *Handle, now: i64) void {
        const svc = &self.svc;
        const waits = now < self.look_again_at;
        const works = svc.phase == .downloading or svc.outcome == .running or svc.catalog_inflight or self.prep.stage != .none or (self.look_due and !self.look_stopped);
        const only_says = if (self.look_at) |l| l.dest.len == 0 else true;
        const looking: Looking = if (only_says) .off else if (waits) svc.look.looking else if (works) .getting else if (self.look_stopped) .stopped else .done;
        for (self.look_lacks.items) |*l| l.on_its_way &= @intFromBool(looking == .getting);
        const new: LookView = .{ .looking = looking, .missing = self.look_seen, .again_at = if (waits) self.look_again_at else 0 };
        if (std.meta.eql(new, svc.look)) return;
        svc.look = new;
        svc.changed = true;
    }

    // ---- the prepare ------------------------------------------------------

    fn canPrepare(self: *Handle) bool {
        const sets = self.sets orelse return false;
        return self.baker != null and sets.prepared_root.len != 0;
    }

    /// Start a download, and stop the prepare it replaces.
    fn startRun(self: *Handle, districts: []const u8, dest: []const u8, again: bool) void {
        self.svc.prepares = self.canPrepare();
        const before = self.svc.run;
        self.svc.start(districts, dest, again);
        self.replacedPrepare(before);
        if (self.svc.phase == .downloading) self.noteUnfinished(maskOf(districts));
    }

    // ---- a download an earlier process left --------------------------------

    /// The store key for the download that runs: the region ids, comma
    /// separated, or `unfinished_update`. It is there from the first request
    /// until what arrived is in a set on the list, so a process that finds it
    /// ended in between.
    pub const unfinished_key = "noaa-unfinished";
    const unfinished_update = "update";

    /// Go on with the download into `dest` that an earlier process did not
    /// finish. Does nothing when there is none.
    ///
    /// What arrived is put on the list and prepared, and only the cells that
    /// are not there are fetched, once a catalog and a scan of `dest` are in.
    /// A district's bundle that was cut off starts from its beginning.
    /// lookout_noaa_cancel ends it.
    pub fn @"resume"(self: *Handle, dest: []const u8) void {
        self.mu.lock();
        defer self.mu.unlock();
        defer self.svc.publish();
        if (self.svc.phase == .downloading or self.left != null or dest.len == 0) return;
        const st = self.store orelse return;
        const sets = self.sets orelse return;
        const text = st.text(settings.group_chartsets, unfinished_key) orelse return;
        const mask = maskOfIds(text);
        if (mask == 0 and !std.mem.eql(u8, text, unfinished_update)) return self.noteUnfinished(null);

        const path = self.svc.alloc.dupe(u8, dest) catch return;
        encunpack.clearLeftovers(self.svc.alloc, path);
        encunpack.makeDir(path) catch {};
        // A set the last process already listed is scanned as this one
        // starts, and may have been read by now.
        const count = sets.scanCount();
        const after: u64 = if (sets.add(path)) count else 0;
        _ = sets.setManaged(path, true);
        self.unfinished = mask;
        self.left = .{ .mask = mask, .path = path, .after = after };
        self.svc.loadCachedCatalog();
        if (self.svc.cat == null) self.svc.refresh();
        self.stepLeft();
    }

    /// Start the download resume found, once what it needs is in.
    fn stepLeft(self: *Handle) void {
        const left = self.left orelse return;
        const sets = self.sets orelse return;
        switch (sets.scannedSince(left.path, left.after)) {
            .waiting => return,
            // The mariner took the set off the list.
            .gone => {
                self.dropLeft();
                return self.noteUnfinished(null);
            },
            .read => {},
        }
        if (self.svc.cat == null or self.svc.get == null) return;
        self.left = null;
        defer self.svc.alloc.free(left.path);
        self.syncHeld();
        if (left.mask == 0) return self.startUpdate(left.path);
        var buf: [noaa.regions.len]u8 = undefined;
        const districts = districtsOf(left.mask, &buf);
        // All of it is there, and only the preparing was cut off.
        if (self.svc.costOf(districts).cells != 0) self.startRun(districts, left.path, false);
    }

    fn dropLeft(self: *Handle) void {
        const left = self.left orelse return;
        self.svc.alloc.free(left.path);
        self.left = null;
    }

    /// The regions of the record: the ones a download fetches now or at the
    /// next start. None for an update.
    fn unfinishedOnDisk(self: *Handle) u64 {
        const st = self.store orelse return 0;
        return maskOfIds(st.text(settings.group_chartsets, unfinished_key) orelse return 0);
    }

    /// Write which download runs, or that none does. At once: this is for a
    /// process that ends with no warning.
    fn noteUnfinished(self: *Handle, mask: ?u64) void {
        self.unfinished = mask;
        const st = self.store orelse return;
        const g = settings.group_chartsets;
        if (mask) |m| {
            var buf: [ids_max]u8 = undefined;
            st.setText(g, unfinished_key, if (m == 0) unfinished_update else idsOf(m, &buf));
        } else {
            if (!st.has(g, unfinished_key)) return;
            st.remove(g, unfinished_key);
        }
        st.flush();
    }

    /// Take the record away once the transfers have ended and the set that
    /// holds them is on the list. A set on the list finishes its prepare by
    /// itself at the next start. With charts the connection lost the record
    /// stays, and the next start asks for them again.
    fn settleUnfinished(self: *Handle) void {
        if (self.unfinished == null or self.left != null) return;
        if (self.svc.phase == .downloading) return;
        if (self.svc.transfers_end != null and self.prep.stage == .none) return;
        if (self.svc.unreached) {
            self.unfinished = null;
        } else self.noteUnfinished(null);
        // A run that brought nothing stopped the prepare of what was there.
        self.scans_moved.store(true, .release);
    }

    /// A new download writes into the set a prepare may be reading. The
    /// prepare stops, and the new run's prepare covers its files.
    fn replacedPrepare(self: *Handle, before: u32) void {
        if (self.svc.run == before or self.svc.phase != .downloading) return;
        self.stop_next = false;
        self.dropPrepare(false);
    }

    /// End the prepare where it is, with no record on the set. A run
    /// waiting on it ends cancelled. `wait` joins its bake, and otherwise
    /// adopt frees the bake once it stops.
    fn dropPrepare(self: *Handle, wait: bool) void {
        if (self.prep.stage == .none) return;
        if (self.prep.job) |j| if (self.baker) |b| {
            b.cancel(j);
            if (wait) b.free(j) else self.retired.append(self.svc.alloc, j) catch b.free(j);
        };
        self.prep.job = null;
        if (self.prep.for_run and self.svc.run == self.prep.run and self.svc.outcome == .running) {
            self.svc.transfers_end = null;
            self.svc.endRun(.cancelled, "");
        }
        self.clearPrepare();
    }

    fn clearPrepare(self: *Handle) void {
        const alloc = self.svc.alloc;
        if (self.prep.path.len != 0) alloc.free(self.prep.path);
        if (self.prep.bands.len != 0) alloc.free(self.prep.bands);
        self.prep = .{};
        // The counts stay for a shell to read the end from, until the next
        // run or prepare starts.
        self.svc.prep.preparing = false;
        self.svc.changed = true;
    }

    /// Free the stopped bakes that have ended.
    fn reapBakes(self: *Handle) void {
        const b = self.baker orelse return;
        var i: usize = 0;
        while (i < self.retired.items.len) {
            const j = self.retired.items[i];
            if (b.poll(j).running) {
                i += 1;
                continue;
            }
            _ = self.retired.swapRemove(i);
            b.free(j);
        }
    }

    /// Move the prepare on. Called from adopt with `mu` held.
    fn stepPrepare(self: *Handle) void {
        self.reapBakes();
        const moved = self.scans_moved.swap(false, .acq_rel);
        switch (self.prep.stage) {
            .none => {
                if (self.svc.phase == .downloading) return;
                if (self.svc.transfers_end != null) return self.beginPrepare(self.svc.dest, true);
                if (!moved or !self.canPrepare()) return;
                const path = self.sets.?.resumePath() orelse return;
                self.beginPrepare(path, false);
            },
            .scan_in => self.awaitScanIn(),
            .baking => self.pollBake(),
            .scan_out => self.awaitScanOut(),
        }
    }

    /// Put the set on the list as the service's and wait for a scan of it.
    /// A run's set is read again, because the scan before the download does
    /// not list what arrived. A resumed set's last scan lists its files.
    fn beginPrepare(self: *Handle, path: []const u8, for_run: bool) void {
        const sets = self.sets orelse return;
        const own = self.svc.alloc.dupe(u8, path) catch {
            if (for_run) self.endWaitingRun(.failed, "out of memory");
            return;
        };
        var after: u64 = 0;
        if (for_run) {
            after = sets.scanCount();
            if (!sets.add(own)) _ = sets.rescan(own);
            _ = sets.setManaged(own, true);
        }
        self.prep = .{
            .stage = .scan_in,
            .path = own,
            .after = after,
            .for_run = for_run,
            .run = self.svc.run,
            .stopped = for_run and self.stop_next,
        };
        self.stop_next = false;
        self.svc.prep = .{ .preparing = true };
        self.svc.changed = true;
        self.awaitScanIn();
    }

    /// End a run whose prepare did not start.
    fn endWaitingRun(self: *Handle, outcome: Outcome, why: []const u8) void {
        self.svc.transfers_end = null;
        self.svc.endRun(outcome, why);
    }

    fn awaitScanIn(self: *Handle) void {
        const sets = self.sets orelse return self.finishPrepare();
        switch (sets.scannedSince(self.prep.path, self.prep.after)) {
            .waiting => return,
            .gone => {
                self.prep.stopped = true;
                return self.finishPrepare();
            },
            .read => {},
        }
        if (self.prep.stopped) {
            sets.noteCancel(self.prep.path);
            return self.finishPrepare();
        }
        // A bake stopped for a new download may still be writing. Its end
        // wakes the shell, and the next adopt continues from here.
        if (self.retired.items.len != 0) return;
        self.startBake(sets);
    }

    /// Bake what the set lists to prepare into its prepared directory, in
    /// the order and the layout src/shell/bake.zig sets.
    fn startBake(self: *Handle, sets: *chartsets.Sets) void {
        const alloc = self.svc.alloc;
        const b = self.baker orelse return self.finishPrepare();
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();

        // The list is borrowed until the next call that changes it, so it is
        // copied before anything else runs.
        const files = sets.toPrepare(self.prep.path);
        const items = a.alloc(bake.Item, files.len) catch return self.failPrepare("out of memory");
        for (files, items) |f, *it| {
            it.* = .{
                .path = a.dupe(u8, std.mem.span(f.path)) catch return self.failPrepare("out of memory"),
                .name = a.dupe(u8, std.mem.span(f.name)) catch return self.failPrepare("out of memory"),
                .band = @intCast(@max(0, @min(255, f.band))),
                .work = switch (f.kind) {
                    .source => .cell,
                    .raster_source => .sheet,
                    else => .lift,
                },
            };
        }
        if (items.len == 0) return self.finishPrepare();
        bake.order(items);

        const out_dir = std.fs.path.join(a, &.{ sets.prepared_root, bake.preparedName(self.prep.path) }) catch
            return self.failPrepare("out of memory");
        const ins = alloc.alloc([:0]u8, items.len) catch return self.failPrepare("out of memory");
        const outs = alloc.alloc([:0]u8, items.len) catch {
            alloc.free(ins);
            return self.failPrepare("out of memory");
        };
        var made: usize = 0;
        var counts: [3]usize = @splat(0);
        const bands = alloc.alloc(u8, items.len) catch null;
        for (items, 0..) |it, i| {
            const out = bake.outputPath(a, out_dir, self.prep.path, it) catch break;
            if (std.fs.path.dirname(out)) |d| encunpack.makeDir(d) catch {};
            ins[i] = alloc.dupeSentinel(u8, it.path, 0) catch break;
            outs[i] = alloc.dupeSentinel(u8, out, 0) catch {
                alloc.free(ins[i]);
                break;
            };
            made += 1;
            counts[@intCast(@backingInt(it.work))] += 1;
            if (bands) |x| x[i] = it.band;
        }
        const source = alloc.dupeSentinel(u8, self.prep.path, 0) catch null;
        if (made != items.len or source == null or bands == null) {
            for (ins[0..made], outs[0..made]) |x, y| {
                alloc.free(x);
                alloc.free(y);
            }
            alloc.free(ins);
            alloc.free(outs);
            if (source) |x| alloc.free(x);
            if (bands) |x| alloc.free(x);
            return self.failPrepare("out of memory");
        }
        const job = b.start(alloc, source.?, ins, outs, counts[0], counts[1], counts[2], bake.isArchive(self.prep.path), self.svc.wake, self.svc.user) orelse {
            alloc.free(bands.?);
            return self.failPrepare("could not start preparing the downloaded charts");
        };
        self.prep.job = job;
        self.prep.bands = bands.?;
        self.prep.stage = .baking;
        var view = PrepView{ .preparing = true, .to_prepare = @intCast(items.len) };
        for (items) |it| {
            if (it.band >= 1 and it.band <= 6) view.band_total[it.band - 1] += 1;
        }
        self.svc.prep = view;
        self.svc.changed = true;
    }

    /// End a prepare that could not bake, and fail the run waiting on it.
    fn failPrepare(self: *Handle, why: []const u8) void {
        self.prep.ok = false;
        copyZ(&self.prep.why, why);
        self.finishPrepare();
    }

    /// Read the bake. When it has stopped, record how it ended on the set and
    /// read the set again.
    fn pollBake(self: *Handle) void {
        const b = self.baker orelse return self.finishPrepare();
        const sets = self.sets orelse return self.finishPrepare();
        const job = self.prep.job orelse return self.finishPrepare();
        const st = b.poll(job);

        // The bake runs coarse band first, so the count fills the bands in
        // the order the files were handed over.
        var view = self.svc.prep;
        view.prepared = @min(st.done, view.to_prepare);
        view.left_s = st.left_s;
        view.band_done = @splat(0);
        for (self.prep.bands[0..view.prepared]) |band| {
            if (band >= 1 and band <= 6) view.band_done[band - 1] += 1;
        }
        // A scale that is whole goes onto the chart while the next one is made,
        // so a person sees the coast long before the last harbor is ready.
        const more = scalesDone(view) > scalesDone(self.svc.prep) and view.prepared < view.to_prepare;
        if (!std.meta.eql(view, self.svc.prep)) {
            self.svc.prep = view;
            self.svc.changed = true;
        }
        if (st.running) {
            if (more and !self.prep.stopped) _ = sets.rescan(self.prep.path);
            return;
        }

        sets.noteBake(self.prep.path, b.ins(job), st.ok and !self.prep.stopped);
        self.prep.baked = st.baked;
        self.prep.ok = st.ok;
        self.prep.why = st.why;
        b.free(job);
        self.prep.job = null;
        self.prep.after = sets.scanCount();
        self.prep.stage = .scan_out;
        _ = sets.rescan(self.prep.path);
        self.awaitScanOut();
    }

    fn scalesDone(view: PrepView) usize {
        var n: usize = 0;
        for (view.band_done, view.band_total) |done, total| n += @intFromBool(total > 0 and done == total);
        return n;
    }

    fn awaitScanOut(self: *Handle) void {
        const sets = self.sets orelse return self.finishPrepare();
        if (sets.scannedSince(self.prep.path, self.prep.after) == .waiting) return;
        self.finishPrepare();
    }

    /// End the prepare. A run waiting on it ends: cancelled when it was
    /// stopped, finished when a chart was prepared or none had to be, and
    /// empty when the bake refused every file.
    fn finishPrepare(self: *Handle) void {
        const p = &self.prep;
        if (p.for_run and self.svc.run == p.run and self.svc.outcome == .running) {
            const transfers = self.svc.transfers_end orelse .finished;
            self.svc.transfers_end = null;
            if (p.stopped or transfers == .cancelled) {
                self.svc.endRun(.cancelled, "");
            } else if (!p.ok) {
                const why = std.mem.sliceTo(&p.why, 0);
                self.svc.endRun(.failed, if (why.len != 0) why else "the downloaded charts could not be prepared");
            } else if (p.baked > 0 or self.svc.prep.to_prepare == 0) {
                self.svc.endRun(.finished, "");
            } else {
                self.svc.endRun(.empty, "none of the downloaded charts could be prepared");
            }
        }
        if (self.sets) |sets| sets.noteChanged();
        self.clearPrepare();
    }
};

fn bit(i: usize) u64 {
    return @as(u64, 1) << @intCast(i);
}

fn regionIndex(id: []const u8) ?usize {
    for (noaa.regions, 0..) |r, i| {
        if (std.mem.eql(u8, r.id, id)) return i;
    }
    return null;
}

/// The districts as a mask over noaa.regions.
fn maskOf(districts: []const u8) u64 {
    var m: u64 = 0;
    for (noaa.regions, 0..) |r, i| {
        if (std.mem.indexOfScalar(u8, districts, r.district) != null) m |= bit(i);
    }
    return m;
}

fn maskOfIds(ids: []const u8) u64 {
    var buf: [noaa.regions.len]u8 = undefined;
    return maskOf(noaa.districtsFromIds(&buf, ids));
}

const ids_max = noaa.regions.len * 8;

/// The region ids of a mask, comma separated, written into `buf`.
fn idsOf(mask: u64, buf: *[ids_max]u8) []const u8 {
    var n: usize = 0;
    for (noaa.regions, 0..) |r, i| {
        if (mask & bit(i) == 0) continue;
        if (n != 0) {
            buf[n] = ',';
            n += 1;
        }
        @memcpy(buf[n..][0..r.id.len], r.id);
        n += r.id.len;
    }
    return buf[0..n];
}

/// The districts of a mask, written into `buf`.
fn districtsOf(mask: u64, buf: *[noaa.regions.len]u8) []const u8 {
    var n: usize = 0;
    for (noaa.regions, 0..) |r, i| {
        if (mask & bit(i) == 0) continue;
        buf[n] = r.district;
        n += 1;
    }
    return buf[0..n];
}

comptime {
    // A mask holds a bit per region.
    std.debug.assert(noaa.regions.len <= 64);
}

/// True when NOAA has a later edition or update of the chart `have`.
fn isNewer(c: noaa.Cell, have: chartsets.Sets.Held) bool {
    return c.edition > have.edition or (c.edition == have.edition and c.update > have.update);
}

/// The index of `name` in `have`, sorted by name, or null.
fn heldIndex(have: []const chartsets.Sets.Held, name: []const u8) ?usize {
    var lo: usize = 0;
    var hi: usize = have.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        switch (std.mem.order(u8, have[mid].name, name)) {
            .eq => return mid,
            .lt => lo = mid + 1,
            .gt => hi = mid,
        }
    }
    return null;
}

/// Copy a slice into a fixed buffer and terminate it. A value too long for the
/// buffer is truncated.
fn copyZ(dst: []u8, src: []const u8) void {
    const n = @min(src.len, dst.len - 1);
    @memcpy(dst[0..n], src[0..n]);
    dst[n] = 0;
}

// ---- tests ----------------------------------------------------------------

const testing = std.testing;

/// A catalog of one cell, small enough to write in a test and complete enough
/// to parse.
const test_catalog =
    \\<ENC_Product_Catalog><date_valid>20250903</date_valid>
    \\<cell><name>US5MD1MC</name><lname>Chesapeake Bay Entrance</lname>
    \\<cscale>20000</cscale><edtn>27</edtn><updn>3</updn><isdt>20250801</isdt>
    \\<zipfile_location>https://charts.noaa.gov/ENCs/US5MD1MC.zip</zipfile_location>
    \\<zipfile_size>1048576</zipfile_size><coast_guard_district>5</coast_guard_district>
    \\<panel><vertex><lat>36.0</lat><long>-76.5</long></vertex>
    \\<vertex><lat>37.0</lat><long>-75.5</long></vertex></panel></cell>
    \\</ENC_Product_Catalog>
;

/// Point the cache root at a directory of this test's own.
///
/// Every test that reaches the catalog cache needs this. The root is a global
/// the host sets once. Without it a test reads whatever catalog the machine
/// running it holds, and passes or fails on that.
fn testCacheRoot(tmp: *std.testing.TmpDir) ![]u8 {
    const dir = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    cachedir.setRoot(dir);
    return dir;
}

test "a service with no fetcher reports why and stays idle" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer testing.allocator.free(root);

    var s = Service.init(testing.allocator);
    defer s.deinit();

    s.refresh();
    try testing.expectEqual(Phase.idle, s.phase);
    try testing.expect(s.catalog_err.len != 0);
    try testing.expect(!s.haveCatalog());

    // Pricing a selection with no catalog returns a zero cost.
    const c = s.costOf(&.{5});
    try testing.expectEqual(@as(u32, 0), c.cells);
}

test "a region's cells are selected once for each catalog" {
    var s = Service.init(testing.allocator);
    defer s.deinit();
    s.cat = try oneDistrict(testing.allocator, 5, 30);

    const first = try s.regionOf(&s.cat.?, 5);
    const again = try s.regionOf(&s.cat.?, 5);
    try testing.expectEqual(first.ptr, again.ptr);
    try testing.expectEqual(@as(usize, 30), first.len);
    try testing.expectEqual(@as(u32, 30), s.costOf(&.{5}).cells);

    // Another catalog selects again. The old one is freed after, so the
    // new cells cannot reuse its memory.
    var old = s.cat.?;
    s.cat = try oneDistrict(testing.allocator, 5, 10);
    old.deinit();
    try testing.expectEqual(@as(usize, 10), (try s.regionOf(&s.cat.?, 5)).len);
    try testing.expectEqual(@as(u32, 10), s.costOf(&.{5}).cells);
}

test "a download refuses to start before a catalog is read" {
    var s = Service.init(testing.allocator);
    defer s.deinit();
    s.start(&.{5}, "/tmp/lookout-noaa-test-should-not-exist", false);
    try testing.expectEqual(Phase.idle, s.phase);
    try testing.expect(s.err.len != 0);
}

test "the catalog is kept, and the next run reads it with no network" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer testing.allocator.free(root);

    {
        var s = Service.init(testing.allocator);
        defer s.deinit();
        s.cacheCatalog(test_catalog);
    }

    // A separate run with no fetcher. This is a mariner with no network. The
    // picker has to price their water and let them delete it.
    var s = Service.init(testing.allocator);
    defer s.deinit();

    try testing.expect(!s.haveCatalog());
    s.refresh();
    try testing.expect(s.haveCatalog());
    try testing.expectEqual(Phase.ready, s.phase);
    // The catalog is real, so a region prices against it.
    try testing.expect(s.costOf(&.{5}).cells > 0);
    // checked_at is the time of the network read, from the file's mtime.
    try testing.expect(s.checked_at > 0);
}

test "a catalog the cache does not hold leaves the service idle" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer testing.allocator.free(root);

    var s = Service.init(testing.allocator);
    defer s.deinit();

    s.refresh();
    try testing.expect(!s.haveCatalog());
    try testing.expectEqual(Phase.idle, s.phase);
}

test "the snapshot fits a long error into its buffer" {
    var s = Service.init(testing.allocator);
    defer s.deinit();
    const long = &@as([400]u8, @splat('x'));
    s.setErr(long);
    const snap = s.snapshot();
    try testing.expectEqual(@as(u8, 0), snap.err[255]);
    try testing.expectEqual(@as(u8, 'x'), snap.err[254]);
    // Reading the snapshot clears the change flag.
    try testing.expect(!s.changed);
}

test "two reads of the same state match byte for byte" {
    var a: State = undefined;
    var b: State = undefined;
    @memset(std.mem.asBytes(&a), 0xAA);
    @memset(std.mem.asBytes(&b), 0xAA);
    var one = Handle.init(testing.allocator);
    defer one.deinit();
    one.svc.setErr("no network");
    one.svc.publish();
    Handle.read(&one, &a);
    var two = Handle.init(testing.allocator);
    defer two.deinit();
    two.svc.setErr("no network");
    two.svc.publish();
    Handle.read(&two, &b);
    try testing.expectEqualSlices(u8, std.mem.asBytes(&a), std.mem.asBytes(&b));
    // The six bytes between date and checked_at.
    try testing.expectEqualSlices(u8, &@as([6]u8, @splat(0)), std.mem.asBytes(&a)[18..24]);
}

test "copyZ terminates a value that fits and one that does not" {
    var buf: [8]u8 = @splat(0xAA);
    copyZ(&buf, "abc");
    try testing.expectEqualStrings("abc", std.mem.sliceTo(&buf, 0));
    copyZ(&buf, "abcdefghijkl");
    try testing.expectEqualStrings("abcdefg", std.mem.sliceTo(&buf, 0));
}

/// A catalog holding `cells` charts in one district, each with a zip url.
pub fn oneDistrict(alloc: std.mem.Allocator, district: u8, cells: u32) !noaa.Catalog {
    const xml = try districtXml(alloc, district, cells, 1);
    defer alloc.free(xml);
    return noaa.parse(alloc, xml);
}

/// The catalog text oneDistrict parses, with every cell at `edition`. The
/// caller frees it.
fn districtXml(alloc: std.mem.Allocator, district: u8, cells: u32, edition: u32) ![]u8 {
    var xml: std.ArrayList(u8) = .empty;
    errdefer xml.deinit(alloc);
    try xml.appendSlice(alloc, "<ENC_Product_Catalog><date_valid>20250903</date_valid>");
    for (0..cells) |k| {
        const row = try std.fmt.allocPrint(
            alloc,
            "<cell><name>US5{d:0>2}{d:0>3}</name><lname>Cell</lname>" ++
                "<cscale>20000</cscale><edtn>{d}</edtn><updn>0</updn><isdt>20250903</isdt>" ++
                "<zipfile_location>https://charts.noaa.gov/ENCs/US5{d:0>2}{d:0>3}.zip</zipfile_location>" ++
                "<zipfile_size>1000</zipfile_size>" ++
                "<coast_guard_district>{d}</coast_guard_district>" ++
                "<panel><vertex><lat>1.00</lat><long>-70.00</long></vertex>" ++
                "<vertex><lat>1.40</lat><long>-69.60</long></vertex></panel></cell>",
            .{ district, k, edition, district, k, district },
        );
        defer alloc.free(row);
        try xml.appendSlice(alloc, row);
    }
    try xml.appendSlice(alloc, "</ENC_Product_Catalog>");
    return xml.toOwnedSlice(alloc);
}

/// A fetcher that records what it was asked for and answers nothing.
const Recorder = struct {
    ids: std.ArrayList(u64) = .empty,
    urls: std.ArrayList([]u8) = .empty,
    alloc: std.mem.Allocator,

    fn deinit(self: *Recorder) void {
        for (self.urls.items) |u| self.alloc.free(u);
        self.urls.deinit(self.alloc);
        self.ids.deinit(self.alloc);
    }

    fn get(user: ?*anyopaque, req_id: u64, url: [*:0]const u8, allow_file: c_int) callconv(.c) void {
        _ = allow_file;
        const self: *Recorder = @ptrCast(@alignCast(user orelse return));
        self.ids.append(self.alloc, req_id) catch return;
        const own = self.alloc.dupe(u8, std.mem.span(url)) catch return;
        self.urls.append(self.alloc, own) catch self.alloc.free(own);
    }
};

test "a bundle NOAA does not serve is asked for cell by cell" {
    const alloc = testing.allocator;
    const dest = "/tmp/lookout-noaa-bundle-404";
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 30);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);

    // Thirty cells is past bundle_at, so the district goes as one zip.
    s.start(&.{5}, dest, false);
    try testing.expectEqual(Phase.downloading, s.phase);
    try testing.expectEqual(@as(usize, 1), s.plan.items.len);
    try testing.expectEqual(@as(u32, 30), s.planCells());
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);
    try testing.expect(std.mem.endsWith(u8, rec.urls.items[0], "05CGD_ENCs.zip"));

    // NOAA answers 404. The download goes on with a request for each cell,
    // and the bundle stops counting toward the total.
    s.respondChunk(rec.ids.items[0], "", 404, true);
    s.adopt();
    try testing.expectEqual(@as(usize, 31), s.plan.items.len);
    try testing.expectEqual(@as(u32, 30), s.planCells());
    try testing.expectEqual(@as(u32, 0), s.failed);
    try testing.expectEqual(@as(u32, 0), s.done);
    // Four go out at once, and the rest follow as those land.
    try testing.expectEqual(@as(usize, 1 + MAX_INFLIGHT), rec.ids.items.len);
    try testing.expect(std.mem.endsWith(u8, rec.urls.items[1], ".zip"));
    try testing.expect(!std.mem.endsWith(u8, rec.urls.items[1], "CGD_ENCs.zip"));

    s.cancelAll();
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};
}

test "a bundle part way down counts the charts its bytes have brought" {
    const alloc = testing.allocator;
    const dest = "/tmp/lookout-noaa-inflight";
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 30);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);

    // One bundle standing for thirty cells of a thousand bytes each.
    try testing.expectEqual(@as(u32, 30), s.snapshot().total);
    try testing.expectEqual(@as(u32, 0), s.snapshot().done);
    // A bundle is no chart, so there is no name to say.
    try testing.expectEqual(@as(u8, 0), s.snapshot().chart[0]);

    // Half the bytes have landed and nothing has finished.
    const id = rec.ids.items[0];
    const half: [15000]u8 = @splat(0);
    s.respondChunk(id, &half, 200, false);
    const mid = s.snapshot();
    try testing.expectEqual(@as(u32, 15), mid.done);
    try testing.expectEqual(@as(u64, 15000), mid.bytes_done);

    // It never runs past the plan.
    const rest: [30000]u8 = @splat(0);
    s.respondChunk(id, &rest, 200, false);
    try testing.expectEqual(@as(u32, 30), s.snapshot().done);

    s.cancelAll();
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};
}

/// The share of the download a bar shows, in millionths.
fn testShare(s: State) u64 {
    return s.bytes_done * 1_000_000 / s.bytes_total;
}

test "a bundle that landed stays counted while it is unpacked" {
    const alloc = testing.allocator;
    const dest = "/tmp/lookout-noaa-landed";
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 30);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);

    // Two thirds of the stated bytes, which is the whole file. The unpack
    // waits, so the bundle has landed and nothing of it is stored.
    s.unpack_work.lock();
    defer s.cancelAll();
    defer s.unpack_work.unlock();
    const body: [20000]u8 = @splat(0);
    s.respondChunk(rec.ids.items[0], &body, 200, true);
    const at = s.snapshot();
    try testing.expectEqual(@as(u64, 20000), at.bytes_done);
    try testing.expectEqual(@as(u32, 20), at.done);
    // The count is the bundle's own, and no floor holds it.
    try testing.expectEqual(@as(u64, 20000), s.inFlight().bytes);
}

test "the share of a download never falls when a bundle breaks into charts" {
    const alloc = testing.allocator;
    const dest = "/tmp/lookout-noaa-one-way";
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 30);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);

    const half: [15000]u8 = @splat(0);
    s.respondChunk(rec.ids.items[0], &half, 200, false);
    var last = testShare(s.snapshot());
    try testing.expectEqual(@as(u64, 500_000), last);

    // The connection breaks, and each chart is asked for on its own. They
    // come to more than the bundle said.
    s.respondChunk(rec.ids.items[0], "", 0, true);
    s.adopt();
    s.bytes_total += 7000;
    try testing.expect(testShare(s.snapshot()) >= last);

    // The bar waits until the charts pass it, and goes on. Each chart comes
    // in two pieces.
    const filler: [1300]u8 = @splat('x');
    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US505000/US505000.000", .data = &filler }});
    defer alloc.free(zip);
    var at: usize = 1;
    var tries: usize = 0;
    while (s.phase == .downloading and tries < 5000) : (tries += 1) {
        while (at < rec.ids.items.len) : (at += 1) {
            for ([_][]const u8{ zip[0..600], zip[600..] }, 0..) |piece, k| {
                s.respondChunk(rec.ids.items[at], piece, 200, k == 1);
                const now = testShare(s.snapshot());
                try testing.expect(now >= last);
                last = now;
            }
        }
        s.adopt();
        const now = testShare(s.snapshot());
        try testing.expect(now >= last);
        last = now;
        lock.sleepMs(1);
    }
    try testing.expectEqual(Phase.ready, s.phase);
    try testing.expectEqual(@as(u32, 30), s.snapshot().done);
    try testing.expect(last > 900_000);

    // A new download starts at nothing.
    s.cancelAll();
    s.start(&.{5}, dest, false);
    try testing.expectEqual(@as(u64, 0), s.snapshot().bytes_done);

    // The charts of a view do too, after a download that came half way.
    s.respondChunk(rec.ids.items[rec.ids.items.len - 1], &half, 200, false);
    try testing.expectEqual(@as(u64, 500_000), testShare(s.snapshot()));
    s.startLook(&.{.{ .cell = 0 }}, dest);
    try testing.expect(s.snapshot().bytes_total != 0);
    try testing.expectEqual(@as(u64, 0), s.snapshot().bytes_done);
    s.cancelAll();
}

/// Read a file a test expects to exist. Owned by `alloc`.
fn testRead(alloc: std.mem.Allocator, path: []const u8) ![]u8 {
    const io = std.Io.Threaded.global_single_threaded.io();
    return std.Io.Dir.cwd().readFileAlloc(io, path, alloc, .limited(1 << 20));
}

fn testExists(path: []const u8) bool {
    const io = std.Io.Threaded.global_single_threaded.io();
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

test "a catalog read that fails states its own error, apart from the download's" {
    const alloc = testing.allocator;
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();
    s.setProvider(Recorder.get, null, null, &rec);

    s.refresh();
    s.respond(rec.ids.items[0], "", 500);
    s.adopt();
    const snap = s.snapshot();
    try testing.expectEqualStrings("could not read NOAA's chart catalog", std.mem.sliceTo(&snap.catalog_error, 0));
    try testing.expectEqual(@as(u8, 0), snap.err[0]);

    // A download refused for want of a catalog states it as the download's.
    s.start(&.{5}, "/tmp/lookout-noaa-test-should-not-exist", false);
    try testing.expect(s.err.len != 0);
    try testing.expect(s.catalog_err.len != 0);

    // The next read clears the catalog's error.
    s.refresh();
    try testing.expectEqual(@as(usize, 0), s.catalog_err.len);
}

test "a list that did not change comes one time, also after a start" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer alloc.free(root);
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    const last = struct {
        fn url(r: *const Recorder) []const u8 {
            return r.urls.items[r.urls.items.len - 1];
        }
        fn id(r: *const Recorder) u64 {
            return r.ids.items[r.ids.items.len - 1];
        }
    };
    {
        var s = Service.init(alloc);
        defer s.deinit();
        s.setProvider(Recorder.get, null, null, &rec);
        s.refresh();
        try testing.expectEqualStrings(noaa.catalog_url, last.url(&rec));
        // The mark of another answer is not the one of this list.
        s.respondMark(last.id(&rec) + 1, "other");
        s.respond(last.id(&rec), test_catalog, 200);
        s.adopt();
        s.refresh();
        try testing.expectEqualStrings(noaa.catalog_url, last.url(&rec));
        s.respondMark(last.id(&rec), "2261%22");
        s.respond(last.id(&rec), test_catalog, 200);
        s.adopt();
        s.refresh();
        try testing.expectEqualStrings(noaa.catalog_url ++ "#2261%22", last.url(&rec));
        // It did not change: the list stays, and the look counts.
        const reads = s.fresh_reads;
        s.checked_at = 5;
        s.respond(last.id(&rec), "", 304);
        s.adopt();
        try testing.expect(s.haveCatalog() and s.catalog_err.len == 0 and !s.catalog_inflight);
        try testing.expect(s.checked_at > 5);
        try testing.expectEqual(reads + 1, s.fresh_reads);
    }
    var s = Service.init(alloc);
    defer s.deinit();
    s.setProvider(Recorder.get, null, null, &rec);
    s.refresh();
    try testing.expectEqualStrings(noaa.catalog_url ++ "#2261%22", last.url(&rec));
    // A list that does not read well leaves the old one with its mark.
    s.respondMark(last.id(&rec), "bad");
    s.respond(last.id(&rec), "no list", 200);
    s.adopt();
    s.refresh();
    try testing.expectEqualStrings(noaa.catalog_url ++ "#2261%22", last.url(&rec));
    // A server with no marks, or with one that no URL can have
    s.respondMark(last.id(&rec), "a b");
    s.respond(last.id(&rec), test_catalog, 200);
    s.adopt();
    s.refresh();
    try testing.expectEqualStrings(noaa.catalog_url, last.url(&rec));
    s.respondMark(last.id(&rec), "whole");
    s.respond(last.id(&rec), test_catalog, 200);
    s.adopt();
    // The power went, and the list on the disk is shorter than the one that came.
    const path = s.catalogCachePath().?;
    defer alloc.free(path);
    try std.Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = path, .data = std.mem.trimEnd(u8, test_catalog, "\n >") });
    var after = Service.init(alloc);
    defer after.deinit();
    after.setProvider(Recorder.get, null, null, &rec);
    after.refresh();
    try testing.expect(after.haveCatalog());
    try testing.expectEqualStrings(noaa.catalog_url, last.url(&rec));
}

test "a catalog read during a download leaves the download running" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-refresh-mid";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer alloc.free(root);

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    // Ten cells, under bundle_at, so each is its own request.
    s.cat = try oneDistrict(alloc, 5, 10);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);
    try testing.expectEqual(Phase.downloading, s.phase);
    try testing.expectEqual(@as(usize, MAX_INFLIGHT), rec.ids.items.len);

    // Try Again in the picker reads the catalog mid transfer.
    s.refresh();
    try testing.expectEqual(Phase.downloading, s.phase);
    try testing.expect(s.catalog_inflight);
    const cat_id = rec.ids.items[rec.ids.items.len - 1];
    try testing.expect(std.mem.endsWith(u8, rec.urls.items[rec.urls.items.len - 1], "ENCProdCat.xml"));
    // A second refresh issues no request while the first is out.
    s.refresh();
    try testing.expectEqual(@as(usize, MAX_INFLIGHT + 1), rec.ids.items.len);

    s.respond(cat_id, test_catalog, 200);
    s.adopt();
    try testing.expect(!s.catalog_inflight);
    try testing.expectEqual(Phase.downloading, s.phase);

    // Every cell request fails. The plan issues all ten requests and ends,
    // instead of stopping after the first four.
    var answered: usize = 0;
    while (answered < rec.ids.items.len) : (answered += 1) {
        const id = rec.ids.items[answered];
        if (id == cat_id) continue;
        s.respond(id, "", 500);
        s.adopt();
    }
    try testing.expectEqual(@as(usize, 10 + 1), rec.ids.items.len);
    try testing.expectEqual(Phase.ready, s.phase);
    try testing.expectEqual(@as(u32, 10), s.failed);
}

test "an update with no fetcher says so and leaves the phase" {
    var s = Service.init(testing.allocator);
    defer s.deinit();
    s.cat = try oneDistrict(testing.allocator, 5, 3);
    s.phase = .ready;
    const installed = [_]noaa.Installed{.{ .name = "US505000", .edition = 0, .update = 0 }};
    s.startUpdate(&installed, "/tmp/lookout-noaa-test-should-not-exist");
    try testing.expectEqual(Phase.ready, s.phase);
    try testing.expectEqualStrings("no network provider", s.err);
}

test "a bundle that will not unpack fails every chart it stood for" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-bundle-broken";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 30);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);
    try testing.expectEqual(@as(u32, 30), s.planCells());

    // Bytes arrive and are not a zip.
    s.respond(rec.ids.items[0], "not a zip at all", 200);
    var tries: usize = 0;
    while (s.phase == .downloading and tries < 2000) : (tries += 1) {
        s.adopt();
        lock.sleepMs(1);
    }
    try testing.expectEqual(Phase.ready, s.phase);
    const snap = s.snapshot();
    try testing.expectEqual(@as(u32, 30), snap.failed);
    try testing.expectEqual(snap.total, snap.done + snap.failed);
}

test "the unpack thread ends with the download" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-unpacker-ends";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 1);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, dest, false);
    try testing.expect(s.unpackerRunning());

    const zip = try encunpack.testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" },
    });
    defer alloc.free(zip);
    s.respond(rec.ids.items[0], zip, 200);

    var tries: usize = 0;
    while ((s.phase == .downloading or s.unpackerRunning()) and tries < 2000) : (tries += 1) {
        s.adopt();
        lock.sleepMs(1);
    }
    try testing.expectEqual(Phase.ready, s.phase);
    try testing.expectEqual(@as(u32, 1), s.done);
    try testing.expect(!s.unpackerRunning());
    try testing.expect(testExists(dest ++ "/ENC_ROOT/US505000/US505000.000"));

    // A second download starts a thread of its own.
    s.start(&.{5}, dest, true);
    try testing.expect(s.unpackerRunning());
    s.cancelAll();
}

test "a chart that comes without one of its updates counts as failed, and the old one stays" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-lacks-update";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 1);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    const all = [_]encunpack.TestEntry{
        .{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" },
        .{ .name = "ENC_ROOT/US505000/US505000.002", .data = "second" },
        .{ .name = "ENC_ROOT/US505000/US505000.001", .data = "first" },
    };
    for ([_]usize{ 3, 2 }) |n| {
        s.start(&.{5}, dest, true);
        const zip = try encunpack.testZip(alloc, all[0..n]);
        defer alloc.free(zip);
        s.respond(rec.ids.items[rec.ids.items.len - 1], zip, 200);
        var tries: usize = 0;
        while ((s.phase == .downloading or s.unpackerRunning()) and tries < 2000) : (tries += 1) {
            s.adopt();
            lock.sleepMs(1);
        }
        try testing.expectEqual(@as(u32, if (n == 3) 1 else 0), s.done);
        try testing.expectEqual(@as(u32, if (n == 3) 0 else 1), s.failed);
        try testing.expect(testExists(dest ++ "/ENC_ROOT/US505000/US505000.001"));
    }
    try testing.expectEqualStrings("US505000 came damaged or without an update, so the one you have stays", s.err);
}

/// How many part files are left in `dir`.
fn testParts(dir: []const u8) !usize {
    const io = std.Io.Threaded.global_single_threaded.io();
    var d = try std.Io.Dir.cwd().openDir(io, dir, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    var n: usize = 0;
    while (try it.next(io)) |e| {
        if (std.mem.endsWith(u8, e.name, ".zip.part")) n += 1;
    }
    return n;
}

test "a new download starts while the cancelled one's cells are still queued" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const old = "/tmp/lookout-noaa-restart-old";
    const new = "/tmp/lookout-noaa-restart-new";
    std.Io.Dir.cwd().deleteTree(io, old) catch {};
    std.Io.Dir.cwd().deleteTree(io, new) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, old) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, new) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 10);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, old, false);
    try testing.expectEqual(@as(usize, MAX_INFLIGHT), rec.ids.items.len);

    // The test holds the unpack lock, so the first thread cannot finish a
    // cell before the second download starts.
    s.unpack_work.lock();
    var held = true;
    defer if (held) s.unpack_work.unlock();

    const zip = try encunpack.testZip(alloc, &.{
        .{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" },
    });
    defer alloc.free(zip);
    for (rec.ids.items) |id| s.respond(id, zip, 200);
    try testing.expectEqual(@as(usize, MAX_INFLIGHT), try testParts(old));

    s.cancelAll();
    s.start(&.{5}, new, false);
    try testing.expectEqual(Phase.downloading, s.phase);
    try testing.expect(!testExists(old ++ "/ENC_ROOT"));

    s.unpack_work.unlock();
    held = false;
    var tries: usize = 0;
    while (s.reap.items.len != 0 and tries < 2000) : (tries += 1) {
        s.adopt();
        lock.sleepMs(1);
    }
    try testing.expectEqual(@as(usize, 0), s.reap.items.len);
    // Every queued cell of the cancelled download was dropped unwritten, and
    // its part file with it.
    try testing.expect(!testExists(old ++ "/ENC_ROOT"));
    try testing.expectEqual(@as(usize, 0), try testParts(old));
    s.cancelAll();
}

test "a bundle leaves the cells already held as they are" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-bundle-held";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    var s = Service.init(alloc);
    defer s.deinit();
    s.cat = try oneDistrict(alloc, 5, 412);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);

    // The first 300 cells are held. Two of them are on disk here.
    var names: [412][8]u8 = undefined;
    var held: [300][]const u8 = undefined;
    for (&names, 0..) |*n, k| _ = try std.fmt.bufPrint(n, "US505{d:0>3}", .{k});
    for (&held, 0..) |*h, k| h.* = &names[k];
    s.setHeld(&held);
    try encunpack.makeDir(dest ++ "/ENC_ROOT/US505000");
    try encunpack.makeDir(dest ++ "/ENC_ROOT/US505299");
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/ENC_ROOT/US505000/US505000.000", .data = "held" });
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = dest ++ "/ENC_ROOT/US505299/US505299.000", .data = "held" });

    s.start(&.{5}, dest, false);
    // 112 missing is past bundle_at, so the district comes as one bundle.
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);

    var paths: [412][40]u8 = undefined;
    var entries: [412]encunpack.TestEntry = undefined;
    for (&entries, 0..) |*e, k| e.* = .{
        .name = try std.fmt.bufPrint(&paths[k], "ENC_ROOT/{s}/{s}.000", .{ &names[k], &names[k] }),
        .data = "bundle",
    };
    const zip = try encunpack.testZip(alloc, &entries);
    defer alloc.free(zip);
    s.respond(rec.ids.items[0], zip, 200);

    var tries: usize = 0;
    while (s.phase == .downloading and tries < 5000) : (tries += 1) {
        s.adopt();
        lock.sleepMs(1);
    }
    try testing.expectEqual(Phase.ready, s.phase);

    // The held cells on disk are the ones that were there.
    for ([_][]const u8{ dest ++ "/ENC_ROOT/US505000/US505000.000", dest ++ "/ENC_ROOT/US505299/US505299.000" }) |p| {
        const got = try testRead(alloc, p);
        defer alloc.free(got);
        try testing.expectEqualStrings("held", got);
    }
    // A held cell stored elsewhere is not written here.
    try testing.expect(!testExists(dest ++ "/ENC_ROOT/US505150"));
    // Every missing cell is written.
    var written: usize = 0;
    for (names[300..]) |*n| {
        var buf: [96]u8 = undefined;
        const p = try std.fmt.bufPrint(&buf, dest ++ "/ENC_ROOT/{s}/{s}.000", .{ n, n });
        if (testExists(p)) written += 1;
    }
    try testing.expectEqual(@as(usize, 112), written);
}

/// Run adopt until the download ends or two seconds pass. The unpack thread
/// posts on its own time.
fn testDrain(s: *Service) void {
    var tries: usize = 0;
    while ((s.phase == .downloading or s.unpackerRunning()) and tries < 2000) : (tries += 1) {
        s.adopt();
        lock.sleepMs(1);
    }
}

test "each way a download ends sets its outcome and numbers the run" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-outcomes";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.none)), s.snapshot().outcome);
    try testing.expectEqual(@as(u32, 0), s.snapshot().run);

    // Refused: no catalog.
    s.start(&.{5}, dest, false);
    try testing.expectEqual(Outcome.refused, s.outcome);
    try testing.expectEqual(@as(u32, 1), s.run);

    s.cat = try oneDistrict(alloc, 5, 2);
    s.phase = .ready;
    s.setProvider(Recorder.get, null, null, &rec);

    // Finished: one chart arrives, one fails.
    s.start(&.{5}, dest, false);
    try testing.expectEqual(Outcome.running, s.outcome);
    try testing.expectEqual(@as(u32, 2), s.run);
    try testing.expectEqual(@as(usize, 2), rec.ids.items.len);
    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" }});
    defer alloc.free(zip);
    s.respond(rec.ids.items[0], zip, 200);
    s.respond(rec.ids.items[1], "", 500);
    testDrain(&s);
    try testing.expectEqual(Outcome.finished, s.outcome);
    try testing.expectEqual(@as(u32, 1), s.done);
    try testing.expectEqual(@as(u32, 1), s.failed);

    // Failed: every chart fails.
    s.start(&.{5}, dest, true);
    try testing.expectEqual(@as(u32, 3), s.run);
    for (rec.ids.items[2..]) |id| s.respond(id, "", 404);
    testDrain(&s);
    try testing.expectEqual(Outcome.failed, s.outcome);

    // Cancelled.
    s.start(&.{5}, dest, true);
    try testing.expectEqual(@as(u32, 4), s.run);
    s.cancelAll();
    try testing.expectEqual(Outcome.cancelled, s.outcome);

    // Empty: every chart is held, so no request goes out.
    const before = rec.ids.items.len;
    s.setHeld(&.{ "US505000", "US505001" });
    s.start(&.{5}, dest, false);
    try testing.expectEqual(Outcome.empty, s.outcome);
    try testing.expectEqual(@as(u32, 5), s.run);
    try testing.expectEqual(before, rec.ids.items.len);

    // Empty: an update with no reissue.
    const current = [_]noaa.Installed{.{ .name = "US505000", .edition = 1, .update = 0 }};
    s.startUpdate(&current, dest);
    try testing.expectEqual(Outcome.empty, s.outcome);
    try testing.expectEqual(@as(u32, 6), s.run);

    // The snapshot has both.
    const snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.empty)), snap.outcome);
    try testing.expectEqual(@as(u32, 6), snap.run);
}

test "a refused order and a failed transfer each set retry by cause" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-retry";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var s = Service.init(alloc);
    defer s.deinit();

    // No catalog: a refresh can supply one.
    s.start(&.{5}, dest, false);
    var snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.refused)), snap.outcome);
    try testing.expectEqual(@as(u8, 1), snap.retry);

    s.cat = try oneDistrict(alloc, 5, 2);
    s.phase = .ready;

    // No fetcher.
    s.start(&.{5}, dest, false);
    snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.refused)), snap.outcome);
    try testing.expectEqual(@as(u8, 0), snap.retry);

    // No download directory: its parent is a file.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "file", .data = "x" });
    const under_file = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/file/lookout-noaa-retry", .{tmp.sub_path});
    defer alloc.free(under_file);
    s.setProvider(Recorder.get, null, null, &rec);
    s.start(&.{5}, under_file, false);
    snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.refused)), snap.outcome);
    try testing.expectEqual(@as(u8, 0), snap.retry);
    try testing.expectEqual(@as(usize, 0), rec.ids.items.len);

    // Every transfer fails on the network.
    s.start(&.{5}, dest, false);
    for (rec.ids.items) |id| s.respond(id, "", 503);
    testDrain(&s);
    snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.failed)), snap.outcome);
    try testing.expectEqual(@as(u8, 1), snap.retry);

    // Every transfer arrives and cannot be written.
    const before = rec.ids.items.len;
    s.start(&.{5}, dest, true);
    for (rec.ids.items[before..]) |id| s.respond(id, "not a zip", 200);
    testDrain(&s);
    snap = s.snapshot();
    try testing.expectEqual(@as(u8, @backingInt(Outcome.failed)), snap.outcome);
    try testing.expectEqual(@as(u8, 0), snap.retry);
}

test "changed rises once for each change and stays down while idle" {
    const alloc = testing.allocator;
    const io = std.Io.Threaded.global_single_threaded.io();
    const dest = "/tmp/lookout-noaa-changed";
    std.Io.Dir.cwd().deleteTree(io, dest) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, dest) catch {};

    // A fetcher that records the ids and counts the wakes.
    const Fetch = struct {
        ids: std.ArrayList(u64) = .empty,
        wakes: std.atomic.Value(u32) = .init(0),

        fn get(user: ?*anyopaque, req_id: u64, url: [*:0]const u8, allow_file: c_int) callconv(.c) void {
            _ = url;
            _ = allow_file;
            const self: *@This() = @ptrCast(@alignCast(user orelse return));
            self.ids.append(testing.allocator, req_id) catch {};
        }
        fn wake(user: ?*anyopaque) callconv(.c) void {
            const self: *@This() = @ptrCast(@alignCast(user orelse return));
            _ = self.wakes.fetchAdd(1, .monotonic);
        }
    };
    var f = Fetch{};
    defer f.ids.deinit(alloc);

    var h = Handle.init(alloc);
    defer h.deinit();
    h.svc.cat = try oneDistrict(alloc, 5, 1);
    h.svc.phase = .ready;
    h.setProvider(Fetch.get, null, Fetch.wake, &f);

    // Publishing the catalog loaded above is one change.
    try testing.expect(h.changed());
    for (0..5) |_| try testing.expect(!h.changed());

    // Replacing the held cells leaves the published state as it was.
    h.svc.setHeld(&.{"US509999"});
    try testing.expect(!h.changed());

    h.download(&.{5}, dest, false);
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u8, @backingInt(Outcome.running)), h.poll().outcome);
    for (0..5) |_| try testing.expect(!h.changed());
    try testing.expectEqual(@as(u32, 0), f.wakes.load(.monotonic));

    // The response wakes the shell. The state stays as it was until changed
    // adopts it.
    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" }});
    defer alloc.free(zip);
    h.respondChunk(f.ids.items[0], zip, 200, true);
    var tries: usize = 0;
    while (f.wakes.load(.monotonic) == 0 and tries < 2000) : (tries += 1) lock.sleepMs(1);
    try testing.expectEqual(@as(u32, 1), f.wakes.load(.monotonic));
    try testing.expectEqual(@as(u8, @backingInt(Outcome.running)), h.poll().outcome);
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u8, @backingInt(Outcome.finished)), h.poll().outcome);
    try testing.expectEqual(@as(u32, 1), h.poll().done);

    // Idle again. The unpack thread is joined without a change to report.
    tries = 0;
    while (h.svc.unpackerRunning() and tries < 2000) : (tries += 1) {
        try testing.expect(!h.changed());
        lock.sleepMs(1);
    }
    try testing.expect(!h.svc.unpackerRunning());
    for (0..5) |_| try testing.expect(!h.changed());
    try testing.expectEqual(@as(u32, 1), f.wakes.load(.monotonic));
}

// ---- the held cells and the update check, off the chart sets -----------------

const library = @import("library.zig");

/// A store and a chart set list in a directory of the test's own.
const SetsFixture = struct {
    tmp: std.testing.TmpDir,
    dir: []u8,
    store: *settings.Store,
    sets: *chartsets.Sets,

    const io = std.Io.Threaded.global_single_threaded.io();

    fn init(inventory: ?library.TakeInventory) !SetsFixture {
        var tmp = testing.tmpDir(.{ .iterate = true });
        errdefer tmp.cleanup();
        const dir = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        errdefer testing.allocator.free(dir);
        const store = try settings.Store.open(testing.allocator, io, dir);
        errdefer store.close();
        const sets = try chartsets.Sets.open(testing.allocator, io, store, "", inventory);
        return .{ .tmp = tmp, .dir = dir, .store = store, .sets = sets };
    }

    fn deinit(self: *SetsFixture) void {
        self.sets.close();
        self.store.close();
        testing.allocator.free(self.dir);
        self.tmp.cleanup();
    }

    /// A folder holding exactly the files named. The caller frees the path.
    fn folder(self: *SetsFixture, name: []const u8, files: []const []const u8) ![]u8 {
        try self.tmp.dir.createDirPath(io, name);
        var buf: [256]u8 = undefined;
        for (files) |f| {
            const sub = try std.fmt.bufPrint(&buf, "{s}/{s}", .{ name, f });
            try self.tmp.dir.writeFile(io, .{ .sub_path = sub, .data = "x" });
        }
        return std.fmt.allocPrint(testing.allocator, "{s}/{s}", .{ self.dir, name });
    }

    /// Wait for the scan worker to finish.
    fn settle(self: *SetsFixture) void {
        for (0..2000) |_| {
            self.sets.mu.lock();
            const idle = !self.sets.running and self.sets.queue.items.len == 0;
            self.sets.mu.unlock();
            if (idle) return;
            lock.sleepMs(1);
        }
    }
};

/// An inventory reporting US505000 at edition 1 in every folder.
fn editionOne(
    _: ?*anyopaque,
    alloc: std.mem.Allocator,
    path: []const u8,
    out: *std.ArrayList(library.InventoryRow),
) bool {
    const cell = std.fmt.allocPrint(alloc, "{s}/US505000.000", .{path}) catch return false;
    out.append(alloc, .{
        .path = cell,
        .name = alloc.dupe(u8, "US505000") catch return false,
        .kind = .source,
        .bytes = 4096,
        .edition = 1,
    }) catch return false;
    return true;
}

test "the held cells follow the chart sets as a set is added and removed" {
    const alloc = testing.allocator;
    var f = try SetsFixture.init(null);
    defer f.deinit();

    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    h.svc.cat = try oneDistrict(alloc, 5, 3);
    h.svc.phase = .ready;

    const a = try f.folder("A", &.{"US505000.000"});
    defer alloc.free(a);
    const b = try f.folder("B", &.{"US505001.000"});
    defer alloc.free(b);

    try testing.expectEqual(@as(u32, 0), h.cost(&.{5}).?.held);
    try testing.expect(f.sets.add(a));
    f.settle();
    try testing.expectEqual(@as(u32, 1), h.cost(&.{5}).?.held);
    try testing.expect(f.sets.add(b));
    f.settle();
    try testing.expectEqual(@as(u32, 2), h.cost(&.{5}).?.held);
    // A set switched off still holds its cells.
    try testing.expect(f.sets.setOn(b, false));
    try testing.expectEqual(@as(u32, 2), h.cost(&.{5}).?.held);
    try testing.expect(f.sets.remove(a));
    const left = h.cost(&.{5}).?;
    try testing.expectEqual(@as(u32, 1), left.held);
    try testing.expectEqual(@as(u32, 2), left.cells);
}

test "the update count reads a catalog from the network, and the cached one counts 0" {
    const alloc = testing.allocator;
    var cache = testing.tmpDir(.{});
    defer cache.cleanup();
    const root = try testCacheRoot(&cache);
    defer alloc.free(root);

    var f = try SetsFixture.init(editionOne);
    defer f.deinit();
    const dir = try f.folder("NOAA", &.{});
    defer alloc.free(dir);
    try testing.expect(f.sets.add(dir));
    try testing.expect(f.sets.setManaged(dir, true));
    f.settle();

    // The cached catalog and the network both list edition 2.
    const xml = try districtXml(alloc, 5, 3, 2);
    defer alloc.free(xml);
    {
        var s = Service.init(alloc);
        defer s.deinit();
        s.cacheCatalog(xml);
    }

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    h.store = f.store;
    h.setProvider(Recorder.get, null, null, &rec);

    h.refresh();
    try testing.expect(h.svc.haveCatalog());
    try testing.expectEqual(@as(u32, 0), h.outdated());
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);

    h.respondChunk(rec.ids.items[0], xml, 200, true);
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u32, 1), h.outdated());
    try testing.expectEqual(@as(u32, 0), h.withdrawn());

    // The next catalog lists another chart in its place, and few charts at all.
    const next = try std.mem.replaceOwned(u8, alloc, xml, "US5", "US6");
    defer alloc.free(next);
    h.refresh();
    h.respondChunk(rec.ids.items[1], next, 200, true);
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u32, 0), h.outdated());
    try testing.expectEqual(@as(u32, 0), h.withdrawn());
    h.least_listed = 1;
    try testing.expectEqual(@as(u32, 1), h.withdrawn());
}

test "with no managed cell the update check sends no request" {
    const alloc = testing.allocator;
    var cache = testing.tmpDir(.{});
    defer cache.cleanup();
    const root = try testCacheRoot(&cache);
    defer alloc.free(root);

    var f = try SetsFixture.init(editionOne);
    defer f.deinit();
    const dir = try f.folder("Mine", &.{});
    defer alloc.free(dir);
    try testing.expect(f.sets.add(dir));
    f.settle();

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    h.store = f.store;
    h.setProvider(Recorder.get, null, null, &rec);

    const now = @divFloor(clock.wallMs(), 1000);
    try testing.expect(!h.updateDue(now));
    try testing.expectEqual(@as(usize, 0), rec.ids.items.len);

    // The same cells in a managed set are checked.
    try testing.expect(f.sets.setManaged(dir, true));
    try testing.expect(h.updateDue(now));
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);
}

test "the update check follows the cadence and records a read that succeeded" {
    const alloc = testing.allocator;
    var cache = testing.tmpDir(.{});
    defer cache.cleanup();
    const root = try testCacheRoot(&cache);
    defer alloc.free(root);

    var f = try SetsFixture.init(editionOne);
    defer f.deinit();
    const dir = try f.folder("NOAA", &.{});
    defer alloc.free(dir);
    try testing.expect(f.sets.add(dir));
    try testing.expect(f.sets.setManaged(dir, true));
    f.settle();

    const xml = try districtXml(alloc, 5, 3, 2);
    defer alloc.free(xml);

    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    h.store = f.store;
    h.setProvider(Recorder.get, null, null, &rec);

    const group = settings.group_chartsets;
    const now = @divFloor(clock.wallMs(), 1000);

    f.store.setText(group, Handle.cadence_key, "never");
    try testing.expect(!h.updateDue(now));
    try testing.expectEqual(@as(usize, 0), rec.ids.items.len);

    // Daily, never checked: due, and one read goes out. The state says a
    // check is running and none is recorded.
    h.setCadence(.daily);
    try testing.expectEqual(Cadence.daily, h.cadence());
    try testing.expect(h.updateDue(now));
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);
    try testing.expectEqual(@as(u8, 1), h.poll().update_checking);
    try testing.expectEqual(@as(i64, 0), h.poll().update_checked_at);
    // A second call while it runs sends no second read.
    try testing.expect(h.updateDue(now));
    try testing.expectEqual(@as(usize, 1), rec.ids.items.len);

    // A failed read leaves the check unrecorded and due.
    h.respondChunk(rec.ids.items[0], "", 500, true);
    _ = h.changed();
    try testing.expect(!f.store.has(group, Handle.checked_key));
    try testing.expect(h.updateDue(now));
    try testing.expectEqual(@as(usize, 2), rec.ids.items.len);

    // A read that succeeds is recorded, and the next day is the next check.
    h.respondChunk(rec.ids.items[1], xml, 200, true);
    _ = h.changed();
    try testing.expect(f.store.has(group, Handle.checked_key));
    try testing.expectEqual(@as(u8, 0), h.poll().update_checking);
    try testing.expect(h.poll().update_checked_at != 0);
    try testing.expectEqual(@as(u32, 1), h.outdated());
    try testing.expect(!h.updateDue(now + 60 * 60));
    try testing.expectEqual(@as(usize, 2), rec.ids.items.len);
    try testing.expect(h.updateDue(now + 25 * 60 * 60));
    try testing.expectEqual(@as(usize, 3), rec.ids.items.len);
    h.respondChunk(rec.ids.items[2], xml, 200, true);
    _ = h.changed();

    // At startup: once per handle, whenever the last check was.
    h.setCadence(.startup);
    try testing.expectEqualStrings("startup", f.store.text(group, Handle.cadence_key).?);
    try testing.expect(!h.updateDue(now + 25 * 60 * 60));
    try testing.expectEqual(@as(usize, 3), rec.ids.items.len);

    var next = Handle.init(alloc);
    defer next.deinit();
    next.sets = f.sets;
    next.store = f.store;
    next.setProvider(Recorder.get, null, null, &rec);
    // The next process says what the last check found, with no read.
    try testing.expectEqual(@as(u32, 1), next.outdated());
    try testing.expectEqual(@as(usize, 3), rec.ids.items.len);
    try testing.expect(next.updateDue(now));
    try testing.expectEqual(@as(usize, 4), rec.ids.items.len);
}

test "a streamed transfer wakes the shell as its bytes arrive, and an idle service stays asleep" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const dest = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/NOAA", .{tmp.sub_path});
    defer alloc.free(dest);

    const Fetch = struct {
        ids: std.ArrayList(u64) = .empty,
        wakes: std.atomic.Value(u32) = .init(0),

        fn get(user: ?*anyopaque, req_id: u64, url: [*:0]const u8, allow_file: c_int) callconv(.c) void {
            _ = url;
            _ = allow_file;
            const self: *@This() = @ptrCast(@alignCast(user orelse return));
            self.ids.append(testing.allocator, req_id) catch {};
        }
        fn wake(user: ?*anyopaque) callconv(.c) void {
            const self: *@This() = @ptrCast(@alignCast(user orelse return));
            _ = self.wakes.fetchAdd(1, .monotonic);
        }
    };
    var f = Fetch{};
    defer f.ids.deinit(alloc);

    var h = Handle.init(alloc);
    defer h.deinit();
    h.svc.cat = try oneDistrict(alloc, 5, 1);
    h.svc.phase = .ready;
    h.setProvider(Fetch.get, null, Fetch.wake, &f);
    _ = h.changed();

    // Idle: no wake and no change.
    for (0..5) |_| try testing.expect(!h.changed());
    try testing.expectEqual(@as(u32, 0), f.wakes.load(.monotonic));

    h.download(&.{5}, dest, false);
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u32, 0), f.wakes.load(.monotonic));

    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US505000/US505000.000", .data = "cell" }});
    defer alloc.free(zip);
    const third = zip.len / 3;
    const id = f.ids.items[0];

    // The first piece wakes the shell, and the bytes are there to read.
    h.respondChunk(id, zip[0..third], 200, false);
    try testing.expectEqual(@as(u32, 1), f.wakes.load(.monotonic));
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u64, third), h.poll().bytes_done);

    // A second piece inside the quarter second raises no wake.
    h.respondChunk(id, zip[third .. 2 * third], 200, false);
    try testing.expectEqual(@as(u32, 1), f.wakes.load(.monotonic));

    // After it, the next piece wakes the shell again.
    lock.sleepMs(Service.progress_every_ms + 10);
    h.respondChunk(id, zip[2 * third .. zip.len - 1], 200, false);
    try testing.expectEqual(@as(u32, 2), f.wakes.load(.monotonic));
    try testing.expect(h.changed());
    try testing.expectEqual(@as(u64, zip.len - 1), h.poll().bytes_done);
    try testing.expectEqual(@as(u8, @backingInt(Outcome.running)), h.poll().outcome);

    h.respondChunk(id, zip[zip.len - 1 ..], 200, true);
    var tries: usize = 0;
    while (h.poll().outcome == @backingInt(Outcome.running) and tries < 2000) : (tries += 1) {
        _ = h.changed();
        lock.sleepMs(1);
    }
    try testing.expectEqual(@as(u8, @backingInt(Outcome.finished)), h.poll().outcome);

    // Idle again: the wakes stop.
    tries = 0;
    while (h.svc.unpackerRunning() and tries < 2000) : (tries += 1) {
        _ = h.changed();
        lock.sleepMs(1);
    }
    const woke = f.wakes.load(.monotonic);
    for (0..5) |_| try testing.expect(!h.changed());
    lock.sleepMs(Service.progress_every_ms + 10);
    try testing.expect(!h.changed());
    try testing.expectEqual(woke, f.wakes.load(.monotonic));
}

// ---- applying a pick ----------------------------------------------------------

/// Four cells. District 5 files 1 and 2, district 7 files 3 and 4, and 3
/// overlaps 2, so each district selects the other's. District 5 selects 1, 2
/// and 3. District 7 selects 2, 3 and 4.
const apply_xml =
    \\<ENC_Product_Catalog><date_valid>20250903</date_valid>
++ applyCell("US500001", 5, "1.0", "1.4") ++ applyCell("US500002", 5, "2.0", "2.4") ++
    applyCell("US500003", 7, "2.1", "2.5") ++ applyCell("US500004", 7, "5.0", "5.4") ++
    \\</ENC_Product_Catalog>
;

fn applyCell(comptime name: []const u8, comptime district: u8, comptime south: []const u8, comptime north: []const u8) []const u8 {
    return "<cell><name>" ++ name ++ "</name><lname>Cell</lname><cscale>20000</cscale>" ++
        "<edtn>1</edtn><updn>0</updn>" ++
        "<zipfile_location>https://charts.noaa.gov/ENCs/" ++ name ++ ".zip</zipfile_location>" ++
        "<zipfile_size>1000</zipfile_size>" ++
        std.fmt.comptimePrint("<coast_guard_district>{d}</coast_guard_district>", .{district}) ++
        "<panel><vertex><lat>" ++ south ++ "</lat><long>-70.00</long></vertex>" ++
        "<vertex><lat>" ++ north ++ "</lat><long>-69.60</long></vertex></panel></cell>";
}

/// A managed NOAA download with its prepared root, and a service over it.
const ApplyFixture = struct {
    tmp: std.testing.TmpDir,
    dir: []u8,
    dest: []u8,
    prepared: []u8,
    store: *settings.Store,
    sets: *chartsets.Sets,
    rec: Recorder,
    h: Handle,

    const io = std.Io.Threaded.global_single_threaded.io();

    /// `unpacked` cells get a source cell under dest, `baked` ones a
    /// prepared chart as well.
    fn init(self: *ApplyFixture, unpacked: []const []const u8, baked: []const []const u8) !void {
        const alloc = testing.allocator;
        self.tmp = testing.tmpDir(.{ .iterate = true });
        self.dir = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{self.tmp.sub_path});
        self.dest = try std.fmt.allocPrint(alloc, "{s}/NOAA", .{self.dir});
        self.prepared = try std.fmt.allocPrint(alloc, "{s}/Charts", .{self.dir});
        try self.tmp.dir.createDirPath(io, "NOAA");
        try self.tmp.dir.createDirPath(io, "Charts");
        for (unpacked) |c| try self.put("NOAA/ENC_ROOT", c, "000");
        for (baked) |c| try self.put("Charts/NOAA", c, "pmtiles");

        self.store = try settings.Store.open(alloc, io, self.dir);
        self.sets = try chartsets.Sets.open(alloc, io, self.store, self.prepared, null);
        _ = self.sets.add(self.dest);
        _ = self.sets.setManaged(self.dest, true);
        self.settle();

        self.rec = .{ .alloc = alloc };
        self.h = Handle.init(alloc);
        self.h.store = self.store;
        self.h.sets = self.sets;
        self.h.svc.cat = try noaa.parse(alloc, apply_xml);
        self.h.svc.phase = .ready;
        self.h.setProvider(Recorder.get, null, null, &self.rec);
    }

    fn deinit(self: *ApplyFixture) void {
        const alloc = testing.allocator;
        self.h.deinit();
        self.rec.deinit();
        self.sets.close();
        self.store.close();
        alloc.free(self.prepared);
        alloc.free(self.dest);
        alloc.free(self.dir);
        self.tmp.cleanup();
    }

    /// A cell directory holding one file of the cell's name.
    fn put(self: *ApplyFixture, parent: []const u8, cell: []const u8, ext: []const u8) !void {
        var buf: [256]u8 = undefined;
        try self.tmp.dir.createDirPath(io, try std.fmt.bufPrint(&buf, "{s}/{s}", .{ parent, cell }));
        const file = try std.fmt.bufPrint(&buf, "{s}/{s}/{s}.{s}", .{ parent, cell, cell, ext });
        try self.tmp.dir.writeFile(io, .{ .sub_path = file, .data = "x" });
    }

    fn has(self: *ApplyFixture, sub: []const u8) bool {
        self.tmp.dir.access(io, sub, .{}) catch return false;
        return true;
    }

    fn settle(self: *ApplyFixture) void {
        for (0..2000) |_| {
            self.sets.mu.lock();
            const idle = !self.sets.running and self.sets.queue.items.len == 0;
            self.sets.mu.unlock();
            if (idle) return;
            lock.sleepMs(1);
        }
    }

    /// Wait for the removers to end and adopt their end.
    fn removed(self: *ApplyFixture) void {
        for (0..2000) |_| {
            self.h.adopt();
            if (self.h.svc.removers.items.len == 0) return;
            lock.sleepMs(1);
        }
    }

    fn record(self: *ApplyFixture) []const u8 {
        return self.store.text(settings.group_chartsets, Handle.record_key) orelse "(none)";
    }
};

test "an apply gives one region back and fetches another" {
    var f: ApplyFixture = undefined;
    const all = [_][]const u8{ "US500001", "US500002", "US500003" };
    try f.init(&all, &all);
    defer f.deinit();
    f.store.setText(settings.group_chartsets, Handle.record_key, "d5");

    const moved = f.h.apply(&.{7}, f.dest, false);

    // Cell 1 is district 5's alone: its source and its chart go. District 7
    // selects 2 and 3, so they stay.
    try testing.expectEqual(@as(u32, 2), moved);
    try testing.expect(!f.has("NOAA/ENC_ROOT/US500001"));
    try testing.expect(!f.has("Charts/NOAA/US500001"));
    for ([_][]const u8{ "NOAA/ENC_ROOT/US500002", "Charts/NOAA/US500002", "NOAA/ENC_ROOT/US500003", "Charts/NOAA/US500003" }) |p|
        try testing.expect(f.has(p));
    try testing.expectEqualStrings("d7", f.record());

    // Cell 4 is fetched.
    var st = f.h.poll();
    try testing.expectEqual(@backingInt(Phase.downloading), st.phase);
    try testing.expectEqual(@as(u32, 1), st.total);
    try testing.expectEqual(@as(usize, 1), f.rec.urls.items.len);
    try testing.expect(std.mem.endsWith(u8, f.rec.urls.items[0], "US500004.zip"));
    try testing.expectEqual(@as(u8, 1), st.removing);
    try testing.expectEqual(@as(u32, 2), st.remove_total);

    f.removed();
    st = f.h.poll();
    try testing.expectEqual(@as(u8, 0), st.removing);
    try testing.expectEqual(@as(usize, 0), trash.sweep(testing.allocator, f.prepared));

    // The set was read again without cell 1.
    f.settle();
    const d7 = f.h.regionState("d7").?;
    try testing.expectEqual(@as(u32, 3), d7.cells);
    try testing.expectEqual(@as(u32, 2), d7.held);
}

test "the regions an apply gives back are the recorded ones the pick leaves out" {
    var f: ApplyFixture = undefined;
    const all = [_][]const u8{ "US500001", "US500002", "US500003", "US500004" };
    try f.init(&all, &all);
    defer f.deinit();
    f.store.setText(settings.group_chartsets, Handle.record_key, "d5,d7");

    // District 7 goes, even though district 5 still covers two of its cells.
    const d5 = maskOf(&.{5});
    const d7 = maskOf(&.{7});
    try testing.expectEqual(d7, f.h.givesBack(&.{5}));
    try testing.expectEqual(@as(u64, 0), f.h.givesBack(&.{ 5, 7 }));
    // An empty pick gives back every region recorded.
    try testing.expectEqual(d5 | d7, f.h.givesBack(&.{}));
}

test "an empty pick during a download stops it and deletes the whole download" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();

    _ = f.h.apply(&.{5}, f.dest, false);
    try testing.expectEqual(@backingInt(Phase.downloading), f.h.poll().phase);
    const run = f.h.poll().run;
    // What arrived before the stop.
    try f.put("NOAA/ENC_ROOT", "US500001", "000");
    try f.put("Charts/NOAA", "US500001", "pmtiles");
    _ = f.sets.takeChanged();

    const moved = f.h.apply(&.{}, f.dest, false);

    const st = f.h.poll();
    try testing.expectEqual(@backingInt(Outcome.cancelled), st.outcome);
    try testing.expectEqual(@backingInt(Phase.ready), st.phase);
    try testing.expectEqual(run, st.run);
    try testing.expectEqual(@as(u32, 2), moved);
    try testing.expect(!f.has("NOAA"));
    try testing.expect(!f.has("Charts/NOAA"));
    try testing.expectEqual(@as(usize, 0), f.sets.all().len);
    try testing.expect(f.sets.takeChanged());
    try testing.expectEqualStrings("", f.record());
    f.removed();
}

test "a cell a kept region shares stays when the other region goes" {
    var f: ApplyFixture = undefined;
    const all = [_][]const u8{ "US500001", "US500002", "US500003", "US500004" };
    try f.init(&all, &all);
    defer f.deinit();
    f.store.setText(settings.group_chartsets, Handle.record_key, "d5,d7");

    const moved = f.h.apply(&.{5}, f.dest, false);

    // District 7 goes. Cells 2 and 3 are district 5's as well.
    try testing.expectEqual(@as(u32, 2), moved);
    try testing.expect(!f.has("NOAA/ENC_ROOT/US500004"));
    try testing.expect(!f.has("Charts/NOAA/US500004"));
    for ([_][]const u8{ "US500001", "US500002", "US500003" }) |c| {
        var buf: [64]u8 = undefined;
        try testing.expect(f.has(try std.fmt.bufPrint(&buf, "Charts/NOAA/{s}", .{c})));
        try testing.expect(f.has(try std.fmt.bufPrint(&buf, "NOAA/ENC_ROOT/{s}", .{c})));
    }
    // District 5 is all here, so no download is ordered.
    try testing.expectEqual(@as(u32, 0), f.h.poll().run);
    try testing.expectEqual(@as(usize, 0), f.rec.urls.items.len);
    try testing.expectEqualStrings("d5", f.record());
    f.removed();
}

test "the region state counts the charts a partial download has prepared" {
    var f: ApplyFixture = undefined;
    // Cell 1 is prepared. Cell 2 arrived and is not prepared yet.
    try f.init(&.{ "US500001", "US500002" }, &.{"US500001"});
    defer f.deinit();

    const d5 = f.h.regionState("d5").?;
    try testing.expectEqual(@as(u32, 3), d5.cells);
    try testing.expectEqual(@as(u32, 1), d5.held);
    try testing.expectEqual(@as(u64, 1000), d5.held_bytes);
    // Only cell 3 is on no set.
    try testing.expectEqual(@as(u64, 1000), d5.bytes);
    try testing.expectEqual(@as(u8, 0), d5.all_held);
    try testing.expectEqual(@as(u8, 0), d5.recorded);
    try testing.expect(f.h.regionState("zz") == null);

    // The rest prepared. With no record, water held whole reads as recorded.
    try f.put("Charts/NOAA", "US500002", "pmtiles");
    try f.put("Charts/NOAA", "US500003", "pmtiles");
    _ = f.sets.rescan(f.dest);
    f.settle();
    const whole = f.h.regionState("d5").?;
    try testing.expectEqual(@as(u8, 1), whole.all_held);
    try testing.expectEqual(@as(u8, 1), whole.recorded);

    // A record naming other water leaves it unticked.
    f.h.download(&.{7}, f.dest, false);
    try testing.expectEqualStrings("d7", f.record());
    try testing.expectEqual(@as(u8, 0), f.h.regionState("d5").?.recorded);
}

/// Charts of district 5 that draw. The folder "Same" has two of edition 2. Each
/// other one adds the first, at edition 1, one of an older engine, and one with no
/// edition. "Edition" and "Update" have one chart that the list does not know yet,
/// and "Newer", "Older", and "Unknown" have one of the other reasons each.
fn drawnCharts(_: ?*anyopaque, alloc: std.mem.Allocator, path: []const u8, out: *std.ArrayList(library.InventoryRow)) bool {
    const same = std.mem.endsWith(u8, path, "Same");
    const rows = [_]library.InventoryRow{
        .{ .path = "", .name = "US505000", .edition = 2 },
        .{ .path = "", .name = "US505001", .edition = 2 },
        .{ .path = "", .name = "US505002", .edition = 1, .update = 9 },
        .{ .path = "", .name = "US505003", .edition = 2, .outdated = true },
        .{ .path = "", .name = "US505004" },
    };
    const ahead = [_]library.InventoryRow{
        .{ .path = "", .name = "US505000", .edition = 3 },
        .{ .path = "", .name = "US505000", .edition = 2, .update = 1 },
    };
    const alone = [_]struct { []const u8, []const library.InventoryRow }{
        .{ "Edition", ahead[0..1] },
        .{ "Update", ahead[1..2] },
        .{ "Newer", rows[2..3] },
        .{ "Older", rows[3..4] },
        .{ "Unknown", rows[4..5] },
    };
    var picked: []const library.InventoryRow = rows[0..if (same) 2 else 5];
    for (alone) |x| if (std.mem.endsWith(u8, path, x[0])) {
        picked = x[1];
    };
    for (picked) |r| {
        var row = r;
        row.kind = .baked;
        row.bytes = 900;
        row.path = std.fmt.allocPrint(alloc, "{s}/{s}.pmtiles", .{ path, r.name }) catch return false;
        row.name = alloc.dupe(u8, r.name) catch return false;
        out.append(alloc, row) catch return false;
    }
    return true;
}

test "a water is the same as NOAA only when each chart of it draws the newest edition" {
    const alloc = testing.allocator;
    var f = try SetsFixture.init(drawnCharts);
    defer f.deinit();
    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    h.store = f.store;
    const xml = try districtXml(alloc, 5, 8, 2);
    defer alloc.free(xml);
    h.svc.cat = try noaa.parse(alloc, xml);
    h.svc.checked_at = 1_700_000_000;

    // Nothing is here, and nothing is compared.
    try testing.expectEqual(@as(i64, 0), h.regionState("d5").?.same_at);

    const mixed = try f.folder("Mixed", &.{});
    defer alloc.free(mixed);
    try testing.expect(f.sets.add(mixed));
    try testing.expect(f.sets.setManaged(mixed, true));
    f.settle();
    const m = h.regionState("d5").?;
    try testing.expectEqual(@as(u32, 5), m.held);
    try testing.expectEqual(@as(u32, 1), m.newer);
    // The one of an older engine is no new chart.
    try testing.expectEqual(@as(u32, 0), m.waiting);
    try testing.expectEqual(@as(u32, 1), m.older_engine);
    try testing.expectEqual(@as(u32, 1), m.unknown);
    try testing.expectEqual(@as(i64, 0), m.same_at);

    // Each chart says the same for itself, and the list says its name and scale.
    const paths = f.sets.compose();
    try testing.expectEqual(@as(usize, 5), paths.len);
    try testing.expectEqual(Origin.Newer.unknown, h.origin(std.mem.span(paths[0])).?.newer);
    h.svc.fresh_reads = 1;
    h.svc.cat.?.cells[1].newer = true;
    for (paths, [_]Origin.Newer{ .none, .behind, .here, .none, .unknown }) |p, newer| {
        const o = h.origin(std.mem.span(p)).?;
        try testing.expectEqual(newer, o.newer);
        try testing.expectEqual(@as(u32, 20000), o.scale);
        try testing.expectEqualStrings("Cell", std.mem.sliceTo(&o.title, 0));
        // The day belongs to the edition of the list.
        try testing.expectEqualStrings(if (newer == .none or newer == .behind) "20250903" else "", std.mem.sliceTo(&o.issued, 0));
        try testing.expectEqual(@as(u8, 0), o.checked);
    }
    try testing.expect(h.origin("/no/chart.pmtiles") == null);
    h.svc.fresh_reads = 0;
    h.svc.cat.?.cells[1].newer = false;
    try testing.expect(f.sets.remove(mixed));

    // One chart with one reason is enough. A chart that is newer than the last list
    // of NOAA is `ahead`, and there is nothing to load for it.
    for ([_]struct { []const u8, [4]u32 }{
        .{ "Newer", .{ 1, 0, 0, 0 } },
        .{ "Older", .{ 0, 1, 0, 0 } },
        .{ "Edition", .{ 0, 0, 1, 0 } },
        .{ "Update", .{ 0, 0, 1, 0 } },
        .{ "Unknown", .{ 0, 0, 0, 1 } },
    }) |case| {
        const at = try f.folder(case[0], &.{});
        defer alloc.free(at);
        try testing.expect(f.sets.add(at));
        try testing.expect(f.sets.setManaged(at, true));
        f.settle();
        const a = h.regionState("d5").?;
        try testing.expectEqual(@as(u32, 1), a.held);
        try testing.expectEqual(case[1], [4]u32{ a.newer, a.older_engine, a.ahead, a.unknown });
        try testing.expectEqual(@as(u32, 0), a.waiting);
        try testing.expectEqual(@as(i64, 0), a.same_at);
        try testing.expect(f.sets.remove(at));
    }

    // Two of the eight charts are here, and both are the newest.
    const same = try f.folder("Same", &.{});
    defer alloc.free(same);
    try testing.expect(f.sets.add(same));
    try testing.expect(f.sets.setManaged(same, true));
    f.settle();
    const s = h.regionState("d5").?;
    try testing.expectEqual(@as(u32, 2), s.held);
    try testing.expectEqual(@as(u32, 0), s.newer + s.waiting + s.older_engine + s.ahead + s.unknown);
    try testing.expectEqual(@as(i64, 1_700_000_000), s.same_at);

    // A read that fails moves no day.
    h.svc.setCatalogErr("no network");
    try testing.expectEqual(@as(i64, 1_700_000_000), h.regionState("d5").?.same_at);

    // The list was cut off on its way.
    h.svc.cat.?.whole = false;
    try testing.expectEqual(@as(i64, 0), h.regionState("d5").?.same_at);
}

test "each reason alone keeps a water from being the same as NOAA" {
    try testing.expect(!(Handle.Holding{}).same());
    try testing.expect((Handle.Holding{ .held = 2 }).same());
    inline for (.{ "newer", "waiting", "older_engine", "ahead", "unknown" }) |name| {
        var h: Handle.Holding = .{ .held = 2 };
        @field(h, name) = 1;
        try testing.expect(!h.same());
    }
}

test "a newer file beside a chart that still draws the old one is waiting" {
    var f: ApplyFixture = undefined;
    try f.init(&.{"US500001"}, &.{"US500001"});
    defer f.deinit();
    try testing.expectEqual(@as(u32, 0), try staleHeld(f.sets));
    lock.sleepMs(20);
    try f.put("NOAA/ENC_ROOT", "US500001", "000");
    _ = f.sets.rescan(f.dest);
    f.settle();
    try testing.expectEqual(@as(u32, 1), try staleHeld(f.sets));
}

fn staleHeld(sets: *chartsets.Sets) !u32 {
    const held = try sets.heldCells(testing.allocator, .charts);
    defer chartsets.Sets.freeHeld(testing.allocator, held);
    var n: u32 = 0;
    for (held) |x| n += @intFromBool(x.stale);
    return n;
}

test "a record under an old key is read into the core's key" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    const g = settings.group_chartsets;
    f.store.setList(g, "noaa-regions", &.{ "d5", "d7" });
    f.store.setFlag(g, "noaa-regions-kept", true);
    f.store.setList(g, "noaa_regions", &.{"d1"});

    try testing.expectEqual(maskOf(&.{ 5, 7 }), f.h.readRecord().?);
    try testing.expectEqualStrings("d5,d7", f.record());
    try testing.expect(!f.store.has(g, "noaa-regions"));
    try testing.expect(!f.store.has(g, "noaa-regions-kept"));
    // The other key stays for the shell that still reads it.
    try testing.expect(f.store.has(g, "noaa_regions"));

    // An emptied record is still a record.
    var h = Handle.init(testing.allocator);
    defer h.deinit();
    h.store = f.store;
    h.writeRecord(0);
    var again = Handle.init(testing.allocator);
    defer again.deinit();
    again.store = f.store;
    try testing.expectEqual(@as(?u64, 0), again.readRecord());
}

// ---- the prepare ---------------------------------------------------------------

/// A bake with no engine under it. It writes a chart for each cell it is
/// given, or none with `fake_refuse`. With `fake_hold` it runs until it is
/// cancelled and writes no chart.
const FakeBake = struct {
    alloc: std.mem.Allocator,
    source: [:0]u8,
    ins: [][:0]u8,
    outs: [][:0]u8,
    done: u32 = 0,
    baked: u32 = 0,
    cancelled: bool = false,
};

var fake_refuse = false;
var fake_hold = false;

fn fakeStart(
    alloc: std.mem.Allocator,
    source: [:0]u8,
    ins: [][:0]u8,
    outs: [][:0]u8,
    cells: usize,
    sheets: usize,
    lifts: usize,
    archive: bool,
    wake: ?WakeFn,
    user: ?*anyopaque,
) ?*anyopaque {
    _ = .{ cells, sheets, lifts, archive, wake, user };
    const j = alloc.create(FakeBake) catch return null;
    j.* = .{ .alloc = alloc, .source = source, .ins = ins, .outs = outs };
    if (fake_hold) return j;
    const io = std.Io.Threaded.global_single_threaded.io();
    for (outs) |o| {
        j.done += 1;
        if (fake_refuse) continue;
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = o, .data = "chart" }) catch continue;
        j.baked += 1;
    }
    return j;
}

fn fakeJob(p: *anyopaque) *FakeBake {
    return @ptrCast(@alignCast(p));
}

fn fakePoll(p: *anyopaque) BakeState {
    const j = fakeJob(p);
    return .{ .done = j.done, .baked = j.baked, .running = fake_hold and !j.cancelled };
}

fn fakeCancel(p: *anyopaque) void {
    fakeJob(p).cancelled = true;
}

fn fakeIns(p: *anyopaque) []const [:0]const u8 {
    return fakeJob(p).ins;
}

fn fakeFree(p: *anyopaque) void {
    const j = fakeJob(p);
    for (j.ins) |x| j.alloc.free(x);
    for (j.outs) |x| j.alloc.free(x);
    j.alloc.free(j.ins);
    j.alloc.free(j.outs);
    j.alloc.free(j.source);
    j.alloc.destroy(j);
}

const fake_baker = Baker{
    .start = fakeStart,
    .poll = fakePoll,
    .cancel = fakeCancel,
    .ins = fakeIns,
    .free = fakeFree,
};

/// Respond to each request the recorder holds with its cell's exchange set.
fn respondCells(f: *ApplyFixture, from: usize) !void {
    const alloc = testing.allocator;
    for (f.rec.ids.items[from..], f.rec.urls.items[from..]) |id, url| {
        const base = std.fs.path.basename(url);
        const name = base[0 .. base.len - ".zip".len];
        const entry = try std.fmt.allocPrint(alloc, "ENC_ROOT/{s}/{s}.000", .{ name, name });
        defer alloc.free(entry);
        const zip = try encunpack.testZip(alloc, &.{.{ .name = entry, .data = "cell" }});
        defer alloc.free(zip);
        f.h.respondChunk(id, zip, 200, true);
    }
}

/// Adopt until `until` holds of the state, and return it.
fn adoptUntil(f: *ApplyFixture, until: *const fn (State) bool) State {
    for (0..5000) |_| {
        f.h.adopt();
        const st = f.h.poll();
        if (until(st)) return st;
        lock.sleepMs(1);
    }
    return f.h.poll();
}

fn runEnded(st: State) bool {
    return st.outcome != @backingInt(Outcome.running);
}

fn baking(st: State) bool {
    return st.to_prepare != 0;
}

/// The one set on the list, as the sets read it.
fn onlySet(f: *ApplyFixture) *const chartsets.Set {
    const rows = f.sets.all();
    std.debug.assert(rows.len == 1);
    return rows[0];
}

/// A fixture whose handle prepares through the fake bake.
fn prepareFixture(f: *ApplyFixture) !void {
    fake_refuse = false;
    fake_hold = false;
    try f.init(&.{}, &.{});
    f.h.baker = fake_baker;
    f.h.follow();
}

test "a download prepares the cells it fetched into the managed set" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();

    f.h.download(&.{5}, f.dest, false);
    try testing.expectEqual(@as(usize, 3), f.rec.ids.items.len);
    try respondCells(&f, 0);
    const st = adoptUntil(&f, runEnded);

    try testing.expectEqual(@as(u8, @backingInt(Outcome.finished)), st.outcome);
    try testing.expectEqual(@as(u8, 0), st.preparing);
    // The counts stay at the end.
    try testing.expectEqual(@as(u32, 3), st.prepared);
    try testing.expectEqual(@as(u32, 3), st.to_prepare);
    for ([_][]const u8{ "US500001", "US500002", "US500003" }) |c| {
        var buf: [64]u8 = undefined;
        try testing.expect(f.has(try std.fmt.bufPrint(&buf, "Charts/NOAA/{s}/{s}.pmtiles", .{ c, c })));
    }
    // The set read back after the bake draws the three charts.
    f.settle();
    const row = onlySet(&f);
    try testing.expectEqual(@as(c_int, 1), row.managed);
    try testing.expectEqual(@as(usize, 3), row.charts);
    try testing.expectEqual(@as(usize, 0), row.to_prepare);
    try testing.expect(f.sets.takeChanged());
}

test "with the switch on a download draws from its own files, and nothing is prepared" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    f.sets.setFromFiles(true);

    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, 0);
    const st = adoptUntil(&f, runEnded);
    try testing.expectEqual(@as(u8, @backingInt(Outcome.finished)), st.outcome);
    try testing.expectEqual(@as(u8, 0), st.preparing);
    try testing.expectEqual(@as(u32, 0), st.to_prepare);
    f.settle();
    try testing.expectEqual(@as(usize, 3), onlySet(&f).charts);
    const open = f.sets.compose();
    try testing.expectEqual(@as(usize, 3), open.len);
    for (open) |path| try testing.expect(std.mem.endsWith(u8, std.mem.span(path), ".000"));
    try testing.expect(!f.has("Charts/NOAA/US500001/US500001.pmtiles"));
}

test "a prepare counts by band while it runs" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    fake_hold = true;
    defer fake_hold = false;

    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, 0);
    const st = adoptUntil(&f, baking);
    try testing.expectEqual(@as(u8, 1), st.preparing);
    try testing.expectEqual(@as(u8, @backingInt(Outcome.running)), st.outcome);
    try testing.expectEqual(@as(u32, 3), st.to_prepare);
    try testing.expectEqual(@as(u32, 0), st.prepared);
    // Every cell here is band 5.
    try testing.expectEqual(@as(u32, 3), st.band_total[4]);
    try testing.expectEqual(@as(u32, 0), st.band_done[4]);

    fakeJob(f.h.prep.job.?).done = 2;
    f.h.adopt();
    try testing.expectEqual(@as(u32, 2), f.h.poll().prepared);
    try testing.expectEqual(@as(u32, 2), f.h.poll().band_done[4]);
    f.h.cancel();
    _ = adoptUntil(&f, runEnded);
}

test "a scale that is whole goes onto the list while the next one is made" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    fake_hold = true;
    defer fake_hold = false;

    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, 0);
    _ = adoptUntil(&f, baking);
    // One of the three cells is a wide one, so there are two scales.
    f.h.prep.bands[0] = 1;
    f.h.svc.prep.band_total = .{ 1, 0, 0, 0, 2, 0 };
    f.settle();
    try testing.expectEqual(@as(usize, 0), onlySet(&f).charts);

    const job = fakeJob(f.h.prep.job.?);
    const io = std.Io.Threaded.global_single_threaded.io();
    for ([_]usize{ 1, 1 }, 0..) |charts, i| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = job.outs[i], .data = "chart" });
        job.done += 1;
        f.h.adopt();
        f.settle();
        // The first cell is a whole scale. The second one is half of the next.
        try testing.expectEqual(charts, onlySet(&f).charts);
    }
    try testing.expectEqual(@as(u8, 1), f.h.poll().preparing);
    f.h.cancel();
    _ = adoptUntil(&f, runEnded);
}

test "a download whose every cell is refused ends empty" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    fake_refuse = true;
    defer fake_refuse = false;

    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, 0);
    const st = adoptUntil(&f, runEnded);

    try testing.expectEqual(@as(u8, @backingInt(Outcome.empty)), st.outcome);
    try testing.expectEqual(@as(u8, 0), st.retry);
    try testing.expect(std.mem.sliceTo(&st.err, 0).len != 0);
    // The refusals are recorded, so the set does not ask for them again.
    f.settle();
    const row = onlySet(&f);
    try testing.expectEqual(@as(usize, 3), row.refused);
    try testing.expectEqual(@as(usize, 0), row.to_prepare);
    try testing.expect(f.sets.resumePath() == null);
}

test "a cancel during the prepare ends cancelled, and the set does not resume" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    fake_hold = true;
    defer fake_hold = false;

    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, 0);
    _ = adoptUntil(&f, baking);
    try testing.expect(f.h.prep.job != null);

    f.h.cancel();
    const st = adoptUntil(&f, runEnded);
    try testing.expectEqual(@as(u8, @backingInt(Outcome.cancelled)), st.outcome);
    try testing.expectEqual(@as(u8, 0), st.preparing);

    f.settle();
    try testing.expectEqual(@as(usize, 3), onlySet(&f).to_prepare);
    try testing.expect(f.sets.resumePath() == null);
    // Nothing starts it again on its own.
    f.h.adopt();
    try testing.expectEqual(@as(u8, 0), f.h.poll().preparing);
}

test "a managed set left unprepared is finished once the sets are read" {
    var f: ApplyFixture = undefined;
    fake_refuse = false;
    fake_hold = false;
    try f.init(&.{ "US500001", "US500002" }, &.{});
    defer f.deinit();
    f.h.baker = fake_baker;
    try testing.expectEqualStrings(f.dest, f.sets.resumePath().?);

    f.h.follow();
    for (0..5000) |_| {
        f.h.adopt();
        if (f.has("Charts/NOAA/US500002/US500002.pmtiles") and f.h.poll().preparing == 0) break;
        lock.sleepMs(1);
    }
    try testing.expect(f.has("Charts/NOAA/US500001/US500001.pmtiles"));
    try testing.expectEqual(@as(u8, 0), f.h.poll().preparing);
    // No run was ordered, so none is numbered.
    try testing.expectEqual(@as(u32, 0), f.h.poll().run);
}

// ---- a download an earlier process left ------------------------------------

fn unfinishedOf(f: *ApplyFixture) []const u8 {
    return f.store.text(settings.group_chartsets, Handle.unfinished_key) orelse "(none)";
}

fn oneCame(st: State) bool {
    return st.done == 1;
}

/// Order district 5, answer its first cell, and let the process end there. A
/// new handle stands in its place, and with `first` the set is not on the
/// list, as in a first download.
fn endInTheMiddle(f: *ApplyFixture, first: bool) !void {
    const alloc = testing.allocator;
    if (first) _ = f.sets.remove(f.dest);
    f.h.download(&.{5}, f.dest, false);
    try testing.expectEqual(@as(usize, 3), f.rec.ids.items.len);
    const zip = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US500001/US500001.000", .data = "cell" }});
    defer alloc.free(zip);
    f.h.respondChunk(f.rec.ids.items[0], zip, 200, true);
    _ = adoptUntil(f, oneCame);
    // Half of the second file is there.
    f.h.respondChunk(f.rec.ids.items[1], "half", 200, false);
    f.h.deinit();
    try testing.expectEqualStrings("d5", unfinishedOf(f));
    f.rec.deinit();
    f.rec = .{ .alloc = alloc };
    f.h = Handle.init(alloc);
    f.h.store = f.store;
    f.h.sets = f.sets;
    f.h.svc.cat = try noaa.parse(alloc, apply_xml);
    f.h.svc.phase = .ready;
    f.h.setProvider(Recorder.get, null, null, &f.rec);
    // A process reads its sets as it starts.
    _ = f.sets.rescan(f.dest);
    f.settle();
    f.h.baker = fake_baker;
    f.h.follow();
}

fn askedAgain(st: State) bool {
    return st.phase == @backingInt(Phase.downloading);
}

test "a download that a process left goes on with the charts that are not there" {
    for ([_]bool{ false, true }) |first| {
        var f: ApplyFixture = undefined;
        try prepareFixture(&f);
        defer f.deinit();
        try endInTheMiddle(&f, first);
        // With no word from the shell nothing starts.
        f.h.adopt();
        try testing.expectEqual(@as(usize, 0), f.rec.ids.items.len);
        // A picker ticks the water that was asked for, and no other.
        try testing.expectEqual(@as(u8, 1), f.h.regionState("d5").?.on_its_way);
        try testing.expectEqual(@as(u8, 0), f.h.regionState("d5").?.recorded);
        try testing.expectEqual(@as(u8, 0), f.h.regionState("d7").?.on_its_way);

        f.h.@"resume"(f.dest);
        _ = adoptUntil(&f, askedAgain);
        try testing.expectEqual(@as(usize, 2), f.rec.urls.items.len);
        for (f.rec.urls.items) |u| try testing.expect(std.mem.indexOf(u8, u, "US500001") == null);
        try respondCells(&f, 0);
        const st = adoptUntil(&f, runEnded);
        try testing.expectEqual(@as(u8, @backingInt(Outcome.finished)), st.outcome);
        // The one that came before is prepared with the other two.
        f.settle();
        try testing.expectEqual(@as(usize, 3), onlySet(&f).charts);
        try testing.expectEqualStrings("(none)", unfinishedOf(&f));
        try testing.expectEqual(@as(u8, 0), f.h.regionState("d5").?.on_its_way);
        try testing.expectEqual(@as(u8, 1), f.h.regionState("d5").?.recorded);
        try testing.expect(!f.has("NOAA/US500002.zip.part"));
    }
}

test "a stop and a finished download leave nothing to go on with" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    f.h.download(&.{5}, f.dest, false);
    try testing.expectEqualStrings("d5", unfinishedOf(&f));
    f.h.cancel();
    try testing.expectEqualStrings("(none)", unfinishedOf(&f));

    const from = f.rec.ids.items.len;
    f.h.download(&.{5}, f.dest, false);
    try respondCells(&f, from);
    _ = adoptUntil(&f, runEnded);
    try testing.expectEqualStrings("(none)", unfinishedOf(&f));
    const asked = f.rec.ids.items.len;
    f.h.@"resume"(f.dest);
    f.h.adopt();
    try testing.expectEqual(asked, f.rec.ids.items.len);
}

test "with no connection the rest waits for the next start, and what is there is prepared" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    try endInTheMiddle(&f, true);
    f.h.@"resume"(f.dest);
    _ = adoptUntil(&f, askedAgain);
    for (f.rec.ids.items) |id| f.h.respondChunk(id, "", 0, true);
    for (0..5000) |_| {
        f.h.adopt();
        if (f.has("Charts/NOAA/US500001/US500001.pmtiles") and f.h.poll().preparing == 0) break;
        lock.sleepMs(1);
    }
    try testing.expect(f.has("Charts/NOAA/US500001/US500001.pmtiles"));
    try testing.expectEqualStrings("d5", unfinishedOf(&f));
}

test "a chart the server does not have is not asked for at each start" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    f.h.download(&.{5}, f.dest, false);
    for (f.rec.ids.items) |id| f.h.respondChunk(id, "", 404, true);
    _ = adoptUntil(&f, runEnded);
    f.h.adopt();
    try testing.expectEqualStrings("(none)", unfinishedOf(&f));
}

// ---- charts that load by themselves -------------------------------------------

/// A view over the water of the cells 1 to 3 of apply_xml, and one over cell 4.
const look_south: noaa.View = .{ .zoom = 13, .box = .{ .start = -70, .width = 0.4, .south = 1.0, .north = 2.5, .known = true } };
const look_north: noaa.View = .{ .zoom = 13, .box = .{ .start = -70, .width = 0.4, .south = 5.0, .north = 5.4, .known = true } };

/// The names that the requests from `from` on ask for, with a space after each.
fn lookAsked(f: *ApplyFixture, from: usize, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    for (f.rec.urls.items[from..]) |u| w.print("{s} ", .{std.fs.path.stem(u)}) catch break;
    return w.buffered();
}

/// NOAA sends the chart of request `i`, and the unpack thread stores it.
fn lookSend(f: *ApplyFixture, i: usize) !void {
    const name = std.fs.path.stem(f.rec.urls.items[i]);
    var buf: [64]u8 = undefined;
    const zip = try encunpack.testZip(testing.allocator, &.{.{ .name = try std.fmt.bufPrint(&buf, "ENC_ROOT/{0s}/{0s}.000", .{name}), .data = "cell" }});
    defer testing.allocator.free(zip);
    const before = f.h.svc.done;
    f.h.respondChunk(f.rec.ids.items[i], zip, 200, true);
    for (0..2000) |_| {
        f.h.adopt();
        if (f.h.svc.done != before or f.h.svc.run_look == false) return;
        lock.sleepMs(1);
    }
    return error.NotStored;
}

/// The sets read the disk again, as they do after a prepare.
fn lookScan(f: *ApplyFixture) void {
    _ = f.sets.rescan(f.dest);
    f.settle();
    f.h.look_due = true;
    f.h.adopt();
}

fn lookSays(f: *ApplyFixture) Looking {
    return @fromBackingInt(f.h.poll().look);
}

test "a view gets the charts that it lacks, two at a time, and then no more" {
    var f: ApplyFixture = undefined;
    try f.init(&.{"US500002"}, &.{});
    defer f.deinit();
    var buf: [256]u8 = undefined;

    f.h.look(look_south, f.dest);
    try testing.expectEqualStrings("US500003 US500001 ", lookAsked(&f, 0, &buf));
    try testing.expectEqual(Looking.getting, lookSays(&f));
    try testing.expectEqual(2, f.h.poll().look_missing);
    var lacks: [1]Missing = undefined;
    try testing.expectEqual(2, f.h.lookMissing(&lacks));
    try testing.expect(lacks[0].on_its_way == 1 and lacks[0].scale == 20000);

    try lookSend(&f, 0);
    try lookSend(&f, 1);
    lookScan(&f);
    try testing.expectEqual(Looking.done, lookSays(&f));
    try testing.expectEqual(0, f.h.poll().look_missing);
    // The same view, and a look from far away, ask for nothing.
    f.h.look(look_south, f.dest);
    var far = look_north;
    far.zoom = 8;
    f.h.look(far, f.dest);
    try testing.expectEqual(2, f.rec.ids.items.len);
    // What a person chose is as it was.
    try testing.expectEqualStrings("(none)", f.record());
}

test "a look leaves the last room of the device alone, and goes on when there is more" {
    var f: ApplyFixture = undefined;
    try f.init(&.{"US500002"}, &.{});
    defer f.deinit();
    const Disk = struct {
        var left: ?u64 = 0;
        fn room(_: []const u8) ?u64 {
            return left;
        }
    };
    f.h.room = Disk.room;

    Disk.left = f.h.svc.lookNeeds(&.{}) + 5999;
    f.h.look(look_south, f.dest);
    try testing.expectEqual(0, f.rec.ids.items.len);
    try testing.expectEqual(Looking.full, lookSays(&f));
    try testing.expectEqual(2, f.h.poll().look_missing);
    try testing.expect(f.h.poll().look_wait_s > 0);
    // Two charts of 1000 bytes each fit now.
    Disk.left = Disk.left.? + 1;
    f.h.look_again_at = 0;
    f.h.look(look_south, f.dest);
    try testing.expectEqual(2, f.rec.ids.items.len);
    try testing.expectEqual(Looking.getting, lookSays(&f));
}

test "a look with no folder says what the view lacks, and asks for nothing" {
    var f: ApplyFixture = undefined;
    try f.init(&.{"US500002"}, &.{});
    defer f.deinit();

    f.h.look(look_south, "");
    try testing.expectEqual(0, f.rec.ids.items.len);
    try testing.expectEqual(Looking.off, lookSays(&f));
    try testing.expectEqual(2, f.h.poll().look_missing);
    var lacks: [2]Missing = undefined;
    try testing.expectEqual(2, f.h.lookMissing(&lacks));
    try testing.expect(lacks[0].on_its_way == 0 and lacks[1].on_its_way == 0);
    // The charts that were on their way stop.
    f.h.look(look_south, f.dest);
    try testing.expectEqual(2, f.rec.ids.items.len);
    f.h.look(look_south, "");
    try testing.expectEqual(2, f.rec.ids.items.len);
    try testing.expect(f.h.poll().phase != @backingInt(Phase.downloading));
    try testing.expectEqual(2, f.h.poll().look_missing);
    f.h.lookOff();
    try testing.expectEqual(0, f.h.poll().look_missing);
}

test "a look with no folder and no list reads no list from NOAA" {
    var h = Handle.init(testing.allocator);
    defer h.deinit();
    h.look(look_south, "");
    try testing.expect(!h.svc.catalog_inflight);
    try testing.expectEqual(0, h.poll().look_missing);
}

test "a new view takes the place of what waits, and not of what is on its way" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    var buf: [256]u8 = undefined;

    f.h.look(look_south, f.dest);
    try testing.expectEqual(LOOK_INFLIGHT, f.rec.ids.items.len);
    try testing.expectEqual(3, f.h.poll().total);
    f.h.look(look_north, f.dest);
    try testing.expectEqual(3, f.h.poll().total);
    try testing.expectEqual(3000, f.h.poll().bytes_total);
    try lookSend(&f, 0);
    try testing.expectEqualStrings("US500004 ", lookAsked(&f, 2, &buf));
}

test "a look waits longer after each fault, and a chart that NOAA does not have is asked for one time" {
    var f: ApplyFixture = undefined;
    try f.init(&.{ "US500001", "US500002", "US500003" }, &.{});
    defer f.deinit();

    f.h.look(look_north, f.dest);
    f.h.respondChunk(f.rec.ids.items[0], "", 0, true);
    f.h.adopt();
    try testing.expectEqual(Looking.network, lookSays(&f));
    var lack: [1]Missing = undefined;
    try testing.expectEqual(1, f.h.lookMissing(&lack));
    try testing.expectEqual(0, lack[0].on_its_way);
    const first = f.h.poll().look_wait_s;
    try testing.expect(first > 25 and first <= 30);
    // Moving the chart does not ask sooner.
    f.h.look(look_north, f.dest);
    f.h.adopt();
    try testing.expectEqual(1, f.rec.ids.items.len);
    try testing.expectEqual(Looking.network, lookSays(&f));

    f.h.look_again_at = clock.ticksMs();
    f.h.adopt();
    try testing.expectEqual(2, f.rec.ids.items.len);
    f.h.respondChunk(f.rec.ids.items[1], "", 503, true);
    f.h.adopt();
    try testing.expectEqual(Looking.refused, lookSays(&f));
    try testing.expect(f.h.poll().look_wait_s > first);

    f.h.look_again_at = clock.ticksMs();
    f.h.adopt();
    f.h.respondChunk(f.rec.ids.items[2], "", 404, true);
    f.h.adopt();
    f.h.look(look_north, f.dest);
    try testing.expectEqual(3, f.rec.ids.items.len);
    try testing.expectEqual(Looking.done, lookSays(&f));
    try testing.expectEqual(1, f.h.poll().look_missing);
}

test "a chart that came and is still not there is not loaded again and again" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    f.h.look(look_north, f.dest);
    try lookSend(&f, 0);
    try f.tmp.dir.deleteTree(ApplyFixture.io, "NOAA");
    try f.tmp.dir.createDirPath(ApplyFixture.io, "NOAA");
    lookScan(&f);
    lookScan(&f);
    try testing.expectEqual(1, f.rec.ids.items.len);
}

test "a look stops for a person, and gives way to what a person orders" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    var buf: [256]u8 = undefined;

    f.h.look(look_north, f.dest);
    f.h.cancel();
    lookScan(&f);
    try testing.expectEqual(1, f.rec.ids.items.len);
    // The next view goes on.
    f.h.look(look_north, f.dest);
    try testing.expectEqual(2, f.rec.ids.items.len);

    _ = f.h.apply(&.{5}, f.dest, false);
    try testing.expectEqualStrings("US500001 US500002 US500003 ", lookAsked(&f, 2, &buf));
    try testing.expectEqual(0, f.h.poll().look_run);
    f.h.adopt();
    try testing.expectEqual(5, f.rec.ids.items.len);
    // Chosen waters stay chosen when the looks end.
    f.h.lookOff();
    try testing.expectEqual(Looking.off, lookSays(&f));
    try testing.expectEqualStrings("d5", f.record());
    try testing.expectEqual(5, f.h.svc.reqs.items.len + 2);
}

test "with no look nothing loads by itself" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    lookScan(&f);
    f.h.lookOff();
    f.h.adopt();
    try testing.expectEqual(0, f.rec.ids.items.len);
    try testing.expectEqual(Looking.off, lookSays(&f));
}

test "a chart of a look is missing until it is prepared, and a fault does not stop the preparing" {
    var f: ApplyFixture = undefined;
    try prepareFixture(&f);
    defer f.deinit();
    fake_hold = true;
    defer fake_hold = false;

    f.h.look(look_south, f.dest);
    try lookSend(&f, 0);
    // The other two do not come. What came is prepared all the same.
    f.h.respondChunk(f.rec.ids.items[1], "", 0, true);
    f.h.adopt();
    try lookSend(&f, 2);
    const st = adoptUntil(&f, baking);
    try testing.expectEqual(2, st.to_prepare);
    try testing.expectEqual(Looking.network, lookSays(&f));
    try testing.expectEqual(3, st.look_missing);

    // The bake goes on over a new view, which asks for nothing before its end.
    f.h.look_again_at = clock.ticksMs();
    f.h.look(look_north, f.dest);
    f.h.adopt();
    try testing.expectEqual(3, f.rec.ids.items.len);
    try testing.expectEqual(Looking.getting, lookSays(&f));
    f.h.look(look_south, f.dest);
    fake_hold = false;
    f.h.cancel();
    _ = adoptUntil(&f, runEnded);
    f.h.look(look_south, f.dest);
    try testing.expectEqual(1, f.h.poll().look_missing);
}

/// An inventory reporting the cells 1 and 4 of apply_xml at edition 1.
fn editionsOne(_: ?*anyopaque, alloc: std.mem.Allocator, path: []const u8, out: *std.ArrayList(library.InventoryRow)) bool {
    for ([_][]const u8{ "US500001", "US500004" }) |name| {
        out.append(alloc, .{
            .path = std.fmt.allocPrint(alloc, "{s}/{s}.000", .{ path, name }) catch return false,
            .name = alloc.dupe(u8, name) catch return false,
            .kind = .source,
            .bytes = 4096,
            .edition = 1,
        }) catch return false;
    }
    return true;
}

test "a look gets the missing charts, then the new editions of the view, and the other ones in a run of their own" {
    const alloc = testing.allocator;
    var f = try SetsFixture.init(editionsOne);
    defer f.deinit();
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    var h = Handle.init(alloc);
    defer h.deinit();
    h.sets = f.sets;
    const xml = try std.mem.replaceOwned(u8, alloc, apply_xml, "<edtn>1</edtn>", "<edtn>2</edtn>");
    defer alloc.free(xml);
    h.svc.cat = try noaa.parse(alloc, xml);
    h.svc.phase = .ready;
    h.setProvider(Recorder.get, null, null, &rec);
    const a = try f.folder("A", &.{ "US500001.000", "US500004.000" });
    defer alloc.free(a);
    _ = f.sets.add(a);
    _ = f.sets.setManaged(a, true);
    f.settle();

    // Cell 2 is not here, 4 is old and in the view, 1 is old and far away.
    var view = look_north;
    view.box.south = 2.3;
    h.look(view, a);
    var names: [4][]const u8 = undefined;
    for (h.svc.plan.items, 0..) |j, i| names[i] = j.name;
    try testing.expectEqual(3, h.svc.plan.items.len);
    try testing.expectEqualStrings("US500004", names[2]);
    try testing.expect(h.svc.plan.items[2].renews and !h.svc.plan.items[1].renews);
    // An old edition draws, so only the two that are not here are missing.
    try testing.expectEqual(2, h.poll().look_missing);

    // Over water with no chart there is time for the one that is far away.
    view.box.start = 10;
    h.look(view, a);
    try testing.expectEqualStrings("US500001", h.svc.plan.items[2].name);
    try testing.expectEqual(0, h.poll().look_missing);
}

test "a chart with two panels is missing in each panel, and not between them" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    f.h.svc.cat.?.deinit();
    // The longitudes are as NOAA writes them west of the 180th meridian.
    f.h.svc.cat = try noaa.parse(testing.allocator,
        \\<EncProductCatalog><cell><name>US5TK2J2</name><cscale>20000</cscale><edtn>1</edtn><updn>0</updn>
        \\<zipfile_location>https://x/US5TK2J2.zip</zipfile_location><zipfile_size>1000</zipfile_size>
        \\<panel><vertex><lat>11.10</lat><long>-190.42</long></vertex><vertex><lat>11.13</lat><long>-190.40</long></vertex></panel>
        \\<panel><vertex><lat>11.23</lat><long>-190.26</long></vertex><vertex><lat>11.25</lat><long>-190.24</long></vertex></panel>
        \\</cell></EncProductCatalog>
    );
    var view: noaa.View = .{ .zoom = 15, .box = .{ .start = 169.66, .width = 0.01, .south = 11.1, .north = 11.25, .known = true } };
    f.h.look(view, f.dest);
    try testing.expectEqual(0, f.rec.ids.items.len);
    try testing.expectEqual(0, f.h.poll().look_missing);

    view.box.start = 169.5;
    view.box.width = 0.3;
    f.h.look(view, f.dest);
    try testing.expectEqual(1, f.rec.ids.items.len);
    try testing.expectEqual(1, f.h.poll().look_missing);
    var lacks: [2]Missing = undefined;
    try testing.expectEqual(2, f.h.lookMissing(&lacks));
    try testing.expectApproxEqAbs(169.58, lacks[0].box.west, 1e-6);
    try testing.expectApproxEqAbs(169.60, lacks[0].box.east, 1e-6);
    try testing.expectApproxEqAbs(169.74, lacks[1].box.west, 1e-6);
}

test "that charts load by themselves is off, and is kept" {
    var f = try SetsFixture.init(null);
    defer f.deinit();
    var h = Handle.init(testing.allocator);
    defer h.deinit();
    h.store = f.store;
    try testing.expect(!h.looks());
    h.setLooks(true);
    var next = Handle.init(testing.allocator);
    defer next.deinit();
    next.store = f.store;
    try testing.expect(next.looks());
    next.setLooks(false);
    try testing.expect(!h.looks());
}

test "a look that a person stopped is not done, and neither is one with a chart that NOAA does not have" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    f.h.look(look_north, f.dest);
    f.h.cancel();
    f.h.adopt();
    f.h.adopt();
    try testing.expectEqual(Looking.stopped, lookSays(&f));
    try testing.expectEqual(1, f.h.poll().look_missing);
    f.h.look(look_north, f.dest);
    try testing.expectEqual(Looking.getting, lookSays(&f));
}

test "a look reads a new list when the one of this device is older than a day" {
    var f: ApplyFixture = undefined;
    try f.init(&.{}, &.{});
    defer f.deinit();
    const wall = @divFloor(clock.wallMs(), 1000);
    f.h.svc.checked_at = wall - 60 * 60;
    f.h.look(look_north, f.dest);
    try testing.expectEqual(1, f.rec.ids.items.len);
    f.h.cancel();
    f.h.svc.checked_at = wall - 30 * 24 * 60 * 60;
    f.h.look(look_north, f.dest);
    try testing.expect(std.mem.endsWith(u8, f.rec.urls.items[1], ".xml"));
    // It does not come. The old list serves, and the next look does not ask again.
    f.h.respondChunk(f.rec.ids.items[1], "", 0, true);
    f.h.adopt();
    f.h.look(look_north, f.dest);
    try testing.expectEqualStrings("US500004", std.fs.path.stem(f.rec.urls.items[2]));
    try testing.expectEqual(3, f.rec.urls.items.len);
}

// ---- the signed list of a store ---------------------------------------------

/// The last request of a recorder
const LastAsk = struct {
    fn url(r: *const Recorder) []const u8 {
        return r.urls.items[r.urls.items.len - 1];
    }
    fn answer(s: *Service, r: *const Recorder, bytes: []const u8, status: c_int) void {
        s.respond(r.ids.items[r.ids.items.len - 1], bytes, status);
        s.adopt();
    }
};

/// A chart that is whole says its edition in the first letters: "7.3 ...".
fn testEdition(path: [*:0]const u8) ?encunpack.Edition {
    const bytes = testRead(testing.allocator, std.mem.span(path)) catch return null;
    defer testing.allocator.free(bytes);
    var it = std.mem.tokenizeAny(u8, bytes, ". ");
    return .{
        .edition = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null,
        .update = std.fmt.parseInt(u32, it.next() orelse return null, 10) catch return null,
    };
}
fn testReads(path: [*:0]const u8) encunpack.Reads {
    const bytes = testRead(testing.allocator, std.mem.span(path)) catch return .not;
    defer testing.allocator.free(bytes);
    return if (std.mem.indexOf(u8, bytes, "cut") == null) .whole else .part;
}

test "a store gives a head, then the index that it names, and the next start needs no network" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer alloc.free(root);
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    const zip = "a zip";
    const old = try chartstore.testList(alloc, 42, 1500, &.{.{ .name = "US5MD1MC", .zip = zip }});
    defer alloc.free(old.index);
    const new = try chartstore.testList(alloc, 43, 1600, &.{ .{ .name = "US5MD1MC", .edition = 2, .zip = zip }, .{ .name = "US5MD1ND", .zip = zip } });
    defer alloc.free(new.index);
    {
        var s = Service.init(alloc);
        defer s.deinit();
        s.store = chartstore.test_store;
        s.setProvider(Recorder.get, null, null, &rec);
        s.refresh();
        try testing.expectEqualStrings("https://store.example/head", LastAsk.url(&rec));
        LastAsk.answer(&s, &rec, &old.head, 200);
        try testing.expect(s.catalog_inflight and !s.haveCatalog());
        try testing.expect(std.mem.startsWith(u8, LastAsk.url(&rec), "https://store.example/i/"));
        LastAsk.answer(&s, &rec, old.index, 200);
        try testing.expect(!s.catalog_inflight and s.haveCatalog() and s.catalog_err.len == 0);
        try testing.expectEqual(1500, s.snapshot().store_looked_at);
        try testing.expectEqual(1, s.snapshot().store);

        // The store looked again and found nothing: a new head on the same index.
        const again = try chartstore.testList(alloc, 43, 1550, &.{.{ .name = "US5MD1MC", .zip = zip }});
        defer alloc.free(again.index);
        const reads = s.fresh_reads;
        const asked = rec.ids.items.len;
        s.refresh();
        LastAsk.answer(&s, &rec, &again.head, 200);
        try testing.expectEqual(asked + 1, rec.ids.items.len);
        try testing.expectEqual(reads + 1, s.fresh_reads);
        try testing.expectEqual(1550, s.snapshot().store_looked_at);

        // What is older, false, or cut off changes nothing here.
        var false_index = try alloc.dupe(u8, new.index);
        defer alloc.free(false_index);
        false_index[60] ^= 1;
        var next = new.head;
        for ([_]struct { []const u8, []const u8 }{ .{ &old.head, "" }, .{ next[0..319], "" }, .{ "<html>", "" } }) |bad| {
            s.refresh();
            LastAsk.answer(&s, &rec, bad[0], 200);
            try testing.expect(s.catalog_err.len > 0 and !s.catalog_inflight);
            try testing.expectEqual(1, s.cat.?.cells.len);
        }
        next = try chartstore.testHead(44, 1600, new.index);
        for ([_][]const u8{ false_index, new.index[0..40], "" }) |bad| {
            s.refresh();
            LastAsk.answer(&s, &rec, &next, 200);
            LastAsk.answer(&s, &rec, bad, 200);
            try testing.expect(s.catalog_err.len > 0 and !s.catalog_inflight);
            try testing.expectEqual(1, s.cat.?.cells.len);
            try testing.expectEqual(1550, s.snapshot().store_looked_at);
        }
        s.refresh();
        LastAsk.answer(&s, &rec, &next, 200);
        LastAsk.answer(&s, &rec, new.index, 200);
        try testing.expect(s.catalog_err.len == 0);
        try testing.expectEqual(2, s.cat.?.cells.len);
    }
    // At the next start the list is here, and an older one is still refused.
    {
        var s = Service.init(alloc);
        defer s.deinit();
        s.store = chartstore.test_store;
        s.loadCachedCatalog();
        try testing.expectEqual(2, s.cat.?.cells.len);
        s.setProvider(Recorder.get, null, null, &rec);
        s.refresh();
        LastAsk.answer(&s, &rec, &old.head, 200);
        try testing.expect(s.catalog_err.len > 0);
    }
    // Another root key, as after a new version of the app: nothing of the old one counts.
    var s = Service.init(alloc);
    defer s.deinit();
    s.store = .{ .base = "https://store.example", .root = @splat(7) };
    s.loadCachedCatalog();
    try testing.expect(!s.haveCatalog());
}

test "the first state names the store of the build" {
    const f = try SetsFixture.init(null);
    defer {
        var x = f;
        x.deinit();
    }
    var h = Handle.init(testing.allocator);
    defer h.deinit();
    h.sets = f.sets;
    h.svc.store = chartstore.test_store;
    h.svc.store_is_test = true;
    h.follow();
    // The app looks at it before there is a loader: a release with a key for tests ends then.
    try testing.expectEqual(@as(u8, @backingInt(Source.tests)), h.poll().store);
}

test "a list that is not written whole leaves the one before, with what NOAA cancelled" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [128]u8 = undefined;
    const kept = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}/kept", .{tmp.sub_path});
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    const old = try chartstore.testList(alloc, 42, 1500, &.{ .{ .name = "US5MD1MC", .zip = "a zip" }, .{ .name = "US5MD1ND", .state = 2, .edition = 0 } });
    defer alloc.free(old.index);
    const new = try chartstore.testList(alloc, 43, 1600, &.{ .{ .name = "US5MD1MC", .edition = 2, .zip = "a zip" }, .{ .name = "US5MD1ND", .state = 2, .edition = 0 } });
    defer alloc.free(new.index);
    const start = struct {
        /// A start with no network finds the list of this time, and the cancelled chart.
        fn finds(dir: []const u8, looked: i64) !void {
            var s = Service.init(testing.allocator);
            defer s.deinit();
            s.store = chartstore.test_store;
            s.kept_dir = dir;
            s.loadCachedCatalog();
            try testing.expectEqual(1, s.cat.?.cancelled.len);
            try testing.expectEqualStrings("US5MD1ND", s.cat.?.cancelled[0]);
            try testing.expectEqual(looked, s.storeLooked());
        }
    };
    var s = Service.init(alloc);
    defer s.deinit();
    s.store = chartstore.test_store;
    s.kept_dir = kept;
    s.setProvider(Recorder.get, null, null, &rec);
    s.refresh();
    LastAsk.answer(&s, &rec, &old.head, 200);
    LastAsk.answer(&s, &rec, old.index, 200);
    try start.finds(kept, 1500);
    // The new one does not get to its name: here a folder has the name to write to first.
    try tmp.dir.createDirPath(testing.io, "kept/chart-store.list.new");
    s.refresh();
    LastAsk.answer(&s, &rec, &new.head, 200);
    LastAsk.answer(&s, &rec, new.index, 200);
    try testing.expectEqual(2, s.cat.?.cells[0].edition);
    try start.finds(kept, 1500);
    // The half of a file that a lost power leaves there counts for nothing.
    try tmp.dir.deleteDir(testing.io, "kept/chart-store.list.new");
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "kept/chart-store.list.new", .data = new.head[0..200] });
    try start.finds(kept, 1500);
    s.refresh();
    const later = try chartstore.testHead(44, 1700, new.index);
    LastAsk.answer(&s, &rec, &later, 200);
    // This head has the index that is known, and the disk has the one before. The two are
    // never joined: the index comes again.
    try start.finds(kept, 1500);
    LastAsk.answer(&s, &rec, new.index, 200);
    try start.finds(kept, 1700);
}

test "a chart from a store goes in only when it is the one that the list names" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try testCacheRoot(&tmp);
    defer alloc.free(root);
    var room: [128]u8 = undefined;
    const dest = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}/charts", .{tmp.sub_path});
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();

    const good = try encunpack.testZip(alloc, &.{.{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "7.3 good" }});
    defer alloc.free(good);
    const Case = struct { files: []const encunpack.TestEntry, comes: bool = false };
    for ([_]Case{
        .{ .files = &.{ .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "8.1 new" }, .{ .name = "ENC_ROOT/US5MD1MC/NOTE.TXT", .data = "a text" } }, .comes = true },
        .{ .files = &.{.{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "8.0 lacks one" }} },
        .{ .files = &.{.{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "8.1 cut" }} },
        .{ .files = &.{.{ .name = "ENC_ROOT/US5MD1ND/US5MD1ND.000", .data = "8.1 another" }} },
        .{ .files = &.{ .{ .name = "ENC_ROOT/US5MD1MC/US5MD1MC.000", .data = "8.1 two" }, .{ .name = "ENC_ROOT/US5MD1ND/US5MD1ND.000", .data = "8.1" } } },
        .{ .files = &.{.{ .name = "README.TXT", .data = "nothing" }} },
    }) |case| {
        const zip = try encunpack.testZip(alloc, case.files);
        defer alloc.free(zip);
        const list = try chartstore.testList(alloc, 42, 1500, &.{.{ .name = "US5MD1MC", .edition = 8, .update = 1, .zip = zip }});
        defer alloc.free(list.index);
        // The file as the list names it, one with another byte, one that is cut off, and
        // one with more behind it
        const other = try alloc.dupe(u8, zip);
        defer alloc.free(other);
        other[45] ^= 1;
        const more = try std.mem.concat(alloc, u8, &.{ zip, "x" });
        defer alloc.free(more);
        for ([_][]const u8{ zip, other, zip[0 .. zip.len - 1], more }, 0..) |sent, i| {
            const io = std.Io.Threaded.global_single_threaded.io();
            std.Io.Dir.cwd().deleteTree(io, dest) catch {};
            try encunpack.makeDir(dest);
            var path: [256]u8 = undefined;
            const old = try std.fmt.bufPrint(&path, "{s}/old.zip", .{dest});
            try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = old, .data = good });
            _ = try encunpack.unpack(alloc, old, dest, &.{}, null);

            var s = Service.init(alloc);
            defer s.deinit();
            s.store = chartstore.test_store;
            s.reader = testReads;
            s.editions = testEdition;
            s.setProvider(Recorder.get, null, null, &rec);
            const head = try chartstore.Head.read(&list.head, s.store.?.root, .{}, null);
            s.cat = try chartstore.readIndex(alloc, list.index, &head, s.store.?.base);
            s.phase = .ready;
            s.startUpdate(&.{.{ .name = "US5MD1MC", .edition = 7, .update = 3 }}, dest);
            try testing.expect(std.mem.startsWith(u8, LastAsk.url(&rec), "https://store.example/z/"));
            s.respond(rec.ids.items[rec.ids.items.len - 1], sent, 200);
            while (s.phase == .downloading) {
                s.adopt();
                lock.sleepMs(1);
            }
            const comes = case.comes and i == 0;
            const has = try testRead(alloc, try std.fmt.bufPrint(&path, "{s}/ENC_ROOT/US5MD1MC/US5MD1MC.000", .{dest}));
            defer alloc.free(has);
            try testing.expectEqualStrings(if (comes) "8.1 new" else "7.3 good", has);
            try testing.expectEqual(if (comes) Outcome.finished else Outcome.failed, s.outcome);
            try testing.expectEqual(comes, s.snapshot().err[0] == 0 and s.failed == 0);
            try testing.expect(!testExists(try std.fmt.bufPrint(&path, "{s}/ENC_ROOT/US5MD1ND", .{dest})));
            // The chart says that it was checked, and only the one that came.
            const cell = try std.fmt.bufPrint(&path, "{s}/ENC_ROOT/US5MD1MC", .{dest});
            const proof = encunpack.Origin.read(cell);
            try testing.expectEqual(comes, proof != null);
            if (proof) |o| {
                var hash: [32]u8 = undefined;
                std.crypto.hash.sha2.Sha256.hash(zip, &hash, .{});
                try testing.expectEqualSlices(u8, &hash, &o.hash);
                try testing.expectEqualSlices(u8, &s.store.?.root, &o.root);
                try testing.expectEqual(encunpack.Edition{ .edition = 8, .update = 1 }, o.edition);
                try testing.expect(o.at > 1_700_000_000);
                // The next one comes from NOAA, and nobody compared it with a list.
                try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "{s}/next.zip", .{dest}), .data = good });
                _ = try encunpack.unpack(alloc, try std.fmt.bufPrint(&path, "{s}/next.zip", .{dest}), dest, &.{}, null);
                try testing.expect(encunpack.Origin.read(try std.fmt.bufPrint(&path, "{s}/ENC_ROOT/US5MD1MC", .{dest})) == null);
            }
            try testing.expect(!testExists(try std.fmt.bufPrint(&path, "{s}/US5MD1MC.zip.part", .{dest})));
        }
    }
}

test "a water of a store comes chart by chart, and no file of a district" {
    const alloc = testing.allocator;
    var charts: [60]chartstore.TestChart = undefined;
    var names: [60][8]u8 = undefined;
    for (&charts, &names, 0..) |*c, *n, i| {
        _ = try std.fmt.bufPrint(n, "US5AA{d:0>3}", .{i});
        c.* = .{ .name = n, .zip = "a zip", .districts = noaa.bitOf(5) };
    }
    const list = try chartstore.testList(alloc, 42, 1500, &charts);
    defer alloc.free(list.index);
    const head = try chartstore.Head.read(&list.head, chartstore.test_store.root, .{}, null);
    var cat = try chartstore.readIndex(alloc, list.index, &head, "https://store.example");
    defer cat.deinit();
    const plan = try noaa.planFetches(alloc, &cat, &.{5}, &.{}, false);
    defer alloc.free(plan);
    try testing.expectEqual(60, plan.len);
    for (plan) |p| try testing.expect(p.cell != null);
}

test "a chart that the store has no file of is named, and its water is whole without it" {
    const alloc = testing.allocator;
    const list = try chartstore.testList(alloc, 42, 1500, &.{
        .{ .name = "US5MD1MC", .zip = "a zip", .districts = noaa.bitOf(5) },
        .{ .name = "US5MD1ND", .state = 4, .edition = 0, .districts = noaa.bitOf(5) },
    });
    defer alloc.free(list.index);
    var h = Handle.init(alloc);
    defer h.deinit();
    h.svc.store = chartstore.test_store;
    h.cache_read = true;
    const head = try chartstore.Head.read(&list.head, chartstore.test_store.root, .{}, null);
    h.svc.cat = try chartstore.readIndex(alloc, list.index, &head, "https://store.example");
    try testing.expectEqual(1, h.regionState("d5").?.cells);
    try testing.expectEqual(1, h.cost(&.{5}).?.cells);
    var out: [2]Name = undefined;
    try testing.expectEqual(1, h.namesOf(.absent, "d5", &out));
    try testing.expectEqualStrings("US5MD1ND", std.mem.sliceTo(&out[0].text, 0));
    // Only the count, a water with no such chart, and no water at all
    try testing.expectEqual(1, h.namesOf(.absent, "d5", &.{}));
    try testing.expectEqual(0, h.namesOf(.absent, "d17", &out));
    try testing.expectEqual(0, h.namesOf(.absent, "", &out));
    // NOAA itself has no such list.
    h.svc.store = null;
    try testing.expectEqual(0, h.namesOf(.absent, "d5", &out));
}

test "a store that wants fewer requests gets them later, and never too many" {
    const alloc = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var room: [128]u8 = undefined;
    const dest = try std.fmt.bufPrint(&room, ".zig-cache/tmp/{s}/charts", .{tmp.sub_path});
    var rec = Recorder{ .alloc = alloc };
    defer rec.deinit();
    const list = try chartstore.testList(alloc, 42, 1500, &.{ .{ .name = "US5MD1MC", .edition = 2, .zip = "a zip" }, .{ .name = "US5MD1ND", .edition = 2, .zip = "a zip" } });
    defer alloc.free(list.index);
    var s = Service.init(alloc);
    defer s.deinit();
    s.store = chartstore.test_store;
    s.setProvider(Recorder.get, null, null, &rec);
    const head = try chartstore.Head.read(&list.head, s.store.?.root, .{}, null);
    s.cat = try chartstore.readIndex(alloc, list.index, &head, s.store.?.base);
    s.phase = .ready;
    // One request is left.
    s.asks = 1;
    s.asks_at = clock.ticksMs() + 1000;
    s.startUpdate(&.{ .{ .name = "US5MD1MC", .edition = 1, .update = 0 }, .{ .name = "US5MD1ND", .edition = 1, .update = 0 } }, dest);
    try testing.expectEqual(1, rec.ids.items.len);
    s.asks_at = clock.ticksMs() - 1000;
    s.adopt();
    try testing.expectEqual(2, rec.ids.items.len);
    // The store refuses: nothing goes out, and no chart failed.
    s.respond(rec.ids.items[0], "", 403);
    s.adopt();
    try testing.expect(s.phase == .downloading and s.failed == 0);
    try testing.expectEqual(2, rec.ids.items.len);
    s.quiet_until = 0;
    s.asks_at = clock.ticksMs() - 1000;
    s.adopt();
    try testing.expectEqual(3, rec.ids.items.len);
    try testing.expectEqualStrings(rec.urls.items[0], rec.urls.items[2]);
    // One that is refused each time fails at the end.
    for (0..20) |_| {
        if (s.phase != .downloading) break;
        s.respond(rec.ids.items[rec.ids.items.len - 1], "", 429);
        s.respond(rec.ids.items[1], "", 500);
        s.quiet_until = 0;
        s.asks_at = clock.ticksMs() - 1000;
        s.adopt();
        s.quiet_until = 0;
        s.asks_at = clock.ticksMs() - 1000;
        s.adopt();
    }
    try testing.expectEqual(Phase.ready, s.phase);
    try testing.expectEqual(2, s.failed);
}

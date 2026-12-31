//! The functions of the core that the new app calls (`include/`).
//!
//! The core and this app are two builds, so they meet only at the C
//! interface. A function that needs the chart is a field of
//! `Api`: the chart thread calls it through that table. The app gives it
//! `core`, and a test gives it a stand-in, so a test needs no GPU and no
//! library of the core.
//!
//! To use one more function: declare it at the end, add a field to `Api`
//! with the same signature, and give the field in `core`. Copy the signature
//! from the header, because the linker does not compare the two.

pub const Handle = opaque {};

/// `lookout_view`
pub const View = extern struct { lon: f64 = 0, lat: f64 = 0, zoom: f64 = 0, rotation_deg: f64 = 0 };

/// `lookout_frame_verdict`
pub const Verdict = enum(c_int) { render = 0, wait = 1, idle = 2, _ };

/// `lookout_frame`
pub const Frame = extern struct { verdict: Verdict, wait_ms: c_int, building: c_int };

/// `lookout_wake`
pub const WakeFn = *const fn (user: ?*anyopaque) callconv(.c) void;

/// `lookout_spot`: a place, with what the view says about it
pub const Spot = extern struct {
    lon: f64 = 0,
    lat: f64 = 0,
    zoom: f64 = 0,
    up_deg: f64 = 0,
    feet: c_int = 0,
    hidden: c_int = 0,
    step: c_int = 0,
    level: c_int = -1,
};

/// `lookout_picks`
pub const Picks = opaque {};
/// `lookout_pick_feature`
pub const Feature = extern struct {
    cls: Text,
    chart: Text,
    title: Text,
    subtitle: Text,
    chip: Text,
    footnote: Text,
    empty: c_int,
    raw: Text,
};
/// `lookout_pick_row`
pub const Row = extern struct { label: Text, value: Text, depth: c_int, file: c_int, picture: c_int };
/// A list of the core: the pointer, and the count behind `*usize`.
pub fn List(comptime T: type) type {
    return ?[*]const *const T;
}
pub const Text = ?[*:0]const u8;

/// `lookout_overlay_obj`
pub const Overlay = extern struct { id: Text = null, id_len: usize = 0, info: ?[*]const u8 = null, info_len: usize = 0, lon: f64 = 0, lat: f64 = 0 };

/// `lookout_marker`
pub const Marker = extern struct { id: u64 = 0, lon: f64 = 0, lat: f64 = 0, name: Text = null, name_len: usize = 0, dropped: i64 = 0 };

/// `lookout_alerts`
pub const Alerts = opaque {};
/// `lookout_alert_severity`
pub const Severity = enum(c_int) { notice = 0, warning = 1, alarm = 2, _ };
/// `lookout_alert`
pub const Alert = extern struct { id: u64, plugin: Text, title: Text, body: Text, severity: Severity, acknowledged: c_int, raised: i64, ended: i64 };

/// `lookout_plugins`
pub const Plugins = opaque {};
/// `lookout_plugin`
pub const Plugin = extern struct { id: Text, name: Text, version: Text, status: Text, origin: c_int, live: c_int };
/// `lookout_plugin_capability`
pub const Right = extern struct { name: Text, sentence: Text, granted: c_int };
/// `lookout_plugin_service`
pub const Service = extern struct { type: Text };
/// `lookout_plugin_setting_kind`
pub const SettingKind = enum(c_int) { number = 0, toggle = 1, text = 2, list = 3, _ };
/// `lookout_plugin_setting`
pub const Setting = extern struct {
    key: Text,
    label: Text,
    desc: Text = null,
    group: Text = null,
    kind: SettingKind,
    section: c_int = 0,
    unit: Text = null,
    min: f64 = 0,
    max: f64 = 0,
    default_number: f64 = 0,
    default_text: Text = null,
    placeholder: Text = null,
    optional: c_int = 0,
    max_text: usize = 0,
    footer: Text = null,
    empty: Text = null,
    add_label: Text = null,
    switch_key: Text = null,
    max_items: usize = 0,
    value: f64 = 0,
};
/// `lookout_plugin_item`
pub const Item = extern struct { id: Text };
/// `lookout_plugin_value`
pub const ItemValue = extern struct { key: Text, kind: SettingKind, number: f64, text: Text };

/// `lookout_tables`
pub const Tables = opaque {};
/// `lookout_table_rows`
pub const TableRows = opaque {};
/// `lookout_column_type`
pub const ColumnType = enum(c_int) { distance = 0, speed = 1, bearing = 2, duration = 3, number = 4, text = 5, flag = 6, _ };
/// `lookout_table_column`
pub const TableColumn = extern struct { key: Text, label: Text, type: ColumnType };
/// `lookout_table`
pub const Table = extern struct { plugin: Text, key: Text, title: Text, menu: Text, sort_key: Text, sort_ascending: c_int, at_lat: Text, at_lon: Text, open: c_int, rows: usize, seq: u64 };
/// `lookout_table_row`
pub const TableRow = extern struct { id: Text, band: i32, located: c_int, lon: f64 = 0, lat: f64 = 0 };
/// `lookout_table_cell_kind`
pub const CellKind = enum(c_int) { absent = 0, number = 1, text = 2, _ };
/// `lookout_table_cell`
pub const Cell = extern struct { type: ColumnType, kind: CellKind, number: f64 = 0, text: Text = null };

/// `lookout_store`, the settings file
pub const Store = opaque {};
/// `LOOKOUT_STORE_PLUGINS`
pub const store_plugins = "plugins.v1";
pub const store_view = "view";
pub const store_mariner = "mariner.v1";
/// Its key `boat` has the draft and the clearance under the keel, in meters.
pub const store_depths = "depths";
/// Its key `done` is 1 when a person went through the first start.
pub const store_setup = "setup";
pub const store_raster = "raster";

/// `lookout_chart_sets`, the charts on this device
pub const Sets = opaque {};
/// `lookout_chart_set`
pub const Set = extern struct {
    path: Text,
    title: Text = null,
    producer: Text = null,
    on: c_int = 1,
    managed: c_int = 0,
    scanned: c_int = 0,
    charts: usize = 0,
    pictures: usize = 0,
    unprepared: usize = 0,
    bytes: u64 = 0,
    band_lo: c_int = 0,
    band_hi: c_int = 0,
    held_back: usize = 0,
    to_prepare: usize = 0,
    refused: usize = 0,
    band_todo: [6]usize = @splat(0),
    band_count: [6]usize = @splat(0),
    outdated: usize = 0,
    unknown: usize = 0,
    incomplete: usize = 0,
};
/// `lookout_file_kind`
pub const FileKind = enum(c_int) { baked = 0, source = 1, update = 2, raster = 3, raster_source = 4, other = 5, _ };
/// `lookout_chart_file`
pub const File = extern struct {
    path: Text,
    name: Text,
    kind: FileKind,
    band: c_int = 0,
    band_name: Text = null,
    bytes: u64 = 0,
    scale: f64 = 0,
    located: c_int = 0,
    west: f64 = 0,
    south: f64 = 0,
    east: f64 = 0,
    north: f64 = 0,
    edition: u32 = 0,
    update: u32 = 0,
    stale: c_int = 0,
    incomplete: c_int = 0,
};
/// `lookout_area`
pub const Area = extern struct { west: f64, south: f64, east: f64, north: f64 };
/// `lookout_better`
pub const Better = extern struct { area: Area, on_its_way: u8 };
/// `lookout_bake`
pub const Bake = opaque {};
/// `lookout_bake_progress`
pub const Progress = extern struct {
    done: u32 = 0,
    total: u32 = 0,
    baked: u32 = 0,
    ok: c_int = 1,
    running: c_int = 0,
    chart: [64]u8 = @splat(0),
    why: [256]u8 = @splat(0),
    left_s: i32 = -1,
};
/// `lookout_prepare`
pub const Prepare = enum(c_int) { cell = 0, sheet = 1, lift = 2 };
/// `lookout_bake_item`
pub const BakeItem = extern struct { path: Text, name: Text, band: c_int, work: Prepare };

/// `lookout_noaa`, the charts of NOAA
pub const Noaa = opaque {};
/// `lookout_noaa_region`
pub const NoaaRegion = extern struct { id: Text, name: Text, blurb: Text = null, district: c_int = 0, west: f64, south: f64, east: f64, north: f64, panel: c_int = 0 };
/// `lookout_noaa_region_info`
pub const NoaaHeld = extern struct { cells: u32 = 0, held: u32 = 0, bytes: u64 = 0, held_bytes: u64 = 0, all_held: u8 = 0, recorded: u8 = 0, on_its_way: u8 = 0, ordered: u8 = 0, newer: u32 = 0, waiting: u32 = 0, older_engine: u32 = 0, ahead: u32 = 0, unknown: u32 = 0, same_at: i64 = 0 };
/// `LOOKOUT_NOAA_BEHIND` and the others
pub const NoaaNames = enum(c_int) { behind = 0, absent = 1, unloaded = 2, cancelled = 3 };
pub const NoaaName = extern struct { text: [12]u8 = @splat(0) };
pub const NoaaOrigin = extern struct {
    name: [64]u8 = @splat(0),
    edition: u32 = 0,
    update: u32 = 0,
    checked_at: i64 = 0,
    hash: [32]u8 = @splat(0),
    managed: u8 = 0,
    checked: u8 = 0,
    newer: u8 = 0,
    issued: [12]u8 = @splat(0),
    scale: u32 = 0,
    title: [128]u8 = @splat(0),
    loaded_at: i64 = 0,
};
/// `lookout_noaa_state`
pub const NoaaState = extern struct {
    phase: enum(u8) { idle = 0, reading = 1, ready = 2, loading = 3, _ } = .idle,
    have_catalog: u8 = 0,
    date: [16]u8 = @splat(0),
    checked_at: i64 = 0,
    catalog_cells: u32 = 0,
    total: u32 = 0,
    done: u32 = 0,
    failed: u32 = 0,
    bytes_total: u64 = 0,
    bytes_done: u64 = 0,
    err: [256]u8 = @splat(0),
    outcome: enum(u8) { none = 0, running = 1, done = 2, empty = 3, stopped = 4, failed = 5, refused = 6, _ } = .none,
    run: u32 = 0,
    retry: u8 = 0,
    removing: u8 = 0,
    remove_done: u32 = 0,
    remove_total: u32 = 0,
    preparing: u8 = 0,
    prepared: u32 = 0,
    to_prepare: u32 = 0,
    band_done: [6]u32 = @splat(0),
    band_total: [6]u32 = @splat(0),
    update_checking: u8 = 0,
    update_checked_at: i64 = 0,
    catalog_error: [256]u8 = @splat(0),
    prepare_left_s: i32 = -1,
    look: enum(u8) { off = 0, done = 1, getting = 2, network = 3, store = 4, refused = 5, stopped = 6, full = 7, _ } = .off,
    look_missing: u32 = 0,
    look_wait_s: u32 = 0,
    look_run: u8 = 0,
    store: enum(u8) { noaa = 0, store = 1, tests = 2, _ } = .noaa,
    store_looked_at: i64 = 0,
};

/// `lookout_depth_plan`: what a boat needs from the chart, in meters. The fields
/// from `draft` on are for the screen, in the unit of the person.
pub const DepthPlan = extern struct {
    draft_m: f64 = 0,
    clearance_m: f64 = 0,
    draft_rounded_m: f64 = 0,
    safety_depth_m: f64 = 0,
    shallow_contour_m: f64 = 0,
    safety_contour_m: f64 = 0,
    deep_contour_m: f64 = 0,
    draft: f64 = 0,
    clearance: f64 = 0,
    safety_depth: f64 = 0,
    safety_contour: f64 = 0,
    deep_contour: f64 = 0,
    clearances: [5]f64 = @splat(0),
    metres_per_unit: f64 = 1,
    draft_step: f64 = 0,
    draft_max: f64 = 0,
};
/// `lookout_depth_preview`: a seabed in a square of 1 by 1, with y down
pub const DepthPreview = extern struct {
    y: [4][49]f64 = @splat(@splat(0)),
    spot_x: [12]f64 = @splat(0),
    spot_y: [12]f64 = @splat(0),
    spot_sounding: [12]c_int = @splat(0),
    spot_bold: [12]c_int = @splat(0),
};

/// `tile57_mariner`, field for field. tile57 only adds new ones at the end, and
/// `rest` has room for them. `areas/mariner.zig` says which ones a person sets.
/// The app gives the others back as they were.
pub const Mariner = extern struct {
    scheme: c_int = 0,
    shallow_contour: f64 = 0,
    safety_contour: f64 = 0,
    deep_contour: f64 = 0,
    safety_depth: f64 = 0,
    four_shade_water: bool = false,
    depth_unit: c_int = 0,
    display_base: bool = false,
    display_standard: bool = false,
    display_other: bool = false,
    data_quality: bool = false,
    show_inform_callouts: bool = false,
    show_meta_bounds: bool = false,
    show_isolated_dangers_shallow: bool = false,
    boundary_style: c_int = 0,
    simplified_points: bool = false,
    show_full_sector_lines: bool = false,
    text_names: bool = false,
    show_light_descriptions: bool = false,
    text_other: bool = false,
    date_dependent: bool = false,
    highlight_date_dependent: bool = false,
    date_view: [9]u8 = @splat(0),
    ignore_scamin: bool = false,
    size_scale: f64 = 0,
    /// An address of the core. The app never reads it.
    viewing_groups_off: usize = 0,
    viewing_groups_off_len: u32 = 0,
    scamin_filter_gate: bool = false,
    show_overscale: bool = false,
    text_size_scale: f64 = 0,
    sounding_size_scale: f64 = 0,
    soundings: u8 = 0,
    device_scale: f64 = 0,
    chart_over_image: bool = false,
    preferred_language: [4]u8 = @splat(0),
    rest: [512]u8 = @splat(0),
};

/// What `links_read` gives: the charts by link.
pub const Links = opaque {};
pub const Link = extern struct { url: Text, name: Text };
pub const LinkState = extern struct { active: Text, attribution: Text, err: Text, busy: c_int, missing: c_int = 0, lacks: Text = "" };

pub const Api = struct {
    close: *const fn (*Handle) callconv(.c) void,
    resize: *const fn (*Handle, u32, u32) callconv(.c) c_int,
    set_pixel_density: *const fn (*Handle, f32) callconv(.c) void,
    frame_next: *const fn (*Handle, *Frame) callconv(.c) void,
    frame_kick: *const fn (*Handle) callconv(.c) void,
    get_view: *const fn (*Handle, *View) callconv(.c) void,
    set_view: *const fn (*Handle, *const View) callconv(.c) void,
    glide_from: *const fn (*Handle, *const View, f64) callconv(.c) void,
    default_view: *const fn (*Handle, *View) callconv(.c) void,
    fit_chart: *const fn (*Handle, *View) callconv(.c) void,
    fit_all: *const fn (*Handle, *View) callconv(.c) void,
    scale_denominator: *const fn (*Handle) callconv(.c) f64,
    overscale: *const fn (*Handle) callconv(.c) f64,
    finer_zoom: *const fn (*Handle) callconv(.c) f64,
    withdrawn: *const fn (*Handle) callconv(.c) c_int,
    scheme_shown: *const fn (*Handle) callconv(.c) c_int,
    atlas_cache_ready: *const fn () callconv(.c) c_int,
    online_cache_dir: *const fn ([*]u8, usize) callconv(.c) usize,
    s52_color: *const fn ([*:0]const u8, u32, *[4]f32) callconv(.c) c_int,
    zoom_delta_for_scale: *const fn (f64, f64) callconv(.c) f64,
    pan_logical: *const fn (*Handle, f32, f32) callconv(.c) void,
    fling_start: *const fn (*Handle, f64, f64) callconv(.c) void,
    zoom_at_logical: *const fn (*Handle, f64, f32, f32) callconv(.c) void,
    zoom_about_logical: *const fn (*Handle, f64, f32, f32) callconv(.c) void,
    zoom_on_symbol: *const fn (*Handle, f64, f32, f32, c_int) callconv(.c) void,
    rotate_drag_logical: *const fn (*Handle, f32, f32, f32, f32) callconv(.c) void,
    reset_rotation: *const fn (*Handle) callconv(.c) void,
    screen_to_geo: *const fn (*Handle, f32, f32, *f64, *f64) callconv(.c) void,
    spot_at: *const fn (*Handle, f64, f64, *Spot) callconv(.c) void,
    spot_at_logical: *const fn (*Handle, f32, f32, *Spot) callconv(.c) void,
    /// From any thread.
    water_at_spot: *const fn (*Handle, *const Spot, f32, [*]f32, usize) callconv(.c) void,
    geo_to_screen: *const fn (*Handle, f64, f64, *f32, *f32) callconv(.c) void,
    follow_set: *const fn (*Handle, c_int) callconv(.c) void,
    follow_active: *const fn (*Handle) callconv(.c) c_int,
    follow_foot: *const fn (*Handle, f32) callconv(.c) void,
    course_up_set: *const fn (*Handle, c_int) callconv(.c) void,
    course_up_active: *const fn (*Handle) callconv(.c) c_int,
    own_ship: *const fn (*Handle, ?*f64, ?*f64) callconv(.c) c_int,
    fmt_position: *const fn (f64, f64, ?[*]u8, usize) callconv(.c) usize,
    fmt_position_compact: *const fn (f64, f64, ?[*]u8, usize) callconv(.c) usize,
    fmt_scale: *const fn (f64, ?[*]u8, usize) callconv(.c) usize,
    band_name: *const fn (f64) callconv(.c) Text,
    parse_position: *const fn ([*:0]const u8, *f64, *f64) callconv(.c) c_int,
    parse_scale: *const fn ([*:0]const u8, *f64) callconv(.c) c_int,
    get_mariner: *const fn (*Handle, *Mariner) callconv(.c) void,
    set_mariner: *const fn (*Handle, *const Mariner) callconv(.c) void,
    set_boat: *const fn (*Handle, f64, f64, c_int) callconv(.c) void,
    mariner_defaults: *const fn (*Mariner) callconv(.c) void,
    depth_plan: *const fn (f64, f64, c_int, *DepthPlan) callconv(.c) void,
    depth_preview: *const fn (*const DepthPlan, *DepthPreview) callconv(.c) void,
    set_fallback_font: *const fn (*Handle, ?[*]const u8, usize) callconv(.c) void,
    font_covers: *const fn ([*]const u8, usize, u32) callconv(.c) c_int,
    label_font_covers: *const fn (u32) callconv(.c) c_int,
    chart_languages: *const fn (*Handle, *usize) callconv(.c) ?[*]const Text,
    memory_warning: *const fn (*Handle) callconv(.c) void,
    set_wake: *const fn (*Handle, ?WakeFn, ?*anyopaque) callconv(.c) void,
    boat_value: *const fn (*Handle, [*:0]const u8, ?*f64, ?*f64) callconv(.c) c_int,
    /// From any thread.
    picks_at_spot: *const fn (*Handle, *const Spot) callconv(.c) ?*Picks,
    picks_free: *const fn (*Picks) callconv(.c) void,
    picks_all: *const fn (*const Picks, *usize) callconv(.c) List(Feature),
    pick_notes: *const fn (*const Feature, *usize) callconv(.c) ?[*]const Text,
    pick_rows: *const fn (*const Feature, *usize) callconv(.c) List(Row),
    pick_source: *const fn (*const Feature, *usize) callconv(.c) List(Row),
    aux_file: *const fn (*Handle, [*:0]const u8, [*:0]const u8, *?[*]const u8, *usize, *Text) callconv(.c) void,
    marker_add: *const fn (*Handle, f64, f64) callconv(.c) u64,
    marker_count: *const fn (*Handle) callconv(.c) u32,
    marker_get: *const fn (*Handle, u32, *Marker) callconv(.c) c_int,
    marker_by_id: *const fn (*Handle, u64, *Marker) callconv(.c) c_int,
    marker_at: *const fn (*Handle, f32, f32, *Marker) callconv(.c) c_int,
    marker_rename: *const fn (*Handle, u64, [*:0]const u8) callconv(.c) c_int,
    marker_remove: *const fn (*Handle, u64) callconv(.c) c_int,
    /// The charts that are known and not ready.
    set_waiting: *const fn (*Handle, [*]const Area, usize) callconv(.c) void,
    /// The places where a better chart exists and does not draw.
    set_better: *const fn (*Handle, [*]const Better, usize) callconv(.c) void,
    overlay_hit: *const fn (*Handle, f32, f32, *Overlay) callconv(.c) c_int,
    overlay_info: *const fn (*Handle, [*:0]const u8, *Overlay) callconv(.c) c_int,
    tables_read: *const fn (*Handle) callconv(.c) ?*Tables,
    tables_free: *const fn (*Tables) callconv(.c) void,
    tables_all: *const fn (*const Tables, *usize) callconv(.c) List(Table),
    table_columns: *const fn (*const Table, *usize) callconv(.c) List(TableColumn),
    table_open: *const fn (*Handle, [*:0]const u8, [*:0]const u8, c_int) callconv(.c) c_int,
    table_rows_read: *const fn (*Handle, [*:0]const u8, [*:0]const u8, Text, c_int) callconv(.c) ?*TableRows,
    table_rows_free: *const fn (*TableRows) callconv(.c) void,
    table_rows_all: *const fn (*const TableRows, *usize) callconv(.c) List(TableRow),
    table_row_cells: *const fn (*const TableRow, *usize) callconv(.c) List(Cell),
    alerts_read: *const fn (*Handle) callconv(.c) ?*Alerts,
    set_http_provider: *const fn (*Handle, ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, ?*const fn (?*anyopaque, u64) callconv(.c) void, ?*anyopaque) callconv(.c) void,
    http_respond_chunk: *const fn (*Handle, u64, ?[*]const u8, usize, c_int, c_int) callconv(.c) void,
    chart_link_add: *const fn (*Handle, [*:0]const u8) callconv(.c) void,
    chart_link_select: *const fn (*Handle, ?[*:0]const u8) callconv(.c) void,
    chart_link_refresh: *const fn (*Handle, [*:0]const u8) callconv(.c) void,
    chart_link_remove: *const fn (*Handle, [*:0]const u8) callconv(.c) void,
    chart_link_picture: *const fn (*Handle, [*:0]const u8, c_int, f64, f64, f64, c_int, c_int, [*]u8) callconv(.c) c_int,
    chart_link_pictures_cancel: *const fn (*Handle) callconv(.c) void,
    chart_links_changed: *const fn (*Handle) callconv(.c) c_int,
    links_read: *const fn (*Handle) callconv(.c) ?*Links,
    links_free: *const fn (*Links) callconv(.c) void,
    links_state: *const fn (*const Links) callconv(.c) *const LinkState,
    links_all: *const fn (*const Links, *usize) callconv(.c) List(Link),
    alerts_free: *const fn (*Alerts) callconv(.c) void,
    alerts_seq: *const fn (*const Alerts) callconv(.c) u64,
    alerts_all: *const fn (*const Alerts, *usize) callconv(.c) List(Alert),
    alert_ack: *const fn (*Handle, u64) callconv(.c) c_int,
    alert_place: *const fn (*Handle, u64, *f64, *f64, *f64) callconv(.c) c_int,
    plugins_load: *const fn (*Handle, [*:0]const u8) callconv(.c) c_int,
    charts_count: *const fn (*Handle) callconv(.c) u32,
    charts_add: *const fn (*Handle, [*]const [*:0]const u8, usize) callconv(.c) c_int,
    chart_outdated: *const fn (*Handle, u32) callconv(.c) ?[*:0]const u8,
    charts_add_behind: *const fn (*Handle, [*]const [*:0]const u8, usize) callconv(.c) c_int,
    charts_refused: *const fn (*Handle) callconv(.c) u32,
    charts_sooner: *const fn (*Handle, [*]const [*:0]const u8, usize) callconv(.c) c_int,
    charts_loading: *const fn (*Handle) callconv(.c) c_int,
    charts_waiting: *const fn (*Handle) callconv(.c) u32,
    chart_refused: *const fn (*Handle, u32, *[*:0]const u8) callconv(.c) ?[*:0]const u8,
    chart_lacking: *const fn (*Handle, u32) callconv(.c) ?[*:0]const u8,
    chart_faults: *const fn (*Handle) callconv(.c) u32,
    plugins_load_installed: *const fn (*Handle) callconv(.c) c_int,
    plugin_inspect: *const fn (*Handle, [*:0]const u8, *usize) callconv(.c) ?[*]const u8,
    /// Null when it worked, else the reason.
    plugin_install: *const fn (*Handle, [*:0]const u8) callconv(.c) Text,
    plugin_uninstall: *const fn (*Handle, [*:0]const u8) callconv(.c) c_int,
    /// 1 when a plugin took the file, 0 when none reads this kind, -1 when it failed.
    open_file: *const fn (*Handle, [*:0]const u8) callconv(.c) c_int,
    plugin_grant: *const fn (*Handle, [*:0]const u8, [*:0]const u8, c_int) callconv(.c) c_int,
    plugin_rights: *const fn (*const Plugin, *usize) callconv(.c) List(Right),
    right_allows: *const fn (*const Right, *usize) callconv(.c) ?[*]const Text,
    setting_services: *const fn (*const Setting, *usize) callconv(.c) List(Service),
    service_values: *const fn (*const Service, *usize) callconv(.c) List(ItemValue),
    plugins_read: *const fn (*Handle) callconv(.c) ?*Plugins,
    plugins_free: *const fn (*Plugins) callconv(.c) void,
    plugins_all: *const fn (*const Plugins, *usize) callconv(.c) List(Plugin),
    plugins_find: *const fn (*const Plugins, [*:0]const u8) callconv(.c) ?*const Plugin,
    plugin_settings: *const fn (*const Plugin, *usize) callconv(.c) List(Setting),
    setting_fields: *const fn (*const Setting, *usize) callconv(.c) List(Setting),
    setting_items: *const fn (*const Setting, *usize) callconv(.c) List(Item),
    item_values: *const fn (*const Item, *usize) callconv(.c) List(ItemValue),
    config_get: *const fn (*Handle, [*:0]const u8, *usize) callconv(.c) ?[*]const u8,
    config_set: *const fn (*Handle, [*:0]const u8, [*:0]const u8) callconv(.c) c_int,
    config_saved: *const fn (*Handle, [*:0]const u8, [*:0]const u8) callconv(.c) c_int,
    store_keys: *const fn (*Store, [*:0]const u8, *usize) callconv(.c) ?[*]const Text,
    store_text: *const fn (*Store, [*:0]const u8, [*:0]const u8) callconv(.c) Text,
    store_set_text: *const fn (*Store, [*:0]const u8, [*:0]const u8, [*:0]const u8) callconv(.c) void,
    store_flush: *const fn (*Store) callconv(.c) void,
    store_aside: *const fn (*const Store) callconv(.c) Text,
    set_store: *const fn (*Handle, ?*Store) callconv(.c) void,
    store_read_mariner: *const fn (*Store, *Mariner) callconv(.c) void,
    store_write_mariner: *const fn (*Store, *const Mariner) callconv(.c) void,
    store_list: *const fn (*Store, [*:0]const u8, [*:0]const u8, *usize) callconv(.c) ?[*]const Text,
    store_set_list: *const fn (*Store, [*:0]const u8, [*:0]const u8, [*]const [*:0]const u8, usize) callconv(.c) void,
    store_flag: *const fn (*Store, [*:0]const u8, [*:0]const u8, c_int) callconv(.c) c_int,
    store_set_flag: *const fn (*Store, [*:0]const u8, [*:0]const u8, c_int) callconv(.c) void,
    raster_add: *const fn (*Handle, [*:0]const u8) callconv(.c) c_int,
    raster_set_count: *const fn (*Handle) callconv(.c) u32,
    raster_set_name: *const fn (*Handle, u32, *usize) callconv(.c) ?[*]const u8,
    raster_set_name_for: *const fn ([*:0]const u8, *usize) callconv(.c) ?[*]const u8,
    raster_set_in_view: *const fn (*Handle, u32) callconv(.c) c_int,
    raster_active_index: *const fn (*Handle) callconv(.c) i32,
    raster_select: *const fn (*Handle, i32) callconv(.c) void,
    raster_cycle: *const fn (*Handle) callconv(.c) void,
    raster_shown: *const fn (*Handle, u32) callconv(.c) c_int,
    raster_set_shown: *const fn (*Handle, u32, c_int) callconv(.c) void,
    raster_set_enabled: *const fn (*Handle, [*:0]const u8, c_int) callconv(.c) c_int,
    chart_hidden: *const fn (*Handle) callconv(.c) c_int,
    set_chart_hidden: *const fn (*Handle, c_int) callconv(.c) void,
};

/// The core itself.
pub const core: Api = .{
    .close = lookout_close,
    .resize = lookout_resize,
    .set_pixel_density = lookout_set_pixel_density,
    .frame_next = lookout_frame_next,
    .frame_kick = lookout_frame_kick,
    .get_view = lookout_get_view,
    .set_view = lookout_set_view,
    .glide_from = lookout_glide_from,
    .default_view = lookout_default_view,
    .fit_chart = lookout_fit_chart,
    .fit_all = lookout_fit_all,
    .scale_denominator = lookout_scale_denominator,
    .overscale = lookout_overscale,
    .finer_zoom = lookout_finer_zoom,
    .withdrawn = lookout_withdrawn,
    .scheme_shown = lookout_scheme_shown,
    .atlas_cache_ready = lookout_atlas_cache_ready,
    .online_cache_dir = lookout_online_cache_dir,
    .s52_color = lookout_s52_color,
    .zoom_delta_for_scale = lookout_zoom_delta_for_scale,
    .pan_logical = lookout_pan_logical,
    .fling_start = lookout_fling_start,
    .zoom_at_logical = lookout_zoom_at_logical,
    .zoom_about_logical = lookout_zoom_about_logical,
    .zoom_on_symbol = lookout_zoom_on_symbol,
    .rotate_drag_logical = lookout_rotate_drag_logical,
    .reset_rotation = lookout_reset_rotation,
    .screen_to_geo = lookout_screen_to_geo,
    .spot_at = lookout_spot_at,
    .spot_at_logical = lookout_spot_at_logical,
    .water_at_spot = lookout_water_at_spot,
    .geo_to_screen = lookout_geo_to_screen,
    .follow_set = lookout_follow_set,
    .follow_active = lookout_follow_active,
    .follow_foot = lookout_follow_foot,
    .course_up_set = lookout_course_up_set,
    .course_up_active = lookout_course_up_active,
    .own_ship = lookout_own_ship,
    .fmt_position = lookout_fmt_position,
    .fmt_position_compact = lookout_fmt_position_compact,
    .fmt_scale = lookout_fmt_scale,
    .band_name = lookout_band_name,
    .parse_position = lookout_parse_position,
    .parse_scale = lookout_parse_scale,
    .get_mariner = lookout_get_mariner,
    .set_mariner = lookout_set_mariner,
    .set_boat = lookout_set_boat,
    .mariner_defaults = lookout_mariner_defaults,
    .depth_plan = lookout_depth_plan,
    .depth_preview = lookout_depth_preview,
    .set_fallback_font = lookout_set_fallback_font,
    .font_covers = lookout_font_covers,
    .label_font_covers = lookout_label_font_covers,
    .chart_languages = lookout_chart_languages,
    .memory_warning = lookout_memory_warning,
    .set_wake = lookout_set_wake,
    .boat_value = lookout_boat_value,
    .picks_at_spot = lookout_picks_at_spot,
    .picks_free = lookout_picks_free,
    .picks_all = lookout_picks_all,
    .pick_notes = lookout_pick_notes,
    .pick_rows = lookout_pick_rows,
    .pick_source = lookout_pick_source,
    .aux_file = lookout_aux_file,
    .marker_add = lookout_marker_add,
    .marker_count = lookout_marker_count,
    .marker_get = lookout_marker_get,
    .marker_by_id = lookout_marker_by_id,
    .marker_at = lookout_marker_at,
    .marker_rename = lookout_marker_rename,
    .marker_remove = lookout_marker_remove,
    .set_waiting = lookout_set_waiting,
    .set_better = lookout_set_better,
    .overlay_hit = lookout_overlay_hit,
    .overlay_info = lookout_overlay_info,
    .tables_read = lookout_tables_read,
    .tables_free = lookout_tables_free,
    .tables_all = lookout_tables_all,
    .table_columns = lookout_table_columns,
    .table_open = lookout_plugin_table_open,
    .table_rows_read = lookout_table_rows_read,
    .table_rows_free = lookout_table_rows_free,
    .table_rows_all = lookout_table_rows_all,
    .table_row_cells = lookout_table_row_cells,
    .alerts_read = lookout_alerts_read,
    .set_http_provider = lookout_set_http_provider,
    .http_respond_chunk = lookout_http_respond_chunk,
    .chart_link_add = lookout_chart_link_add,
    .chart_link_select = lookout_chart_link_select,
    .chart_link_refresh = lookout_chart_link_refresh,
    .chart_link_remove = lookout_chart_link_remove,
    .chart_link_picture = lookout_chart_link_picture,
    .chart_link_pictures_cancel = lookout_chart_link_pictures_cancel,
    .chart_links_changed = lookout_chart_links_changed,
    .links_read = lookout_links_read,
    .links_free = lookout_links_free,
    .links_state = lookout_links_state,
    .links_all = lookout_links_all,
    .alerts_free = lookout_alerts_free,
    .alerts_seq = lookout_alerts_seq,
    .alerts_all = lookout_alerts_all,
    .alert_ack = lookout_plugin_alert_ack,
    .alert_place = lookout_alert_place,
    .plugins_load = lookout_plugins_load,
    .charts_count = lookout_charts_count,
    .charts_add = lookout_charts_add,
    .chart_outdated = lookout_chart_outdated,
    .charts_add_behind = lookout_charts_add_behind,
    .charts_refused = lookout_charts_refused,
    .charts_sooner = lookout_charts_sooner,
    .charts_loading = lookout_charts_loading,
    .charts_waiting = lookout_charts_waiting,
    .chart_refused = lookout_chart_refused,
    .chart_lacking = lookout_chart_lacking,
    .chart_faults = lookout_chart_faults,
    .plugins_load_installed = lookout_plugins_load_installed,
    .plugin_inspect = lookout_plugin_inspect,
    .plugin_install = lookout_plugin_install,
    .plugin_uninstall = lookout_plugin_uninstall,
    .open_file = lookout_open_file,
    .plugin_grant = lookout_plugin_grant_set,
    .plugin_rights = lookout_plugin_capabilities,
    .right_allows = lookout_plugin_capability_allows,
    .setting_services = lookout_plugin_setting_services,
    .service_values = lookout_plugin_service_values,
    .plugins_read = lookout_plugins_read,
    .plugins_free = lookout_plugins_free,
    .plugins_all = lookout_plugins_all,
    .plugins_find = lookout_plugins_find,
    .plugin_settings = lookout_plugin_settings,
    .setting_fields = lookout_plugin_setting_fields,
    .setting_items = lookout_plugin_setting_items,
    .item_values = lookout_plugin_item_values,
    .config_get = lookout_plugin_config_get,
    .config_set = lookout_plugin_config_set,
    .config_saved = lookout_plugin_config_saved,
    .store_keys = lookout_store_keys,
    .store_text = lookout_store_text,
    .store_set_text = lookout_store_set_text,
    .store_flush = lookout_store_flush,
    .store_aside = lookout_store_aside,
    .set_store = lookout_set_store,
    .store_read_mariner = lookout_store_read_mariner,
    .store_write_mariner = lookout_store_write_mariner,
    .store_list = lookout_store_list,
    .store_set_list = lookout_store_set_list,
    .store_flag = lookout_store_flag,
    .store_set_flag = lookout_store_set_flag,
    .raster_add = lookout_raster_add,
    .raster_set_count = lookout_raster_set_count,
    .raster_set_name = lookout_raster_set_name,
    .raster_set_name_for = lookout_raster_set_name_for,
    .raster_set_in_view = lookout_raster_set_in_view,
    .raster_active_index = lookout_raster_active_index,
    .raster_select = lookout_raster_select,
    .raster_cycle = lookout_raster_cycle,
    .raster_shown = lookout_raster_shown,
    .raster_set_shown = lookout_raster_set_shown,
    .raster_set_enabled = lookout_raster_set_enabled,
    .chart_hidden = lookout_chart_hidden,
    .set_chart_hidden = lookout_set_chart_hidden,
};

/// The functions for the charts on this device. They need no chart.
pub const LibraryApi = struct {
    open: *const fn (*Store, [*:0]const u8) callconv(.c) ?*Sets,
    close: *const fn (*Sets) callconv(.c) void,
    changed: *const fn (*Sets) callconv(.c) c_int,
    all: *const fn (*Sets, *usize) callconv(.c) List(Set),
    files: *const fn (*Sets, [*:0]const u8, *usize) callconv(.c) List(File),
    to_prepare: *const fn (*Sets, [*:0]const u8, *usize) callconv(.c) List(File),
    note_bake: *const fn (*Sets, [*:0]const u8, *const Bake) callconv(.c) c_int,
    add: *const fn (*Sets, [*:0]const u8) callconv(.c) c_int,
    rescan: *const fn (*Sets, [*:0]const u8) callconv(.c) c_int,
    remove: *const fn (*Sets, [*:0]const u8) callconv(.c) c_int,
    set_on: *const fn (*Sets, [*:0]const u8, c_int) callconv(.c) c_int,
    set_from_files: *const fn (*Sets, c_int) callconv(.c) void,
    compose: *const fn (*Sets, *usize) callconv(.c) ?[*]const Text,
    compose_boxes: *const fn (*Sets, *usize) callconv(.c) ?[*]const [4]f64,
    bake_start: *const fn ([*:0]const u8, [*]const [*:0]const u8, [*]const [*:0]const u8, usize, usize, usize, c_int) callconv(.c) ?*Bake,
    bake_cancel: *const fn (*Bake) callconv(.c) void,
    bake_poll: *const fn (*const Bake, *Progress) callconv(.c) void,
    bake_free: *const fn (*Bake) callconv(.c) void,
    order: *const fn ([*]BakeItem, usize) callconv(.c) void,
    output_path: *const fn ([*:0]const u8, [*:0]const u8, *const BakeItem, [*]u8, usize) callconv(.c) usize,
    prepared_name: *const fn ([*:0]const u8, [*]u8, usize) callconv(.c) usize,
    trash_prefix: *const fn () callconv(.c) [*:0]const u8,
    /// Deletes each folder in the root whose name begins with the prefix. Slow.
    sweep: *const fn ([*:0]const u8) callconv(.c) usize,
    band_name: *const fn (c_int) callconv(.c) Text,
    /// The settings file: a list in it, and to write it now.
    list: *const fn (*Store, [*:0]const u8, [*:0]const u8, *usize) callconv(.c) ?[*]const Text,
    set_list: *const fn (*Store, [*:0]const u8, [*:0]const u8, [*]const [*:0]const u8, usize) callconv(.c) void,
    flush: *const fn (*Store) callconv(.c) void,
};

/// The core itself.
pub const library: LibraryApi = .{
    .open = lookout_chart_sets_open,
    .close = lookout_chart_sets_close,
    .changed = lookout_chart_sets_changed,
    .all = lookout_chart_sets_all,
    .files = lookout_chart_set_files,
    .to_prepare = lookout_chart_set_to_prepare,
    .note_bake = lookout_chart_sets_note_bake,
    .add = lookout_chart_sets_add,
    .rescan = lookout_chart_sets_rescan,
    .remove = lookout_chart_sets_remove,
    .set_on = lookout_chart_sets_set_on,
    .set_from_files = lookout_chart_sets_set_from_files,
    .compose = lookout_chart_sets_compose,
    .compose_boxes = lookout_chart_sets_compose_boxes,
    .bake_start = lookout_bake_start,
    .bake_cancel = lookout_bake_cancel,
    .bake_poll = lookout_bake_poll,
    .bake_free = lookout_bake_free,
    .order = lookout_bake_order,
    .output_path = lookout_bake_output_path,
    .prepared_name = lookout_bake_prepared_name,
    .trash_prefix = lookout_bake_trash_prefix,
    .sweep = lookout_bake_sweep,
    .band_name = lookout_usage_band_name,
    .list = lookout_store_list,
    .set_list = lookout_store_set_list,
    .flush = lookout_store_flush,
};

// include/lookout.h
/// The charts of NOAA. Only the chart thread calls these, because the sets are
/// its own, but `http_respond_chunk` is for any thread.
/// `lookout_noaa_box`: degrees.
pub const NoaaBox = extern struct { west: f64, south: f64, east: f64, north: f64 };
/// `lookout_noaa_missing`
pub const NoaaMissing = extern struct { box: NoaaBox, scale: u32, on_its_way: u8 };

pub const NoaaApi = struct {
    open: *const fn (?*Store, ?*Sets) callconv(.c) ?*Noaa,
    close: *const fn (*Noaa) callconv(.c) void,
    set_http_provider: *const fn (*Noaa, ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, ?*const fn (?*anyopaque, u64) callconv(.c) void, ?*const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) void,
    http_respond_chunk: *const fn (*Noaa, u64, ?[*]const u8, usize, c_int, c_int) callconv(.c) void,
    http_respond_mark: *const fn (*Noaa, u64, [*:0]const u8) callconv(.c) void,
    changed: *const fn (*Noaa) callconv(.c) c_int,
    poll: *const fn (*Noaa, *NoaaState) callconv(.c) void,
    refresh: *const fn (*Noaa) callconv(.c) void,
    regions: *const fn (*?[*]const NoaaRegion) callconv(.c) usize,
    cost: *const fn (*Noaa, [*:0]const u8, *u32, *u64, *u32, *u64) callconv(.c) c_int,
    region_state: *const fn (*Noaa, [*:0]const u8, *NoaaHeld) callconv(.c) c_int,
    apply: *const fn (*Noaa, [*:0]const u8, [*:0]const u8, c_int) callconv(.c) u32,
    gives_back: *const fn (*Noaa, [*:0]const u8, ?[*]Text, usize) callconv(.c) usize,
    outdated: *const fn (*Noaa) callconv(.c) u32,
    update_size: *const fn (*Noaa) callconv(.c) u64,
    names: *const fn (*Noaa, NoaaNames, [*:0]const u8, ?[*]NoaaName, usize) callconv(.c) usize,
    origin_of: *const fn (*Noaa, [*:0]const u8, *NoaaOrigin) callconv(.c) c_int,
    withdrawn: *const fn (*Noaa) callconv(.c) u32,
    update: *const fn (*Noaa, [*:0]const u8) callconv(.c) void,
    @"resume": *const fn (*Noaa, [*:0]const u8) callconv(.c) void,
    update_check: *const fn (*Noaa) callconv(.c) c_int,
    set_update_check: *const fn (*Noaa, c_int) callconv(.c) void,
    update_due: *const fn (*Noaa) callconv(.c) c_int,
    look: *const fn (*Noaa, ?*const NoaaBox, f64, [*:0]const u8) callconv(.c) void,
    look_missing: *const fn (*Noaa, ?[*]NoaaMissing, usize) callconv(.c) usize,
    looks: *const fn (*Noaa) callconv(.c) c_int,
    set_looks: *const fn (*Noaa, c_int) callconv(.c) void,
    cancel: *const fn (*Noaa) callconv(.c) void,
};
pub const noaa: NoaaApi = .{
    .open = lookout_noaa_open,
    .close = lookout_noaa_close,
    .set_http_provider = lookout_noaa_set_http_provider,
    .http_respond_chunk = lookout_noaa_http_respond_chunk,
    .http_respond_mark = lookout_noaa_http_respond_mark,
    .changed = lookout_noaa_changed,
    .poll = lookout_noaa_poll,
    .refresh = lookout_noaa_refresh,
    .regions = lookout_noaa_regions,
    .cost = lookout_noaa_cost,
    .region_state = lookout_noaa_region_state,
    .apply = lookout_noaa_apply,
    .gives_back = lookout_noaa_gives_back,
    .outdated = lookout_noaa_outdated,
    .update_size = lookout_noaa_update_size,
    .names = lookout_noaa_names,
    .origin_of = lookout_noaa_origin_of,
    .withdrawn = lookout_noaa_withdrawn,
    .update = lookout_noaa_update,
    .@"resume" = lookout_noaa_resume,
    .update_check = lookout_noaa_update_check,
    .set_update_check = lookout_noaa_set_update_check,
    .update_due = lookout_noaa_update_due,
    .look = lookout_noaa_look,
    .look_missing = lookout_noaa_look_missing,
    .looks = lookout_noaa_looks,
    .set_looks = lookout_noaa_set_looks,
    .cancel = lookout_noaa_cancel,
};

pub extern fn lookout_open_charts(paths: ?[*]const [*:0]const u8, n: usize, width: u32, height: u32, want_window: c_int, want_msaa: c_int) ?*Handle;
pub extern fn lookout_render_rgba(h: *Handle, dst: [*]u8, dst_len: usize) c_int;
pub extern fn lookout_set_keeps_picture(h: *Handle, on: c_int) void;
extern fn lookout_close(h: *Handle) void;
extern fn lookout_resize(h: *Handle, width: u32, height: u32) c_int;
extern fn lookout_set_pixel_density(h: *Handle, density: f32) void;
extern fn lookout_get_view(h: *Handle, out: *View) void;
extern fn lookout_set_view(h: *Handle, v: *const View) void;
extern fn lookout_glide_from(h: *Handle, from: *const View, seconds: f64) void;
extern fn lookout_default_view(h: *Handle, out: *View) void;
extern fn lookout_fit_chart(h: *Handle, out: *View) void;
extern fn lookout_fit_all(h: *Handle, out: *View) void;
extern fn lookout_scale_denominator(h: *Handle) f64;
extern fn lookout_overscale(h: *Handle) f64;
extern fn lookout_finer_zoom(h: *Handle) f64;
extern fn lookout_withdrawn(h: *Handle) c_int;
extern fn lookout_scheme_shown(h: *Handle) c_int;
extern fn lookout_atlas_cache_ready() c_int;
extern fn lookout_online_cache_dir(out: [*]u8, cap: usize) usize;
extern fn lookout_pan_logical(h: *Handle, dx_pt: f32, dy_pt: f32) void;
extern fn lookout_fling_start(h: *Handle, vx: f64, vy: f64) void;
extern fn lookout_zoom_at_logical(h: *Handle, dzoom: f64, x_pt: f32, y_pt: f32) void;
extern fn lookout_zoom_about_logical(h: *Handle, dzoom: f64, x_pt: f32, y_pt: f32) void;
extern fn lookout_zoom_on_symbol(h: *Handle, dzoom: f64, x_pt: f32, y_pt: f32, eases: c_int) void;
extern fn lookout_rotate_drag_logical(h: *Handle, x0_pt: f32, y0_pt: f32, x1_pt: f32, y1_pt: f32) void;
extern fn lookout_reset_rotation(h: *Handle) void;
extern fn lookout_screen_to_geo(h: *Handle, x_pt: f32, y_pt: f32, lon: *f64, lat: *f64) void;
extern fn lookout_spot_at(h: *Handle, lon: f64, lat: f64, out: *Spot) void;
extern fn lookout_spot_at_logical(h: *Handle, x_pt: f32, y_pt: f32, out: *Spot) void;
extern fn lookout_water_at_spot(h: *Handle, spot: *const Spot, most: f32, out: [*]f32, count: usize) void;
extern fn lookout_geo_to_screen(h: *Handle, lon: f64, lat: f64, x_pt: *f32, y_pt: *f32) void;
extern fn lookout_follow_set(h: *Handle, on: c_int) void;
extern fn lookout_follow_active(h: *Handle) c_int;
extern fn lookout_follow_foot(h: *Handle, points: f32) void;
extern fn lookout_course_up_set(h: *Handle, on: c_int) void;
extern fn lookout_course_up_active(h: *Handle) c_int;
extern fn lookout_own_ship(h: *Handle, lon: ?*f64, lat: ?*f64) c_int;
extern fn lookout_fmt_position(lat: f64, lon: f64, out: ?[*]u8, cap: usize) usize;
extern fn lookout_fmt_position_compact(lat: f64, lon: f64, out: ?[*]u8, cap: usize) usize;
extern fn lookout_get_mariner(h: *Handle, out: *Mariner) void;
extern fn lookout_set_mariner(h: *Handle, m: *const Mariner) void;
extern fn lookout_set_boat(h: *Handle, draft_m: f64, clearance_m: f64, known: c_int) void;
extern fn lookout_mariner_defaults(m: *Mariner) void;
extern fn lookout_set_fallback_font(h: *Handle, bytes: ?[*]const u8, len: usize) void;
extern fn lookout_font_covers(bytes: [*]const u8, len: usize, codepoint: u32) c_int;
extern fn lookout_label_font_covers(codepoint: u32) c_int;
extern fn lookout_chart_languages(h: *Handle, out_n: *usize) ?[*]const Text;
extern fn lookout_memory_warning(h: *Handle) void;
extern fn lookout_boat_value(h: *Handle, path: [*:0]const u8, value: ?*f64, age_s: ?*f64) c_int;
extern fn lookout_picks_at_spot(h: *Handle, spot: *const Spot) ?*Picks;
extern fn lookout_picks_free(p: *Picks) void;
extern fn lookout_picks_all(p: *const Picks, out_n: *usize) List(Feature);
extern fn lookout_pick_notes(f: *const Feature, out_n: *usize) ?[*]const Text;
extern fn lookout_pick_rows(f: *const Feature, out_n: *usize) List(Row);
extern fn lookout_pick_source(f: *const Feature, out_n: *usize) List(Row);
extern fn lookout_aux_file(h: *Handle, cell: [*:0]const u8, name: [*:0]const u8, bytes: *?[*]const u8, len: *usize, mime: *Text) void;
// include/lookout-plugins.h
extern fn lookout_plugins_load(h: *Handle, dir: [*:0]const u8) c_int;
extern fn lookout_plugins_load_installed(h: *Handle) c_int;
extern fn lookout_plugin_inspect(h: *Handle, path: [*:0]const u8, out_len: *usize) ?[*]const u8;
extern fn lookout_plugin_install(h: *Handle, path: [*:0]const u8) Text;
extern fn lookout_plugin_uninstall(h: *Handle, id: [*:0]const u8) c_int;
extern fn lookout_open_file(h: *Handle, path: [*:0]const u8) c_int;
extern fn lookout_plugin_grant_set(h: *Handle, id: [*:0]const u8, cap: [*:0]const u8, on: c_int) c_int;
extern fn lookout_plugin_capabilities(p: *const Plugin, out_n: *usize) List(Right);
extern fn lookout_plugin_capability_allows(r: *const Right, out_n: *usize) ?[*]const Text;
extern fn lookout_plugin_setting_services(s: *const Setting, out_n: *usize) List(Service);
extern fn lookout_plugin_service_values(s: *const Service, out_n: *usize) List(ItemValue);
extern fn lookout_plugins_read(h: *Handle) ?*Plugins;
extern fn lookout_plugins_free(p: *Plugins) void;
extern fn lookout_plugins_all(p: *const Plugins, out_n: *usize) List(Plugin);
extern fn lookout_plugins_find(p: *const Plugins, id: [*:0]const u8) ?*const Plugin;
extern fn lookout_plugin_settings(p: *const Plugin, out_n: *usize) List(Setting);
extern fn lookout_plugin_setting_fields(s: *const Setting, out_n: *usize) List(Setting);
extern fn lookout_plugin_setting_items(s: *const Setting, out_n: *usize) List(Item);
extern fn lookout_plugin_item_values(i: *const Item, out_n: *usize) List(ItemValue);
extern fn lookout_plugin_config_get(h: *Handle, id: [*:0]const u8, out_len: *usize) ?[*]const u8;
extern fn lookout_plugin_config_set(h: *Handle, id: [*:0]const u8, json: [*:0]const u8) c_int;
extern fn lookout_plugin_config_saved(h: *Handle, id: [*:0]const u8, json: [*:0]const u8) c_int;
extern fn lookout_marker_add(h: *Handle, lon: f64, lat: f64) u64;
extern fn lookout_marker_count(h: *Handle) u32;
extern fn lookout_marker_get(h: *Handle, i: u32, out: *Marker) c_int;
extern fn lookout_marker_by_id(h: *Handle, id: u64, out: *Marker) c_int;
extern fn lookout_marker_at(h: *Handle, x_pt: f32, y_pt: f32, out: *Marker) c_int;
extern fn lookout_marker_rename(h: *Handle, id: u64, name: [*:0]const u8) c_int;
extern fn lookout_marker_remove(h: *Handle, id: u64) c_int;
extern fn lookout_set_waiting(h: *Handle, areas: [*]const Area, n: usize) void;
extern fn lookout_set_better(h: *Handle, places: [*]const Better, n: usize) void;
extern fn lookout_overlay_hit(h: *Handle, x_pt: f32, y_pt: f32, out: *Overlay) c_int;
extern fn lookout_overlay_info(h: *Handle, id: [*:0]const u8, out: *Overlay) c_int;
extern fn lookout_tables_read(h: *Handle) ?*Tables;
extern fn lookout_tables_free(t: *Tables) void;
extern fn lookout_tables_all(t: *const Tables, out_n: *usize) List(Table);
extern fn lookout_table_columns(t: *const Table, out_n: *usize) List(TableColumn);
extern fn lookout_plugin_table_open(h: *Handle, id: [*:0]const u8, key: [*:0]const u8, open: c_int) c_int;
extern fn lookout_table_rows_read(h: *Handle, id: [*:0]const u8, key: [*:0]const u8, sort_key: Text, ascending: c_int) ?*TableRows;
extern fn lookout_table_rows_free(r: *TableRows) void;
extern fn lookout_table_rows_all(r: *const TableRows, out_n: *usize) List(TableRow);
extern fn lookout_table_row_cells(row: *const TableRow, out_n: *usize) List(Cell);
extern fn lookout_alerts_read(h: *Handle) ?*Alerts;
extern fn lookout_set_http_provider(h: *Handle, get: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, cancel: ?*const fn (?*anyopaque, u64) callconv(.c) void, user: ?*anyopaque) void;
extern fn lookout_http_respond_chunk(h: *Handle, id: u64, bytes: ?[*]const u8, len: usize, status: c_int, done: c_int) void;
extern fn lookout_chart_link_add(h: *Handle, link: [*:0]const u8) void;
extern fn lookout_chart_link_select(h: *Handle, url: ?[*:0]const u8) void;
extern fn lookout_chart_link_refresh(h: *Handle, url: [*:0]const u8) void;
extern fn lookout_chart_link_remove(h: *Handle, url: [*:0]const u8) void;
extern fn lookout_chart_link_picture(h: *Handle, url: [*:0]const u8, kind: c_int, lon: f64, lat: f64, zoom: f64, w: c_int, height: c_int, dst: [*]u8) c_int;
extern fn lookout_chart_link_pictures_cancel(h: *Handle) void;
extern fn lookout_chart_links_changed(h: *Handle) c_int;
extern fn lookout_links_read(h: *Handle) ?*Links;
extern fn lookout_links_free(r: *Links) void;
extern fn lookout_links_state(r: *const Links) *const LinkState;
extern fn lookout_links_all(r: *const Links, n: *usize) List(Link);
extern fn lookout_alerts_free(a: *Alerts) void;
extern fn lookout_alerts_seq(a: *const Alerts) u64;
extern fn lookout_alerts_all(a: *const Alerts, out_n: *usize) List(Alert);
extern fn lookout_plugin_alert_ack(h: *Handle, id: u64) c_int;
extern fn lookout_alert_place(h: *Handle, id: u64, lon: *f64, lat: *f64, age: *f64) c_int;
// include/lookout-library.h
extern fn lookout_charts_count(h: *Handle) u32;
extern fn lookout_charts_add(h: *Handle, paths: [*]const [*:0]const u8, n: usize) c_int;
extern fn lookout_charts_add_behind(h: *Handle, paths: [*]const [*:0]const u8, n: usize) c_int;
extern fn lookout_charts_refused(h: *Handle) u32;
extern fn lookout_charts_sooner(h: *Handle, paths: [*]const [*:0]const u8, n: usize) c_int;
extern fn lookout_charts_loading(h: *Handle) c_int;
extern fn lookout_charts_waiting(h: *Handle) u32;
extern fn lookout_chart_refused(h: *Handle, i: u32, reason: *[*:0]const u8) ?[*:0]const u8;
extern fn lookout_chart_lacking(h: *Handle, i: u32) ?[*:0]const u8;
extern fn lookout_chart_faults(h: *Handle) u32;
extern fn lookout_chart_outdated(h: *Handle, i: u32) ?[*:0]const u8;
extern fn lookout_raster_add(h: *Handle, path: [*:0]const u8) c_int;
extern fn lookout_raster_set_count(h: *Handle) u32;
extern fn lookout_raster_set_name(h: *Handle, i: u32, out_len: *usize) ?[*]const u8;
extern fn lookout_raster_set_name_for(path: [*:0]const u8, out_len: *usize) ?[*]const u8;
extern fn lookout_raster_set_in_view(h: *Handle, i: u32) c_int;
extern fn lookout_raster_active_index(h: *Handle) i32;
extern fn lookout_raster_select(h: *Handle, i: i32) void;
extern fn lookout_raster_cycle(h: *Handle) void;
extern fn lookout_raster_shown(h: *Handle, i: u32) c_int;
extern fn lookout_raster_set_shown(h: *Handle, i: u32, shown: c_int) void;
extern fn lookout_raster_set_enabled(h: *Handle, path: [*:0]const u8, enabled: c_int) c_int;
extern fn lookout_chart_hidden(h: *Handle) c_int;
extern fn lookout_set_chart_hidden(h: *Handle, hidden: c_int) void;
extern fn lookout_chart_sets_open(store: *Store, prepared_root: [*:0]const u8) ?*Sets;
extern fn lookout_chart_sets_close(s: *Sets) void;
extern fn lookout_chart_sets_changed(s: *Sets) c_int;
extern fn lookout_chart_sets_all(s: *Sets, out_n: *usize) List(Set);
extern fn lookout_chart_set_files(s: *Sets, path: [*:0]const u8, out_n: *usize) List(File);
extern fn lookout_chart_set_to_prepare(s: *Sets, path: [*:0]const u8, out_n: *usize) List(File);
extern fn lookout_chart_sets_note_bake(s: *Sets, path: [*:0]const u8, b: *const Bake) c_int;
extern fn lookout_chart_sets_add(s: *Sets, path: [*:0]const u8) c_int;
extern fn lookout_chart_sets_rescan(s: *Sets, path: [*:0]const u8) c_int;
extern fn lookout_chart_sets_remove(s: *Sets, path: [*:0]const u8) c_int;
extern fn lookout_chart_sets_set_from_files(s: *Sets, on: c_int) void;
extern fn lookout_chart_sets_set_on(s: *Sets, path: [*:0]const u8, on: c_int) c_int;
extern fn lookout_chart_sets_compose_boxes(s: *Sets, out_n: *usize) ?[*]const [4]f64;
extern fn lookout_chart_sets_compose(s: *Sets, out_n: *usize) ?[*]const Text;
extern fn lookout_bake_start(source: [*:0]const u8, ins: [*]const [*:0]const u8, outs: [*]const [*:0]const u8, cells: usize, sheets: usize, lifts: usize, archive: c_int) ?*Bake;
extern fn lookout_bake_cancel(b: *Bake) void;
extern fn lookout_bake_poll(b: *const Bake, out: *Progress) void;
extern fn lookout_bake_free(b: *Bake) void;
extern fn lookout_bake_order(items: [*]BakeItem, n: usize) void;
extern fn lookout_bake_output_path(out_dir: [*:0]const u8, source: [*:0]const u8, item: *const BakeItem, out: [*]u8, cap: usize) usize;
extern fn lookout_bake_prepared_name(source: [*:0]const u8, out: [*]u8, cap: usize) usize;
extern fn lookout_bake_trash_prefix() [*:0]const u8;
extern fn lookout_bake_sweep(root: [*:0]const u8) usize;
extern fn lookout_usage_band_name(band: c_int) Text;
// include/lookout-shell.h
pub extern fn lookout_store_open(dir: [*:0]const u8) ?*Store;
pub extern fn lookout_store_close(s: *Store) void;
pub extern fn lookout_store_has(s: *Store, group: [*:0]const u8, key: [*:0]const u8) c_int;
extern fn lookout_store_keys(s: *Store, group: [*:0]const u8, out_n: *usize) ?[*]const Text;
extern fn lookout_store_text(s: *Store, group: [*:0]const u8, key: [*:0]const u8) Text;
extern fn lookout_store_set_text(s: *Store, group: [*:0]const u8, key: [*:0]const u8, value: [*:0]const u8) void;
extern fn lookout_store_flush(s: *Store) void;
extern fn lookout_store_aside(s: *const Store) Text;
extern fn lookout_set_store(h: *Handle, s: ?*Store) void;
extern fn lookout_store_read_mariner(s: *Store, out: *Mariner) void;
extern fn lookout_store_write_mariner(s: *Store, m: *const Mariner) void;
extern fn lookout_store_list(s: *Store, group: [*:0]const u8, key: [*:0]const u8, out_n: *usize) ?[*]const Text;
extern fn lookout_store_set_list(s: *Store, group: [*:0]const u8, key: [*:0]const u8, items: [*]const [*:0]const u8, n: usize) void;
extern fn lookout_store_flag(s: *Store, group: [*:0]const u8, key: [*:0]const u8, fallback: c_int) c_int;
extern fn lookout_store_set_flag(s: *Store, group: [*:0]const u8, key: [*:0]const u8, value: c_int) void;
extern fn lookout_depth_plan(draft_m: f64, clearance_m: f64, feet: c_int, out: *DepthPlan) void;
extern fn lookout_depth_preview(plan: *const DepthPlan, out: *DepthPreview) void;
extern fn lookout_frame_next(h: *Handle, out: *Frame) void;
extern fn lookout_frame_kick(h: *Handle) void;
extern fn lookout_fmt_scale(denominator: f64, out: ?[*]u8, cap: usize) usize;
extern fn lookout_band_name(denominator: f64) Text;
extern fn lookout_parse_position(text: [*:0]const u8, lat: *f64, lon: *f64) c_int;
extern fn lookout_parse_scale(text: [*:0]const u8, denominator: *f64) c_int;
extern fn lookout_set_wake(h: *Handle, wake: ?WakeFn, user: ?*anyopaque) void;
extern fn lookout_s52_color(token: [*:0]const u8, scheme: u32, out: *[4]f32) c_int;
extern fn lookout_zoom_delta_for_scale(current: f64, wanted: f64) f64;
extern fn lookout_noaa_open(a0: ?*Store, a1: ?*Sets) ?*Noaa;
extern fn lookout_noaa_close(a0: *Noaa) void;
extern fn lookout_noaa_set_http_provider(a0: *Noaa, a1: ?*const fn (?*anyopaque, u64, [*:0]const u8, c_int) callconv(.c) void, a2: ?*const fn (?*anyopaque, u64) callconv(.c) void, a3: ?*const fn (?*anyopaque) callconv(.c) void, a4: ?*anyopaque) void;
extern fn lookout_noaa_http_respond_chunk(a0: *Noaa, a1: u64, a2: ?[*]const u8, a3: usize, a4: c_int, a5: c_int) void;
extern fn lookout_noaa_http_respond_mark(a0: *Noaa, a1: u64, a2: [*:0]const u8) void;
extern fn lookout_noaa_changed(a0: *Noaa) c_int;
extern fn lookout_noaa_poll(a0: *Noaa, a1: *NoaaState) void;
extern fn lookout_noaa_refresh(a0: *Noaa) void;
extern fn lookout_noaa_regions(a0: *?[*]const NoaaRegion) usize;
extern fn lookout_noaa_cost(a0: *Noaa, a1: [*:0]const u8, a2: *u32, a3: *u64, a4: *u32, a5: *u64) c_int;
extern fn lookout_noaa_region_state(a0: *Noaa, a1: [*:0]const u8, a2: *NoaaHeld) c_int;
extern fn lookout_noaa_apply(a0: *Noaa, a1: [*:0]const u8, a2: [*:0]const u8, a3: c_int) u32;
extern fn lookout_noaa_gives_back(a0: *Noaa, a1: [*:0]const u8, a2: ?[*]Text, a3: usize) usize;
extern fn lookout_noaa_outdated(a0: *Noaa) u32;
extern fn lookout_noaa_update_size(a0: *Noaa) u64;
extern fn lookout_noaa_names(a0: *Noaa, a1: NoaaNames, a2: [*:0]const u8, a3: ?[*]NoaaName, a4: usize) usize;
extern fn lookout_noaa_origin_of(a0: *Noaa, a1: [*:0]const u8, a2: *NoaaOrigin) c_int;
extern fn lookout_noaa_withdrawn(a0: *Noaa) u32;
extern fn lookout_noaa_update(a0: *Noaa, a1: [*:0]const u8) void;
extern fn lookout_noaa_resume(a0: *Noaa, a1: [*:0]const u8) void;
extern fn lookout_noaa_update_check(a0: *Noaa) c_int;
extern fn lookout_noaa_look(n: *Noaa, seen: ?*const NoaaBox, zoom: f64, dest_dir: [*:0]const u8) void;
extern fn lookout_noaa_look_missing(n: *Noaa, out: ?[*]NoaaMissing, cap: usize) usize;
extern fn lookout_noaa_looks(n: *Noaa) c_int;
extern fn lookout_noaa_set_looks(n: *Noaa, on: c_int) void;
extern fn lookout_noaa_set_update_check(a0: *Noaa, a1: c_int) void;
extern fn lookout_noaa_update_due(a0: *Noaa) c_int;
extern fn lookout_noaa_cancel(a0: *Noaa) void;

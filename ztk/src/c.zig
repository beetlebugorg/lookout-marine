//! The functions of the core that the new app calls (`include/`).
//!
//! The core builds with Zig 0.16 and this app with Zig 0.17, so the two meet
//! only at the C interface. A function that needs the chart is a field of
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

pub const Api = struct {
    close: *const fn (*Handle) callconv(.c) void,
    resize: *const fn (*Handle, u32, u32) callconv(.c) c_int,
    set_pixel_density: *const fn (*Handle, f32) callconv(.c) void,
    pixel_density: *const fn (*Handle) callconv(.c) f32,
    frame_next: *const fn (*Handle, *Frame) callconv(.c) void,
    frame_kick: *const fn (*Handle) callconv(.c) void,
    get_view: *const fn (*Handle, *View) callconv(.c) void,
    set_view: *const fn (*Handle, *const View) callconv(.c) void,
    default_view: *const fn (*Handle, *View) callconv(.c) void,
    fit_chart: *const fn (*Handle, *View) callconv(.c) void,
    scale_denominator: *const fn (*Handle) callconv(.c) f64,
    overscale: *const fn (*Handle) callconv(.c) f64,
    zoom_delta_for_scale: *const fn (f64, f64) callconv(.c) f64,
    pan_logical: *const fn (*Handle, f32, f32) callconv(.c) void,
    fling_start: *const fn (*Handle, f64, f64) callconv(.c) void,
    zoom_at_logical: *const fn (*Handle, f64, f32, f32) callconv(.c) void,
    zoom_about_logical: *const fn (*Handle, f64, f32, f32) callconv(.c) void,
    rotate_drag_logical: *const fn (*Handle, f32, f32, f32, f32) callconv(.c) void,
    reset_rotation: *const fn (*Handle) callconv(.c) void,
    screen_to_geo: *const fn (*Handle, f32, f32, *f64, *f64) callconv(.c) void,
    geo_to_screen: *const fn (*Handle, f64, f64, *f32, *f32) callconv(.c) void,
    follow_set: *const fn (*Handle, c_int) callconv(.c) void,
    follow_active: *const fn (*Handle) callconv(.c) c_int,
    course_up_set: *const fn (*Handle, c_int) callconv(.c) void,
    course_up_active: *const fn (*Handle) callconv(.c) c_int,
    own_ship: *const fn (*Handle, ?*f64, ?*f64) callconv(.c) c_int,
    fmt_position: *const fn (f64, f64, ?[*]u8, usize) callconv(.c) usize,
    fmt_position_compact: *const fn (f64, f64, ?[*]u8, usize) callconv(.c) usize,
    memory_warning: *const fn (*Handle) callconv(.c) void,
    set_wake: *const fn (*Handle, ?WakeFn, ?*anyopaque) callconv(.c) void,
    charts_count: *const fn (*Handle) callconv(.c) u32,
};

/// The core itself.
pub const core: Api = .{
    .close = lookout_close,
    .resize = lookout_resize,
    .set_pixel_density = lookout_set_pixel_density,
    .pixel_density = lookout_pixel_density,
    .frame_next = lookout_frame_next,
    .frame_kick = lookout_frame_kick,
    .get_view = lookout_get_view,
    .set_view = lookout_set_view,
    .default_view = lookout_default_view,
    .fit_chart = lookout_fit_chart,
    .scale_denominator = lookout_scale_denominator,
    .overscale = lookout_overscale,
    .zoom_delta_for_scale = lookout_zoom_delta_for_scale,
    .pan_logical = lookout_pan_logical,
    .fling_start = lookout_fling_start,
    .zoom_at_logical = lookout_zoom_at_logical,
    .zoom_about_logical = lookout_zoom_about_logical,
    .rotate_drag_logical = lookout_rotate_drag_logical,
    .reset_rotation = lookout_reset_rotation,
    .screen_to_geo = lookout_screen_to_geo,
    .geo_to_screen = lookout_geo_to_screen,
    .follow_set = lookout_follow_set,
    .follow_active = lookout_follow_active,
    .course_up_set = lookout_course_up_set,
    .course_up_active = lookout_course_up_active,
    .own_ship = lookout_own_ship,
    .fmt_position = lookout_fmt_position,
    .fmt_position_compact = lookout_fmt_position_compact,
    .memory_warning = lookout_memory_warning,
    .set_wake = lookout_set_wake,
    .charts_count = lookout_charts_count,
};

// include/lookout.h
pub extern fn lookout_open_charts(paths: ?[*]const [*:0]const u8, n: usize, width: u32, height: u32, want_window: c_int, want_msaa: c_int) ?*Handle;
pub extern fn lookout_render_rgba(h: *Handle, dst: [*]u8, dst_len: usize) c_int;
extern fn lookout_close(h: *Handle) void;
extern fn lookout_resize(h: *Handle, width: u32, height: u32) c_int;
extern fn lookout_set_pixel_density(h: *Handle, density: f32) void;
extern fn lookout_pixel_density(h: *Handle) f32;
extern fn lookout_get_view(h: *Handle, out: *View) void;
extern fn lookout_set_view(h: *Handle, v: *const View) void;
extern fn lookout_default_view(h: *Handle, out: *View) void;
extern fn lookout_fit_chart(h: *Handle, out: *View) void;
extern fn lookout_scale_denominator(h: *Handle) f64;
extern fn lookout_overscale(h: *Handle) f64;
extern fn lookout_pan_logical(h: *Handle, dx_pt: f32, dy_pt: f32) void;
extern fn lookout_fling_start(h: *Handle, vx: f64, vy: f64) void;
extern fn lookout_zoom_at_logical(h: *Handle, dzoom: f64, x_pt: f32, y_pt: f32) void;
extern fn lookout_zoom_about_logical(h: *Handle, dzoom: f64, x_pt: f32, y_pt: f32) void;
extern fn lookout_rotate_drag_logical(h: *Handle, x0_pt: f32, y0_pt: f32, x1_pt: f32, y1_pt: f32) void;
extern fn lookout_reset_rotation(h: *Handle) void;
extern fn lookout_screen_to_geo(h: *Handle, x_px: f32, y_px: f32, lon: *f64, lat: *f64) void;
extern fn lookout_geo_to_screen(h: *Handle, lon: f64, lat: f64, x_px: *f32, y_px: *f32) void;
extern fn lookout_follow_set(h: *Handle, on: c_int) void;
extern fn lookout_follow_active(h: *Handle) c_int;
extern fn lookout_course_up_set(h: *Handle, on: c_int) void;
extern fn lookout_course_up_active(h: *Handle) c_int;
extern fn lookout_own_ship(h: *Handle, lon: ?*f64, lat: ?*f64) c_int;
extern fn lookout_fmt_position(lat: f64, lon: f64, out: ?[*]u8, cap: usize) usize;
extern fn lookout_fmt_position_compact(lat: f64, lon: f64, out: ?[*]u8, cap: usize) usize;
extern fn lookout_memory_warning(h: *Handle) void;
// include/lookout-library.h
extern fn lookout_charts_count(h: *Handle) u32;
// include/lookout-shell.h
extern fn lookout_frame_next(h: *Handle, out: *Frame) void;
extern fn lookout_frame_kick(h: *Handle) void;
extern fn lookout_set_wake(h: *Handle, wake: ?WakeFn, user: ?*anyopaque) void;
extern fn lookout_zoom_delta_for_scale(current: f64, wanted: f64) f64;

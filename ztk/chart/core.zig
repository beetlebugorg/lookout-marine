//! The calls of the Lookout core that the chart widget uses
//! (`include/lookout.h`, `include/lookout-shell.h`, `include/lookout-library.h`).
//! The core builds with another version of Zig than ztk, so the two meet only
//! at this C interface.

pub const Handle = opaque {};
pub const View = extern struct { lon: f64, lat: f64, zoom: f64, rotation_deg: f64 };
pub const Verdict = enum(c_int) { render = 0, wait = 1, idle = 2 };
pub const Frame = extern struct { verdict: Verdict, wait_ms: c_int, building: c_int };

/// `LOOKOUT_NATIVE_NONE` of `lookout_open`: no window, the frames go to memory.
pub extern fn lookout_open(chart: [*:0]const u8, w: u32, h: u32, want_window: c_int, want_msaa: c_int) ?*Handle;
pub extern fn lookout_close(h: *Handle) void;
pub extern fn lookout_resize(h: *Handle, w_pt: u32, h_pt: u32) c_int;
pub extern fn lookout_set_pixel_density(h: *Handle, density: f32) void;
pub extern fn lookout_default_view(h: *Handle, out: *View) void;
pub extern fn lookout_set_view(h: *Handle, v: *const View) void;
pub extern fn lookout_get_view(h: *Handle, out: *View) void;
pub extern fn lookout_pan_logical(h: *Handle, dx: f32, dy: f32) void;
pub extern fn lookout_zoom_at_logical(h: *Handle, dzoom: f64, x: f32, y: f32) void;
pub extern fn lookout_zoom_about_logical(h: *Handle, dzoom: f64, x: f32, y: f32) void;
pub extern fn lookout_cycle_scheme(h: *Handle) void;
pub extern fn lookout_scale_denominator(h: *Handle) f64;
pub extern fn lookout_frame_next(h: *Handle, out: *Frame) void;
pub extern fn lookout_frame_kick(h: *Handle) void;
pub extern fn lookout_render_rgba(h: *Handle, dst: [*]u8, len: usize) c_int;

pub const Texture = opaque {};
/// `kind` is 1 for Metal and 2 for Vulkan.
pub const TextureHandle = extern struct {
    kind: c_int,
    width: u32,
    height: u32,
    metal: ?*anyopaque,
    fd: c_int,
    memory_type: u32,
    size: u64,
    dedicated: u32,
    device: [16]u8,
    driver: [16]u8,
};
pub extern fn lookout_texture_create(h: *Handle) ?*Texture;
pub extern fn lookout_texture_destroy(h: *Handle, t: *Texture) void;
pub extern fn lookout_render_texture(h: *Handle, t: *Texture) c_int;
pub extern fn lookout_texture_get_handle(h: *Handle, t: *Texture, out: *TextureHandle) c_int;
pub extern fn lookout_texture_handle_free(handle: *TextureHandle) void;

pub const Bake = opaque {};
pub extern fn lookout_bake_start(source: ?[*:0]const u8, ins: [*]const [*:0]const u8, outs: [*]const [*:0]const u8, cells: usize, sheets: usize, lifts: usize, archive: c_int) ?*Bake;
pub extern fn lookout_bake_free(b: *Bake) void;

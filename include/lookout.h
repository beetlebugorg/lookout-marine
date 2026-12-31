/* lookout.h — C ABI for lookout-core: a chart-rendering widget over tile57 +
 * SDL_GPU. Open a baked chart, drive the view, set the full S-52 mariner state,
 * and render (window or offscreen). Build (tessellation) is lazy: set state,
 * then render; the widget re-tessellates only when it must.
 *
 * A minimal, orthogonal surface meant to carry a chartplotter (boat marker,
 * routes, tap-to-identify) on top:
 *   open/close · fit/set/get view · resize · pan/zoom · screen<->geo ·
 *   get/set mariner (ALL S-52 settings) · build/render/snapshot · pick.
 */
#ifndef LOOKOUT_H
#define LOOKOUT_H
#include <stdint.h>
#include <stddef.h>
#include "tile57.h"   /* tile57_mariner, tile57_query_cb */
#ifdef __cplusplus
extern "C" {
#endif

typedef struct lookout lookout;

/* The shell's settings file. lookout-shell.h has the calls; it is declared here
 * because both that header and the set list in lookout-library.h need one. */
typedef struct lookout_store lookout_store;

/* A camera pose. rotation_deg is course-up rotation (0 = north-up). */
typedef struct { double lon, lat, zoom, rotation_deg; } lookout_view;

/* Native handle kinds for lookout_open_in_window. The host hands lookout its
 * native drawing surface and keeps its own toolkit + event loop; lookout
 * renders and presents straight into it:
 *   - Apple: a CAMetalLayer (an NSView's backing layer on macOS, a UIView's
 *     layerClass on iOS), rendered via Metal.
 *   - Android: an ANativeWindow* (ANativeWindow_fromSurface of a SurfaceView's
 *     Surface), rendered via Vulkan. Builds with -Dbackend=vk only.
 *   - Windows / Linux: one of the small structs below, rendered via Vulkan
 *     (-Dbackend=vk). They exist because these window systems need TWO values
 *     to identify a surface, and native_handle is one pointer: fill one in and
 *     pass its address. It is read during the open call and not retained.
 * Values 2, 3 and 6 are reserved (SDL-hosted desktop windows; see gpu_sdl.zig). */

/* HWND to present on. `hinstance` may be NULL — the loader then uses the module
 * the window belongs to. */
typedef struct { void *hinstance; void *hwnd; } lookout_win32_window;

/* Xlib Display* and the Window XID to present on. For a toolkit host, this is
 * the CHILD window created for the chart, not the toplevel. */
typedef struct { void *display; unsigned long window; } lookout_x11_window;

/* wl_display* and the wl_surface* to present on. For a toolkit host, this is
 * the subsurface created for the chart, not the toplevel's surface. */
typedef struct { void *display; void *surface; } lookout_wayland_surface;

typedef enum {
    LOOKOUT_NATIVE_NONE = 0,           /* offscreen only (snapshot) */
    LOOKOUT_NATIVE_METAL_LAYER = 1,    /* CAMetalLayer* (macOS & iOS) */
    LOOKOUT_NATIVE_WIN32_HWND = 4,     /* lookout_win32_window*   (vk backend) */
    LOOKOUT_NATIVE_X11_WINDOW = 5,     /* lookout_x11_window*     (vk backend) */
    LOOKOUT_NATIVE_ANDROID_WINDOW = 7, /* ANativeWindow* (Android, vk backend) */
    LOOKOUT_NATIVE_WAYLAND_SURFACE = 8,/* lookout_wayland_surface* (vk backend) */
    LOOKOUT_NATIVE_D3D12_PANEL = 10    /* no handle (d3d12 backend): the core
                                        * makes a composition swapchain; fetch
                                        * it with lookout_d3d12_swapchain */
} lookout_native_kind;

/* ---- lifecycle --------------------------------------------------------- */
/* Open a baked chart (.pmtiles) and create the GPU device. want_window!=0 opens
 * a window (needs a display); else rendering is offscreen. NULL on error. */
lookout *lookout_open(const char *chart_path, uint32_t width, uint32_t height,
                      int want_window, int want_msaa);
/* Open MANY baked charts and compose them (a chart library / ENC_ROOT cache).
 * tile57 mmaps each path — the set is never fully resident. Enumerate the
 * directory host-side and pass the paths. */
lookout *lookout_open_charts(const char *const *paths, size_t n,
                             uint32_t width, uint32_t height,
                             int want_window, int want_msaa);

/* Embed into your app's view: pass its CAMetalLayer and lookout renders and
 * presents straight into it — your app keeps its own toolkit and event loop.
 * Drive it with lookout_render() each frame; forward input via lookout_pan/
 * zoom/set_view and lookout_resize on native resize. (For hosts that only want
 * pixels, use lookout_snapshot_rgba instead — no layer needed.) */
lookout *lookout_open_in_window(lookout_native_kind kind, void *native_handle,
                                const char *chart_path,
                                uint32_t width, uint32_t height, int want_msaa);
/* Embed a composed chart LIBRARY (a directory of cells) into your native window —
 * like lookout_open_in_window but for many baked charts at once. NULL on error. */
lookout *lookout_open_charts_in_window(lookout_native_kind kind, void *native_handle,
                                       const char *const *paths, size_t n,
                                       uint32_t width, uint32_t height, int want_msaa);
void lookout_close(lookout *h);

/* Give up the host's surface WITHOUT closing the chart, for a shell whose
 * window comes and goes under it: an Android SurfaceView loses its surface
 * every time the app backgrounds, and closing there throws away a library that
 * takes seconds to reopen. The GPU surface and its swapchain go; the opened
 * cells, the atlas bake, the scene and the plugin layer with its alerts all
 * stand. The native handle is free the moment this returns.
 *
 * Also hands back the engine's reclaimable caches when a memory warning has
 * asked for them, because there is no frame left to do it in.
 *
 * Externally serialized like lookout_close: no other call may be in flight,
 * and nothing may render until a surface is attached again. */
void lookout_detach_surface(lookout *h);

/* Present on a new native surface after a detach: `kind` and `native_handle`
 * are the pair lookout_open_in_window took, width and height are LOGICAL
 * points. Only the surface and the swapchain are rebuilt. Returns 0, or -1
 * when the new surface cannot be adopted, which leaves the chart detached so a
 * host that must have a view can fall back to reopening. */
int  lookout_attach_surface(lookout *h, lookout_native_kind kind,
                            void *native_handle,
                            uint32_t width, uint32_t height);

/* 1 if the symbol/font atlas cache is already built — the next open won't need
 * the one-time rasterize (~1.3s at 1x, more at HiDPI). Call before opening to
 * show a "preparing chart symbols" indicator only on the first run. */
int lookout_atlas_cache_ready(void);

/* Point the atlas cache at a host-owned writable directory, BEFORE opening.
 * Desktop hosts can skip this (XDG_CACHE_HOME, LOCALAPPDATA on Windows, or the
 * platform default under HOME apply); Android must call it, having no cache path in its environment. */
void lookout_set_cache_dir(const char *path);

/* The folder where the shell can keep the files of online charts, in the same cache.
 * The answer is the length, or 0 with no cache or with too little room in `out`. The
 * core makes no folder and reads nothing there. */
size_t lookout_online_cache_dir(char *out, size_t cap);

/* ---- view -------------------------------------------------------------- */
void lookout_fit_chart(lookout *h, lookout_view *out); /* fit the chart with the most detail */
void lookout_fit_all(lookout *h, lookout_view *out); /* fit all open charts */
void lookout_default_view(lookout *h, lookout_view *out); /* opening view, no saved pose */
void lookout_set_view(lookout *h, const lookout_view *v);
/* Glide from the view `from` to the one that is set now, in `seconds`. Call it
 * after lookout_set_view, lookout_follow_set, lookout_course_up_set, or
 * lookout_reset_rotation, with the view of before. A view far away starts near
 * its end, with the zoom and the turn of the new view. The last picture stays
 * until the renderer has one for the new place, for 0.5 s at most. A pan, a
 * zoom, a turn, or a fling with 0,0 ends it where it is. With 0 seconds the new
 * view stays as it is. */
void lookout_glide_from(lookout *h, const lookout_view *from, double seconds);
void lookout_get_view(lookout *h, lookout_view *out);
int  lookout_resize(lookout *h, uint32_t width, uint32_t height); /* points */
float lookout_pixel_density(lookout *h);                          /* HiDPI px/pt */
/* Declare the host's scale factor (Android DisplayMetrics.density, GTK's
 * gtk_widget_get_scale_factor, …) instead of letting the backend infer it from
 * surface pixels / declared points. Optional, but state it whenever the host
 * knows: inference is a division that a mid-resize or mid-rotation frame can
 * catch between the two values. */
void lookout_set_pixel_density(lookout *h, float density);

/* ---- interaction --------------------------------------------------------- */
/* Each place on the screen is in points from the top left corner of the view,
 * the unit of lookout_resize, also on a screen with more than one pixel for a
 * point. Do not multiply or divide by the pixel density. */
void lookout_pan(lookout *h, float dx_pt, float dy_pt);
void lookout_zoom_at(lookout *h, double dzoom, float x_pt, float y_pt);
void lookout_pan_logical(lookout *h, float dx_pt, float dy_pt);
/* Zoom by `dzoom` about a point, eased: the camera reaches the new zoom about
 * 85 ms later. For a wheel click or a keyboard step, so a discrete input draws
 * as a continuous move. */
void lookout_zoom_at_logical(lookout *h, double dzoom, float x_pt, float y_pt);
/* The same zoom with no ease, for a gesture that states the zoom continuously,
 * such as a pinch. The chart holds the point under the fingers and follows
 * them frame for frame. Clears an ease already running. */
void lookout_zoom_about_logical(lookout *h, double dzoom, float x_pt, float y_pt);
/* A zoom about a point that can be on a symbol of the chart, for a wheel, a touchpad, and a
 * double click. On a symbol the chart grows about the true place of that symbol, so it
 * stands still. The symbol is looked up when the zoom begins. Beside a symbol, and while
 * the chart follows the boat, it is one of the two calls above: with an ease, or with
 * none when `eases` is 0. */
void lookout_zoom_on_symbol(lookout *h, double dzoom, float x_pt, float y_pt, int eases);
void lookout_screen_to_geo(lookout *h, float x_pt, float y_pt, double *lon, double *lat);
void lookout_geo_to_screen(lookout *h, double lon, double lat, float *x_pt, float *y_pt);
/* How far the charted water goes from a point of the screen, in points, for an
 * effect that must stay on the water, such as the ripple of a touch. It fills
 * out[0..count] with a distance for each direction: the first is straight up on
 * the screen, and the others follow clockwise around the whole circle. A
 * distance is at most `most`, and at most 64. 0 is land, or no chart. */
void lookout_water_logical(lookout *h, float x_pt, float y_pt, float most, float *out, size_t count);
/* A question that holds up no frame, in two steps. First make a spot: a place
 * with what the view of now says about it. That takes the lock of a frame, for
 * an instant. Then ask with the spot, from a thread of your own. The question
 * takes no lock of a frame, and its answer is the one for the view of the spot,
 * also when the chart has moved since. lookout_close must wait for the question.
 * The fields are for the core. */
typedef struct {
    double lon, lat, zoom, up_deg;
    int feet, hidden, step, level;
} lookout_spot;
void lookout_spot_at(lookout *h, double lon, double lat, lookout_spot *out);
void lookout_spot_at_logical(lookout *h, float x_pt, float y_pt, lookout_spot *out);
/* As lookout_water_logical. */
void lookout_water_at_spot(lookout *h, const lookout_spot *spot, float most, float *out, size_t count);

/* ---- follow mode -------------------------------------------------------- */
/* Hold own ship at a fixed point on screen — the horizontal centre, three
 * quarters down the view, so the water ahead fills it — and move the chart
 * under the ship as the fix updates. Turning it on moves the chart at once
 * when a fresh fix exists. With no fix, or one past the 5 s staleness window,
 * the camera holds and follow waits for one.
 *
 * The core turns follow off itself on lookout_pan and lookout_pan_logical: a
 * pan hands the chart back to the mariner. Zoom and rotation leave it on, and
 * a zoom while following pivots on own ship whatever point you pass.
 *
 * The position comes from the plugin layer, so follow needs plugins running to
 * do anything. */
void lookout_follow_set(lookout *h, int on);

/* What follow mode is doing: 0 off, 1 following own ship, 2 on but waiting for
 * a fix. Non-zero means follow is on, so `!= 0` is enough for a control that
 * draws two states. Poll it on your render tick: the core turns follow off on
 * a pan, so a button that tracks only its own taps goes wrong. */
int lookout_follow_active(lookout *h);

/* How much of the foot of the view something covers, such as a bar, in the points of
 * lookout_resize. The chart holds own ship above it, at three quarters of the free
 * height, and an area that reaches above it has its sign there. 0 at the start. While
 * the chart follows, the new place counts at once: call lookout_glide_from after it to
 * glide there. */
void lookout_follow_foot(lookout *h, float points);

/* Course up: turn the chart so own ship's heading points up the screen, and
 * keep turning it as the ship turns. Heading when the compass is fresh, else
 * course over ground; with neither the chart holds and the control waits.
 * Independent of follow — either mode works alone.
 *
 * The core turns course up off itself when the mariner rotates the chart by
 * hand or asks for north up. */
void lookout_course_up_set(lookout *h, int on);

/* 0 off, 1 turning with own ship, 2 on but waiting for a heading. */
int lookout_course_up_active(lookout *h);

/* Own ship does not step from fix to fix. The core carries the newest fix
 * forward along COG at SOG (stopping at the 5 s staleness window) and both the
 * camera and the own-ship overlay ride that display position, so the boat sits
 * still on screen and the chart slides. While it moves, lookout_needs_redraw
 * answers 1 every frame. */

/* ---- own ship's position ------------------------------------------------ */
/* What a position readout may say. A stale fix is never presented as a live
 * one, which is why the middle state exists: "the fix dropped" and "you never
 * set one up" are different problems and want different answers from the
 * mariner. */
typedef enum {
    LOOKOUT_FIX_NONE = 0, /* no source of position at all */
    LOOKOUT_FIX_LOST = 1, /* a source exists, its fix aged out or was lost */
    LOOKOUT_FIX_LIVE = 2  /* a fix inside its freshness window */
} lookout_fix_state;

/* Own ship's REPORTED position, and how much to believe it. Returns a
 * lookout_fix_state; *lon and *lat (either may be NULL) are written ONLY for
 * LOOKOUT_FIX_LIVE.
 *
 * A READOUT SHOWS THESE NUMBERS OR IT SHOWS NONE. It never falls back to the
 * map centre or the cursor: a coordinate with no boat behind it is exactly the
 * ambiguity this removes, and panning away from own ship is when a mistaken
 * value is dangerous. The coordinates of a PLACE come from the chart menu,
 * on demand, at the point the mariner asked about.
 *
 * The reported fix, not the display position own ship draws at: that one is
 * carried forward along COG between fixes, and a dead-reckoned number must
 * never be shown as a reported value. Staleness is the vessel store's own account,
 * so there is no second clock to disagree with it.
 *
 * LOOKOUT_FIX_NONE is the state that carries a fix-it: no plugin has ever
 * published a position, so the mariner has no source configured (desktop:
 * offer Settings > Connections) or the device's own receiver has not been
 * asked for permission (phones and tablets). */
int lookout_own_ship(lookout *h, double *lon, double *lat);

/* One number of the boat, by its Signal K path: metres, metres per second,
 * kelvin, pascals, and degrees for an angle, not radians. For example
 * navigation.speedOverGround, navigation.courseOverGroundTrue,
 * environment.depth.belowTransducer.
 *
 * Returns a lookout_fix_state. LOST is a value past its freshness window, or a
 * source that says it has none now. *age_s is the age of the last word of the
 * source. For LOST, *value has the old number when there is one, so a readout
 * can show it as old. It must never look live.
 *
 * Both are NaN when there is no such number, and either may be NULL. */
int lookout_boat_value(lookout *h, const char *path, double *value, double *age_s);

/* ---- markers ------------------------------------------------------------- */
/*
 * The mariner's own mark on the water: a rock they were told about, a crab
 * pot, an anchorage to come back to. Not a route and not a waypoint in a
 * navigation sense.
 *
 * The core owns them, because every shell shows the same ones and they must
 * survive a restart, and they are CHART-INDEPENDENT: a marker belongs to the
 * boat, not to the cell that happened to be open, so it survives changing
 * chart libraries. The core writes them under the per-user directory beside
 * the installed plugins (macOS: ~/Library/Application Support/Lookout Marine/
 * markers.json) and reads them back at every open. A shell stores nothing.
 *
 * They draw themselves, in the S-52 mariner magenta reserved for the mariner's
 * own additions, with their names beside them. A shell adds no drawing code.
 */

/* One marker. `name` is NUL-terminated and BORROWED: valid until the next call
 * that changes the markers (add, rename, remove). Copy it if you keep it. */
typedef struct {
    uint64_t    id;
    double      lon, lat;
    const char *name;
    size_t      name_len;
    int64_t     dropped_ms; /* when it was dropped, Unix epoch milliseconds */
} lookout_marker;

/* Drop a marker at a geographic point. Returns its id, or 0 when nothing could
 * be stored.
 *
 * THE DROP NEVER WAITS FOR TYPING. A mariner drops a mark one-handed on a
 * moving boat, so this places it AND names it in one call: "Mark 1", "Mark 2",
 * counting up from the highest number in use, so two marks are never called
 * the same thing and a mariner who never renames one still has something to
 * say on the radio. Renaming is a separate, unhurried action. */
uint64_t lookout_marker_add(lookout *h, double lon, double lat);

/* Walk the markers in drop order. lookout_marker_get answers 1 while `i` is in
 * range, 0 past the end; lookout_marker_by_id answers 0 once a marker is
 * gone. */
uint32_t lookout_marker_count(lookout *h);
int lookout_marker_get(lookout *h, uint32_t i, lookout_marker *out);
int lookout_marker_by_id(lookout *h, uint64_t id, lookout_marker *out);

/* The marker nearest a LOGICAL point: 1 when one is within about 14 pt of it,
 * 0 when none is. This is what decides a chart menu's items: over a marker it
 * offers Rename and Remove in place of Drop. */
int lookout_marker_at(lookout *h, float x_pt, float y_pt, lookout_marker *out);

/* Rename one marker, up to 32 characters; longer is cut on a character
 * boundary. An EMPTY name keeps the old one, because a field the mariner
 * cleared and left is not a request for a nameless mark. Returns 0, or -1 for
 * an unknown id. */
int lookout_marker_rename(lookout *h, uint64_t id, const char *name);

/* Remove one marker. Returns 0, or -1 for an unknown id. */
int lookout_marker_remove(lookout *h, uint64_t id);

/* The edges of a chart, in degrees. */
typedef struct {
    double west, south, east, north;
} lookout_area;

/* Say on the chart where a chart is known and not ready to draw. Each area in
 * view gets a dashed outline, and the words "Chart not ready yet" where they
 * have room. The list takes the place of the one before it, and it is copied.
 * With `n` 0 it is empty. An area over the 180th meridian is left out. A new
 * handle has no areas. The shell gives the files of
 * lookout_chart_set_to_prepare that are `located` and not `stale`: a stale one
 * still draws its older chart. */
void lookout_set_waiting(lookout *h, const lookout_area *areas, size_t n);

/* A place that a better chart would show with more detail than the one that draws.
 * An area over the 180th meridian has an east above 180. */
typedef struct {
    lookout_area area;
    uint8_t on_its_way; /* 1 while the better chart is on its way */
} lookout_better;

/* Say on the chart where a better one exists and does not draw. Without it a coarse
 * chart looks like the best one. Each place gets a thin outline and the words
 * "Better chart on its way" or "Better chart not here", in a color that no object of
 * a chart has. The list takes the place of the one before it, and it is copied. A new
 * handle has none. lookout_noaa_look_missing gives the places for the charts of NOAA. */
void lookout_set_better(lookout *h, const lookout_better *places, size_t n);

/* Free a string the API handed over. lookout and the shell need not share a
 * malloc, so bytes lookout allocates only lookout can free. */
void lookout_string_free(char *s);

/* ---- mariner (ALL S-52 display settings) ------------------------------- */
/* Fill *m with tile57's canonical defaults, then edit and set. */
void lookout_mariner_defaults(tile57_mariner *m);
void lookout_get_mariner(lookout *h, tile57_mariner *out);
/* Apply the full state. Visibility-only changes (scheme, categories, text,
 * soundings, size) apply live; emission-changing ones (contours, units, dates,
 * viewing groups, point/boundary style, overscale, extra size scales) mark a
 * rebuild, done lazily on the next render. */
void lookout_set_mariner(lookout *h, const tile57_mariner *m);
/* The draft of the boat and the water that must be left below the keel, in meters. The
 * core raises an alarm when the sounder shows less than both. Pass 0 for `known` when the
 * draft is not from the person: the words of the alarm then ask for it. A draft of 0 or of
 * more than 100 m switches the alarm off, and it is off until the first call. */
void lookout_set_boat(lookout *h, double draft_m, double clearance_m, int known);
/* The warning of a danger on the chart ahead of the boat: 1 is on, and it is on until the
 * first call. It looks along the course for the next minute, and half a minute for land and
 * for water that is less deep than the safety contour. It needs a position, a course, a
 * speed of more than 0.75 m/s, and the plugins. No warning does not say that the way is
 * safe. A warning says that nobody looks ahead: at once when the chart is a picture or one
 * from the network with no chart of ours under it, and after half a minute when the chart
 * gives no answer, when no chart of ours has the water at the boat, or when the position
 * comes with no course or no speed. Water with no survey and water that only a coarse chart
 * has give no such warning. `height_m` is the height of the boat over the water. With 0,
 * nobody knows it, and a bridge or a cable is in no warning. */
void lookout_set_ahead(lookout *h, int on, double height_m);
/* The label languages the open charts state, as NUL-terminated ISO 639-2
 * codes, ascending. A shell offers the mariner these and nothing else: a
 * preferred_language outside the set draws the portrayed name. An S-57 chart
 * codes its one national name "und", which answers any language, so a set of
 * exactly {"und"} is a national-names switch rather than a menu.
 *
 * NULL with *out_n 0 when the library states none. The array and the codes
 * belong to the handle and are replaced when the open library changes, so a
 * shell that keeps them copies them. */
const char *const *lookout_chart_languages(lookout *h, size_t *out_n);

/* Hand over a font for the scripts the bundled label face has no glyphs for.
 *
 * The bundled Noto Sans covers Latin, Greek and Cyrillic. A chart naming its
 * features in another script draws blanks without this: CJK alone is some
 * 20,000 glyphs, which no bundled face or prebaked sheet carries. The layout
 * reports the characters it could not draw and lookout bakes exactly those out
 * of `bytes`, so only what a chart actually names is ever rasterized.
 *
 * Every platform ships a face for the scripts its users read, and each shell
 * knows where its own font store is, so the SHELL finds the file and lookout
 * takes the bytes — the same division as lookout_set_cache_dir. `bytes` is a
 * TrueType file or a collection, of which the first face is read. It is
 * BORROWED: keep it mapped for the life of the handle. NULL, or len 0, clears
 * it. A platform with nothing to offer passes nothing and draws blanks, as it
 * did before. */
void lookout_set_fallback_font(lookout *h, const uint8_t *bytes, size_t len);

/* 1 when a face can draw a codepoint: it has a glyph for it AND the glyph
 * baker can read that glyph's outlines. Ask before handing a face over.
 *
 * The two are not the same question, and a platform font store answers the
 * first one only. Apple's UI faces cover CJK and are exactly what CoreText
 * returns for Chinese text, but they carry Apple's own `cidg` outlines rather
 * than glyf or CFF, and nothing comes out of them. Installing one draws blank
 * labels with nothing to say why. Walk the faces the platform offers for a
 * character of the script and install the first that answers 1. No handle:
 * this is a question about bytes. */
int lookout_font_covers(const uint8_t *bytes, size_t len, uint32_t codepoint);

/* The same question about the face lookout already draws labels with, so a
 * shell can tell which of a chart's languages need a platform font and which
 * are drawn already. A chart stating Finnish, Inuktitut, Inari Sami and
 * Swedish needs a face for ONE of them: without this a shell looks up the
 * first, finds a Latin face it did not need, and leaves the syllabics blank. */
int lookout_label_font_covers(uint32_t codepoint);

/* ---- S-52 colours ------------------------------------------------------ */

/* One colour from the palette the engine draws with, by S-52 token (DEPVS,
 * DEPMS, DEPMD, DEPDW, LANDA, ...) and scheme (tile57_scheme: 0 day, 1 dusk,
 * 2 night), as RGBA in 0..1. Returns 1 and fills `out` when the token is in
 * the table, else 0.
 *
 * The core adds BAND1 to BAND6, a ramp for the six usage bands from overview
 * to berthing. In the day scheme BAND2 to BAND5 equal DEPDW, DEPMD, DEPMS and
 * DEPVS. Dusk and night have a ramp of their own, dimmest at BAND1.
 *
 * For a shell drawing its own chart legend. Reading the engine's own table
 * keeps a legend and the chart from drifting apart. */
int lookout_s52_color(const char *token, uint32_t scheme, float out[4]);

/* ---- build + render ---------------------------------------------------- */
int lookout_build(lookout *h);                 /* force (re)tessellation */
int lookout_render(lookout *h);                /* one window frame (1=drawn, 0=headless) */
/* One live frame as RGBA rows from the top, for a host that draws the chart as
 * a picture in a scene of its own (LOOKOUT_NATIVE_NONE). dst has width x height
 * x 4 bytes, in PIXELS. Returns 1 when it wrote a frame, 0 when there was none,
 * -1 on an error. Unlike lookout_snapshot_rgba it never waits for a build. */
int lookout_render_rgba(lookout *h, uint8_t *dst, size_t dst_len);
/* With 1, the host still shows the last picture that lookout_render_rgba or
 * lookout_render_texture gave it. When the next one would be the same, these two then
 * draw nothing, write nothing, and return 2. Set it to 0 when that picture is gone, for
 * example after a resize. It starts with 0. */
void lookout_set_keeps_picture(lookout *h, int on);

/* A texture that lookout draws a frame into and that the renderer of the host
 * samples with no copy, on the same GPU. It works for a handle with no window
 * (LOOKOUT_NATIVE_NONE), with Metal and with Vulkan on Linux.
 *
 * The host makes two or three at the size of the chart, draws into one that
 * its renderer does not use, and shows it. After a resize it makes new ones. */
typedef struct lookout_texture lookout_texture;
/* A new texture at the current size, or NULL when the GPU cannot share one:
 * then use lookout_render_rgba. */
lookout_texture *lookout_texture_create(lookout *h);
/* Call it before lookout_close. A handle of the texture stays valid. */
void lookout_texture_destroy(lookout *h, lookout_texture *t);
/* As lookout_render, into the texture. It returns when the GPU has drawn the
 * frame. -1 also when the chart has another size than the texture. 2 as in
 * lookout_set_keeps_picture. */
int lookout_render_texture(lookout *h, lookout_texture *t);

typedef struct {
    int kind;               /* 1 = Metal, 2 = Vulkan */
    uint32_t width, height; /* PIXELS */
    void *metal;            /* id<MTLTexture>, BGRA8Unorm, one reference */
    /* Vulkan: an OPAQUE_FD of the memory of a VkImage. The importer makes its
     * image with the same values: 2D, one level, layer and sample, optimal
     * tiling, R8G8B8A8_UNORM, usage color attachment, sampled and transfer
     * source. A drawn frame has the layout SHADER_READ_ONLY_OPTIMAL and is
     * released to VK_QUEUE_FAMILY_EXTERNAL. */
    int fd;
    uint32_t memory_type;   /* memoryTypeIndex */
    uint64_t size;          /* allocationSize */
    uint32_t dedicated;     /* 1 = the allocation is dedicated to the image */
    uint8_t device[16];     /* deviceUUID: only the same GPU and driver can */
    uint8_t driver[16];     /* driverUUID  read the memory */
} lookout_texture_handle;
/* What the renderer of the host needs. Returns 1, or 0 on an error. The host
 * frees the handle with lookout_texture_handle_free, on any thread, also after
 * lookout_texture_destroy and lookout_close. */
int lookout_texture_get_handle(lookout *h, lookout_texture *t, lookout_texture_handle *out);
void lookout_texture_handle_free(lookout_texture_handle *handle);
/* 1 if a redraw is needed (view/state changed, a build is filling in, or the
 * view left coverage). When 0 the chart is static — block on events, no CPU.
 * Render on demand: call lookout_render only when this returns 1. */
int lookout_needs_redraw(lookout *h);

/* D3D12-panel mode only. The core-owned IDXGISwapChain* for
 * ISwapChainPanelNative::SetSwapChain; NULL on any other kind or backend.
 * The core keeps ownership and resizes it on lookout_resize. */
void *lookout_d3d12_swapchain(lookout *h);

int lookout_snapshot_png(lookout *h, const char *path);
int lookout_snapshot_rgba(lookout *h, uint8_t *dst, size_t dst_len); /* w*h*4 */

/* ---- pick (S-52 cursor pick at a geo point) ---------------------------- */
void lookout_pick(lookout *h, double lon, double lat, const tile57_query_cb *cb);

/* The pick a chartplotter should SHOW, through the same callback: the features
 * worth reporting, best first. The engine reports in draw order, which puts the
 * land area before the light that was tapped, so the core applies three rules
 * every shell would otherwise re-invent:
 *
 *   - a meta object stays only when it carries something to read (M_NPUB holds
 *     the chart's cautions; M_QUAL answers every pick and says nothing),
 *   - a feature the cell gave no attributes never leads,
 *   - the most specific object wins: point, then line, then area, and what the
 *     object is decides within that.
 *
 * It also states depths in the mariner's unit and prints that unit, because a
 * cell holds only metres: VALSOU, VALDCO, DRVAL1 and DRVAL2 read "17 ft" or
 * "5.4 m", matching the chart label digit for digit. Feet are whole feet,
 * truncated down. Heights (VERCLR, HEIGHT, ELEVAT) stay metric — a height is a
 * unit the mariner does not carry.
 *
 * Use this for a pick report; use lookout_pick when you want the engine's own
 * list untouched, in metres. */
void lookout_pick_ranked(lookout *h, double lon, double lat, const tile57_query_cb *cb);

/* ---- reading the pick ------------------------------------------------------
 *
 * The same pick as lookout_pick_ranked, as structs: the page the engine
 * composed beside the payload the cell states. A read is a copy, and everything
 * it hands back dies at lookout_picks_free. */

typedef struct lookout_picks lookout_picks;

/* Why a feature's body has nothing to read. */
typedef enum {
    /* It has something to read. */
    LOOKOUT_PICK_READS         = 0,
    /* The cell gave the feature no attributes at all. */
    LOOKOUT_PICK_NO_ATTRIBUTES = 1,
    /* What it gave is provenance, and the mariner asked about the water. */
    LOOKOUT_PICK_SOURCE_ONLY   = 2
} lookout_pick_empty;

/* One line of the page, or one line of the source fold. `depth` indents a
 * sub-attribute under its heading: S-101 nests where S-57 was flat. */
typedef struct {
    const char *label;
    const char *value;
    int depth;
    /* 1 when the value names a file the bake stored beside the chart
     * (TXTDSC, NTXTDS, PICREP, fileReference), and 1 again when that file is a
     * picture rather than text. lookout_aux_file reads it. */
    int file;
    int picture;
} lookout_pick_row;

typedef struct {
    /* The S-57 class and the cell, as the engine reported them. */
    const char *cls;
    const char *chart;
    /* The operative fact, then the object in chart language. `subtitle` is
     * empty when the page has none. */
    const char *title;
    const char *subtitle;
    const char *chip;
    /* The provenance line: the cell, the source, its date, the scale range. */
    const char *footnote;
    lookout_pick_empty empty;
    /* The payload as the cell states it, in METRES, for the clipboard. The
     * page above states depths in the mariner's unit. */
    const char *raw;
} lookout_pick_feature;

/* The features under a point, best first, by the rules lookout_pick_ranked
 * applies. NULL when the engine could not look or there is no memory: a shell
 * must not show that as a place with nothing in it. */
lookout_picks *lookout_picks_read(lookout *h, double lon, double lat);
/* The same for a spot, with no lock of a frame. */
lookout_picks *lookout_picks_at_spot(lookout *h, const lookout_spot *spot);
void           lookout_picks_free(lookout_picks *p);
const lookout_pick_feature *const *lookout_picks_all(const lookout_picks *p, size_t *out_n);
/* What the cell wrote for a mariner to read. */
const char *const *lookout_pick_notes(const lookout_pick_feature *f, size_t *out_n);
/* The page's detail rows, in reading order. */
const lookout_pick_row *const *lookout_pick_rows(const lookout_pick_feature *f, size_t *out_n);
/* The payload flattened depth first, object keys in alphabetical order. A
 * container becomes a heading row with no value and its parts indent under it.
 * This is the source fold, and the clipboard copy. */
const lookout_pick_row *const *lookout_pick_source(const lookout_pick_feature *f, size_t *out_n);

/* A file a picked feature points at, rather than carries: TXTDSC and NTXTDS name
 * a text file, PICREP names a picture, and S-101 puts the same in a
 * fileReference. `cell` is the chart name the pick reported; `name` is the value
 * of the attribute. The bake stores those files beside the chart, and the match
 * ignores case.
 *
 * *bytes is NULL and *len is 0 when the chart carries no such file. The bytes
 * belong to the handle and stay valid until lookout_close; *mime is static. */
void lookout_aux_file(lookout *h, const char *cell, const char *name,
                      const uint8_t **bytes, size_t *len, const char **mime);

/* ---- convenience live toggles ------------------------------------------ */
void lookout_cycle_scheme(lookout *h);
void lookout_toggle_text(lookout *h);
void lookout_toggle_soundings(lookout *h);
void lookout_toggle_other_category(lookout *h);
void lookout_nudge_safety_contour(lookout *h, double delta);
void lookout_adjust_size(lookout *h, float factor);

/* ---- smooth interaction ------------------------------------------------ */
/* Shift-drag course-up rotation: rotate about the view centre by the angle the
 * cursor swept from (x0,y0) to (x1,y1), both logical points. */
void lookout_rotate_drag_logical(lookout *h, float x0_pt, float y0_pt, float x1_pt, float y1_pt);
/* Snap the view back to north-up. */
void lookout_reset_rotation(lookout *h);
/* OS memory warning: trim reclaimable engine caches at the next safe point. */
void lookout_memory_warning(lookout *h);
/* Start a momentum pan with a logical-px/sec velocity (0,0 stops any coast when
 * a grab starts). */
void lookout_fling_start(lookout *h, double vx, double vy);
/* 1 while an eased zoom or fling is in progress — render every frame while true. */
int  lookout_animating(lookout *h);
/* Advance the eased zoom / fling by dt seconds; call each frame while animating. */
void lookout_tick_anim(lookout *h, double dt);
/* 1 while a background tessellation is filling in — use a short idle timeout. */
int  lookout_is_building(lookout *h);
/* 1 when the producer withdrew what is open, and nothing current is with it. The
 * chart still draws, with stripes, so the app must say that it is not for
 * navigation. A withdrawn chart in a set with others does not draw at all, and
 * then this is 0. The answer comes some moments after the open. */
int  lookout_withdrawn(lookout *h);
/* The colors (tile57_scheme) of the picture that is up. After a change of the
 * scheme this follows some frames later, so change the colors of the app with
 * it, and nothing bright stands beside a dark chart. */
int  lookout_scheme_shown(lookout *h);
/* The current view's 1:N scale denominator (for the HUD), from the camera math. */
/* Live overscale factor (>=1), of the chart in view that is enlarged the most;
 * indicate when > ~1.05. */
double lookout_overscale(lookout *h);
/* About the zoom at which a more detailed chart of this view comes on the screen, or 0 when
 * none waits. Between the scales of two charts the wider one stays, larger than its survey,
 * and it can lack a danger that the finer one has: tell the person to zoom in. */
double lookout_finer_zoom(lookout *h);
double lookout_scale_denominator(lookout *h);

/* The rest of the surface. Including lookout.h includes all four headers. */
#include "lookout-library.h"
#include "lookout-plugins.h"
#include "lookout-shell.h"

#ifdef __cplusplus
}
#endif
#endif /* LOOKOUT_H */

/* lookout-shell.h - the shell kit: the license manifest, the format kit and
 * the coverage coastline.
 * Included from lookout.h. */
#ifndef LOOKOUT_SHELL_H
#define LOOKOUT_SHELL_H
#include <stdint.h>
#include <stddef.h>
#include "lookout.h"
#ifdef __cplusplus
extern "C" {
#endif

/* ---- licenses ---------------------------------------------------------- */

/* This app's terms and every component it is built from, as JSON, for the
 * licenses screen. Baked in from vendor/licenses/licenses.json, so it is
 * complete with no connection.
 *
 *   {"app":{"name":"Lookout Marine","summary":"...","license":"MIT",
 *           "copyright":"...","url":"...","text":"<the full MIT text>"},
 *    "components":[
 *      {"id":"ztcl","name":"ztcl","group":"Plugins",
 *       "summary":"...","license":"BSD 2-Clause",
 *       "license_short":"BSD-2-Clause",
 *       "license_note":"...","version":"1.0.0","commit":"25bd7eb...",
 *       "pinned_in":"build.zig.zon","copyright":"...","url":"...",
 *       "shells":["android","ztk-linux","ztk-macos","ztk-windows","ztk-ios","ztk-android"],
 *       "text":"<the full license text>","notice":""}]}
 *
 * `app` is this app's own terms. It is not a component and does not belong in
 * the component count.
 *
 * `shells` is which builds carry that component: "android" for the app in
 * android/, and "ztk-linux", "ztk-macos", "ztk-windows", "ztk-ios" or
 * "ztk-android" for the app in ztk/. One manifest serves every build, so a shell draws the
 * entries that name it and no others.
 *
 * `license_short` names the same terms in twenty characters or less, for the
 * narrow column a list of components is read down. `license` is what a detail
 * pane says.
 *
 * `text` is the license, whole and unmodified, hard-wrapped as upstream wrote
 * it. Never truncate it or summarize it on screen.
 *
 * `notice` is the component's NOTICE file, which Apache 2.0 section 4(d) makes
 * travel with the software. It is a separate obligation from the license and
 * is empty for a component that ships none.
 *
 * An empty `license` means the terms could not be determined. The entry still
 * ships, and `license_note` says why. Empty `version` or `commit` means
 * upstream states none, and a component that publishes neither has both empty.
 *
 * Static storage: valid for the life of the process, needs no handle and is
 * safe from any thread. *out_len (NULL to ignore) receives the length. */
const char *lookout_licenses_json(size_t *out_len);

/* ---- reading the licenses --------------------------------------------------
 *
 * The same manifest, as structs, filtered to the shell that asks. A read is a
 * copy, and everything it hands back dies at lookout_licenses_free. */

typedef struct lookout_licenses lookout_licenses;

/* Above this many components a screen groups the rows under their headings and
 * offers a search. Below it the headings outnumber the rows. */
#define LOOKOUT_LICENSES_GROUP_ABOVE 12

/* One component, or this app's own terms. Every field above is documented for
 * lookout_licenses_json and means the same here. */
typedef struct {
    const char *id;
    const char *name;
    const char *group;
    const char *summary;
    const char *license;
    const char *license_short;
    const char *license_note;
    const char *version;
    const char *commit;
    const char *pinned_in;
    const char *copyright;
    const char *url;
    const char *text;
    const char *notice;
} lookout_license;

/* The components `shell` ships with: "android", "ztk-linux", "ztk-macos",
 * "ztk-windows", "ztk-ios" or "ztk-android". One manifest serves every build, so a shell reads the entries
 * that name it and no others. A shell the manifest never names gets this app's
 * terms and no components. NULL only when the read cannot be allocated. */
lookout_licenses *lookout_licenses_read(const char *shell);
void              lookout_licenses_free(lookout_licenses *l);
/* The components, in the order the manifest lists them. Group them by `group`
 * in that order, which the manifest sets. */
const lookout_license *const *lookout_licenses_all(const lookout_licenses *l, size_t *out_n);
/* This app's own terms. NOT a component and not in the count above, so it does
 * not belong in a component tally. Only `name`, `summary`, `license`,
 * `copyright`, `url` and `text` are set; the rest are empty. */
const lookout_license *lookout_licenses_app(const lookout_licenses *l);

/* ---- the settings store ----------------------------------------------------
 *
 * What a shell keeps across launches, in one file: the camera pose, the
 * recents, the mariner settings, the plugin values, the chart links, the chart
 * sets and the raster charts. Four shells kept four stores over four platform
 * preference systems, and every one of them had to be taught the same key
 * names.
 *
 * THE FILE IS JSON at <dir>/settings.json: one object of groups, each an object
 * of keys. A value keeps the type it was written with, so a number is a JSON
 * number, a flag is true or false and a list is an array of strings. What a
 * value MEANS is still the accessor's business, and every accessor coerces: a
 * number read as text is its shortest form, and text read as a number is
 * parsed.
 *
 * WRITES COALESCE. A pose saved every three seconds does not fsync a file
 * every three seconds: a write marks the store dirty and the file is written at
 * the next lookout_store_flush, at lookout_store_close, or once the oldest
 * unwritten change is a second old.
 *
 * ONE LOCK over the file, so two writers cannot interleave and lose a group.
 *
 * A FILE THAT WILL NOT PARSE is set aside as settings.json.broken-<ms>-<n>
 * before an empty store replaces it, so each damaged copy stays and a mariner's
 * library is recoverable. lookout_store_aside names it. When the file can not be
 * set aside, the store never writes over it.
 *
 * No handle: a shell reads its store before it opens anything. */

/* `lookout_store` is declared in lookout.h, because the set list in
 * lookout-library.h needs one too.
 *
 * The groups. A shell that names its own group here names it for every shell. */
#define LOOKOUT_STORE_VIEW       "view"
#define LOOKOUT_STORE_RECENTS    "recents"
#define LOOKOUT_STORE_RASTER     "raster"
#define LOOKOUT_STORE_MARINER    "mariner.v1"
#define LOOKOUT_STORE_PLUGINS    "plugins.v1"
#define LOOKOUT_STORE_CHARTLINKS "chartlinks"
#define LOOKOUT_STORE_CHARTSETS  "chartsets"

/* Open the store under `dir`, reading settings.json if it is there. The
 * directory is made at the first write, so a shell that only reads leaves no
 * trace. NULL only when the store cannot be allocated. */
lookout_store *lookout_store_open(const char *dir);
/* The path of the file that this open set aside, because it would not parse.
 * NULL when nothing was wrong. A shell tells the person, as the app starts with
 * no settings then. The path of settings.json itself means that the file could not
 * be set aside: the store saves nothing until the person moves it. Borrowed until the store closes. */
const char *lookout_store_aside(const lookout_store *s);
/* Write anything waiting, then close. */
void lookout_store_close(lookout_store *s);
/* Write anything waiting now, whatever the coalesce window says. */
void lookout_store_flush(lookout_store *s);

int    lookout_store_has(lookout_store *s, const char *group, const char *key);
/* NULL when the key is not set. Borrowed until the next write to this store. */
const char *lookout_store_text(lookout_store *s, const char *group, const char *key);
/* `fallback` when the key is not set or does not parse as a number. */
double lookout_store_number(lookout_store *s, const char *group, const char *key,
                            double fallback);
/* "true" and "1" are true, "false" and "0" false, anything else `fallback`. */
int    lookout_store_flag(lookout_store *s, const char *group, const char *key,
                          int fallback);
/* NULL and *out_n 0 when the key is not set. Borrowed until the next write. */
const char *const *lookout_store_list(lookout_store *s, const char *group,
                                      const char *key, size_t *out_n);
/* The keys set under a group, in the order they were written. This is how a
 * shell reads back the plugin ids it saved a config for. Borrowed until the
 * next write. */
const char *const *lookout_store_keys(lookout_store *s, const char *group,
                                      size_t *out_n);

void lookout_store_set_text(lookout_store *s, const char *group, const char *key,
                            const char *value);
/* Written in its shortest form, so an integral value writes as an integer. */
void lookout_store_set_number(lookout_store *s, const char *group, const char *key,
                              double value);
void lookout_store_set_flag(lookout_store *s, const char *group, const char *key,
                            int value);
/* An EMPTY list clears the key, so a read of it comes back empty. */
void lookout_store_set_list(lookout_store *s, const char *group, const char *key,
                            const char *const *items, size_t n);
/* Forget a key. Forgetting the last key of a group forgets the group. */
void lookout_store_remove(lookout_store *s, const char *group, const char *key);

/* The mariner's display settings, read out of a store and written into one with
 * NO CHART OPEN. A settings screen is reachable before anything is opened and
 * after everything is closed, and what it shows and what it saves must be the
 * mariner's own choices either way.
 *
 * The read OVERLAYS: fill *m with lookout_mariner_defaults first, and a key the
 * store does not hold leaves that field alone. The same fields cross as the
 * engine's own save, so a setting made with no chart open is there when one is.
 *
 * `device_scale`, `scamin_filter_gate` and the viewing groups are not among
 * them: the first is the device's, the next one is a debug toggle, and the last
 * is a borrowed pointer.
 *
 * With a chart open the ENGINE does this itself, on its own cadence. Use these
 * only where there is no handle. */
void lookout_store_read_mariner(lookout_store *s, tile57_mariner *out);
void lookout_store_write_mariner(lookout_store *s, const tile57_mariner *m);

/* Hand the store to a chart handle and the ENGINE keeps the camera pose and the
 * mariner's display settings in it: they are restored at once, the pose is
 * written down as the mariner moves, and both are written at lookout_close and
 * lookout_detach_surface. Four shells each had their own copy of this, with the
 * same fields and the same cadence.
 *
 * The store belongs to the SHELL and must outlive the handle. Pass NULL to
 * detach, which writes the pose down on the way out. A handle with no store
 * persists nothing and behaves exactly as it did before there was one.
 *
 * The pose goes in the `view` group and the settings in `mariner.v1`, under
 * the names above, so a chart opened on one shell and moved on another reopens
 * where it was left.
 *
 * `device_scale`, `scamin_filter_gate` and the viewing groups are NOT saved: the
 * first is the device's, the next one is a debug toggle, and the last is a
 * borrowed pointer. */
void lookout_set_store(lookout *h, lookout_store *s);

/* ---- the frame loop --------------------------------------------------------
 *
 * When the next frame is, and what to advance before it: the gap since the last
 * tick, the fling, the queued chart-link answers, and the verdict.
 *
 * lookout_tick_anim, lookout_animating and lookout_needs_redraw stay for a
 * shell that has not adopted this. */

typedef enum {
    LOOKOUT_FRAME_RENDER = 0,
    /* Nothing to draw yet, and something is loading: ask again in `wait_ms`. */
    LOOKOUT_FRAME_WAIT   = 1,
    /* Nothing is moving. Stop the loop; lookout_frame_kick starts it again. */
    LOOKOUT_FRAME_IDLE   = 2
} lookout_frame_verdict;

typedef struct {
    lookout_frame_verdict verdict;
    /* For LOOKOUT_FRAME_WAIT: how long before asking again. 0 is the next
     * display tick, the rate a build fills in at. */
    int wait_ms;
    /* 1 while a background tessellation is filling in, for the loader. */
    int building;
} lookout_frame;

/* One tick. The gap since the last tick is measured here and capped: an app
 * that was in the background for a minute must not advance a fling by a minute.
 *
 * A shell that skips a LOOKOUT_FRAME_RENDER loses nothing, because the next
 * tick measures the whole elapsed gap. */
void lookout_frame_next(lookout *h, lookout_frame *out);

/* Start the loop again after a change the shell made itself: a gesture, an
 * opened chart, a setting. */
void lookout_frame_kick(lookout *h);

/* Called when a plugin has something new, a position, a target, an alert, or a
 * table, while the loop is stopped. Kick the loop then. With a wake set, the
 * loop stops when the plugins are quiet for some seconds: lookout_frame_next
 * then answers LOOKOUT_FRAME_IDLE. With none it asks again four times a second
 * for as long as a plugin runs.
 *
 * It comes once for each stop of the loop, from any thread. Post to the shell's
 * own loop and return. Do not call into lookout from it. After the function
 * returns with wake NULL, no call runs any more. */
typedef void (*lookout_wake)(void *user);
void lookout_set_wake(lookout *h, lookout_wake wake, void *user);

/* ---- the format kit ----------------------------------------------------
 *
 * The strings a mariner reads and the text a mariner types. Each writes into
 * the caller's buffer and allocates nothing, so none of it needs a handle and
 * all of it is safe from any thread.
 *
 * A writer NUL-terminates `out` and returns the length written, excluding the
 * NUL. It returns 0 and writes an empty string when `cap` is short, when `out`
 * is NULL, or when there is no string for the value. The buffer sizes below are
 * large enough for every value. */

#define LOOKOUT_COORD_MAX    32
#define LOOKOUT_POSITION_MAX 72
#define LOOKOUT_SCALE_MAX    32
#define LOOKOUT_COUNT_MAX    32
#define LOOKOUT_BYTES_MAX    32
#define LOOKOUT_DURATION_MAX 48
#define LOOKOUT_DEPTH_MAX    32

/* Degrees and decimal minutes with a hemisphere: "38°58.578'N". A longitude
 * (is_lat = 0) has three degree digits, so a pair keeps its column width.
 * Returns 0 for a value that is not finite. */
size_t lookout_fmt_coord_dm(double value, int is_lat, char *out, size_t cap);

/* A full position, latitude first: "38°58.578'N 076°28.920'W". */
size_t lookout_fmt_position(double lat, double lon, char *out, size_t cap);

/* The 1:N display scale with group separators: "1:13,267". The separator is a
 * comma on every shell, independent of locale. A denominator of zero or less
 * writes "1:—". */
size_t lookout_fmt_scale(double denominator, char *out, size_t cap);

/* The display scale at the width a phone has for it: from 1,000,000 up, in
 * millions to three significant figures ("1:4.80M", "1:12.3M", "1:123M").
 * Below that, the same string as lookout_fmt_scale. */
size_t lookout_fmt_scale_compact(double denominator, char *out, size_t cap);

/* A full position at two decimals of minutes, about two metres:
 * "38°58.58'N 076°28.92'W". For a readout row with no room for the third. */
size_t lookout_fmt_position_compact(double lat, double lon, char *out, size_t cap);

/* A count with a comma between each group of three: "7,214". The separator is
 * a comma on every shell, independent of locale. */
size_t lookout_fmt_count(uint64_t n, char *out, size_t cap);

/* A size, a thousand to the megabyte as NOAA states a download. Below a
 * gigabyte, megabytes to a tenth ("226.5 MB", "12 MB"). From there, gigabytes
 * to a hundredth ("1.23 GB", "10 GB"). Trailing zeros are dropped. */
size_t lookout_fmt_bytes(uint64_t bytes, char *out, size_t cap);

/* How a time is said: a countdown on a running job, or an estimate before one
 * starts. */
enum {
    LOOKOUT_DURATION_LEFT  = 0, /* "under a minute left", "about 3 min left",
                                   "about 1.5 h left" */
    LOOKOUT_DURATION_ABOUT = 1  /* "under a minute", "about a minute",
                                   "about 3 minutes", "about 1.5 hours" */
};

/* About how long `seconds` is, in one of the styles above: to the minute under
 * an hour, to a tenth of an hour past it. Returns 0 for a time that is negative
 * or not finite. */
size_t lookout_fmt_duration(double seconds, int style, char *out, size_t cap);

/* The unit for lookout_fmt_depth. LOOKOUT_DEPTH_BARE may be or-ed in to leave
 * the unit off, for a field that shows its unit beside it. */
enum {
    LOOKOUT_DEPTH_METRES = 0,
    LOOKOUT_DEPTH_FEET   = 1,
    LOOKOUT_DEPTH_BARE   = 2
};

/* A depth given in metres, shown in `unit` to a tenth, with a whole number
 * shown whole: "5 m", "1.8 m", "12 ft". Returns 0 for a depth that is not
 * finite. */
size_t lookout_fmt_depth(double v_m, int unit, char *out, size_t cap);

/* The S-52 navigational purpose band for a display scale: "Berthing",
 * "Harbor", "Approach", "Coastal", "General", "Overview", or "—" below 1:0.001.
 * Static storage, valid for the life of the process. */
const char *lookout_band_name(double denominator);

/* The name of an S-57 usage band, 1 to 6: "Overview", "General", "Coastal",
 * "Approach", "Harbor", "Berthing", or "Unknown" for any other number. Static
 * storage, valid for the life of the process. */
const char *lookout_usage_band_name(int band);

/* Parse a position the mariner typed: a decimal pair ("38.98, -76.48") or
 * degrees with hemispheres ("38°58.8'N 076°29.0'W", "38 58 30 N, 76 29 W").
 * Either half may lead in the hemisphere form. Returns 1 and fills *out_lat and
 * *out_lon (either may be NULL), or 0 when the text is not a position.
 *
 * The two axes differ, in both forms. A latitude past 90 is refused: the poles
 * are the ends of the axis. A longitude past 180 is wrapped: it names a real
 * place, so 181 East arrives as 179 West. A value already at either end of the
 * longitude range keeps its sign. */
int lookout_parse_position(const char *text, double *out_lat, double *out_lon);

/* Parse a scale the mariner typed: "25000", "25,000", "1:25000", "25k",
 * "1:2.5M". Returns 1 and fills *out_denominator (may be NULL), or 0 when the
 * text is not a scale. A denominator outside 100 to 100,000,000 is refused. */
int lookout_parse_scale(const char *text, double *out_denominator);

/* A wanted display scale as a zoom delta, to hand to lookout_zoom_at. At one
 * latitude the denominator is C·cos(lat)/2^zoom, so the engine's own zoom does
 * the work and keeps its limits and its easing. Returns 0 when either
 * denominator is zero or less. */
double lookout_zoom_delta_for_scale(double current_denominator,
                                    double wanted_denominator);

/* ---- the depth plan ----------------------------------------------------
 *
 * The four depth settings, derived from the boat: its draft and the clearance
 * the mariner wants under the keel. Depths cross in metres. `feet` picks the
 * unit on screen, which decides the contour ladder, the clearances offered and
 * what the step displays. None of it needs a handle. */

#define LOOKOUT_METRES_PER_FOOT 0.3048

/* A struct tag with no typedef, because the call has the same name, the way
 * `struct stat` and stat() do. */
struct lookout_depth_plan {
    /* The boat the plan was made for, in metres. The clearance is the next
     * larger one that the unit offers, or the largest. A draft of zero or less stands for the
     * starting keelboat: 1.7 m with 0.6 m, or 5.5 ft with 2 ft. */
    double draft_m;
    double clearance_m;
    /* The draft rounded to the nearest half unit. A change of unit writes this
     * back as the draft. */
    double draft_rounded_m;

    /* The settings, in metres. The safety depth is draft plus clearance,
     * rounded up to a whole unit. The shallow contour equals it. The safety
     * contour is the first rung of the ladder at or past it, and the deep
     * contour the first rung at or past twice the safety contour. Both stop at
     * the last rung. */
    double safety_depth_m;
    double shallow_contour_m;
    double safety_contour_m;
    double deep_contour_m;

    /* What the step displays, in the unit on screen. */
    double draft;
    double clearance;
    double safety_depth;
    double safety_contour;
    double deep_contour;
    /* The clearances offered, smallest first. A unit with fewer than five has a
     * 0 in the rest: leave those out. */
    double clearances[5];
    double metres_per_unit;  /* 1, or LOOKOUT_METRES_PER_FOOT */
    /* One press of the draft stepper, and the deepest draft the step accepts:
     * 0.5 and 100 ft, or 0.1 and 30 m. The plan's draft is held between one
     * step and the most. */
    double draft_step;
    double draft_max;
};

/* Fill `out` for a boat. `feet` is 1 for feet, 0 for metres. A NULL `out` is
 * ignored. */
void lookout_depth_plan(double draft_m, double clearance_m, int feet,
                        struct lookout_depth_plan *out);

/* The depth step's picture: a seabed falling away from a shore, with four
 * lines across it and twelve soundings on it. The soundings are multiples of
 * the safety contour, so each keeps its place and its number until the contour
 * steps to the next rung, and the shading moves over them.
 *
 * Every coordinate is in a unit square with y down, to scale by the panel's
 * size. A line's point i is at x = i / 48. Fill each band as the shape from the
 * bottom left, along its line, to the bottom right: the deep contour's band
 * first, then the safety contour's, then the safety depth's, then the shore's
 * as land. */
#define LOOKOUT_DEPTH_PREVIEW_POINTS 49
#define LOOKOUT_DEPTH_PREVIEW_SPOTS 12

enum {
    LOOKOUT_DEPTH_LINE_SHORE = 0,
    LOOKOUT_DEPTH_LINE_SAFETY_DEPTH = 1,
    LOOKOUT_DEPTH_LINE_SAFETY_CONTOUR = 2,
    LOOKOUT_DEPTH_LINE_DEEP_CONTOUR = 3,
};

struct lookout_depth_preview {
    double y[4][LOOKOUT_DEPTH_PREVIEW_POINTS];
    double spot_x[LOOKOUT_DEPTH_PREVIEW_SPOTS];
    double spot_y[LOOKOUT_DEPTH_PREVIEW_SPOTS];
    /* In the unit on screen, rounded up to a whole number. */
    int spot_sounding[LOOKOUT_DEPTH_PREVIEW_SPOTS];
    /* 1 at or shallower than the safety depth, which the chart draws bold. */
    int spot_bold[LOOKOUT_DEPTH_PREVIEW_SPOTS];
};

/* Fill `out` for `plan`. A NULL either is ignored. */
void lookout_depth_preview(const struct lookout_depth_plan *plan,
                           struct lookout_depth_preview *out);

/* ---- the coverage coastline --------------------------------------------
 *
 * The coastline a NOAA region picker draws under the regions, baked into the
 * core from the GSHHG data the basemap is baked from. It covers the waters
 * the picker shows, simplified to 0.02 degrees.
 *
 * A window is a lon/lat box in degrees, w to e and s to n, drawn in Mercator
 * into a px_w by px_h rectangle with its origin at the top left. Longitude
 * maps straight through, with no wrap. */

/* GSHHG levels. A lake is its own ring, filled over the land it sits in. */
#define LOOKOUT_COAST_LAND 1
#define LOOKOUT_COAST_LAKE 2

/* Width over height of the window drawn in Mercator, for sizing the
 * rectangle. 1 for an empty window. */
double lookout_map_aspect(double w, double e, double s, double n);

/* Project `count` points into the window's rectangle. `lonlat` holds
 * longitude and latitude pairs, and `xy` receives x and y pairs. */
void lookout_map_project(double w, double e, double s, double n,
                         double px_w, double px_h,
                         const double *lonlat, float *xy, size_t count);

/* The rings of one level that reach into the window, projected into its
 * rectangle. Returns the number of points. `xy` has room for `cap` points,
 * as x and y pairs. `ends[i]` is the index one past ring i's last point, so
 * the last ring ends at the returned count. Every ring has at least four
 * points, so `ends` needs at most a quarter as many entries as there are
 * points. The call writes only when both buffers hold the whole result: a
 * call with cap 0 returns the size to allocate. The buffers are the
 * caller's.
 *
 * A ring's last point repeats its first. Fill the land rings as one path, then the lake rings
 * as another. A ring that crosses the antimeridian is left out, because
 * drawn straight through it spans the map. */
size_t lookout_coastline_rings(int level, double w, double e, double s,
                               double n, double px_w, double px_h,
                               float *xy, size_t cap,
                               uint32_t *ends, size_t ends_cap);

#ifdef __cplusplus
}
#endif
#endif /* LOOKOUT_SHELL_H */

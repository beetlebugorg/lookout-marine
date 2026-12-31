/* lookout-plugins.h - what the core has for the plugins that the shell runs: the
 * alerts, the overlay, the ships, and their connections. Included from lookout.h. */
#ifndef LOOKOUT_PLUGINS_H
#define LOOKOUT_PLUGINS_H
#include <stdint.h>
#include <stddef.h>
#include "lookout.h"
#ifdef __cplusplus
extern "C" {
#endif

/* ---- the alerts ----------------------------------------------------------- */

/* Acknowledge one alert by its id: the alarm stops sounding, and the alert
 * stays listed (as "acknowledged") until the condition clears. It silences THAT
 * alert and no other: a mariner who has seen the vessel crossing ahead has not
 * seen the one coming up astern. Once the condition clears and returns, the
 * plugin raises it again and it sounds again. Returns 0, or -1 when no alert
 * holds that id. */
int lookout_plugin_alert_ack(lookout *h, uint64_t id);

/* Where the vessel or the danger on the chart is that an alert is about, so a shell keeps
 * it in sight. A danger on the chart has the age 0.
 * Returns 1, its last place, and the seconds since it said that, or 0 when the
 * alert is about no vessel, or nobody knows where it is. */
int lookout_alert_place(lookout *h, uint64_t id, double *lon, double *lat, double *age);

/* ---- reading the alerts ----------------------------------------------------
 *
 * The same alerts, as structs. A read is a copy, and everything it hands back
 * dies at lookout_alerts_free. */

typedef struct lookout_alerts lookout_alerts;

/* An alarm is audible and repeats until it is acknowledged. A warning and a
 * notice are visible only. A marine alarm does not time out, and looking at it
 * is not acknowledging it. */
typedef enum {
    LOOKOUT_ALERT_NOTICE  = 0,
    LOOKOUT_ALERT_WARNING = 1,
    LOOKOUT_ALERT_ALARM   = 2
} lookout_alert_severity;

typedef struct {
    /* What lookout_plugin_alert_ack names. Never reused. */
    uint64_t id;
    const char *plugin;
    const char *title;
    const char *body;
    lookout_alert_severity severity;
    int acknowledged;
    /* Wall clock in milliseconds since the epoch. */
    int64_t raised;
    /* The same clock, when the danger ended and nobody has answered yet. 0 while
     * the danger is there. The alert still waits for its answer. */
    int64_t ended;
} lookout_alert;

/* NULL when no plugin layer is up. */
lookout_alerts *lookout_alerts_read(lookout *h);
void            lookout_alerts_free(lookout_alerts *a);
/* Bumps on every change to the set: re-read when it moves, and leave the list
 * alone when it has not. */
uint64_t lookout_alerts_seq(const lookout_alerts *a);
/* Every alert raised and not yet seen off. The order is fixed: what nobody has
 * answered first, then a danger that is there, then the loudest, then the oldest,
 * so an alert on screen does
 * not jump when another arrives beneath it. */
const lookout_alert *const *lookout_alerts_all(const lookout_alerts *a, size_t *out_n);

/* ---- the overlay ---------------------------------------------------------- */

/* One overlay object, as a hit test or an id lookup answers.
 *
 * `id` is NUL-terminated and goes straight back to lookout_overlay_info().
 * `info` is the pick payload in JSON, {"title":"...","rows":[["key","value"],...]}, NULL
 * when the object carries none. `lon`/`lat` are where the object draws NOW.
 * Every pointer is borrowed until the next overlay call. */
typedef struct {
    const char *id;
    size_t      id_len;
    const char *info;
    size_t      info_len;
    double      lon, lat;
} lookout_overlay_obj;

/* The overlay symbol nearest a LOGICAL point: 1 when one answers, 0 when none
 * is within about 14 pt. Use it on a tap: pin an info bubble to the id it
 * returns, and follow the object with lookout_overlay_info(). A tap that hits
 * an overlay symbol should not also open the chart pick report. */
int lookout_overlay_hit(lookout *h, float x_pt, float y_pt, lookout_overlay_obj *out);

/* What that object says now: 1 while it exists, 0 once it is gone (the target
 * aged out, or its plugin stopped). Payload and anchor are both current, so a
 * pinned bubble re-reads them every render tick to move itself and refresh its
 * values, and closes itself when this returns 0. */
int lookout_overlay_info(lookout *h, const char *id, lookout_overlay_obj *out);

/* Plugins that the shell runs itself, such as one with a panel in its window. The
 * core gives each of them a place, and checks each call against the rights that the
 * person allowed.
 *
 * `grants` is JSON: {"name":"NMEA 0183","caps":["net.tcp-client","vessel.publish"],
 * "tcp":["local"],"udp":[10110],"http":["example.com"],"ws":["local"]}.
 * lookout_guest_open() starts one again when it is open. 1, or 0 when the grants are
 * not good or there is no room. */
int lookout_guest_open(lookout *h, const char *id, const char *grants, size_t len);

/* It ended: its connections, values, and alarms go. After a fault, an alarm that
 * nobody answered stays, and one more says that the plugin has stopped. `fault` is 1 when
 * you start it again in some seconds, and 2 when a person must do it. */
void lookout_guest_close(lookout *h, const char *id, int fault);

/* What it asks for. `handle` is the connection of SEND and END. */
enum {
    LOOKOUT_GUEST_PUBLISH = 0,    /* {"source":1,"updates":[{"path":..,"value":..,"ts":..}]} */
    LOOKOUT_GUEST_SHIPS = 1,      /* {"source":1,"targets":[{"mmsi":..,"lat":..}]} */
    LOOKOUT_GUEST_ALARM = 2,      /* {"key":..,"severity":"alarm","title":..,"body":..} */
    LOOKOUT_GUEST_ALARM_OVER = 3, /* {"key":..} */
    LOOKOUT_GUEST_TCP = 4,        /* the host, and in `more` the port. Gives the connection */
    LOOKOUT_GUEST_UDP = 5,        /* the port. Gives the connection */
    LOOKOUT_GUEST_WEB_SOCKET = 6, /* {"url":..,"protocols":[..]}. Gives the connection */
    LOOKOUT_GUEST_HTTP = 7,       /* {"url":..}. Gives the connection */
    LOOKOUT_GUEST_SEND = 8,       /* the bytes */
    LOOKOUT_GUEST_END = 9,
    LOOKOUT_GUEST_LOAD = 10,      /* the key. Gives the size, and `out` has the value if it fits.
                                   * With no key, all: two uint32_t with the sizes of a
                                   * key and its value, then both, and so on */
    LOOKOUT_GUEST_SAVE = 11,      /* the key, and in `more` the value */
    LOOKOUT_GUEST_CHANGED = 12    /* The person changed its settings. A connection that
                                   * they switched off takes its position along, with no
                                   * alarm */
};

/* One call of it. -1 when it is refused. */
int64_t lookout_guest_call(lookout *h, const char *id, int what, int64_t handle,
                           const uint8_t *text, size_t text_len,
                           const uint8_t *more, size_t more_len,
                           uint8_t *out, size_t out_cap);

/* What happened to a connection: 0 it opened, 1 data, 2 it closed. An answer of HTTP
 * is one event, `closed` with its body. `status` is that of HTTP, or the code that a
 * WebSocket closed with. */
typedef struct {
    const char *id;
    size_t id_len;
    int64_t handle;
    int kind;
    int status;
    const uint8_t *data;
    size_t len;
} lookout_guest_event;

/* The next event of any of them. 1, or 0 when there is no more. Borrowed until the
 * next call. The function of lookout_set_wake() is called when one comes. */
int lookout_guest_next(lookout *h, lookout_guest_event *out);

/* A ship or a mark that AIS brought. SI units, degrees, and seconds. NaN for a value
 * that nobody sent, and -1 for no kind. */
typedef struct {
    uint32_t mmsi;
    int kind;
    uint8_t aid, virtual_aid, off_place, distress, test;
    uint8_t name_len;
    char name[34];
    double lat, lon, speed, course, heading, age;
} lookout_ship;

/* All of them, `cap` at most. Gives how many there are. `seq` moves with each change. */
size_t lookout_ships(lookout *h, lookout_ship *out, size_t cap, uint64_t *seq);

/* Drawings of the shell on the chart, under a name of their own. `json` is one
 * batch: {"set":[OBJECT,...],"del":["id",...]}. A second object with the same id
 * takes the place of the first. The chart moves them in the same frame, and
 * lookout_overlay_hit() finds one as "SOURCE/id". 1, or 0 when the text is not a
 * batch or there is no room for more objects. */
int lookout_overlay_draw(lookout *h, const char *source, const char *json, size_t len);

/* All drawings of that name go. */
void lookout_overlay_clear(lookout *h, const char *source);

#ifdef __cplusplus
}
#endif
#endif /* LOOKOUT_PLUGINS_H */

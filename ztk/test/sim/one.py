#!/usr/bin/env python3
"""One boat, one trip, one judge.

    xvfb-run -a test/sim/one.py zig-out/bin/lookout test/sim/annapolis.trip CHART [SPEED [SHIP.trip ...]]

Sails the trip SPEED times faster than real, and sends it as NMEA 0183, one
place for each second of the trip. The app shows it, and watch.tcl writes down
what a person sees. The judge knows only what was sent and when, and the clock
of the computer. It never asks the app for the truth.

    the place   is one that was sent, to a meter in the core and two on the screen
    live        only up to 5 seconds after the GPS sent it, and "lost" after it
    the screen  has the place of the core, and none when it is lost
    late        not more than 1 s in the middle and 2 s in 99 of 100 looks, and the
                boat never jumps back
    the way     speed and course are those of the place
    the app     says something at least each 2 seconds, and ends by itself
    each ship   is in the list with the place, the distance, the bearing, the nearest
                pass, and the time to it that the judge works out from what was sent
    an alarm    comes for a ship that passes closer than 926 meters in less than ten
                minutes, for no other one, and the banner has its number
    the chart   has a symbol at the place of the boat and of each ship, with its line
                before the bow, and a ship is red when it is a danger (each 5 seconds,
                and the ships only up to a SPEED of 5)
    the memory  is flat after the first third, in a run of five minutes or more

With ZTK_HEADLESS=1 it needs no xvfb-run, as the app opens no window. That is the
way for many boats on one computer.

CELL=FILE.000, the source of the chart, asks for the warning of shallow water:
less than SAFE meters (3.6) within AHEAD seconds (120) in front of the boat.
Lookout has no such warning yet, so the judge counts the moments and does not
fail. With the first alarm that names no ship it judges the time of the warning.

LAPS=N sails the trip N times, for a high speed. FAULT=shift sends each place
100 m off, FAULT=old sends the place of ten seconds ago, FAULT=silent goes silent
after a third of the trip and tells the judge nothing, and FAULT=kill ends the
app in the middle. With ships, FAULT=astray sends each of them 2,000 m to the
north, and FAULT=swap sends the first two with the number of the other. Each
one must fail. test/sim/false.py gives the judge false screens with no app.

It is blind for a boat that lies still: its places are all the same, so an old
one looks new. A trip at anchor needs places that differ a little.
"""
import json, math, os, re, signal, socket, subprocess, sys, tempfile, threading, time

here = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, here + "/../core")
from boat import ais, line, position
from depth import Cell

# The rule of Lookout: five seconds without the instrument is a lost one
# (src/plugin/store.zig). SLACK is for a busy computer.
OLD, SLACK = 5.0, 1.0
# docs/docs/user-guide/ais-traffic.md: half a nautical mile and ten minutes,
# and the plugin looks once a second. With no own place for ten seconds there is
# no nearest pass (plugins/ais/main.zig).
NEAR, SOON, LOOK, ALONE = 926, 600, 2.5, 10.0


def read(path):
    with open(path) as f:
        return [[float(x) for x in l.split()] for l in f if l.strip() and l[0] != "#"]


def at(trip, t):
    """Latitude, longitude, course, speed, and if the GPS talks, T seconds into the trip."""
    for a, b in zip(trip, trip[1:]):
        if t < b[0]:
            k = (t - a[0]) / (b[0] - a[0])
            return a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3], a[4], a[6] > 0
    return trip[-1][1], trip[-1][2], trip[-1][3], trip[-1][4], trip[-1][6] > 0


def meters(a, b):
    return math.hypot((a[0] - b[0]) * 111120, (a[1] - b[1]) * 111320 * math.cos(math.radians(a[0])))


def nearest(own, ship):
    """Distance, bearing, nearest pass, and the seconds to it, from two (latitude, longitude, course, knots)."""
    east = (ship[1] - own[1]) * 111320 * math.cos(math.radians((own[0] + ship[0]) / 2))
    north = (ship[0] - own[0]) * 111120
    way = [(math.sin(math.radians(c)) * v * 1852 / 3600, math.cos(math.radians(c)) * v * 1852 / 3600) for _, _, c, v in (own, ship)]
    x, y = way[1][0] - way[0][0], way[1][1] - way[0][1]
    t = -(east * x + north * y) / (x * x + y * y)
    return math.hypot(east, north), math.degrees(math.atan2(east, north)) % 360, math.hypot(east + x * t, north + y * t), t


class Boat:
    def __init__(self, trip, speed, fault, laps, ships):
        self.trip, self.speed, self.fault = trip, speed, fault
        self.long, self.start, self.late = trip[-1][0] * laps, None, 0.0
        # What the judge hears: (the clock, latitude, longitude, course, knots)
        self.sent = []
        self.ships, self.heard = ships, {k: [] for k in ships}
        self.server = socket.create_server(("127.0.0.1", 0))
        self.port = self.server.getsockname()[1]
        self.gate, self.now = threading.Event(), []
        threading.Thread(target=self.take, daemon=True).start()
        threading.Thread(target=self.sail, daemon=True).start()

    def take(self):
        # A new chart starts the plugins again, so they connect again.
        while True:
            self.now.append(self.server.accept()[0])

    def sail(self):
        self.gate.wait()
        self.start = time.time()
        for second in range(int(self.long)):
            due = self.start + second / self.speed
            time.sleep(max(0, due - time.time()))
            self.late = max(self.late, time.time() - due)
            here = second % self.trip[-1][0]
            for n, (mmsi, way) in enumerate(self.ships.items()):
                # A ship with less than 14 knots reports each ten seconds.
                if (second - 3 * n) % 10:
                    continue
                lat, lon, course, knots, _ = at(way, here)
                self.heard[mmsi].append((time.time(), lat, lon, course, knots))
                if self.fault == "astray":
                    lat += 2000 / 111120
                if self.fault == "swap" and n < 2:
                    mmsi = list(self.ships)[1 - n]
                self.send(ais(lat, lon, knots, course, mmsi))
            lat, lon, course, knots, talks = at(self.trip, here)
            if not talks:
                continue
            u = time.gmtime(self.start + second)
            y, x = lat, lon
            if self.fault == "shift":
                y += 100 / 111120
            if self.fault == "old" and second > 10 * self.speed:
                y, x = at(self.trip, second - 10 * self.speed)[:2]
            rmc = f"GPRMC,{time.strftime('%H%M%S', u)}.00,A,{position(y, 2)},N,{position(x, 3)},W,{knots},{course},{time.strftime('%d%m%y', u)},,,A"
            self.sent.append((time.time(), lat, lon, course, knots))
            if self.fault != "silent" or second <= self.long / 3:
                self.send(line(rmc))

    def send(self, text):
        for c in list(self.now):
            try:
                c.sendall(text.encode())
            except OSError:
                self.now.remove(c)


def usage(pid):
    """Megabytes in memory, and seconds of the processor."""
    with open(f"/proc/{pid}/statm") as f:
        mb = int(f.read().split()[1]) * os.sysconf("SC_PAGE_SIZE") / 1e6
    with open(f"/proc/{pid}/stat") as f:
        w = f.read().rsplit(")", 1)[1].split()
    return mb, (int(w[11]) + int(w[12])) / os.sysconf("SC_CLK_TCK")


def judge(sent, saw):
    """The faults, as a list of (the clock, words), and how late the screen was."""
    bad, late, i = [], [], 0
    before, last, apart = None, {}, []

    def check(t, who, place, near):
        # The newest one that was sent and is this place
        k = next((j for j in range(i - 1, -1, -1) if meters(sent[j][1:], place) < near), None)
        if k is None:
            off = min((meters(s[1:], place) for s in sent[:i]), default=None)
            bad.append((t, f"{who}: a place that nobody sent" + (f", {off:.0f} m off" if off is not None else "")))
            return None
        if t - sent[k][0] > OLD + SLACK:
            bad.append((t, f"{who}: a place of {t - sent[k][0]:.1f} s ago looks live"))
        if k < last.get(who, 0):
            bad.append((t, f"{who}: the boat jumps back to a place of {t - sent[k][0]:.1f} s ago"))
        last[who] = k
        return k

    for t, state, lon, lat, text, *way in saw:
        # The app has no parts of a millisecond.
        while i < len(sent) and sent[i][0] <= t + 0.001:
            i += 1
        shown = re.fullmatch(r"(\d+)°([\d.]+)'N\s+(\d+)°([\d.]+)'W", text)
        core = screen = None
        if state == "live":
            core = check(t, "core", (float(lat), float(lon)), 1)
            if way and core is not None:
                # Speed and course have the age of the place, or that of a neighbor.
                near = sent[max(0, core - 1):core + 2]
                if "-" in way or not any(abs(float(way[0]) - s[4] * 1852 / 3600) < 0.03 and abs(float(way[1]) - s[3]) < 0.1 for s in near):
                    bad.append((t, f"the boat goes {near[0][4]} knots to {near[0][3]}, and the app has {way[0]} m/s to {way[1]}"))
        elif any(SLACK < t - s[0] < OLD - SLACK for s in reversed(sent[max(0, i - 2000):i])):
            bad.append((t, f"\"{state}\" while the GPS talks"))
        if shown:
            # Three decimals of a minute are up to 1.2 meters.
            screen = check(t, "screen", (int(shown[1]) + float(shown[2]) / 60, -int(shown[3]) - float(shown[4]) / 60), 1.4)
            if screen is not None:
                # How long there was a newer place
                late.append(max(0, t - sent[screen + 1][0]) if screen + 1 < i else 0)
        # The core and the screen change one after the other. That is short and rare.
        differ = bool(shown) != (state == "live") or (None not in (core, screen) and sent[core][0] - sent[screen][0] > 0.3)
        if differ:
            apart = [a for a in apart if t - a < 10] + ([t] if before is None else [])
            before = before or t
            if t - before >= 0.3 or len(apart) >= 3:
                bad.append((t, f"the core and the screen differ: \"{state}\" {lat} {lon}, and \"{text}\""))
        else:
            before = None
    order = sorted(late) or [0]
    for part, most in ((0.5, 1), (0.99, 2)):
        if order[int(len(order) * part)] > most:
            bad.append((saw[-1][0], f"the screen is {order[int(len(order) * part)]:.1f} s late in {100 - 100 * part:.0f} of 100 looks"))
    return bad, late


def judge_ships(sent, heard, lists, alarms, pictures):
    """The faults of the list and of the alarms, and how many numbers were right."""
    bad, right, drawn = [], 0, 0
    alone = [(a[0] + ALONE, b[0]) for a, b in zip(sent, sent[1:] + [(math.inf,)])]

    def truth(ship, t, back=LOOK):
        """What was true for a program that looked at any moment of the last BACK seconds."""
        def lately(events):
            before = [e for e in events if e[0] <= t - back][-1:]
            return before + [e for e in events if t - back < e[0] <= t + 0.001]

        return [(s, nearest(o[1:], s[1:])) for s in lately(ship) for o in lately(sent)]

    def danger(n):
        return n[2] < NEAR and 0 < n[3] < SOON

    for t, rows in lists:
        if t < sent[0][0]:
            continue
        silent = any(a < t - LOOK and t < b for a, b in alone)
        near_silent = any(a - 1 < t < b + LOOK for a, b in alone)
        found = {int(r[2]): r for r in rows}
        for mmsi, ship in heard.items():
            r = found.pop(mmsi, None)
            if r is None:
                if ship and t - ship[0][0] > LOOK:
                    bad.append((t, f"ship {mmsi} is not in the list"))
                continue
            can = truth(ship, t)
            if not any(meters(s[1:3], (float(r[1]), float(r[0]))) < 2 for s, _ in can):
                bad.append((t, f"ship {mmsi}: a place that it did not send"))
            if silent:
                if r[3] or r[6] or r[7]:
                    bad.append((t, f"ship {mmsi} has a distance, and the boat has no place"))
                continue
            if near_silent and not r[3]:
                continue

            def same(n):
                if not r[3] or abs(float(r[3]) - n[0]) > 5 or abs((float(r[4]) - n[1] + 180) % 360 - 180) > 0.5:
                    return False
                if (r[8] == "alarm") != danger(n):
                    return min(abs(n[2] - NEAR), abs(n[3]) * 10, abs(n[3] - SOON) * 10) < 10
                if n[3] < -1:
                    return not r[6] and not r[7]
                return n[3] < 1 or (r[6] != "" and r[7] != "" and abs(float(r[6]) - n[2]) < 5 and abs(float(r[7]) - n[3]) < 2)

            if any(same(n) for _, n in can):
                right += 1
            elif can:
                n = can[-1][1]
                bad.append((t, f"ship {mmsi} is listed as {r[3:]}, and it is at {n[0]:.0f} m, {n[1]:.0f} degrees, and passes at {n[2]:.0f} m in {n[3]:.0f} s"))
        for mmsi in found:
            bad.append((t, f"ship {mmsi} is in the list, and nobody sent it"))
    # When each ship became a danger, from what was sent
    for mmsi, ship in heard.items():
        begins = None
        for m in sorted(e[0] for e in sent + ship):
            s = next((e for e in reversed(ship) if e[0] <= m), None)
            o = next((e for e in reversed(sent) if e[0] <= m), None)
            if s and o and danger(nearest(o[1:], s[1:])):
                begins = m
                break
        for t, raised, banner in alarms:
            of = [a for a in raised if str(mmsi) in a[0]]
            if of and (begins is None or t < begins):
                bad.append((t, f"ship {mmsi} has an alarm, and is no danger"))
            if begins is not None and t > begins + LOOK and not of:
                bad.append((t, f"ship {mmsi} is a danger, and has no alarm"))
            if of and begins is not None and of[0][1] == "0" and str(mmsi) not in banner and "more" not in banner and t > begins + LOOK:
                bad.append((t, f"the banner does not name ship {mmsi}: {banner}"))
    for t, symbols in pictures:
        for mmsi, lon, lat, *n in symbols:
            mmsi, place, n = int(mmsi), (float(lat), float(lon)), [int(x) for x in n]
            name = f"ship {mmsi}" if mmsi else "the boat"
            others = [next((e for e in reversed(way) if e[0] <= t), None) for k, way in {0: sent, **heard}.items() if k != mmsi]
            if any(o and meters(place, o[1:3]) < 700 for o in others):
                continue  # One symbol can cover the other.
            if mmsi:
                can = truth(heard[mmsi], t, LOOK + 1.5)  # The list was up to a second old.
                if not any(meters(s[1:3], place) < 2 for s, _ in can):
                    bad.append((t, f"{name} is drawn at a place that it did not send"))
                red = {danger(x) for _, x in can}
                if any(a - 1 < t < b + LOOK for a, b in alone):
                    red = {False} if any(a < t - LOOK and t < b for a, b in alone) else {True, False}
                colors = [1 if x else 2 for x in red]
            else:
                colors = [0]
            seen = [c for c in colors if n[c] > 25]
            if not seen:
                bad.append((t, f"{name} is not on the chart at its place, in {' or '.join(('dark', 'red', 'violet')[c] for c in colors)}: {n[:3]}"))
            elif max(n[3], n[3 + seen[0]]) < 2 or n[6 + seen[0]]:  # The long line of the boat is dark, and can cover it.
                bad.append((t, f"{name} has no line before its bow, or one behind it: {n[3:]}"))
            else:
                drawn += 1
    return bad, right, drawn


def judge_depth(cell, sent, alarms, ships, safe, ahead):
    """The faults of the warning, and how many looks missed one. A look counts when
    all of the last LOOK seconds needed one, or none did."""
    need = [(e[0], cell.ahead(*e[1:], safe, ahead) is not None) for e in sent]
    given = [(t, any(a[1] == "0" and not any(str(m) in a[0] for m in ships) for a in raised)) for t, raised, _ in alarms]
    built = any(g for _, g in given)
    bad, missing, before = [], 0, False
    for t, g in given:
        lately = {n for s, n in need if t - LOOK < s <= t}
        if lately == {True}:
            missing += not g
            if built and not g:
                bad.append((t, "shallow water is near, and there is no warning"))
        elif lately == {False} and g and not before:
            bad.append((t, "a new warning of shallow water, and there is none"))
        before = g
    return bad, missing, built


def main():
    app, path, chart = sys.argv[1:4]
    speed = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
    fault = os.environ.get("FAULT", "")
    trip = read(path)
    ships = {int(re.search(r"(\d{9})\.trip$", p)[1]): read(p) for p in sys.argv[5:]}
    if trip[-1][0] / speed < 1:
        # A late place would look like the new one of the next lap.
        sys.exit("FAILED a lap is shorter than a second, so the judge is blind")
    boat = Boat(trip, speed, fault, int(os.environ.get("LAPS", "1")), ships)
    last = boat.long / speed
    # Time for the chart before the boat starts, and for a lost GPS after it
    before, after = 8.0, 0.5
    saw, other, load, lists, alarms, pictures = [], [], [], [], [], []
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=home + "/config", XDG_DATA_HOME=home + "/data",
                   XDG_CACHE_HOME=home + "/cache", LOOKOUT_NMEA=f"127.0.0.1:{boat.port}")
        beats = socket.create_server(("127.0.0.1", 0)) if env.get("ZTK_HEADLESS") == "1" else None
        p = subprocess.Popen([app, here + "/watch.tcl", str(before + last + after), str(beats.getsockname()[1] if beats else 0), str(int(bool(ships))), chart], env=env, encoding="utf-8", errors="replace",
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)  # puts of the app goes to stderr
        first = threading.Event()
        # KEEP=FILE keeps each line of the app.
        keep = open(os.environ["KEEP"], "w") if "KEEP" in os.environ else None

        def hear():
            for l in p.stdout:
                if keep:
                    keep.write(l)
                w = l.rstrip("\n").split(" ", 7)
                if w[0] == "saw":
                    saw.append((int(w[1]) / 1000, w[2], w[3], w[4], w[7].strip() if len(w) > 7 else "", w[5], w[6]))
                    first.set()
                elif w[0] == "ships":
                    lists.append((int(w[1]) / 1000, json.loads(l.split(" ", 2)[2])))
                elif w[0] == "picture":
                    pictures.append((int(w[1]) / 1000, json.loads(l.split(" ", 2)[2])))
                elif w[0] == "alarm":
                    d, text = json.JSONDecoder(), l.split(" ", 2)[2]
                    raised, end = d.raw_decode(text)
                    alarms.append((int(w[1]) / 1000, raised, " ".join(d.raw_decode(text[end:].strip())[0][0])))
                elif w[0] in ("error", "end"):
                    other.append(l.strip())

        def beat():
            c = beats.accept()[0]
            try:
                while True:
                    c.sendall(b"\n")
                    time.sleep(0.1)
            except OSError:
                pass

        threading.Thread(target=hear, daemon=True).start()
        if beats:
            threading.Thread(target=beat, daemon=True).start()
        if not first.wait(60):
            p.kill()
            sys.exit("FAILED the app did not start")
        time.sleep(before)
        boat.gate.set()
        begin = time.time()
        while p.poll() is None and time.time() - begin < last + after + 30:
            try:
                load.append((time.time(), *usage(p.pid)))
            except (OSError, IndexError):
                break
            if fault == "kill" and time.time() - begin > last / 2:
                p.send_signal(signal.SIGKILL)
            time.sleep(min(1, last / 60))
        hung = p.poll() is None and time.time() - begin >= last + after + 30
        if hung:
            p.kill()
        p.wait()
        time.sleep(0.2)
    bad, behind = judge(boat.sent, saw)
    if speed > 5:
        # The list of the ships is a second old, and by then they moved on the chart.
        pictures = [(t, [x for x in symbols if x[0] == "0"]) for t, symbols in pictures]
    more, right, drawn = judge_ships(boat.sent, boat.heard, lists, alarms, pictures)
    bad += more
    missing = 0
    if "CELL" in os.environ:
        safe, ahead = float(os.environ.get("SAFE", "3.6")), float(os.environ.get("AHEAD", "120"))
        more, missing, built = judge_depth(Cell(os.environ["CELL"]), boat.sent, alarms, ships, safe, ahead)
        bad += more
        if missing and not built:
            print(f"NOT BUILT YET: a warning of less than {safe} m of water, due in {missing} of {len(alarms)} looks")
    faults = {}
    for t, words in bad:
        faults.setdefault(re.sub(r"[\d.]+", "N", words), []).append((t - boat.start, words))
    failed = [f"{len(v)} times, first {v[0][0]:.1f} s after the start: {v[0][1]}" for v in faults.values()]
    if hung or p.returncode or not any(o.startswith("end") for o in other):
        failed.append(f"the app {'did not end' if hung else f'ended with {p.returncode}'}")
    if ships and right < len(lists):
        failed.append(f"only {right} right lines in {len(lists)} lists of the ships")
    if last >= 60 and (ships or speed <= 1) and drawn < last / 5 * (0.5 if speed <= 1 else 0.1 if speed <= 5 else 0):
        failed.append(f"only {drawn} right symbols on the chart")
    failed += [o for o in other if o.startswith("error")]
    gap = max((b[0] - a[0] for a, b in zip(saw, saw[1:])), default=99)
    if gap > 2:
        failed.append(f"the app said nothing for {gap:.1f} s")
    if len(behind) < 0.5 * len([s for s in saw if s[0] > boat.start]) * len(boat.sent) / boat.long:
        failed.append(f"only {len(behind)} looks at a live place")
    # The memory, without the first third: the chart loads there.
    rest = load[len(load) // 3:]
    half = len(rest) // 2
    grown = max(m for _, m, _ in rest[half:]) - max(m for _, m, _ in rest[:half]) if half else 0
    if grown > 5 and last >= 300:  # a short run has steps of 10 MB
        failed.append(f"the memory grew by {grown:.0f} MB in the second half")
    cpu = (load[-1][2] - load[0][2]) / (load[-1][0] - load[0][0]) if len(load) > 1 else 0
    lags = sorted(behind) or [0]
    print(json.dumps({
        "speed": speed, "trip s": boat.long, "real s": round(last, 1), "sent": len(boat.sent), "looks": len(saw), "live": len(behind), "ships right": right, "symbols right": drawn,
        "late s (middle, 99 of 100, most)": [round(lags[int(len(lags) * q)], 2) for q in (0.5, 0.99)] + [round(lags[-1], 2)],
        "sender late s": round(boat.late, 3), "processor %": round(100 * cpu), "MB": [round(load[0][1]), round(max(m for _, m, _ in load))] if load else [],
        "MB grown": round(grown, 1), "longest silence of the app s": round(gap, 2)}))
    for f in failed:
        print("FAILED " + f)
    print("failed" if failed else "ok")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

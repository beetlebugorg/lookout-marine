#!/usr/bin/env python3
"""One boat, one trip, one judge.

    xvfb-run -a test/sim/one.py zig-out/bin/lookout test/sim/annapolis.trip CHART [SPEED]

Sails the trip SPEED times faster than real, and sends it as NMEA 0183, one
place for each second of the trip. The app shows it, and watch.tcl writes down
what a person sees. The judge knows only what was sent and when, and the clock
of the computer. It never asks the app for the truth.

    the place   is one that was sent, to a meter in the core and two on the screen
    live        only up to 5 seconds after the GPS sent it, and "lost" after it
    the screen  has a place when the core says "live", and none when it is lost
    the app     says something at least each 2 seconds, and ends by itself
    the memory  is flat after the first third, in a run of five minutes or more

With ZTK_HEADLESS=1 it needs no xvfb-run, as the app opens no window. That is the
way for many boats on one computer.

LAPS=N sails the trip N times, for a high speed. FAULT=shift sends each place
100 m off, FAULT=old sends the place of ten seconds ago, FAULT=silent goes silent
after a third of the trip and tells the judge nothing, and FAULT=kill ends the
app in the middle. Each one must fail.
"""
import json, math, os, re, signal, socket, subprocess, sys, tempfile, threading, time

here = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, here + "/../core")
from boat import line, position

# The rule of Lookout: five seconds without the instrument is a lost one
# (src/plugin/store.zig). SLACK is for a busy computer.
OLD, SLACK = 5.0, 1.0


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


class Boat:
    def __init__(self, trip, speed, fault, laps):
        self.trip, self.speed, self.fault = trip, speed, fault
        self.long, self.start, self.late = trip[-1][0] * laps, None, 0.0
        # What the judge hears: (the clock, latitude, longitude)
        self.sent = []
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
            lat, lon, course, knots, talks = at(self.trip, second % self.trip[-1][0])
            if not talks:
                continue
            u = time.gmtime(self.start + second)
            y, x = lat, lon
            if self.fault == "shift":
                y += 100 / 111120
            if self.fault == "old" and second > 10 * self.speed:
                y, x = at(self.trip, second - 10 * self.speed)[:2]
            rmc = f"GPRMC,{time.strftime('%H%M%S', u)}.00,A,{position(y, 2)},N,{position(x, 3)},W,{knots},{course},{time.strftime('%d%m%y', u)},,,A"
            self.sent.append((time.time(), lat, lon))
            if self.fault == "silent" and second > self.long / 3:
                continue
            for c in list(self.now):
                try:
                    c.sendall(line(rmc).encode())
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
    """The faults, as a list of (the clock, words), and how far the screen was behind."""
    bad, behind, i, before = [], [], 0, None

    def check(t, who, place, near):
        # The newest one that was sent and is this place
        k = next((j for j in range(i - 1, -1, -1) if meters(sent[j][1:], place) < near), None)
        if k is None:
            off = min((meters(s[1:], place) for s in sent[:i]), default=None)
            bad.append((t, f"{who}: a place that nobody sent" + (f", {off:.0f} m off" if off is not None else "")))
        elif t - sent[k][0] > OLD + SLACK:
            bad.append((t, f"{who}: a place of {t - sent[k][0]:.1f} s ago looks live"))
        return k

    for t, state, lon, lat, text in saw:
        while i < len(sent) and sent[i][0] <= t + 0.001:  # the app has no parts of a millisecond
            i += 1
        shown = re.fullmatch(r"(\d+)°([\d.]+)'N\s+(\d+)°([\d.]+)'W", text)
        if state == "live":
            check(t, "core", (float(lat), float(lon)), 1)
        elif any(SLACK < t - s[0] < OLD - SLACK for s in reversed(sent[max(0, i - 2000):i])):
            bad.append((t, f"\"{state}\" while the GPS talks"))
        if shown:
            # Three decimals of a minute are up to a meter.
            k = check(t, "screen", (int(shown[1]) + float(shown[2]) / 60, -int(shown[3]) - float(shown[4]) / 60), 2)
            if k is not None:
                behind.append(sent[i - 1][0] - sent[k][0])
        # The core and the screen change one after the other, within one look.
        if bool(shown) != (state == "live") and before == (state, bool(shown)):
            bad.append((t, f"the core says \"{state}\", and the screen \"{text}\""))
        before = (state, bool(shown))
    return bad, behind


def main():
    app, path, chart = sys.argv[1:4]
    speed = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
    fault = os.environ.get("FAULT", "")
    trip = read(path)
    if trip[-1][0] / speed < 1:
        # A late place would look like the new one of the next lap.
        sys.exit("FAILED a lap is shorter than a second, so the judge is blind")
    boat = Boat(trip, speed, fault, int(os.environ.get("LAPS", "1")))
    last = boat.long / speed
    # Time for the chart before the boat starts, and for a lost GPS after it
    before, after = 8.0, 0.5
    saw, other, load = [], [], []
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=home + "/config", XDG_DATA_HOME=home + "/data",
                   XDG_CACHE_HOME=home + "/cache", LOOKOUT_NMEA=f"127.0.0.1:{boat.port}")
        beats = socket.create_server(("127.0.0.1", 0)) if env.get("ZTK_HEADLESS") == "1" else None
        p = subprocess.Popen([app, here + "/watch.tcl", str(before + last + after), str(beats.getsockname()[1] if beats else 0), chart], env=env, encoding="utf-8", errors="replace",
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)  # puts of the app goes to stderr
        first = threading.Event()

        def hear():
            for l in p.stdout:
                w = l.rstrip("\n").split(" ", 5)
                if w[0] == "saw":
                    saw.append((int(w[1]) / 1000, w[2], w[3], w[4], w[5].strip() if len(w) > 5 else ""))
                    first.set()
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
    faults = {}
    for t, words in bad:
        faults.setdefault(re.sub(r"[\d.]+", "N", words), []).append((t - boat.start, words))
    failed = [f"{len(v)} times, first {v[0][0]:.1f} s after the start: {v[0][1]}" for v in faults.values()]
    if hung or p.returncode or not any(o.startswith("end") for o in other):
        failed.append(f"the app {'did not end' if hung else f'ended with {p.returncode}'}")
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
        "speed": speed, "trip s": boat.long, "real s": round(last, 1), "sent": len(boat.sent), "looks": len(saw), "live": len(behind),
        "behind s (middle, 99 of 100, most)": [round(lags[int(len(lags) * q)], 2) for q in (0.5, 0.99)] + [round(lags[-1], 2)],
        "sender late s": round(boat.late, 3), "processor %": round(100 * cpu), "MB": [round(load[0][1]), round(max(m for _, m, _ in load))] if load else [],
        "MB grown": round(grown, 1), "longest silence of the app s": round(gap, 2)}))
    for f in failed:
        print("FAILED " + f)
    print("failed" if failed else "ok")
    sys.exit(1 if failed else 0)


main()

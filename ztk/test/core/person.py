#!/usr/bin/env python3
"""A person who types nonsense, goes back and forth, and loses the app in the middle:
    test/core/person.py zig-out/bin/lookout CELL.000 [NAME] [SEED]
NAME is one of the checks below; without it all run. Exit 1 when one is red.
#: test app.settings-import-1 {40 markers and each setting of 0.3.0 are there after a hard stop, and one time only}
#: test setup.depths-11 {no hard stop and no older file leaves depths that are too small for the boat, and the app says so}
#: test setup.flow-6 {after nonsense, back and forth, and hard stops, the boat is the one that was typed}
"""
import json, os, random, shutil, subprocess, sys, tempfile, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
APP, CELL = map(os.path.abspath, sys.argv[1:3])
TOP = tempfile.mkdtemp()


def start(home, step, cells=CELL, seed=1, count=0, end="exit", write=0):
    """One start of the app; stops it at the word STOP, or at the WRITEth change of settings.json after WATCH."""
    os.makedirs(home, exist_ok=True)
    env = {k: os.environ[k] for k in ("PATH", "LANG", "LD_LIBRARY_PATH", "VK_ICD_FILENAMES", "ZTK_SCALE") if k in os.environ}
    env |= dict(HOME=home, XDG_CONFIG_HOME=home + "/config", XDG_DATA_HOME=home + "/data", XDG_CACHE_HOME=TOP + "/cache", ZTK_HEADLESS="1")
    p = subprocess.Popen([APP, HERE + "/person.tcl", step, cells, home, str(seed), str(count), end],
                         stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
    clock = threading.Timer(300, p.kill)
    clock.start()

    def watch(file=home + "/config/lookout-marine/settings.json", n=0):
        was = os.stat(file).st_ino
        while p.poll() is None:
            now = os.stat(file).st_ino
            if now != was:
                was, n = now, n + 1
                if n == write:
                    p.kill()

    bad, say = [], {}
    for line in p.stdout:
        line = line.decode("utf8", "replace").rstrip("\n")
        if "STOP" in line:
            p.kill()
        if "WATCH" in line and write:
            threading.Thread(target=watch, daemon=True).start()
        word, _, text = line.partition("\t")
        if word == "BAD":
            bad.append(text)
        say[word] = text
    p.wait()
    clock.cancel()
    if p.returncode not in ((-9, 0) if write else (-9,) if end == "kill" else (0,)):
        bad.append(f"the app ended with {p.returncode} in {step}")
    return bad, say


# ---- From 0.3.0

NAMES = [f"Mark {n}" for n in range(1, 21)] + [
    'Rock "awash"', "Crab pot \\ 2", "Ankerplatz Süd", "Été ☀", "صخرة", "岩", "a" * 32, "é" * 32, "tab\there", "{x} $y [z]",
    "%s%n", "Mark 7 buoy", "; exit", "-command", "Same", "Same", "\U0001f980 pot", "#", "0", "end\\"]
r = random.Random(5)
MARKS = [dict(id=3 * n, lon=r.uniform(-76.6, -76.3), lat=r.uniform(38.8, 39.1), dropped_ms=1700000000000 + n, name=x) for n, x in enumerate(NAMES, 1)]
MARKS[4] |= dict(lon=-179.9999999, lat=89.0)
MARKS[5] |= dict(lon=-179.9999999, lat=89.0)  # Two at one place
# The groups and the keys that 0.3.0 writes
OLD = {
    "view": dict(lon=-76.482, lat=38.976, zoom=13.7, rotation_deg=45, imported=True),
    "recents": dict(paths=["/charts/one", "/charts/two"]),
    "raster": dict(paths=["/no/such/a.mbtiles", "/no/such/b.mbtiles"], off=["/no/such/b.mbtiles"], hidden=["harbor"], chart_hidden=False),
    "chartsets": dict(paths=[CELL, "/media/stick/ENC"], off=["/media/stick/ENC"], seeded=True),
    "chartlinks": dict(links=json.dumps([dict(url="https://example.org/style.json", name="Harbor é")]), active=""),
    "mariner.v1": dict(scheme=2, depth_unit=1, shallow_contour=1.8288, safety_contour=4.572, deep_contour=9.144, safety_depth=4.572,
                       size_scale=1.25, text_names=False, date_view="20260901", highlight_date_dependent=True),
    "plugins.v1": {"org.beetlebug.ais": '{"cpa_limit":1500,"cpa_alarm":false}', "org.example.gone": '{"a":"b\\nc"}'},
}


def old():
    home = TOP + "/old"
    settings, marks = home + "/config/lookout-marine/settings.json", home + "/data/lookout-marine/markers.json"
    for file, data in (settings, OLD), (marks, dict(markers=MARKS)):
        os.makedirs(os.path.dirname(file))
        with open(file, "w") as f:
            json.dump(data, f, ensure_ascii=False)
    bad, new = [], []
    for n, end in enumerate(("kill", "exit", "kill")):
        more, say = start(home, "old", end=end)
        bad += more
        if say.get("MARKS") != str(40 + n):
            bad.append(f"start {n + 1} shows {say.get('MARKS')} markers, and not {40 + n}")
        new.append(say.get("NEW", "id none").split()[1])
        now = json.load(open(marks))["markers"]
        if now[:40] != MARKS:
            bad.append(f"after start {n + 1} the markers are not those of before: {[m['name'] for m in now]}")
        if [str(m["id"]) for m in now[40:]] != new or [m["name"] for m in now[40:]] != [f"Mark {21 + x}" for x in range(n + 1)]:
            bad.append(f"after start {n + 1} the new markers are {now[40:]}")
        there = json.load(open(settings))
        for group, keys in OLD.items():
            for k, was in keys.items():
                is_ = there.get(group, {}).get(k)
                if is_ != was and not (isinstance(was, float) and isinstance(is_, float) and abs(is_ - was) < 1e-4):
                    bad.append(f"after start {n + 1} {group}/{k} is {is_!r}, and was {was!r}")
    return bad


# ---- The first start

def walk(seed, starts=6):
    home, bad = f"{TOP}/walk{seed}", []
    for n in range(starts):
        more, say = start(home, "walk", seed=seed * 100 + n, count=5 + 3 * n, end=random.Random(seed * 100 + n).choice(("kill", "exit")))
        bad += [f"seed {seed}, start {n + 1}: {b}" for b in more]
    return bad


def ready():
    home = TOP + "/ready"
    if not os.path.exists(home):
        bad, _ = start(home, "setup")
        if bad:
            sys.exit(f"no setup: {bad}")
    return home


def half():
    """A stop between two writes of one choice"""
    bad = []
    for write in 1, 2:
        home = f"{TOP}/half{write}"
        shutil.copytree(ready(), home)
        bad += start(home, "larger", write=write)[0]
        bad += [f"stopped at write {write}: {b}" for b in start(home, "look")[0]]
    return bad


def fit():
    """A settings file whose depths are of a smaller boat, such as one of an older version.
    Depths that a person chose stay, also when the boat needs more."""
    bad = []
    for by in None, "boat", "hand":
        home = f"{TOP}/fit-{by}"
        shutil.copytree(ready(), home)
        file = home + "/config/lookout-marine/settings.json"
        data = json.load(open(file))
        data["depths"].pop("by", None)
        data["depths"] |= {"boat": "5.5 0.6"} | ({"by": by} if by else {})
        with open(file, "w") as f:
            json.dump(data, f)
        found, say = start(home, "look")
        if by == "hand":
            bad += [] if found else ["the app took away the depths that a person chose"]
        else:
            bad += [f"depths by {by}: {b}" for b in found]
            if "too small for your boat" not in say.get("NOTE", ""):
                bad.append(f"depths by {by}: the app does not say that it took deeper ones")
    return bad


def unit():
    home = TOP + "/unit"
    shutil.copytree(ready(), home)
    return start(home, "unit")[0]


def rest():
    """A folder of eight charts, and the app ends when three are ready"""
    cells = TOP + "/cells"
    os.mkdir(cells)
    for n in range(1, 9):
        shutil.copy(CELL, f"{cells}/US5TT{n}AA.000")
    home = TOP + "/rest"
    return start(home, "folder", cells=cells, count=3, end="kill")[0] + start(home, "rest", cells=cells)[0]


def walks():
    return [b for seed in (1, 2, 3) for b in walk(seed)]


CHECKS = dict(old=old, walks=walks, half=half, fit=fit, unit=unit, rest=rest)
red = 0
try:
    for name in sys.argv[3:4] or CHECKS:
        bad = walk(int(sys.argv[4])) if name == "walks" and len(sys.argv) > 4 else CHECKS[name]()
        print("FAILED" if bad else "ok", name, *bad[:12], sep="\n   " if bad else " ", flush=True)
        red |= bool(bad)
finally:
    shutil.rmtree(TOP, ignore_errors=True)
sys.exit(red)

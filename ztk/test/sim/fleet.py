#!/usr/bin/env python3
"""Many boats at once, each with its own Lookout and its own judge (one.py).

    LOOKOUT_PLUGINS=DIR test/sim/fleet.py APP CHART BOATS [SECONDS]

The boats sail in real time off Annapolis, as chance has it (SEED=N), and each
one hears the next HEAR boats by AIS (all others without it). So each Lookout must have the place, the nearest
pass, and the alarm right for each other boat. APP is the app, with
ZTK_HEADLESS=1, for about eight boats, or lookout-deck, with no window, for many.
JUDGED=N runs only the
first N, and the others are only heard. KEEP=DIR keeps the lines of each app. The numbers of the boats begin with 899, which no real vessel has.
"""
import json, os, random, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))


def main():
    app, chart, boats = sys.argv[1], sys.argv[2], int(sys.argv[3])
    seconds = int(sys.argv[4]) if len(sys.argv) > 4 else 120
    hear, judged = min(boats - 1, int(os.environ.get("HEAR", boats))), min(boats, int(os.environ.get("JUDGED", boats)))
    os.environ["FLEET"] = "1"  # A single boat can have each ship under a bar; the fleet not.
    chance = random.Random(int(os.environ.get("SEED", "1")))
    with tempfile.TemporaryDirectory() as home:
        trips = []
        for n in range(boats):
            # Two legs of a boat that goes 3 to 25 knots, in a square of 5 km
            lat, lon = chance.uniform(38.935, 38.98), chance.uniform(-76.465, -76.407)
            course, knots, turn = chance.uniform(0, 360), chance.uniform(3, 25), chance.randrange(seconds // 4, seconds * 3 // 4)
            lines = []
            for t, c in ((0, course), (turn, (course + chance.uniform(-60, 60)) % 360), (seconds, course)):
                if lines:
                    way = knots * 1852 / 3600 * (t - lines[-1][0])
                    lat, lon = one.go(lat, lon, lines[-1][3], way)
                lines.append((t, lat, lon, c, knots))
            trips.append(f"{home}/ship-{899000100 + n}.trip")
            with open(trips[-1], "w") as f:
                f.writelines("%d %.6f %.6f %.1f %.1f 1.8 1\n" % l for l in lines)
        # A file for each, as many boats would block a pipe that nobody reads yet.
        logs = [open(f"{home}/{n}.log", "w+") for n in range(judged)]
        runs = [subprocess.Popen([sys.executable, here + "/one.py", app, t, chart, "1"] + [trips[(n + k) % boats] for k in range(1, hear + 1)],
                                 stdout=log, stderr=subprocess.STDOUT,
                                 env=dict(os.environ, KEEP=f"{os.environ['KEEP']}/{os.path.basename(t)}.log") if "KEEP" in os.environ else None) for n, (t, log) in enumerate(zip(trips, logs))]
        bad, found = 0, []
        for n, (run, log) in enumerate(zip(runs, logs)):
            run.wait()
            log.seek(0)
            text = log.read()
            found += [json.loads(l) for l in text.splitlines() if l.startswith("{")]
            if run.returncode:
                bad += 1
                if bad <= 5:
                    print(f"boat {n}: " + "\n    ".join(l[:300] for l in text.splitlines() if l[0] != "{"))
    symbols = sum(f["symbols right"] for f in found)
    if os.environ.get("ZTK_HEADLESS") and symbols < boats:
        print(f"FAILED only {symbols} right symbols on the charts")
        bad += 1
    late = [f["late s (middle, 99 of 100, most)"] for f in found]
    print(json.dumps({
        "boats": judged, "each hears": hear, "seconds": seconds, "right boats": judged - bad, "right lines of the lists": sum(f["ships right"] for f in found), "right symbols": symbols,
        "processor % of each": round(sum(f["processor %"] for f in found) / max(1, len(found)), 1), "MB of each": round(sum(f["MB"][1] for f in found) / max(1, len(found))),
        "late s, 99 of 100, worst boat": max((l[1] for l in late), default=None), "late s, most": max((l[2] for l in late), default=None),
        "longest silence s": max((f["longest silence of the app s"] for f in found), default=None), "sender late s": max((f["sender late s"] for f in found), default=None)}))
    print("failed" if bad else "ok")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    sys.dont_write_bytecode = True
    sys.path.insert(0, here)
    import one
    main()

# Makes app/noaa/coast.tcl, the small map of the waters: the land and the large
# lakes of the United States in three parts, from the coastline of the app.
#
#   python3 tools/coast.py ../vendor/gshhg/coastline.geojson.gz > app/noaa/coast.tcl
import gzip, json, math, sys

PARTS = {"states": (-127.5, 23.5, -65.5, 50.5, 700), "alaska": (-179.5, 50.5, -129.5, 71.8, 150), "hawaii": (-161, 18.3, -154.2, 22.8, 150)}
# Lakes smaller than this, in square degrees, are left out.
LAKE = .7


def y(lat):
    return (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2


def clip(points, axis, limit, keep_less):
    """The part of a polygon on one side of a line."""
    out = []
    for i, p in enumerate(points):
        q = points[i - 1]
        a, b = (q[axis] <= limit) == keep_less, (p[axis] <= limit) == keep_less
        if a != b:
            t = (limit - q[axis]) / (p[axis] - q[axis])
            out.append(tuple(q[k] + t * (p[k] - q[k]) for k in (0, 1)))
        if b:
            out.append(p)
    return out


def thin(points, far):
    """Fewer points, with none of them farther than `far` from the old line."""
    keep = {0, len(points) - 1}
    todo = [(0, len(points) - 1)]
    while todo:
        a, b = todo.pop()
        (x0, y0), (x1, y1) = points[a], points[b]
        n = math.hypot(x1 - x0, y1 - y0)
        best, at = far, None
        for i in range(a + 1, b):
            px, py = points[i]
            d = abs((x1 - x0) * (y0 - py) - (x0 - px) * (y1 - y0)) / n if n else math.hypot(px - x0, py - y0)
            if d > best:
                best, at = d, i
        if at:
            keep.add(at)
            todo += [(a, at), (at, b)]
    return [points[i] for i in sorted(keep)]


def straight(ring):
    """A ring with no jump from 180 to -180: Siberia goes on past 180."""
    out, turn = [], 0
    for i, (a, b) in enumerate(ring):
        if i and abs(a - ring[i - 1][0]) > 180:
            turn += 360 if a < ring[i - 1][0] else -360
        out.append((a + turn, b))
    return out


features = json.load(gzip.open(sys.argv[1]))["features"]
print("# The coast for the map of the waters. tools/coast.py makes this file: do not")
print("# change it. The data is GSHHG (vendor/gshhg, LGPL).")
print("#")
print("# PART to {box {WEST SOUTH EAST NORTH} high HEIGHT land {{X Y ...} ...} lake ...}.")
print("# X goes from 0 to 1000 over the width of the part, and Y has the same scale.")
print("namespace eval noaa { variable coast }")
for name, (w, s, e, n, px) in PARTS.items():
    k = 1000 * 360 / (e - w)
    top, high = y(n), (y(s) - y(n)) * k
    out = {1: [], 2: []}
    for f in features:
        g, level = f["geometry"], f["properties"]["level"]
        if level not in out:
            continue
        for p in [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]:
            whole = straight(p[0])
            for turn in (-360, 0, 360):
                ring = [(a + turn, b) for a, b in whole]
                xs, ys = [a[0] for a in ring], [a[1] for a in ring]
                if max(xs) < w or min(xs) > e or max(ys) < s or min(ys) > n:
                    continue
                if level == 2 and (max(xs) - min(xs)) * (max(ys) - min(ys)) < LAKE:
                    continue
                q = [((a - w) / 360 * k, (y(max(-85, min(85, b))) - top) * k) for a, b in ring]
                for axis, limit, less in ((0, -5, False), (0, 1005, True), (1, -5, False), (1, high + 5, True)):
                    q = clip(q, axis, limit, less) if q else q
                # Half a point of the screen is not to be seen.
                q = thin(q, 500 / px) if len(q) > 3 else []
                if len(q) > 3 and (max(a for a, _ in q) - min(a for a, _ in q)) > 1000 / px:
                    out[level].append(" ".join(f"{round(a)} {round(b)}" for a, b in q))
    print(f"dict set noaa::coast {name} {{")
    print(f"    box {{{w} {s} {e} {n}}} high {high:.1f}")
    for level, word in ((1, "land"), (2, "lake")):
        print(f"    {word} {{")
        for q in out[level]:
            print(f"        {{{q}}}")
        print("    }")
    print("}")

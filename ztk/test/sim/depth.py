#!/usr/bin/env python3
"""The depth of the water, from the source cell of a chart (S-57), for the judge.

    test/sim/depth.py CELL.000 TRIP [SAFE [AHEAD]]

It says when a boat on the trip must get a warning: when water of less than SAFE
meters is in front of it, within AHEAD seconds on its course and speed. It
shares no code with Lookout or tile57, so it can find a fault of theirs.
"""
import math, os, struct, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

DEPARE, DRGARE, LNDARE, DRVAL1 = 42, 46, 71, 87


def records(data):
    """Each record of an ISO 8211 file, as {tag: bytes}."""
    at = 0
    while at < len(data):
        size, base = int(data[at:at + 5]), int(data[at + 12:at + 17])
        a, b, _, c = (int(chr(x)) for x in data[at + 20:at + 24])
        out, i = {}, at + 24
        while data[i] != 0x1E:
            tag = data[i:i + c].decode()
            n, start = int(data[i + c:i + c + a]), int(data[i + c + a:i + c + a + b])
            out[tag] = data[at + base + start:at + base + start + n - 1]
            i += c + a + b
        yield out
        at += size


class Cell:
    """The areas with a depth, and the land. An area is a list of edges, in no order."""

    def __init__(self, path):
        with open(path, "rb") as f:
            all = list(records(f.read()))[1:]
        scale = next(struct.unpack_from("<I", r["DSPM"], 16)[0] for r in all if "DSPM" in r)
        lines, self.areas, self.contours = {}, [], set()
        for r in all:
            if "VRID" in r:
                points = [(y / scale, x / scale) for y, x in struct.iter_unpack("<ii", r.get("SG2D", b""))]
                ends = [r["VRPT"][i:i + 5] for i in range(0, len(r.get("VRPT", b"")), 9)]
                lines[r["VRID"][:5]] = (points, ends)
        for r in all:
            if "FRID" not in r:
                continue
            form, kind = r["FRID"][5], struct.unpack_from("<H", r["FRID"], 7)[0]
            if form != 3 or kind not in (DEPARE, DRGARE, LNDARE):
                continue
            values, i, text = {}, 0, r.get("ATTF", b"")
            while i < len(text):
                end = text.index(0x1F, i + 2)
                values[struct.unpack_from("<H", text, i)[0]] = text[i + 2:end].decode("latin-1")
                i = end + 1
            edges = []
            for i in range(0, len(r["FSPT"]), 8):
                points, ends = lines[r["FSPT"][i:i + 5]]
                way = lines[ends[0]][0] + points + lines[ends[1]][0]
                edges += zip(way, way[1:])
            box = [f(p[k] for e in edges for p in e) for k in (0, 1) for f in (min, max)]
            low = -math.inf if kind == LNDARE else float(values[DRVAL1]) if values.get(DRVAL1) else None
            self.areas.append((box, edges, low))
            if kind == DEPARE and low is not None:
                self.contours.add(low)

    def contour(self, safe):
        """The safety contour that counts: the next deeper one, when the chart has none of SAFE
        (S-52 PresLib 10.5.12)."""
        return min((low for low in self.contours if low >= safe), default=safe)

    def at(self, lat, lon):
        """The least depth at a place, minus infinity on land, and None when the chart does not know."""
        found = []
        for (south, north, west, east), edges, low in self.areas:
            if not (south <= lat <= north and west <= lon <= east):
                continue
            inside = False
            for (y1, x1), (y2, x2) in edges:
                if (y1 > lat) != (y2 > lat) and lon < x1 + (x2 - x1) * (lat - y1) / (y2 - y1):
                    inside = not inside
            if inside:
                found.append(low)
        return None if not found or None in found else min(found)

    def ahead(self, lat, lon, course, knots, safe, seconds):
        """Seconds until the boat is in water of less than SAFE, or None. Not known counts as too shallow."""
        step = knots * 1852 / 3600
        for s in range(0, int(seconds) + 1, 2):
            y = lat + math.cos(math.radians(course)) * step * s / 111120
            x = lon + math.sin(math.radians(course)) * step * s / (111320 * math.cos(math.radians(lat)))
            low = self.at(y, x)
            if low is None or low < safe:
                return s
        return None


def main():
    from one import at, read
    cell, trip = Cell(sys.argv[1]), read(sys.argv[2])
    safe = cell.contour(float(sys.argv[3]) if len(sys.argv) > 3 else 2 * trip[0][5])
    seconds = float(sys.argv[4]) if len(sys.argv) > 4 else 360
    before = 0
    for t in range(int(trip[-1][0])):
        lat, lon, course, knots, _ = at(trip, t)
        s = cell.ahead(lat, lon, course, knots, safe, seconds)
        now = "none" if s is None else "in it" if s == 0 else "ahead"
        if now != before:
            print(f"{t:4d} s  {now:6}  {cell.at(lat, lon)} m here{'' if not s else f', less than {safe} m in {s} s'}")
        before = now


if __name__ == "__main__":
    main()

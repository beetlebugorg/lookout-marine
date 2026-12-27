#!/usr/bin/env python3
"""Gives the judge of one.py false screens, with no app. Each one must fail, and
the true one must pass. The first four are the idea of Josephine. With the source
of the chart, false.py CELL.000, it has the warnings of shallow water too."""
import os, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from depth import Cell
from one import at, here, judge, judge_depth, position, read

trip = read(here + "/annapolis.trip")
sent = [(1000.0 + s, *at(trip, s)[:4]) for s in range(300)]


def text(s):
    lat, lon = (position(v, 2) for v in s[1:3])
    return f"{lat[:2]}°{float(lat[2:]):06.3f}'N  0{lon[:2]}°{float(lon[2:]):06.3f}'W"


def look(t, core, screen=None, state="live", way=None):
    c, s = (sent[max(0, min(299, int(k - 1000)))] for k in (core, core if screen is None else screen))
    return t, state, str(c[2]), str(c[1]), "No position for 9 s" if screen == 0 else text(s), *(way or (str(c[4] * 1852 / 3600), str(c[3])))


looks = [1010.05 + n / 10 for n in range(2800)]
screens = {
    "a true one": [look(t, t) for t in looks],
    "each place 5 s late": [look(t, t - 5) for t in looks],
    "forward and back": [look(t, t - 5 * (n % 2)) for n, t in enumerate(looks)],
    "the screen 5 s behind the core": [look(t, t, t - 5) for t in looks],
    "the readout on and off": [look(t, t, 0 if n % 2 else None) for n, t in enumerate(looks)],
    "a speed that stays": [look(t, t, way=("3.0867", "330.0")) for t in looks],
    "a wrong speed": [look(t, t, way=("6.0", str(at(trip, int(t - 1000))[2]))) for t in looks],
}
code = 0
for name, saw in screens.items():
    bad, _ = judge(sent, saw)
    right = (not bad) == (name == "a true one")
    print(f"{'ok' if right else 'FAILED'} {name}: {len(bad)} faults{', first: ' + bad[0][1] if bad else ''}")
    code |= not right
if len(sys.argv) > 1:
    cell, trip = Cell(sys.argv[1]), read(here + "/shoal.trip")
    sent = [(1000.0 + s, *at(trip, s)[:4]) for s in range(660)]
    due = [cell.ahead(*e[1:], 3.6, 120) is not None for e in sent]
    for name, when in {
        "a true warning": lambda s: due[s],
        "a warning 30 s early": lambda s: due[min(659, s + 30)],
        "a warning 20 s late": lambda s: due[max(0, s - 20)],
        "a warning that is always there": lambda s: True,
    }.items():
        alarms = [(1000.05 + s, [["Shallow water ahead", "0"]] if when(s) else [], "") for s in range(660)]
        bad, _, _ = judge_depth(cell, sent, alarms, {}, 3.6, 120)
        right = (not bad) == (name == "a true warning")
        print(f"{'ok' if right else 'FAILED'} {name}: {len(bad)} faults{', first: ' + bad[0][1] if bad else ''}")
        code |= not right
sys.exit(code)

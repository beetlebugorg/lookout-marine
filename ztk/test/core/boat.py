#!/usr/bin/env python3
"""A boat for test/core/boat.tcl: an NMEA 0183 server and the program under test.

    test/core/boat.py zig-out/bin/lookout test/core/boat.tcl

It sends position, course, speed, and depth five times a second, and one vessel
that comes toward the boat, so the AIS plugin raises an alarm. After QUIET
seconds, 8 without a window and an hour with one, it sends nothing more.

To look at it in a window, with a chart in place of the test:

    ZTK_HEADLESS= test/core/boat.py zig-out/bin/lookout CHART.pmtiles
"""
import os, socket, subprocess, sys, threading, time

WINDOW = os.environ.get("ZTK_HEADLESS") == ""
QUIET = float(os.environ.get("QUIET", "3600" if WINDOW else "8"))
LAT, LON = 38.9763, -76.4767


def line(body, start="$"):
    k = 0
    for c in body:
        k ^= ord(c)
    return f"{start}{body}*{k:02X}\r\n"


def ais(lat, lon, sog, cog):
    """A position report of a class A vessel (message 1)."""
    bits = ""

    def put(v, n):
        nonlocal bits
        bits += format(v & ((1 << n) - 1), f"0{n}b")

    for v, n in [(1, 6), (0, 2), (367000001, 30), (0, 4), (128, 8), (int(sog * 10), 10), (1, 1),
                 (round(lon * 600000), 28), (round(lat * 600000), 27), (int(cog * 10), 12), (int(cog), 9),
                 (time.gmtime().tm_sec, 6), (0, 2), (0, 3), (0, 1), (0, 19)]:
        put(v, n)
    text = ""
    for i in range(0, len(bits), 6):
        c = int(bits[i:i + 6], 2)
        text += chr(c + 48 if c < 40 else c + 56)
    return line(f"AIVDM,1,1,,A,{text},0", "!")


def position(v, wide):
    v = abs(v)
    return f"{int(v):0{wide}d}{v % 1 * 60:07.4f}"


def feed(server):
    c, _ = server.accept()
    start = time.time()
    while time.time() - start < QUIET:
        t = time.gmtime()
        rmc = f"GPRMC,{time.strftime('%H%M%S', t)}.00,A,{position(LAT, 2)},N,{position(LON, 3)},W,6.0,45.0,{time.strftime('%d%m%y', t)},,,A"
        try:
            c.sendall((line(rmc) + line("SDDBT,13.8,f,4.2,M,2.3,F") + ais(LAT + 0.01, LON + 0.0129, 8.0, 225.0)).encode())
        except OSError:
            return
        time.sleep(0.2)
    time.sleep(60)


server = socket.create_server(("127.0.0.1", 0))
threading.Thread(target=feed, args=(server,), daemon=True).start()
env = dict({"ZTK_HEADLESS": "1"}, **os.environ, LOOKOUT_NMEA=f"127.0.0.1:{server.getsockname()[1]}")
if WINDOW:
    del env["ZTK_HEADLESS"]
sys.exit(subprocess.run(sys.argv[1:], env=env, timeout=None if WINDOW else 60).returncode)

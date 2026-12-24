#!/usr/bin/env python3
"""A boat for test/core/boat.tcl: an NMEA 0183 server and the program under test.

    test/core/boat.py zig-out/bin/lookout test/core/boat.tcl

It sends position, course, speed, and depth five times a second, and one vessel
that comes toward the boat, so the AIS plugin raises an alarm. After QUIET
seconds it sends nothing more. With MOVE=1 the boat really moves, 0.0002 degrees
each time: east for 5 seconds, and then south.
"""
import os, socket, subprocess, sys, tempfile, threading, time

QUIET = float(os.environ.get("QUIET", "8"))
MOVE = os.environ.get("MOVE")
LAT, LON = 38.9763, -76.4767


def line(body, start="$"):
    k = 0
    for c in body:
        k ^= ord(c)
    return f"{start}{body}*{k:02X}\r\n"


def ais(lat, lon, sog, cog, mmsi=899000001):
    """A position report of a class A vessel (message 1)."""
    bits = ""

    def put(v, n):
        nonlocal bits
        bits += format(v & ((1 << n) - 1), f"0{n}b")

    for v, n in [(1, 6), (0, 2), (mmsi, 30), (0, 4), (128, 8), (int(sog * 10), 10), (1, 1),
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


def take(server):
    # A new chart starts the plugins again, so they connect again.
    while True:
        threading.Thread(target=feed, args=(server.accept()[0],), daemon=True).start()


# When the boat started to move. A second connection meets it on its way.
start_of_way = time.time()


def way():
    """The place and the course of the boat now."""
    if not MOVE:
        return LAT, LON, 45.0
    steps = (time.time() - start_of_way) / 0.2
    east = min(steps, 25)
    return LAT - 0.0002 * (steps - east), LON + 0.0002 * east, 90.0 if steps <= 25 else 180.0


def feed(c):
    start = time.time()
    while time.time() - start < QUIET:
        lat, lon, course = way()
        t = time.gmtime()
        # Degrees that the vessel came nearer: 8 knots toward the southwest
        gone = 8.0 / 3600 / 60 * 0.7071 * (time.time() - start)
        rmc = f"GPRMC,{time.strftime('%H%M%S', t)}.00,A,{position(lat, 2)},N,{position(lon, 3)},W,6.0,{course},{time.strftime('%d%m%y', t)},,,A"
        try:
            c.sendall((line(rmc) + line("SDDBT,13.8,f,4.2,M,2.3,F") + ais(LAT + 0.01 - gone, LON + 0.0129 - gone * 1.29, 8.0, 225.0)).encode())
        except OSError:
            return
        time.sleep(0.2)
    time.sleep(60)


if __name__ == "__main__":
    server = socket.create_server(("127.0.0.1", 0))
    threading.Thread(target=take, args=(server,), daemon=True).start()
    # ZTK_HEADLESS= shows the window.
    env = dict({"ZTK_HEADLESS": "1"}, **os.environ, LOOKOUT_NMEA=f"127.0.0.1:{server.getsockname()[1]}")
    if not env["ZTK_HEADLESS"]:
        del env["ZTK_HEADLESS"]
    # A home of its own: the app remembers a turned chart, and it must not change the
    # settings of the person who runs this.
    with tempfile.TemporaryDirectory() as home:
        env.update(HOME=home, XDG_CONFIG_HOME=home + "/config", XDG_DATA_HOME=home + "/data", APPDATA=home)
        code = subprocess.run(sys.argv[1:], env=env, timeout=60).returncode
    sys.exit(code)

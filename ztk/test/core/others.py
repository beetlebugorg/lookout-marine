#!/usr/bin/env python3
"""The features of the connections, the plugins, and the online charts.

    test/core/others.py zig-out/bin/lookout CHART.pmtiles

It starts others.tcl in a window, with a new home and all that the script talks
to on this device: the map service of online.py, an NMEA gateway of a boat, and
two versions of a plugin of somebody else. LIMIT gives the seconds, or 300.
"""
import json, os, socket, subprocess, sys, tempfile, threading, time, zipfile

here = os.path.dirname(os.path.abspath(__file__))
app, chart = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])


def line(body):
    n = 0
    for c in body:
        n ^= ord(c)
    return f"${body}*{n:02X}\r\n".encode()


def boat(c):
    try:
        while True:
            c.sendall(line("GPRMC,120000,A,3858.578,N,07628.602,W,7.5,045.0,241226,,") + line("SDDPT,3.3,0.0"))
            time.sleep(0.2)
    except OSError:
        pass


def listen(server):
    while True:
        threading.Thread(target=boat, args=(server.accept()[0],), daemon=True).start()


def pack(path, version, rights):
    module = os.path.join(os.path.dirname(app), "plugins", "org.beetlebug.ownship.wasm")
    number = {"key": "length", "label": "Length", "kind": "number", "min": 1, "max": 24, "default": 6}
    manifest = {"id": "org.example.test", "name": "Test", "api": 1, "version": version, "capabilities": rights,
                "settings": {"groups": [{"label": "Test", "tab": "vessels", "fields": [number]}]}}
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(manifest))
        z.write(module, "org.example.test.wasm")


gateway = socket.create_server(("127.0.0.1", 0))
threading.Thread(target=listen, args=(gateway,), daemon=True).start()
with tempfile.TemporaryDirectory() as t:
    pack(f"{t}/one.lkplug", "1.0", ["vessel.read", "overlay.draw"])
    pack(f"{t}/two.lkplug", "2.0", ["vessel.read", "overlay.draw", {"net.http": ["example.com"]}])
    maps = subprocess.Popen([sys.executable, os.path.join(here, "online.py"), t], stderr=subprocess.DEVNULL)
    try:
        while not os.path.exists(f"{t}/port"):
            time.sleep(0.05)
        home = f"{t}/home"
        env = {**os.environ, "LOOKOUT_COPY": "1", "HOME": home, "XDG_CONFIG_HOME": f"{home}/config",
               "XDG_DATA_HOME": f"{home}/data", "XDG_CACHE_HOME": f"{home}/cache"}
        env.pop("ZTK_HEADLESS", None)
        os.makedirs(home)
        args = [app, os.path.join(here, "others.tcl"), chart, t, str(gateway.getsockname()[1])]
        code = subprocess.run(args, env=env, timeout=float(os.environ.get("LIMIT", "300"))).returncode
    finally:
        maps.terminate()
        maps.wait()
sys.exit(code)

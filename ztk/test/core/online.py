"""Plays a map service for online.sh.

    online.py DIR

It writes its port to DIR/port and each request to DIR/log. /style.json is a map
style with PNG tiles, /red.json another one with the same names in it, and
/n0.json and so on have a name of their own. /six.json has six sources, and
/many.json has more than a map can hold. The tiles
of /broken.json do not come, and /gap.json has one hole in each 16 tiles. /spy.json is one that names files of this device.
/signs.json has a red sign, a green name, a blue circle, and a black border on each tile.
/satellite/tiles.json is a TileJSON, and /satellite/moved.json an address that
moved to it. They have a folder of their own, because the core takes a style.json
beside a TileJSON. With the file DIR/slow, a tile takes 5 seconds,
and with DIR/stuck it gets no answer until that file is gone, for 60 seconds at most."""
import http.server
import json
import os
import struct
import sys
import time
import zlib

here = sys.argv[1]
CREDIT = "<a href='https://example.org'>&copy; The mappers</a>"


def png(z, x, y, red):
    """Squares of two colors, so that a person sees each tile."""
    dark = (x + y) % 2
    line = bytes((220 if red else 40, 120 + 60 * dark, 200 - 80 * dark)) * 256
    return image(256, 256, line * 256)


def image(width, height, rgb):
    raw = b"".join(b"\0" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))

    def part(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))

    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(raw)) + part(b"IEND", b"")


def varint(n):
    out = b""
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def field(number, body):
    """A part of a vector tile: a number, or bytes with their length."""
    if isinstance(body, int):
        return varint(number << 3) + varint(body)
    return varint(number << 3 | 2) + varint(len(body)) + body


def layer(name, kind, commands):
    """A layer of a vector tile with one feature. KIND 1 is a point and 2 a line."""
    feature = field(3, kind) + field(4, b"".join(varint(n) for n in commands))
    return field(3, field(15, 2) + field(1, name.encode()) + field(2, feature) + field(5, 4096))


def signs_tile():
    """The places are in 4096 parts of a tile, each as its distance from the one before, times two."""
    return (layer("buoy", 1, [9, 1024 * 2, 1024 * 2]) + layer("pile", 1, [9, 3072 * 2, 1024 * 2])
            + layer("border", 2, [9, 512 * 2, 3072 * 2, 10, 3072 * 2, 0]))


def signs_style(base):
    def sign(name, kind, where, **more):
        return {"id": name, "type": kind, "source": "v", "source-layer": where, **more}
    place = lambda x: ["literal", ["left", [x, 0], "right", [-x, 0]]]
    return {
        "version": 8, "name": "Signs", "sprite": base + "/sheet",
        "sources": {"v": {"type": "vector", "tiles": [base + "/signs/{z}/{x}/{y}"], "maxzoom": 14}},
        "layers": [
            {"id": "sea", "type": "background", "paint": {"background-color": "#ffffff"}},
            sign("border", "line", "border", paint={"line-pattern": "black", "line-width": 8}),
            sign("pile", "circle", "pile", paint={"circle-radius": 10, "circle-color": "#0000ff"}),
            sign("buoy", "symbol", "buoy", layout={"icon-image": ["image", "red"], "icon-overlap": "always"}),
            sign("name", "symbol", "buoy", paint={"text-color": "#00ff00"}, layout={
                "text-field": ["format", "HH", {}], "text-size": 48,
                "text-variable-anchor-offset": ["interpolate", ["linear"], ["zoom"], 5, place(0.5), 20, place(0.6)]}),
        ]}


class Service(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def answer(self, status, body, kind="application/json", **more):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for name, value in more.items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def gap(self):
        """One tile of each 16 does not come."""
        z, x, y = self.path[5:-4].split("/")
        return int(x) % 4 == 0 and int(y) % 4 == 0

    def keep(self):
        """/keep/RULE/N.png with the rule of the service for it: `fresh` for an hour, `check` each
        time, `never` to keep it, or `plain` with no word. `empty` is a place with nothing (204),
        and `gone` one that is not there (404), both with no word. The file DIR/new gives another edition,
        and DIR/dead no file. With DIR/busy it has too much to do (429), and the file says for how long."""
        has = lambda name: os.path.exists(os.path.join(here, name))
        if has("slow"):
            time.sleep(5)
        if has("dead"):
            return self.answer(503, b"")
        if has("busy"):
            with open(os.path.join(here, "busy")) as f:
                wait = f.read().strip()
            return self.answer(429, b"", **({"Retry-After": wait} if wait else {}))
        rule = self.path.split("/")[2]
        if rule in ("empty", "gone"):
            return self.answer(204 if rule == "empty" else 404, b"")
        mark = '"2"' if has("new") else '"1"'
        more = {"fresh": {"Cache-Control": "public, max-age=3600", "ETag": mark}, "check": {"Cache-Control": "no-cache", "ETag": mark},
                "never": {"Cache-Control": "no-store"}, "plain": {}}[rule]
        if self.headers.get("If-None-Match") == mark:
            with open(os.path.join(here, "log"), "a") as f:
                f.write("0 same\n")
            return self.answer(304, b"", **more)
        self.answer(200, (mark + self.path).encode() * 100, "image/png", **more)

    def do_GET(self):
        with open(os.path.join(here, "log"), "a") as f:
            f.write(f"{self.client_address[1]} {self.path}\n")
        # The name `localhost` stands for another service.
        name = "localhost" if self.headers.get("Host", "").startswith("localhost") else "127.0.0.1"
        base = f"http://{name}:{self.server.server_port}"
        source = {"type": "raster", "tiles": [base + "/t/{z}/{x}/{y}.png"], "tileSize": 256, "minzoom": 0, "maxzoom": 16, "attribution": CREDIT}
        if self.path == "/style.json":
            style = {"version": 8, "name": "Harbor map", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/red.json":
            source["tiles"] = [base + "/red/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Red map", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/signs.json":
            self.answer(200, json.dumps(signs_style(base)).encode())
        elif self.path.startswith("/signs/"):
            self.answer(200, signs_tile(), "application/x-protobuf")
        elif self.path.startswith("/sheet") and self.path.endswith(".json"):
            self.answer(200, json.dumps({"red": {"x": 0, "y": 0, "width": 16, "height": 16, "pixelRatio": 1}, "black": {"x": 16, "y": 0, "width": 16, "height": 16, "pixelRatio": 1}}).encode())
        elif self.path.startswith("/sheet"):
            line = b"\xff\0\0" * 16 + b"\0\0\0" * 16
            self.answer(200, image(32, 16, line * 16), "image/png")
        elif self.path == "/broken.json":
            source["tiles"] = [base + "/broken/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Broken", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/gap.json":
            source["tiles"] = [base + "/gap/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Gap", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/rest.json":
            source["tiles"] = [base + "/rest/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Rest", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path.startswith("/rest/"):
            self.answer(429, b"", **{"Retry-After": "600"})
        elif self.path.startswith("/gap/") and self.gap():
            self.answer(503, b"")
        elif self.path.startswith("/broken/"):
            self.answer(503, b"")
        elif self.path.startswith("/n"):
            name = self.path[1:-5]
            style = {"version": 8, "name": name, "sources": {name: source}, "layers": [{"id": "a", "type": "raster", "source": name}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path in ("/six.json", "/many.json"):
            names = [f"s{i}" for i in range(6 if self.path == "/six.json" else 130)]
            style = {"version": 8, "name": "Sources", "sources": {n: source for n in names}, "layers": [{"id": n, "type": "raster", "source": n} for n in names]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/spy.json":
            source["tiles"] = ["file://" + here + "/secret/{z}/{x}/{y}.png"]
            style = {"version": 8, "name": "Spy", "sources": {"a": source}, "layers": [{"id": "a", "type": "raster", "source": "a"}]}
            self.answer(200, json.dumps(style).encode())
        elif self.path == "/satellite/tiles.json":
            self.answer(200, json.dumps({"tilejson": "2.2.0", "name": "Satellite", **{k: v for k, v in source.items() if k not in ("type", "tileSize")}}).encode())
        elif self.path == "/satellite/moved.json":
            self.answer(302, b"", Location="/satellite/tiles.json")
        elif self.path.startswith("/keep/"):
            self.keep()
        elif self.path.startswith(("/t/", "/red/", "/gap/")):
            for _ in range(600):
                if not os.path.exists(os.path.join(here, "stuck")):
                    break
                time.sleep(0.1)
            if os.path.exists(os.path.join(here, "slow")):
                time.sleep(5)
            kind, z, x, y = self.path[1:-4].split("/")
            self.answer(200, png(int(z), int(x), int(y), kind == "red"), "image/png")
        else:
            self.answer(404, b"")



class Server(http.server.ThreadingHTTPServer):
    # The queue of Python holds 5 new connections. With more, the kernel drops
    # one, and the app waits 1, 3, or 7 seconds before it tries again.
    request_queue_size = 128


server = Server(("127.0.0.1", 0), Service)
server.daemon_threads = True
with open(os.path.join(here, "port.new"), "w") as f:
    f.write(str(server.server_port))
os.rename(os.path.join(here, "port.new"), os.path.join(here, "port"))
server.serve_forever()

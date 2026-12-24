#!/usr/bin/env python3
"""A Signal K server for test/core/signalk.tcl, and the program under test.

    test/core/signalk.py zig-out/bin/lookout test/core/signalk.tcl

It serves the WebSocket stream of a boat on 127.0.0.1. The program runs two
times with one new folder for its settings: `choose PORT`, and then `again`,
which must find the server with no command.

NEARBY=1 says on the network that the server is there, for nearby.screen.tcl. It
needs a running avahi-daemon and avahi-publish.
"""
import base64, hashlib, json, os, socket, struct, subprocess, sys, tempfile, threading, time

SELF = "vessels.urn:mrn:imo:mmsi:234567890"


def frame(text):
    b = text.encode()
    return (b"\x81" + (bytes([len(b)]) if len(b) < 126 else b"\x7e" + struct.pack(">H", len(b)))) + b


def serve(c):
    head = b""
    while b"\r\n\r\n" not in head:
        got = c.recv(4096)
        if not got:
            return
        head += got
    key = next(x.split(b":", 1)[1].strip() for x in head.split(b"\r\n") if x.lower().startswith(b"sec-websocket-key"))
    accept = base64.b64encode(hashlib.sha1(key + b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest()).decode()
    c.sendall(f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n\r\n".encode())
    c.sendall(frame(json.dumps({"name": "test", "version": "1.7.0", "self": SELF, "roles": ["master", "main"]})))
    while True:
        values = [{"path": "navigation.position", "value": {"longitude": -76.4767, "latitude": 38.9763}},
                  {"path": "navigation.speedOverGround", "value": 2.5},
                  {"path": "environment.depth.belowTransducer", "value": 4.2}]
        now = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime())
        c.sendall(frame(json.dumps({"context": SELF, "updates": [{"timestamp": now, "$source": "test", "values": values}]})))
        time.sleep(0.2)


def work(c):
    try:
        serve(c)
    except OSError:
        pass


def listen():
    while True:
        threading.Thread(target=work, args=(server.accept()[0],), daemon=True).start()


server = socket.create_server(("0.0.0.0" if os.environ.get("NEARBY") else "127.0.0.1", 0))
threading.Thread(target=listen, daemon=True).start()
said = subprocess.Popen(["avahi-publish", "-s", "Signal K of Aurora", "_signalk-ws._tcp", str(server.getsockname()[1])]) if os.environ.get("NEARBY") else None
with tempfile.TemporaryDirectory() as home:
    env = {"ZTK_HEADLESS": "1", **os.environ, "HOME": home, "XDG_CONFIG_HOME": home, "APPDATA": home}
    env.pop("LOOKOUT_NMEA", None)
    for args in (["choose", str(server.getsockname()[1])], ["again"]):
        code = subprocess.run(sys.argv[1:] + args, env=env, timeout=60).returncode
        if code or said:
            break
if said:
    said.terminate()
sys.exit(code)

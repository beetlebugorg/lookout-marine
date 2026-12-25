"""The NMEA 0183 sentences of the simulator: a checksum, a position, and an AIS report."""
import time


def line(body, start="$"):
    k = 0
    for c in body:
        k ^= ord(c)
    return f"{start}{body}*{k:02X}\r\n"


def ais(lat, lon, sog, cog, mmsi):
    """A position report of a class A vessel (message 1)."""
    bits = ""
    for v, n in [(1, 6), (0, 2), (mmsi, 30), (0, 4), (128, 8), (int(sog * 10), 10), (1, 1),
                 (round(lon * 600000), 28), (round(lat * 600000), 27), (int(cog * 10), 12), (int(cog), 9),
                 (time.gmtime().tm_sec, 6), (0, 2), (0, 3), (0, 1), (0, 19)]:
        bits += format(v & ((1 << n) - 1), f"0{n}b")
    text = ""
    for i in range(0, len(bits), 6):
        c = int(bits[i:i + 6], 2)
        text += chr(c + 48 if c < 40 else c + 56)
    return line(f"AIVDM,1,1,,A,{text},0", "!")


def position(v, wide):
    v = abs(v)
    return f"{int(v):0{wide}d}{v % 1 * 60:07.4f}"

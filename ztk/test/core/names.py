#!/usr/bin/env python3
"""Writes a copy of an S-57 cell in which each name also has a national name.

    test/core/names.py CELL.000 OUT.000 TEXT

A national name (NOBJNM) is in the field NATF of a feature, as UCS-2.
"""
import struct, sys

OBJNAM, NOBJNM = 116, 301
END = b"\x1e"


def fields(record):
    size_len, size_pos, size_tag = int(record[20:21]), int(record[21:22]), int(record[23:24])
    base = int(record[12:17])
    each = size_tag + size_len + size_pos
    out = []
    for i in range(24, base - 1, each):
        entry = record[i:i + each]
        n, at = int(entry[size_tag:size_tag + size_len]), int(entry[size_tag + size_len:])
        out.append((entry[:size_tag], record[base + at:base + at + n]))
    return out


def join(leader, parts):
    table, data = b"", b""
    for tag, body in parts:
        table += tag + b"%06d%06d" % (len(body), len(data))
        data += body
    base = 24 + len(table) + 1
    return b"%05d" % (base + len(data)) + leader[5:12] + b"%05d" % base + leader[17:20] + b"6604" + table + END + data


def main(cell, out, text):
    raw = open(cell, "rb").read()
    records, at = [], 0
    while at < len(raw):
        n = int(raw[at:at + 5])
        records.append(raw[at:at + n])
        at += n
    names = 0
    done = [records[0]]
    assert b"NATF" in records[0], "the cell does not describe NATF"
    for r in records[1:]:
        parts, changed = [], False
        for tag, body in fields(r):
            if tag == b"DSSI":
                # The second byte is the level of the national text: 2 is UCS-2.
                body, changed = body[:1] + b"\x02" + body[2:], True
            parts.append((tag, body))
            if tag != b"ATTF":
                continue
            i = 0
            while i + 2 < len(body):
                (code,) = struct.unpack_from("<H", body, i)
                end = body.index(b"\x1f", i + 2)
                if code == OBJNAM and end > i + 2:
                    value = struct.pack("<H", NOBJNM) + text.encode("utf-16-le") + b"\x1f\x00\x1e\x00"
                    parts.append((b"NATF", value))
                    names, changed = names + 1, True
                i = end + 1
        done.append(join(r[:24], parts) if changed else r)
    open(out, "wb").write(b"".join(done))
    print(names, "names")


main(*sys.argv[1:])

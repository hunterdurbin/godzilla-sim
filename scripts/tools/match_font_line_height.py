#!/usr/bin/env python3
"""Writes a copy of a font whose lines are as tall as another font's.

Godot gives a font the height of its tallest fallback, so a fallback with taller
lines would grow every row of the UI. Only the line height changes (ascent,
descent and line gap of the `hhea` table, and the two checksums over them);
the glyphs stay as they are. Used for assets/ui/fonts/NotoSansJP-Regular.otf
(assets/ui/fonts/README.md); check_font_glyphs.py checks the result.

Usage: python3 scripts/tools/match_font_line_height.py <font> <like this font> <out>
"""
import struct
import sys

from check_font_glyphs import line_metrics, tables


def checksum(data):
    data = bytes(data) + b"\0" * (-len(data) % 4)
    return sum(struct.unpack(">%dI" % (len(data) // 4), data)) & 0xFFFFFFFF


def matched(font, like):
    out = bytearray(font)
    units = line_metrics(font)[3]
    ascent, descent, gap, like_units = line_metrics(like)
    found = tables(font)
    entry, offset, length = found["hhea"]
    struct.pack_into(">hhh", out, offset + 4,
                     *(int(value * units / like_units) for value in (ascent, descent, gap)))
    struct.pack_into(">I", out, entry + 4, checksum(out[offset:offset + length]))
    # The whole file's checksum, taken with its own field at 0.
    head = found["head"][1]
    struct.pack_into(">I", out, head + 8, 0)
    struct.pack_into(">I", out, head + 8, (0xB1B0AFBA - checksum(out)) & 0xFFFFFFFF)
    return bytes(out)


def main():
    if len(sys.argv) != 4:
        print(__doc__.strip().split("\n")[-1])
        return 2
    with open(sys.argv[1], "rb") as font, open(sys.argv[2], "rb") as like:
        out = matched(font.read(), like.read())
    with open(sys.argv[3], "wb") as fh:
        fh.write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Zero-dependency generator for the 1024x1024 App Icon (white X on black).

Run from anywhere: python3 scripts/generate_icon.py
Writes XOrigImage/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
"""
import os
import struct
import zlib

SIZE = 1024
OUT = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "XOrigImage", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png",
)

# Geometry of the X (normalised 0...1). Two flat-ended diagonal bars.
HALF_WIDTH = 0.080
ALONG_LIMIT = 0.405
ROOT2 = 2 ** 0.5


def inside_bar(nx, ny, sx, sy):
    """Return True if (nx, ny) lies in a bar with direction (sx, sy)."""
    dx, dy = nx - 0.5, ny - 0.5
    along = (dx * sx + dy * sy) / ROOT2
    perp = (-dx * sy + dy * sx) / ROOT2
    return abs(perp) <= HALF_WIDTH and abs(along) <= ALONG_LIMIT


def coverage(px, py):
    """2x2 supersampled coverage of the X glyph at pixel (px, py)."""
    hits = 0
    for oy in (0.25, 0.75):
        for ox in (0.25, 0.75):
            nx = (px + ox) / SIZE
            ny = (py + oy) / SIZE
            if inside_bar(nx, ny, 1.0, 1.0) or inside_bar(nx, ny, 1.0, -1.0):
                hits += 1
    return hits / 4.0


def png_chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def main():
    rows = []
    for y in range(SIZE):
        row = bytearray(b"\x00")  # PNG filter type 0 for this scanline
        for x in range(SIZE):
            c = coverage(x, y)
            v = int(round(255 * c))
            row += bytes((v, v, v))
        rows.append(bytes(row))
    raw = b"".join(rows)
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    png = (b"\x89PNG\r\n\x1a\n"
           + png_chunk(b"IHDR", ihdr)
           + png_chunk(b"IDAT", zlib.compress(raw, 9))
           + png_chunk(b"IEND", b""))
    with open(OUT, "wb") as fh:
        fh.write(png)
    print("wrote", OUT, len(png), "bytes")


if __name__ == "__main__":
    main()

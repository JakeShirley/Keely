#!/usr/bin/env python3
"""Generates the placeholder app icon (original artwork, no third-party marks):
a dark keyboard tile with three rows of keys and an accent space bar."""
import os, struct, zlib

S = 1024
BG = (0x1E, 0x1E, 0x1E)
KEY = (0x42, 0x42, 0x42)
ACCENT = (0x53, 0x83, 0xEC)

def rounded(px, x0, y0, x1, y1, r, color):
    for y in range(max(0, y0), min(S, y1)):
        row = px[y]
        for x in range(max(0, x0), min(S, x1)):
            dx = max(x0 + r - x, 0, x - (x1 - r - 1))
            dy = max(y0 + r - y, 0, y - (y1 - r - 1))
            if dx * dx + dy * dy <= r * r:
                row[x] = color

px = [[BG] * S for _ in range(S)]
key, gap, r = 96, 22, 18
rows = [(5, 0), (4, 0.5), (3, 1.0)]
total_w = 5 * key + 4 * gap
x_start = (S - total_w) // 2
y = 250
for count, indent in rows:
    x = x_start + int(indent * (key + gap))
    for _ in range(count):
        rounded(px, x, y, x + key, y + key, r, KEY)
        x += key + gap
    y += key + gap
rounded(px, x_start + key // 2, y + 10, x_start + total_w - key // 2, y + 10 + key - 20, r, ACCENT)

raw = b"".join(b"\x00" + bytes(c for p in row for c in p) for row in px)
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
out = os.path.join(os.path.dirname(__file__), "..", "..", "App", "Resources", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")
open(out, "wb").write(png)
print("wrote", os.path.abspath(out))

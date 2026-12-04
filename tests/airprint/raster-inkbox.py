#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""raster-inkbox.py FILE: prints the bounding box of the ink on the first page of a CUPS raster,
in points, as "WIDTH HEIGHT LEFT TOP".

Reads the stream as Apple's cgpdftoraster writes it for a 1-bit black printer: a 4-byte sync
word ("3SaR": version 3, little-endian, uncompressed), a 1796-byte header, then cupsHeight rows
of cupsBytesPerLine bytes in which a set bit is ink. Offsets below count from the start of the
file, sync word included."""
import struct
import sys

SYNC = b"3SaR"
HEADER_END = 4 + 1796


def field(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def main(path):
    data = open(path, "rb").read()
    if data[:4] != SYNC:
        sys.exit(f"{path}: not an uncompressed little-endian CUPS raster (sync {data[:4]!r})")
    xdpi, ydpi = field(data, 280), field(data, 284)
    height, bytes_per_line = field(data, 380), field(data, 396)
    left = right = top = bottom = None
    for y in range(height):
        row = data[HEADER_END + y * bytes_per_line: HEADER_END + (y + 1) * bytes_per_line]
        inked = row.strip(b"\0")
        if not inked:
            continue
        first_byte = len(row) - len(row.lstrip(b"\0"))
        last_byte = first_byte + len(inked) - 1
        first = first_byte * 8 + (8 - row[first_byte].bit_length())
        low_bit = row[last_byte] & -row[last_byte]          # lowest set bit = rightmost pixel
        last = last_byte * 8 + (8 - low_bit.bit_length())
        left = first if left is None else min(left, first)
        right = last if right is None else max(right, last)
        top = y if top is None else top
        bottom = y
    if left is None:
        sys.exit(f"{path}: the page has no ink")
    to_pt_x, to_pt_y = 72.0 / xdpi, 72.0 / ydpi
    print(round((right - left + 1) * to_pt_x), round((bottom - top + 1) * to_pt_y),
          round(left * to_pt_x), round(top * to_pt_y))


if __name__ == "__main__":
    main(sys.argv[1])

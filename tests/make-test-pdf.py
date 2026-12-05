#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Writes a minimal A4 PDF (text + filled box on each page) to the given path.

Usage: make-test-pdf.py OUT [PAGES]
PAGES defaults to 1: one page with the text "SpliX macOS test page". With more pages,
page N shows the text "Page N", so that a page printed out of order can be told apart.
"""
import sys
pages = int(sys.argv[2]) if len(sys.argv) > 2 else 1
font = 3 + 2 * pages  # object number of the font, after a page object and a stream per page
objs = [
    b"<< /Type /Catalog /Pages 2 0 R >>",
    b"<< /Type /Pages /Kids [%s] /Count %d >>"
    % (b" ".join(b"%d 0 R" % (3 + 2 * i) for i in range(pages)), pages),
]
for n in range(1, pages + 1):
    text = b"SpliX macOS test page" if pages == 1 else b"Page %d" % n
    content = b"BT /F1 36 Tf 72 700 Td (" + text + b") Tj ET 72 72 200 200 re f"
    objs += [
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents %d 0 R "
        b"/Resources << /Font << /F1 %d 0 R >> >> >>" % (len(objs) + 2, font),
        b"<< /Length %d >>stream\n" % len(content) + content + b"\nendstream",
    ]
objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
out, offs = b"%PDF-1.4\n", []
for i, o in enumerate(objs):
    offs.append(len(out))
    out += b"%d 0 obj\n" % (i + 1) + o + b"\nendobj\n"
xref = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
for o in offs:
    out += b"%010d 00000 n \n" % o
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
open(sys.argv[1], "wb").write(out)

#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Guards the reason the bridge forwards every job with fit-to-page. For "2 pages per sheet" an
# iPhone sends a landscape PDF page; macOS's PDF filter prints it unrotated and cut off unless
# asked to fit it, and fitting must not shrink or move a page that already fits. This runs
# Apple's own filter on reference pages and measures where the ink lands. The expected box was
# measured on macOS 27.2.1; if a macOS update changes it, this is where it shows.
. "$(dirname "$0")/harness.sh"; new_sandbox
FILTER=/usr/libexec/cups/filter/cgpdftoraster
[ -x "$FILTER" ] || { echo "$T_NAME: SKIP (no cgpdftoraster on this macOS)"; exit 0; }
add_queue Samsung_ML-2160 ml2160 A4
here="$(dirname "$0")"
python3 "$here/make-ref-pdf.py" "$SANDBOX/portrait.pdf" 595 842
python3 "$here/make-ref-pdf.py" "$SANDBOX/landscape.pdf" 842 595

# inkbox PDF OPTIONS   "WIDTH HEIGHT LEFT TOP" in points, as it would land on the sheet
inkbox() {
  PPD="$SPLIX_CUPS_PPD_DIR/Samsung_ML-2160.ppd" "$FILTER" 1 tester rotation 1 "$2" "$1" > "$SANDBOX/page.ras" 2>/dev/null \
    || { echo "filter failed"; return; }
  python3 "$here/raster-inkbox.py" "$SANDBOX/page.ras" 2>&1
}
# assert_box LABEL "W H L T" ACTUAL   every number within 3 points
assert_box() {
  local label="$1" i=1 e a d bad=0
  for e in $2; do
    a="$(echo "$3" | cut -d' ' -f"$i")"; i=$((i+1))
    case "$a" in ""|*[!0-9]*) bad=1; break;; esac
    d=$((a - e)); [ "$d" -ge -3 ] && [ "$d" -le 3 ] || bad=1
  done
  if [ "$bad" -eq 0 ]; then ok; else fail "$label" "expected about: $2
actual:         $3"; fi
}
WANT="495 742 39 35"   # the 50-point inset rectangle, upright, inside A4's printable area
assert_box "portrait page, plain"            "$WANT" "$(inkbox "$SANDBOX/portrait.pdf"  "PageSize=A4")"
assert_box "portrait page, fit-to-page"      "$WANT" "$(inkbox "$SANDBOX/portrait.pdf"  "PageSize=A4 fit-to-page")"
assert_box "landscape page, fit-to-page"     "$WANT" "$(inkbox "$SANDBOX/landscape.pdf" "PageSize=A4 fit-to-page")"
finish

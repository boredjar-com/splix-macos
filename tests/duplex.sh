#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Offline test of manual two-sided printing (ML-2160 PPD, no duplexer), no printer needed:
#   N-page PDF --(Apple cgpdftoraster)--> CUPS raster --(build/rastertoqpdl)--> QPDL
# SpliX prints the even pages from the last down, then the odd pages from the first up. Before
# macos/patches/cache.cpp.patch, jobs of 31 pages or more never finished: SpliX keeps 30 pages
# in memory (CACHESIZE) and waited forever for a page it had swapped to disk.
set -uo pipefail
TOP="$(cd "$(dirname "$0")/.." && pwd)"
FILTER="$TOP/build/rastertoqpdl"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
[ -x "$FILTER" ] || { echo "build first: ./macos/build.sh"; exit 1; }
shopt -s nullglob

gunzip -c "$TOP/build/ppds/ml2160.ppd.gz" > "$WORK/ml2160.ppd"
export PPD="$WORK/ml2160.ppd"
OPTS="PageSize=A4 Duplex=DuplexNoTumble"
pass=0; fail=0
for n in 30 31 32 33 50; do
  python3 "$TOP/tests/make-test-pdf.py" "$WORK/$n.pdf" "$n"
  if ! /usr/libexec/cups/filter/cgpdftoraster 1 tester duplex 1 "$OPTS" "$WORK/$n.pdf" > "$WORK/$n.ras" 2>"$WORK/$n.ras.log"; then
    echo "FAIL $n pages: cgpdftoraster"; fail=$((fail+1)); continue
  fi
  # Expected order: even pages from M down to 2, then odd pages from 1 up, M = n rounded up to even
  m=$(( (n + 1) / 2 * 2 ))
  expected="$( { seq "$m" -2 2; seq 1 2 "$((m - 1))"; } | tr '\n' ' ')"
  before=" $(echo /tmp/splixV2-page*) "
  # (the braces keep bash's "Alarm clock" notice out of the test output)
  { perl -e 'alarm 60; exec @ARGV' "$FILTER" 1 tester duplex 1 "$OPTS" "$WORK/$n.ras" > "$WORK/$n.qpdl" 2>"$WORK/$n.log"; } 2>/dev/null
  rc=$?
  # Swap files SpliX left in /tmp (path fixed in cache.cpp): report and remove the ones this run made
  left=""
  for f in /tmp/splixV2-page*; do
    [[ "$before" == *" $f "* ]] || { left="$left $f"; rm -f "$f"; }
  done
  got="$(sed -n 's/^PAGE: \([0-9]*\) .*/\1/p' "$WORK/$n.log" | tr '\n' ' ')"
  if [ $rc -eq 142 ]; then
    echo "FAIL $n pages: hung"; fail=$((fail+1))
  elif [ $rc -ne 0 ]; then
    echo "FAIL $n pages: rastertoqpdl exit $rc :: $(grep -E 'ERROR|CRIT' "$WORK/$n.log" | head -1)"; fail=$((fail+1))
  elif [ "$got" != "$expected" ]; then
    echo "FAIL $n pages: page order $got, expected $expected"; fail=$((fail+1))
  elif ! { head -c 9 "$WORK/$n.qpdl" | grep -q $'\x1b%-12345X' &&
           grep -aq 'ENTER LANGUAGE *= *QPDL' "$WORK/$n.qpdl" &&
           tail -c 9 "$WORK/$n.qpdl" | grep -q $'\x1b%-12345X'; }; then
    echo "FAIL $n pages: bad QPDL framing"; fail=$((fail+1))
  elif [ -n "$left" ]; then
    echo "FAIL $n pages: left swap files in /tmp:$left"; fail=$((fail+1))
  else
    echo "ok   $n pages"; pass=$((pass+1))
  fi
done
echo "duplex: $pass passed, $fail failed"
[ $fail -eq 0 ]

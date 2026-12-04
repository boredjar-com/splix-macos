#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs the AirPrint bridge tests (tests/airprint/test-*.sh). They need no printer and no root,
# and they never advertise on the network.
set -u
TOP="$(cd "$(dirname "$0")/.." && pwd)"
ls "$TOP"/build/ppds/*.ppd.gz >/dev/null 2>&1 || { echo "build first: ./macos/build.sh"; exit 1; }
rc=0
for t in "$TOP"/tests/airprint/test-*.sh; do
  bash "$t" || rc=1
done
if [ $rc -eq 0 ]; then echo "airprint: all test files passed"; else echo "airprint: FAILED"; fi
exit $rc

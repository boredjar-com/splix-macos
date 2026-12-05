#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Runs the print-queue save/restore tests (tests/queues/test-*.sh). They need no printer and no
# root, and they never touch the real CUPS queues.
set -u
TOP="$(cd "$(dirname "$0")/.." && pwd)"
rc=0
for t in "$TOP"/tests/queues/test-*.sh; do
  bash "$t" || rc=1
done
if [ $rc -eq 0 ]; then echo "queues: all test files passed"; else echo "queues: FAILED"; fi
exit $rc

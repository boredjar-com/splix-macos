#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Regression test for the race in SpliX's page cache fixed by macos/patches/cache.cpp.patch.
# Builds tests/cache-race/race_test.cpp with AddressSanitizer twice, against SpliX's cache.cpp
# as shipped and as patched. The unpatched build must fail (otherwise the test no longer
# reproduces the race and proves nothing) and the patched build must pass. No printer needed.
set -u
TOP="$(cd "$(dirname "$0")/.." && pwd)"
SPLIX="$TOP/third_party/splix-2.0.1"
T="$TOP/tests/cache-race"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

FLAGS=(-O1 -g -fsanitize=address -fno-omit-frame-pointer -std=gnu++14 -Wno-deprecated-declarations
       -I"$SPLIX/include" -DTHREADS=2 -DCACHESIZE=30)
HOOK=(-include "$T/hooks.h")

patch --quiet --forward -o "$WORK/cache.cpp" "$SPLIX/src/cache.cpp" "$TOP/macos/patches/cache.cpp.patch" \
  || { echo "cache-race: FAILED, the patch does not apply"; exit 1; }
clang++ "${FLAGS[@]}" -c "$T/race_test.cpp" -o "$WORK/race_test.o" &&
clang++ "${FLAGS[@]}" -c "$T/hooks.cpp" -o "$WORK/hooks.o" &&
clang++ "${FLAGS[@]}" "${HOOK[@]}" -c "$SPLIX/src/semaphore.cpp" -o "$WORK/semaphore.o" &&
for f in page band bandplane; do clang++ "${FLAGS[@]}" -c "$SPLIX/src/$f.cpp" -o "$WORK/$f.o" || exit 1; done &&
clang++ "${FLAGS[@]}" "${HOOK[@]}" -c "$SPLIX/src/cache.cpp" -o "$WORK/cache-unpatched.o" &&
clang++ "${FLAGS[@]}" "${HOOK[@]}" -c "$WORK/cache.cpp" -o "$WORK/cache-patched.o" \
  || { echo "cache-race: FAILED to build"; exit 1; }
for v in unpatched patched; do
  clang++ -fsanitize=address "$WORK"/{race_test,hooks,semaphore,page,band,bandplane}.o "$WORK/cache-$v.o" \
    -o "$WORK/race-$v" || { echo "cache-race: FAILED to link"; exit 1; }
done

pass=0 fail=0
check() { # name expected-outcome
  local out rc
  out=$(ASAN_OPTIONS=abort_on_error=0 perl -e 'alarm 60; exec @ARGV' "$WORK/race-$1" 2>&1); rc=$?
  if [ $rc -eq 142 ]; then echo "FAIL $1: hung"; fail=$((fail+1)); return; fi
  if [ "$2" = fails ] && [ $rc -ne 0 ] && grep -q "ERROR: AddressSanitizer" <<<"$out"; then
    echo "ok   $1: AddressSanitizer stopped it ($(grep -m1 -o 'AddressSanitizer: [A-Za-z-]*' <<<"$out" | cut -d' ' -f2))"
    pass=$((pass+1))
  elif [ "$2" = passes ] && [ $rc -eq 0 ]; then
    echo "ok   $1: no error"; pass=$((pass+1))
  else
    echo "FAIL $1: exit $rc, expected: $2"; grep -m3 -E "ERROR|race_test" <<<"$out"; fail=$((fail+1))
  fi
}
check unpatched fails
check patched passes
echo "cache-race: $pass passed, $fail failed"
[ $fail -eq 0 ]

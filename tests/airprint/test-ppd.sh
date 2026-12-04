#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The PPD copy a bridge advertises: two-sided printing is removed for printers that have no
# duplexer (SpliX marks them with ManualDuplex "On"), every other PPD is left untouched.
. "$(dirname "$0")/harness.sh"; new_sandbox
. "$TOP/macos/airprint/splix-airprint-lib.sh"

stripped=0; untouched=0; stripped_models=" "; untouched_models=" "
for gz in "$TOP"/build/ppds/*.ppd.gz; do
  m="$(basename "$gz" .ppd.gz)"; src="$SANDBOX/$m.src.ppd"; dst="$SANDBOX/$m.dst.ppd"
  gunzip -c "$gz" > "$src"
  assert_status "$m: copy made" 0 splix_make_bridge_ppd "$src" "$dst"
  if grep -q '^\*QPDL ManualDuplex: "On"' "$src"; then
    stripped=$((stripped+1)); stripped_models="$stripped_models$m "
    assert_status "$m: no Duplex option left" 1 grep -qE '^\*(OpenUI|CloseUI:|DefaultDuplex|Duplex|UIConstraints:|NonUIConstraints:).*\*?Duplex' "$dst"
    assert_eq "$m: nothing but the ManualDuplex line mentions Duplex" "" "$(grep -v '^\*QPDL ManualDuplex' "$dst" | grep 'Duplex')"
    assert_status "$m: ManualDuplex line kept" 0 grep -q '^\*QPDL ManualDuplex: "On"' "$dst"
    assert_status "$m: PageSize kept" 0 grep -q '^\*OpenUI \*PageSize' "$dst"
    assert_status "$m: still a valid PPD" 0 cupstestppd -R "$TOP/build/testroot" -W all -q "$dst"
  else
    untouched=$((untouched+1)); untouched_models="$untouched_models$m "
    assert_status "$m: unchanged" 0 cmp -s "$src" "$dst"
  fi
done
assert_eq "PPDs without a duplexer" 45 "$stripped"
assert_eq "PPDs left untouched" 37 "$untouched"
assert_contains "ML-2160 has no duplexer" "$stripped_models" " ml2160 "
assert_contains "ML-3471ND keeps two-sided" "$untouched_models" " ml3471nd "
assert_status "ML-3471ND copy still offers Duplex" 0 grep -q '^\*OpenUI \*Duplex' "$SANDBOX/ml3471nd.dst.ppd"

rm -f "$SANDBOX/none.ppd"
splix_make_bridge_ppd /nonexistent "$SANDBOX/none.ppd" 2>/dev/null
assert_status "unreadable source fails" 1 test $? -eq 0
finish

#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Restoring saved SpliX print queues (sq_restore_all) and finding the queue of a URI.
. "$(dirname "$0")/../airprint/harness.sh"; new_sandbox
. "$(dirname "$0")/ipp-stub.sh"
lpadmin_stub
[ -f "$TOP/macos/splix-queues.sh" ] || { fail "macos/splix-queues.sh exists"; finish; }
. "$TOP/macos/splix-queues.sh"

SAYLOG="$SANDBOX/say.log"
say() { echo "$*" >> "$SAYLOG"; }
URI="dnssd://Samsung%20ML-2160%20Series._riousbprint._tcp.local./"
DIR="$SANDBOX/saved"; mkdir -p "$DIR"

# record NAME URI INFO LOCATION SHARED POLICY DEFAULT   a saved queue: .conf plus a SpliX .ppd
record() {
  printf 'uri=%s\ninfo=%s\nlocation=%s\nshared=%s\nerror_policy=%s\nserver_default=%s\n' \
    "$2" "$3" "$4" "$5" "$6" "$7" > "$DIR/$1.conf"
  gunzip -c "$TOP/build/ppds/ml2160.ppd.gz" > "$DIR/$1.ppd"
}
reset() { rm -rf "$DIR"; mkdir -p "$DIR"; rm -f "$SPLIX_CUPS_PPD_DIR"/*.ppd "$SANDBOX/ipp"/* "$SAYLOG"; : > "$SANDBOX/lpadmin.log"; rm -rf "$SANDBOX/lpadmin"; mkdir "$SANDBOX/lpadmin"; unset STUB_LPADMIN_FAIL; }
args_of() { # args_of Q   the argument file of the `-p Q` call
  local f
  for f in "$SANDBOX/lpadmin"/*.args; do
    [ "$(sed -n 2p "$f")" = "$1" ] && [ "$(sed -n 1p "$f")" = "-p" ] && { cat "$f"; return; }
  done
}

# 1. two saved queues on one URI, nothing installed
reset
record Samsung_ML-2160 "$URI" "Ana's office printer" "Planta 1 · Sala" true retry-job yes
record Oficina "$URI" "Oficina" "" false abort-job no
assert_status "restore: succeeds" 0 sq_restore_all "$DIR"
assert_eq "restore: both created" "p:Oficina
p:Samsung_ML-2160" "$(grep '^p:' "$SANDBOX/lpadmin.log" | sort)"
a="$(args_of Samsung_ML-2160)"
assert_contains "restore: -E" "$a" "-E"
assert_contains "restore: -v" "$a" "$URI"
assert_contains "restore: -P is the saved ppd" "$a" "$DIR/Samsung_ML-2160.ppd"
assert_contains "restore: -D one argument" "$a" "Ana's office printer"
assert_contains "restore: -L one argument" "$a" "Planta 1 · Sala"
assert_contains "restore: shared" "$a" "printer-is-shared=true"
assert_contains "restore: policy" "$a" "printer-error-policy=retry-job"
assert_contains "restore: other queue policy" "$(args_of Oficina)" "printer-error-policy=abort-job"
assert_eq "restore: default set once" 1 "$(lpadmin_count d:Samsung_ML-2160)"
assert_eq "restore: no other default" 1 "$(grep -c '^d:' "$SANDBOX/lpadmin.log")"
assert_eq "restore: folder left empty" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"
assert_contains "restore: log" "$(cat "$SAYLOG")" "restored queue Oficina -> $URI"
assert_status "sq_uri_owner finds a queue" 0 sq_uri_owner "$URI"
assert_status "sq_uri_owner: unknown URI" 1 sq_uri_owner "usb://nothing"
case "$(sq_uri_owner "$URI")" in Oficina|Samsung_ML-2160) ok;; *) fail "sq_uri_owner prints a queue name";; esac

# 2. name already exists
reset
record Oficina "$URI" Oficina "" false retry-job no
add_queue Oficina ml2160; ipp_fixture Oficina "usb://other"
sq_restore_all "$DIR"
assert_eq "name exists: no lpadmin" 0 "$(wc -l < "$SANDBOX/lpadmin.log" | tr -d ' ')"
assert_eq "name exists: record removed" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"
assert_contains "name exists: log" "$(cat "$SAYLOG")" "saved queue Oficina not restored: a queue with that name exists"

# 2b. a raw queue (no PPD) with that name exists: it counts
reset
record Raw "$URI" Raw "" false retry-job no
ipp_fixture Raw "socket://10.0.0.9"
sq_restore_all "$DIR"
assert_eq "raw queue exists: no lpadmin" 0 "$(wc -l < "$SANDBOX/lpadmin.log" | tr -d ' ')"
assert_eq "raw queue exists: record removed" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"

# 3. URI belongs to an existing SpliX queue
reset
record Oficina "$URI" Oficina "" false retry-job no
add_queue Mi_impresora ml2160; ipp_fixture Mi_impresora "$URI"
sq_restore_all "$DIR"
assert_eq "uri owned: no lpadmin" 0 "$(wc -l < "$SANDBOX/lpadmin.log" | tr -d ' ')"
assert_eq "uri owned: record removed" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"
assert_contains "uri owned: log names the queue" "$(cat "$SAYLOG")" "saved queue Oficina not restored: that printer already has queue Mi_impresora"

# 4. lpadmin fails for one record
reset
record Samsung_ML-2160 "$URI" X "" false retry-job yes
record Oficina "$URI" Oficina "" false retry-job no
export STUB_LPADMIN_FAIL=Oficina
sq_restore_all "$DIR"
assert_status "failed: .conf kept" 0 test -f "$DIR/Oficina.conf"
assert_status "failed: .ppd kept" 0 test -f "$DIR/Oficina.ppd"
assert_status "failed: other restored" 0 test -f "$SPLIX_CUPS_PPD_DIR/Samsung_ML-2160.ppd"
assert_status "failed: other record removed" 1 test -e "$DIR/Samsung_ML-2160.conf"
assert_contains "failed: log" "$(cat "$SAYLOG")" "restoring queue Oficina failed; its saved settings are kept"
unset STUB_LPADMIN_FAIL

# 5. second run after the restored queue is gone: record already consumed
reset
record Oficina "$URI" Oficina "" false retry-job no
sq_restore_all "$DIR"
rm -f "$SPLIX_CUPS_PPD_DIR/Oficina.ppd" "$SANDBOX/ipp/Oficina"
: > "$SANDBOX/lpadmin.log"
sq_restore_all "$DIR"
assert_eq "second run: no lpadmin" 0 "$(wc -l < "$SANDBOX/lpadmin.log" | tr -d ' ')"

# 6. odd names and hostile values
reset
record "bad name" "$URI" X "" false retry-job no
record Evil "$URI" '$(touch "$SANDBOX/pwned")' '`touch "$SANDBOX/pwned"`' false retry-job no
sq_restore_all "$DIR"
assert_eq "hostile: only Evil restored" "p:Evil" "$(grep '^p:' "$SANDBOX/lpadmin.log")"
assert_contains "hostile: text kept as-is" "$(args_of Evil)" '$(touch "$SANDBOX/pwned")'
assert_status "hostile: nothing executed" 1 test -e "$SANDBOX/pwned"
assert_status "invalid name record left alone" 0 test -f "$DIR/bad name.conf"

# 7. values ipptool escapes (\ " [) and an IPv6 address: save, restore, save again, unchanged
reset
F_URI='socket://[fe80::1%25en0]:9100'
F_INFO='Lab'"'"'s "big" printer \ [A4], x'
F_LOC='C:\Shared\ [2] "x"'
add_queue Fancy ml2160
printf '        device-uri (uri) = %s\n        printer-info (textWithoutLanguage) = %s\n        printer-location (textWithoutLanguage) = %s\n        printer-is-shared (boolean) = true\n        printer-error-policy (nameWithoutLanguage) = stop-printer\n' \
  "$F_URI" "$F_INFO" "$F_LOC" > "$SANDBOX/ipp/Fancy"
assert_eq "escaped: the stub answers like ipptool" 'socket://\[fe80::1%25en0]:9100' \
  "$("$SPLIX_IPPTOOL" -t -v "ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd/printers/Fancy" x.test | sed -n 's/^ *device-uri (uri) = //p')"
assert_status "escaped: first save" 0 sq_save_all "$DIR"
first="$(cat "$DIR/Fancy.conf")"
rm -f "$SPLIX_CUPS_PPD_DIR/Fancy.ppd" "$SANDBOX/ipp/Fancy"
sq_restore_all "$DIR"
a="$(args_of Fancy)"
assert_eq "escaped: -v gets the address exactly" 1 "$(printf '%s\n' "$a" | grep -c -x -F -- "$F_URI")"
assert_eq "escaped: -D gets the description exactly" 1 "$(printf '%s\n' "$a" | grep -c -x -F -- "$F_INFO")"
assert_eq "escaped: -L gets the location exactly" 1 "$(printf '%s\n' "$a" | grep -c -x -F -- "$F_LOC")"
assert_eq "escaped: no backslash added anywhere" 0 "$(printf '%s\n' "$a" | grep -c -F -e '\\' -e '\"' -e '\[')"
assert_eq "escaped: sq_uri_owner finds the IPv6 queue" Fancy "$(sq_uri_owner "$F_URI")"
assert_status "escaped: second save" 0 sq_save_all "$DIR"
assert_eq "escaped: second record equals the first" "$first" "$(cat "$DIR/Fancy.conf")"

# 8. an error policy that is not one of CUPS's four cannot add lpadmin options
reset
record Pol "$URI" Pol "" false 'retry-job printer-is-shared=true' no
record Stop "$URI" Stop "" false stop-printer no
sq_restore_all "$DIR"
a="$(args_of Pol)"
assert_eq "hostile policy: replaced by retry-job" 1 "$(printf '%s\n' "$a" | grep -c -x -F 'printer-error-policy=retry-job')"
assert_eq "hostile policy: no extra option" 0 "$(printf '%s\n' "$a" | grep -c -F 'printer-is-shared=true')"
assert_eq "hostile policy: the queue is not shared" false "$(sq_attr Pol printer-is-shared)"
assert_eq "valid policy kept" 1 "$(args_of Stop | grep -c -x -F 'printer-error-policy=stop-printer')"
finish

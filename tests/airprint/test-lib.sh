#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared library: queue discovery, the name iPhones see, logging.
. "$(dirname "$0")/harness.sh"; new_sandbox
. "$TOP/macos/airprint/splix-airprint-lib.sh"
add_queue Samsung_ML-2160 ml2160 A4; add_queue Office.Laser ml3471nd A4; add_foreign_queue HP_Foreign

assert_eq "queues sorted, foreign excluded" "Office.Laser
Samsung_ML-2160" "$(splix_queues)"
assert_status "valid queue" 0 splix_is_queue Samsung_ML-2160
for bad in HP_Foreign nope "" "../x" "-rf" ".hidden" "a/b"; do
  assert_status "rejects '$bad'" 1 splix_is_queue "$bad"
done

assert_eq "name from model" "Samsung ML-2160 AirPrint @ Office Mac" "$(splix_bridge_name Samsung_ML-2160)"
set_description Samsung_ML-2160 "Despacho"
assert_eq "name from description" "Despacho AirPrint @ Office Mac" "$(splix_bridge_name Samsung_ML-2160)"
set_description Samsung_ML-2160 "Ana's printer"
assert_eq "an apostrophe in the description survives" "Ana's printer AirPrint @ Office Mac" "$(splix_bridge_name Samsung_ML-2160)"
set_description Samsung_ML-2160 "-v --help"
case "$(splix_bridge_name Samsung_ML-2160)" in -*) fail "a name never starts with a dash (ippeveprinter would read it as an option)" "$(splix_bridge_name Samsung_ML-2160)";; *) ok;; esac
set_description Samsung_ML-2160 "Samsung_ML-2160"

# Bonjour allows 63 bytes. The Mac's name is cut to fit, and the cut must never leave half a
# character: try it with the accented part shifted byte by byte so some cut lands inside one.
for pad in "" x xx xxx xxxx; do
  SPLIX_COMPUTER_NAME="${pad}MacBook Pro de José Ángel Fernández-Castañeda Rodríguez (oficina)"
  long="$(splix_bridge_name Samsung_ML-2160)"
  assert_status "long name '$pad': <= 63 bytes" 0 test "$(printf %s "$long" | wc -c)" -le 63
  assert_status "long name '$pad': valid UTF-8" 0 sh -c 'printf %s "$1" | iconv -f UTF-8 -t UTF-8 >/dev/null' _ "$long"
  assert_contains "long name '$pad': keeps the printer and the start of the Mac's name" "$long" "Samsung ML-2160 AirPrint @ ${pad}MacBook Pro de Jos"
  assert_status "long name '$pad': uses the room it has" 0 test "$(printf %s "$long" | wc -c)" -ge 60
done
SPLIX_COMPUTER_NAME="Office Mac"
set_description Samsung_ML-2160 "Laser del despacho (AirPrint)"
assert_eq "a description that already says AirPrint is not given it twice" "Laser del despacho (AirPrint) @ Office Mac" "$(splix_bridge_name Samsung_ML-2160)"
set_description Samsung_ML-2160 "Samsung_ML-2160"

mark_set_up
splix_log "hello"; assert_contains "log line" "$(cat "$LOG_FILE")" " hello"
head -c 300000 /dev/zero | tr '\0' 'x' >> "$LOG_FILE"; splix_log "after"
assert_status "rotated" 0 test -f "$LOG_FILE.1"
assert_status "new log is small" 0 test "$(wc -c < "$LOG_FILE")" -lt 1000

# --- the state folders, as "register" prepares them as root -----------------------------------
# Run here with this account as every owner. What matters: fixed folders made one by one, with
# their modes, and nothing followed or changed inside the ones the service account owns.
me="$(id -un):$(id -gn)"; S="$SANDBOX/fresh/AirPrint"
SPLIX_AIRPRINT_STATE="$S"; . "$TOP/macos/airprint/splix-airprint-lib.sh"
assert_status "prepare: succeeds" 0 splix_prepare_state "$me" "$me" "$me"
assert_eq "prepare: state root 755" 755 "$(mode_of "$S")"
assert_eq "prepare: enabled 775" 775 "$(mode_of "$S/enabled")"
assert_eq "prepare: service 755" 755 "$(mode_of "$S/service")"
assert_eq "prepare: home 700 (TLS keychain)" 700 "$(mode_of "$S/service/home")"
assert_eq "prepare: spool 700 (documents in transit)" 700 "$(mode_of "$S/service/spool")"
for d in ppd run log ports; do assert_eq "prepare: $d 755" 755 "$(mode_of "$S/service/$d")"; done
: > "$S/service/ppd/keep"; chmod 600 "$S/service/ppd/keep"
mkdir "$SANDBOX/elsewhere"; chmod 755 "$SANDBOX/elsewhere"
rmdir "$S/service/home"; ln -s "$SANDBOX/elsewhere" "$S/service/home"
rmdir "$S/service/spool"; : > "$S/service/spool"
assert_status "prepare again: succeeds" 0 splix_prepare_state "$me" "$me" "$me"
assert_status "prepare again: a planted symlink is replaced by a folder" 1 test -L "$S/service/home"
assert_eq "prepare again: home is 700 again" 700 "$(mode_of "$S/service/home")"
assert_eq "prepare again: the symlink's target was not touched" 755 "$(mode_of "$SANDBOX/elsewhere")"
assert_status "prepare again: a planted file is replaced by a folder" 0 test -d "$S/service/spool"
assert_eq "prepare again: files inside are left alone" 600 "$(mode_of "$S/service/ppd/keep")"
finish

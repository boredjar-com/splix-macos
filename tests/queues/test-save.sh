#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Saving the SpliX print queues (macos/splix-queues.sh) and the uninstaller's --keep-settings.
. "$(dirname "$0")/../airprint/harness.sh"; new_sandbox
line_of() { grep -n -F -- "$2" "$1" | head -1 | cut -d: -f1; }
before() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]; }

. "$(dirname "$0")/ipp-stub.sh"

[ -f "$TOP/macos/splix-queues.sh" ] || { fail "macos/splix-queues.sh exists"; finish; }
. "$TOP/macos/splix-queues.sh"

# launchd starts cupsd from its domain socket; TCP 631 is open only while cupsd runs, and it
# exits when idle. Every request goes through the socket (the stub answers nowhere else).
assert_eq "the library never asks ipp://localhost" 0 "$(grep -c 'ipp://localhost' "$TOP/macos/splix-queues.sh")"
assert_eq "the library asks cupsd's domain socket" 1 "$(grep -c "^SQ_CUPS_URI='ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd'\$" "$TOP/macos/splix-queues.sh")"

cat > "$SANDBOX/ipp/Samsung_ML-2160" <<'IPP'
        device-uri (uri) = ipp://printer.local/ipp/print
        printer-info (textWithoutLanguage) = Ana's office printer
        printer-location (textWithoutLanguage) = Planta 1 · Sala
        printer-is-shared (boolean) = true
        printer-error-policy (nameWithoutLanguage) = retry-job
IPP
cat > "$SANDBOX/ipp/Oficina.2" <<'IPP'
        device-uri (uri) = usb://Samsung/ML-2160?serial=X
        printer-info (textWithoutLanguage) = Oficina
        printer-location (textWithoutLanguage) = 
        printer-is-shared (boolean) = false
        printer-error-policy (nameWithoutLanguage) = abort-job
IPP
printf '%s' "Samsung_ML-2160" > "$SANDBOX/ipp-default"
add_queue Samsung_ML-2160 ml2160
add_queue Oficina.2 ml2160 Letter
add_foreign_queue Other

assert_eq "sq_list: only the SpliX queues" "Oficina.2
Samsung_ML-2160" "$(sq_list | sort)"
assert_eq "sq_attr: info" "Ana's office printer" "$(sq_attr Samsung_ML-2160 printer-info)"
assert_eq "sq_attr: empty value" "" "$(sq_attr Oficina.2 printer-location)"
assert_eq "sq_attr: absent queue" "" "$(sq_attr Nope printer-info)"
assert_status "sq_is_server_default: yes" 0 sq_is_server_default Samsung_ML-2160
assert_status "sq_is_server_default: no" 1 sq_is_server_default Oficina.2

assert_status "sq_save_all succeeds" 0 sq_save_all "$SANDBOX/saved"
assert_eq "Samsung_ML-2160.conf" "uri=ipp://printer.local/ipp/print
info=Ana's office printer
location=Planta 1 · Sala
shared=true
error_policy=retry-job
server_default=yes" "$(cat "$SANDBOX/saved/Samsung_ML-2160.conf")"
assert_eq "Oficina.2.conf" "uri=usb://Samsung/ML-2160?serial=X
info=Oficina
location=
shared=false
error_policy=abort-job
server_default=no" "$(cat "$SANDBOX/saved/Oficina.2.conf")"
for q in Samsung_ML-2160 Oficina.2; do
  assert_status "$q.ppd is a byte copy" 0 cmp -s "$SPLIX_CUPS_PPD_DIR/$q.ppd" "$SANDBOX/saved/$q.ppd"
done
assert_status "nothing saved for a foreign queue" 1 test -e "$SANDBOX/saved/Other.conf" -o -e "$SANDBOX/saved/Other.ppd"
assert_eq "the folder is mode 755" 755 "$(mode_of "$SANDBOX/saved")"

# The .conf is private from its first byte, whatever the caller's umask; the .ppd is 644.
# The real _sq_pick is wrapped to note the mode of the .conf being written while it is open.
eval "$(declare -f _sq_pick | sed '1s/^_sq_pick /_sq_pick_real /')"
_sq_pick() {
  local f
  for f in "$SANDBOX/modes-dir"/.*.conf; do [ -f "$f" ] && mode_of "$f" >> "$SANDBOX/conf-modes"; done
  _sq_pick_real "$@"
}
( umask 022; sq_save_all "$SANDBOX/modes-dir" )
. "$TOP/macos/splix-queues.sh"     # the real _sq_pick again
assert_status "the .conf was seen while being written" 0 test -s "$SANDBOX/conf-modes"
assert_eq "the .conf is never readable by others, even while written" "600" "$(sort -u "$SANDBOX/conf-modes" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
rm -rf "$SANDBOX/modes-dir"
( umask 077; sq_save_all "$SANDBOX/modes-dir" )
for q in Samsung_ML-2160 Oficina.2; do
  assert_eq "$q.conf is mode 600" 600 "$(mode_of "$SANDBOX/modes-dir/$q.conf")"
  assert_eq "$q.ppd is mode 644, even under umask 077" 644 "$(mode_of "$SANDBOX/modes-dir/$q.ppd")"
done
rm -rf "$SANDBOX/modes-dir" "$SANDBOX/conf-modes"

# ipptool -v escapes \, " and [ in values; the record holds the values themselves.
add_queue Fancy ml2160
cat > "$SANDBOX/ipp/Fancy" <<'IPP'
        device-uri (uri) = socket://[fe80::1%25en0]:9100
        printer-info (textWithoutLanguage) = Lab's "big" printer \ [A4], x
        printer-location (textWithoutLanguage) = C:\Shared\ [2] "x"
        printer-is-shared (boolean) = false
        printer-error-policy (nameWithoutLanguage) = stop-printer
IPP
assert_contains "the stub escapes like ipptool: info" "$("$SPLIX_IPPTOOL" -t -v "ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd/printers/Fancy" x.test)" \
  'printer-info (textWithoutLanguage) = Lab'"'"'s \"big\" printer \\ \[A4], x'
assert_contains "the stub escapes like ipptool: IPv6 uri" "$("$SPLIX_IPPTOOL" -t -v "ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd/printers/Fancy" x.test)" \
  'device-uri (uri) = socket://\[fe80::1%25en0]:9100'
assert_eq "sq_attr unescapes: info" 'Lab'"'"'s "big" printer \ [A4], x' "$(sq_attr Fancy printer-info)"
assert_eq "sq_attr unescapes: IPv6 uri" 'socket://[fe80::1%25en0]:9100' "$(sq_attr Fancy device-uri)"
assert_status "escaped values: sq_save_all succeeds" 0 sq_save_all "$SANDBOX/fancy"
assert_eq "escaped values: saved as they are" 'uri=socket://[fe80::1%25en0]:9100
info=Lab'"'"'s "big" printer \ [A4], x
location=C:\Shared\ [2] "x"
shared=false
error_policy=stop-printer
server_default=no' "$(cat "$SANDBOX/fancy/Fancy.conf")"
rm -rf "$SANDBOX/fancy" "$SPLIX_CUPS_PPD_DIR/Fancy.ppd" "$SANDBOX/ipp/Fancy"

# A failing ipptool, or no device-uri, must fail the save and keep the earlier good record.
good="$(cat "$SANDBOX/saved/Oficina.2.conf")"; goodppd="$(cat "$SANDBOX/saved/Oficina.2.ppd")"
mv "$SANDBOX/ipp/Oficina.2" "$SANDBOX/ipp-Oficina.2.keep"
assert_status "ipptool failing: sq_save_all fails" 1 sq_save_all "$SANDBOX/saved"
assert_eq "ipptool failing: earlier .conf unchanged" "$good" "$(cat "$SANDBOX/saved/Oficina.2.conf")"
assert_eq "ipptool failing: earlier .ppd unchanged" "$goodppd" "$(cat "$SANDBOX/saved/Oficina.2.ppd")"
grep -v 'device-uri' "$SANDBOX/ipp-Oficina.2.keep" > "$SANDBOX/ipp/Oficina.2"
assert_status "no device-uri: sq_save_all fails" 1 sq_save_all "$SANDBOX/saved"
assert_eq "no device-uri: earlier .conf unchanged" "$good" "$(cat "$SANDBOX/saved/Oficina.2.conf")"
assert_eq "no leftover temp files" 0 "$(ls -A "$SANDBOX/saved" | grep -c '^\.')"
mv "$SANDBOX/ipp-Oficina.2.keep" "$SANDBOX/ipp/Oficina.2"

# A queue name that is not a plain name is never used as a path.
add_queue 'bad name' ml2160
add_queue '..evil;x' ml2160
assert_eq "sq_list ignores odd names" "Oficina.2
Samsung_ML-2160" "$(sq_list | sort)"
rm -f "$SPLIX_CUPS_PPD_DIR/bad name.ppd" "$SPLIX_CUPS_PPD_DIR/..evil;x.ppd"

rm -f "$SPLIX_CUPS_PPD_DIR"/Samsung_ML-2160.ppd "$SPLIX_CUPS_PPD_DIR"/Oficina.2.ppd
assert_status "no SpliX queues: sq_save_all succeeds" 0 sq_save_all "$SANDBOX/empty"
assert_eq "no SpliX queues: no .conf" 0 "$(ls "$SANDBOX/empty" | grep -c '\.conf$')"

un="$TOP/macos/uninstall.sh"
assert_status "uninstall.sh parses" 0 bash -n "$un"
assert_status "uninstall: --keep-settings is documented in the script" 0 grep -qF -- '--keep-settings' "$un"
assert_status "uninstall: saves before the first lpadmin -x" 0 before "$(line_of "$un" 'sq_save_all "$SPLIX_QUEUES_DIR"')" "$(line_of "$un" 'lpadmin -x')"
assert_status "uninstall: --keep-settings keeps the settings folder" 0 grep -qF '[ "$keep" -eq 1 ] || rm -rf "/Library/Application Support/SpliX"' "$un"
# --keep-settings removes only the queues sq_save_all could save (it skips names that fail
# sq_valid_name); without the option every SpliX queue goes. The script is never run here.
guard="$(line_of "$un" 'if [ "$keep" -eq 1 ] && ! sq_valid_name "$q"; then')"
assert_eq "uninstall: one keep-mode name guard" 1 "$(grep -cF 'if [ "$keep" -eq 1 ] && ! sq_valid_name "$q"; then' "$un")"
assert_status "uninstall: the guard is inside the queue loop" 0 before "$(line_of "$un" 'for ppd in /etc/cups/ppd/*.ppd')" "$guard"
assert_status "uninstall: the guard comes before lpadmin -x" 0 before "$guard" "$(line_of "$un" 'lpadmin -x "$q"')"
assert_contains "uninstall: the guard says the queue was kept" "$(sed -n "$((guard+1))p" "$un")" 'echo "kept print queue $q:'
assert_eq "uninstall: and skips it" "continue" "$(sed -n "$((guard+2))p" "$un" | tr -d ' ')"
assert_status "uninstall: --bogus exits 2" 2 "$un" --bogus
assert_status "uninstall: two arguments exit 2" 2 "$un" --keep-settings --keep-settings
finish

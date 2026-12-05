#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Saving the SpliX print queues (macos/splix-queues.sh) and the uninstaller's --keep-settings.
. "$(dirname "$0")/../airprint/harness.sh"; new_sandbox
line_of() { grep -n -F -- "$2" "$1" | head -1 | cut -d: -f1; }
before() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]; }

# Stand-in for ipptool: answers from $SANDBOX/ipp/<queue> (attribute lines in ipptool's -v
# format) and $SANDBOX/ipp-default (the default printer's name). Last two arguments: URI, file.
mkdir -p "$SANDBOX/ipp"
cat > "$SANDBOX/stubs/ipptool" <<STUB
#!/bin/sh
for a in "\$@"; do prev="\$uri"; uri="\$a"; done
uri="\$prev"
printf '    some noise line\n'
case "\$uri" in
  */printers/*)
    f="$SANDBOX/ipp/\${uri##*/}"
    [ -f "\$f" ] || exit 1
    cat "\$f";;
  *)
    [ -f "$SANDBOX/ipp-default" ] || { echo "status-code = client-error-not-found (No default printer.)"; exit 0; }
    printf '        printer-name (nameWithoutLanguage) = %s\n' "\$(cat "$SANDBOX/ipp-default")";;
esac
STUB
chmod +x "$SANDBOX/stubs/ipptool"
export SPLIX_IPPTOOL="$SANDBOX/stubs/ipptool"
export SPLIX_QUEUES_DIR="$SANDBOX/queues"

[ -f "$TOP/macos/splix-queues.sh" ] || { fail "macos/splix-queues.sh exists"; finish; }
. "$TOP/macos/splix-queues.sh"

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
assert_status "uninstall: --bogus exits 2" 2 "$un" --bogus
assert_status "uninstall: two arguments exit 2" 2 "$un" --keep-settings --keep-settings
finish

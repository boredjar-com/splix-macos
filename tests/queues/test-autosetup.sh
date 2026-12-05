#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# macos/splix-autosetup.sh in a sandbox: the restore pass, vendor repair, and no second queue for
# a printer that already has one. Every tool and path is overridden or stubbed; nothing real is touched.
. "$(dirname "$0")/../airprint/harness.sh"; new_sandbox
. "$(dirname "$0")/ipp-stub.sh"
lpadmin_stub
AS="$TOP/macos/splix-autosetup.sh"
[ -f "$TOP/macos/splix-queues.sh" ] || { fail "macos/splix-queues.sh exists"; finish; }

URI="dnssd://Samsung%20ML-2160%20Series._riousbprint._tcp.local./"
PPDS="$SANDBOX/ppds"; mkdir -p "$PPDS"
for f in "$TOP"/build/ppds/*.ppd.gz; do cp "$f" "$PPDS/SpliX-$(basename "$f")"; done
export SPLIX_PPD_DIR="$PPDS"
export SPLIX_AUTOSETUP_LOG="$SANDBOX/autosetup.log"
export SPLIX_LPINFO="$SANDBOX/stubs/lpinfo"
cat > "$SPLIX_LPINFO" <<STUB
#!/bin/sh
printf 'Device: uri = %s\n        class = network\n        info = Samsung ML-2160 Series\n        device-id = MFG:Samsung;CMD:SPL;MDL:ML-2160 Series;CLS:PRINTER;\n' '$URI'
STUB
printf '#!/bin/sh\necho "lpstat stub: no system default destination"\n' > "$SANDBOX/stubs/lpstat"
printf '#!/bin/sh\n[ "$1" = "-u" ] && shift 2\nexec "$@"\n' > "$SANDBOX/stubs/sudo"
printf '#!/bin/sh\necho en_US\n' > "$SANDBOX/stubs/defaults"
chmod +x "$SPLIX_LPINFO" "$SANDBOX/stubs/lpstat" "$SANDBOX/stubs/sudo" "$SANDBOX/stubs/defaults"
export PATH="$SANDBOX/stubs:$PATH"
LIVELOG=/Library/Printers/SpliX/autosetup.log
live_before="$(stat -f '%m %z' "$LIVELOG" 2>/dev/null || echo none)"

DIR="$SANDBOX/queues"
reset() { rm -rf "$DIR"; mkdir -p "$DIR"; rm -f "$SPLIX_CUPS_PPD_DIR"/*.ppd "$SANDBOX/ipp"/* "$SPLIX_AUTOSETUP_LOG"; rm -rf "$SANDBOX/lpadmin"; mkdir "$SANDBOX/lpadmin"; : > "$SANDBOX/lpadmin.log"; }
queues() { ls "$SPLIX_CUPS_PPD_DIR" | sed 's/\.ppd$//' | sort | tr '\n' ' '; }
run() { bash "$AS" > "$SANDBOX/out" 2>&1; }

# existing SpliX queue under another name, same URI
reset
add_queue Oficina ml2160; ipp_fixture Oficina "$URI"
run
assert_eq "other name: no new queue" "Oficina " "$(queues)"
assert_contains "other name: log" "$(cat "$SANDBOX/out")" "already has queue Oficina"
assert_eq "other name: no lpadmin" 0 "$(wc -l < "$SANDBOX/lpadmin.log" | tr -d ' ')"
assert_contains "other name: written to the sandbox log" "$(cat "$SPLIX_AUTOSETUP_LOG")" "already has queue Oficina"

# existing SpliX queue with the derived name: refreshed
reset
add_queue Samsung_ML-2160 ml2160; ipp_fixture Samsung_ML-2160 "$URI"
run
assert_eq "same name: refreshed" 1 "$(lpadmin_count p:Samsung_ML-2160)"
a="$(cat "$SANDBOX/lpadmin/1.args")"
assert_contains "same name: -P" "$a" "ml2160.ppd.gz"
assert_contains "same name: PageSize" "$a" "PageSize="

# vendor-driver queue under another name, same URI
reset
cat > "$SPLIX_CUPS_PPD_DIR/Oficina.ppd" <<'PPD'
*PPD-Adobe: "4.3"
*ModelName: "Samsung ML-2160"
*cupsFilter: "application/vnd.cups-raster 0 /Library/Printers/Samsung/UPD/Filters/rastertosec"
PPD
ipp_fixture Oficina "$URI"
run
assert_eq "vendor: one queue" "Oficina " "$(queues)"
assert_status "vendor: switched to SpliX" 0 grep -q 'Printers/SpliX/rastertoqpdl' "$SPLIX_CUPS_PPD_DIR/Oficina.ppd"
assert_eq "vendor: only Oficina touched" "p:Oficina" "$(cat "$SANDBOX/lpadmin.log")"

# saved record, nothing installed
reset
printf 'uri=%s\ninfo=Oficina\nlocation=\nshared=false\nerror_policy=retry-job\nserver_default=no\n' "$URI" > "$DIR/Samsung_ML-2160.conf"
gunzip -c "$TOP/build/ppds/ml2160.ppd.gz" > "$DIR/Samsung_ML-2160.ppd"
run
assert_eq "restore: exactly one queue" "Samsung_ML-2160 " "$(queues)"
assert_eq "restore: created once, then refreshed" 2 "$(lpadmin_count p:Samsung_ML-2160)"
assert_contains "restore: first call has -v" "$(cat "$SANDBOX/lpadmin/1.args")" "$URI"
assert_contains "restore: second call refreshes" "$(cat "$SANDBOX/lpadmin/2.args")" "ml2160.ppd.gz"
assert_eq "restore: record consumed" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"

# saved record under a custom name at the detected printer's address, nothing installed:
# restored, and detection then finds it by its address instead of adding Samsung_ML-2160
reset
printf 'uri=%s\ninfo=Oficina\nlocation=\nshared=false\nerror_policy=retry-job\nserver_default=no\n' "$URI" > "$DIR/Oficina.conf"
gunzip -c "$TOP/build/ppds/ml2160.ppd.gz" > "$DIR/Oficina.ppd"
run
assert_eq "custom name: exactly one queue" "Oficina " "$(queues)"
assert_eq "custom name: restored once" 1 "$(lpadmin_count p:Oficina)"
assert_eq "custom name: no Samsung_ML-2160 added" 0 "$(lpadmin_count p:Samsung_ML-2160)"
assert_contains "custom name: log says restored" "$(cat "$SANDBOX/out")" "restored queue Oficina -> $URI"
assert_contains "custom name: log says the printer has it" "$(cat "$SANDBOX/out")" "already has queue Oficina"
assert_eq "custom name: record consumed" 0 "$(ls -A "$DIR" | wc -l | tr -d ' ')"

# nothing at all
reset
run
assert_eq "fresh: queue added" "Samsung_ML-2160 " "$(queues)"
assert_contains "fresh: -v and -E" "$(cat "$SANDBOX/lpadmin/1.args")" "$URI"
assert_contains "fresh: log" "$(cat "$SANDBOX/out")" "adding queue Samsung_ML-2160"

assert_eq "the real autosetup.log is untouched" "$live_before" "$(stat -f '%m %z' "$LIVELOG" 2>/dev/null || echo none)"
finish

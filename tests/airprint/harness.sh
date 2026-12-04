#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared helpers for the AirPrint bridge tests: assertions, a throwaway sandbox that stands in
# for /Library, /etc/cups and the system tools, and fixtures. Sourced by tests/airprint/test-*.sh.
set -u
TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T_NAME="$(basename "$0")"
T_PASS=0; T_FAIL=0

ok()   { T_PASS=$((T_PASS+1)); }
fail() { T_FAIL=$((T_FAIL+1)); echo "FAIL $T_NAME: $1"; if [ -n "${2:-}" ]; then printf '%s\n' "$2" | sed 's/^/     /'; fi; }

assert_eq() { if [ "$2" = "$3" ]; then ok; else fail "$1" "expected: $2
actual:   $3"; fi; }
assert_contains() { case "$2" in *"$3"*) ok;; *) fail "$1" "missing: $3
in: $2";; esac; }
assert_not_contains() { case "$2" in *"$3"*) fail "$1" "unexpected: $3
in: $2";; *) ok;; esac; }
# assert_status LABEL CODE CMD...   runs CMD in this shell and compares its exit status
assert_status() {
  local label="$1" want="$2" got; shift 2
  "$@" >/dev/null 2>&1; got=$?
  if [ "$got" -eq "$want" ]; then ok; else fail "$label" "exit $got, expected $want: $*"; fi
}
# wait_for SECONDS CMD...   polls every 0.2 s until CMD succeeds; fails after SECONDS
wait_for() {
  local tries=$(( $1 * 5 )); shift
  while [ "$tries" -gt 0 ]; do
    "$@" >/dev/null 2>&1 && return 0
    sleep 0.2; tries=$((tries-1))
  done
  "$@" >/dev/null 2>&1
}
finish() { echo "$T_NAME: $T_PASS passed, $T_FAIL failed"; [ "$T_FAIL" -eq 0 ] || exit 1; exit 0; }

# --- sandbox -----------------------------------------------------------------------------
# The path contains a space on purpose: the real state folder lives under "Application Support".
new_sandbox() {
  SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/splix airprint test.XXXXXX")"
  SANDBOX="$(cd "$SANDBOX" && pwd -P)"
  trap sandbox_cleanup EXIT
  mkdir -p "$SANDBOX/cups-ppd" "$SANDBOX/launchd" "$SANDBOX/stubs" "$SANDBOX/lp-calls" "$SANDBOX/info"
  export SANDBOX
  export SPLIX_AIRPRINT_STATE="$SANDBOX/state"
  export SPLIX_CUPS_PPD_DIR="$SANDBOX/cups-ppd"
  export SPLIX_LAUNCHD_DIR="$SANDBOX/launchd"
  export SPLIX_LP="$SANDBOX/stubs/lp"
  export SPLIX_LPOPTIONS="$SANDBOX/stubs/lpoptions"
  export SPLIX_LAUNCHCTL="$SANDBOX/stubs/launchctl"
  export SPLIX_COMPUTER_NAME="Office Mac"
  export SPLIX_AIRPRINT_DNSSD=off          # tests never advertise on the network
  export SPLIX_AIRPRINT_BASE_PORT=18631
  unset STUB_LP_EXIT

  cat > "$SPLIX_LP" <<STUB
#!/bin/sh
# Stand-in for lp: records the call instead of printing.
dir="$SANDBOX/lp-calls"
n=\$(( \$(ls "\$dir" | grep -c '\\.args\$') + 1 ))
for a in "\$@"; do printf '%s\\n' "\$a"; done > "\$dir/\$n.args"
for last in "\$@"; do :; done
[ -f "\${last:-}" ] && cp "\$last" "\$dir/\$n.doc"
if [ "\${STUB_LP_EXIT:-0}" -ne 0 ]; then echo "lp: Error - stub failure." >&2; exit "\$STUB_LP_EXIT"; fi
echo "request id is Q-\$n (1 file(s))"
STUB
  cat > "$SPLIX_LPOPTIONS" <<STUB
#!/bin/sh
# Stand-in for lpoptions -p QUEUE: one line in the real tool's format, with the queue's
# description. Like the real one, a value is wrapped in single quotes when it has a space,
# and a quote inside it is not escaped.
q=""; while [ \$# -gt 0 ]; do case "\$1" in -p) q="\${2:-}"; shift;; esac; shift; done
f="$SANDBOX/info/\$q"
info="\$q"; [ -f "\$f" ] && info="\$(cat "\$f")"
case "\$info" in *" "*) info="'\$info'";; esac
printf "copies=1 finishings=3 printer-commands=none printer-info=%s printer-is-accepting-jobs=true printer-is-shared=false printer-make-and-model='Some Model (SpliX)' printer-state=3\\n" "\$info"
STUB
  cat > "$SPLIX_LAUNCHCTL" <<STUB
#!/bin/sh
printf '%s\\n' "\$*" >> "$SANDBOX/launchctl-calls"
STUB
  chmod +x "$SPLIX_LP" "$SPLIX_LPOPTIONS" "$SPLIX_LAUNCHCTL"
}
sandbox_cleanup() {
  if [ "$(type -t test_cleanup)" = function ]; then test_cleanup; fi
  case "${SANDBOX:-}" in *"splix airprint test."*) rm -rf "$SANDBOX";; esac
}

# --- fixtures ----------------------------------------------------------------------------
# add_queue NAME MODEL [PAGESIZE]   a SpliX queue, from the generated PPD build/ppds/MODEL.ppd.gz
add_queue() {
  local dst="$SPLIX_CUPS_PPD_DIR/$1.ppd"
  gunzip -c "$TOP/build/ppds/$2.ppd.gz" > "$dst" || { echo "fixture: no PPD for model $2"; exit 1; }
  if [ -n "${3:-}" ]; then
    sed -i '' -E "s/^\*Default(PageSize|PageRegion|ImageableArea|PaperDimension):.*/*Default\1: $3/" "$dst"
  fi
}
# add_foreign_queue NAME   a queue that does not use the SpliX filter
add_foreign_queue() {
  cat > "$SPLIX_CUPS_PPD_DIR/$1.ppd" <<'PPD'
*PPD-Adobe: "4.3"
*ModelName: "Foreign Laser"
*cupsFilter: "application/vnd.cups-raster 0 /Library/Printers/Other/rastertoother"
PPD
}
set_description() { printf '%s' "$2" > "$SANDBOX/info/$1"; }
# mark_set_up   the state a Mac has after the first "on": folders plus the registered plist
mark_set_up() {
  mkdir -p "$SPLIX_AIRPRINT_STATE/enabled" "$SPLIX_AIRPRINT_STATE/service/home" \
           "$SPLIX_AIRPRINT_STATE/service/spool" "$SPLIX_AIRPRINT_STATE/service/ppd" \
           "$SPLIX_AIRPRINT_STATE/service/run" "$SPLIX_AIRPRINT_STATE/service/log" \
           "$SPLIX_AIRPRINT_STATE/service/ports"
  : > "$SPLIX_LAUNCHD_DIR/com.boredjar.splix-macos.airprint.plist"
}
lp_calls() { ls "$SANDBOX/lp-calls" | grep -c '\.args$'; }
# evil_path   a folder of impostors for the tools the scripts call by name; each one leaves
# $SANDBOX/pwned-path if it is ever run. Put it first in PATH to see that nobody runs them.
evil_path() {
  local t
  mkdir -p "$SANDBOX/evil"
  for t in grep sed awk head wc tr iconv basename dirname sort ls date mv rm mkdir id ps cat find install chown chmod; do
    printf '#!/bin/sh\n: > "%s/pwned-path"\nexit 1\n' "$SANDBOX" > "$SANDBOX/evil/$t"; chmod +x "$SANDBOX/evil/$t"
  done
  printf '%s\n' "$SANDBOX/evil"
}
mode_of() { stat -f %Lp "$1" 2>/dev/null; }
lp_args()  { cat "$SANDBOX/lp-calls/$1.args"; }

#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The splix-airprint command: status, on, off, and its refusals. "status --plain" is the
# contract the app relies on, so its exact text is asserted.
. "$(dirname "$0")/harness.sh"; new_sandbox
. "$TOP/macos/airprint/splix-airprint-lib.sh"
add_queue Samsung_ML-2160 ml2160 A4; add_queue Office.Laser ml3471nd A4; add_foreign_queue HP_Foreign
cmd="$TOP/macos/airprint/splix-airprint"; TAB="$(printf '\t')"
sleeper=""; test_cleanup() { [ -z "$sleeper" ] || kill "$sleeper" 2>/dev/null; }
plain_row() { "$cmd" status --plain | grep "^$1$TAB"; }

# --- --version ------------------------------------------------------------------------------
assert_eq "--version from a checkout: the development line" "SpliX for macOS, development copy (no VERSION file)" "$("$cmd" --version)"
assert_status "--version needs no root, exits 0" 0 "$cmd" --version
mkdir "$SANDBOX/vc"
cp "$cmd" "$TOP/macos/airprint/splix-airprint-lib.sh" "$SANDBOX/vc/"
echo "SpliX for macOS 9.9.9 (SpliX 2.0.1)" > "$SANDBOX/vc/VERSION"
assert_eq "--version prints the VERSION file next to it" "SpliX for macOS 9.9.9 (SpliX 2.0.1)" "$("$SANDBOX/vc/splix-airprint" --version)"

# --- a Mac where AirPrint was never turned on ---------------------------------------------
assert_eq "plain status, nothing set up" "Office.Laser${TAB}off${TAB}no${TAB}-${TAB}Samsung ML-3471ND AirPrint @ Office Mac
Samsung_ML-2160${TAB}off${TAB}no${TAB}-${TAB}Samsung ML-2160 AirPrint @ Office Mac" "$("$cmd" status --plain)"
assert_status "human status works too" 0 "$cmd" status
assert_contains "human status lists the queue" "$("$cmd" status)" "Samsung_ML-2160"

err="$("$cmd" on 2>&1 >/dev/null)"; assert_eq "first on without root" 4 $?
assert_contains "tells how" "$err" "sudo $cmd on"
assert_status "nothing created" 1 test -e "$SPLIX_AIRPRINT_STATE/enabled"
assert_status "state root not created either" 1 test -e "$SPLIX_AIRPRINT_STATE"

out="$("$cmd" off 2>&1)"; assert_eq "off before any setup" 0 $?
assert_contains "says it is already off" "$out" "already off"
assert_status "off creates nothing" 1 test -e "$SPLIX_AIRPRINT_STATE"

err="$("$cmd" register 2>&1 >/dev/null)"; assert_eq "register without root" 4 $?
assert_contains "register tells how" "$err" "sudo $cmd on"
assert_status "register created nothing" 1 test -e "$SPLIX_AIRPRINT_STATE"
assert_status "register did not touch launchd" 1 test -e "$SANDBOX/launchctl-calls"

mkdir "$SANDBOX/only-foreign"; cp "$SPLIX_CUPS_PPD_DIR/HP_Foreign.ppd" "$SANDBOX/only-foreign/"
SPLIX_CUPS_PPD_DIR="$SANDBOX/only-foreign" "$cmd" on >/dev/null 2>&1; assert_eq "no SpliX queue at all" 2 $?

# --- after the first "on" has registered the service ---------------------------------------
mark_set_up
out="$("$cmd" on Samsung_ML-2160)"; assert_eq "on" 0 $?
assert_contains "says the name" "$out" "Samsung ML-2160 AirPrint @ Office Mac"
assert_contains "says the queue" "$out" "Samsung_ML-2160"
assert_status "marker" 0 test -f "$ENABLED_DIR/Samsung_ML-2160"
assert_status "only that one" 1 test -e "$ENABLED_DIR/Office.Laser"
assert_contains "status shows on, not running" "$("$cmd" status --plain)" "Samsung_ML-2160${TAB}on${TAB}no${TAB}-${TAB}"
assert_contains "human status says it is not running" "$("$cmd" status)" "not running"
assert_status "on again is harmless" 0 "$cmd" on Samsung_ML-2160
"$cmd" off >/dev/null

err="$("$cmd" on HP_Foreign 2>&1 >/dev/null)"; assert_eq "foreign queue" 2 $?
assert_contains "names the queue" "$err" "HP_Foreign"
"$cmd" on nope >/dev/null 2>&1; assert_eq "unknown queue" 2 $?
"$cmd" on Office.Laser nope >/dev/null 2>&1; assert_eq "one bad queue fails the call" 2 $?
assert_status "and nothing was turned on" 1 test -e "$ENABLED_DIR/Office.Laser"

"$cmd" on >/dev/null; assert_eq "on with no queue" 0 $?
assert_eq "turns every SpliX queue on" "Office.Laser
Samsung_ML-2160" "$(ls "$ENABLED_DIR")"
out="$("$cmd" off Samsung_ML-2160)"; assert_eq "off one" 0 $?
assert_eq "leaves the other" "Office.Laser" "$(ls "$ENABLED_DIR")"
"$cmd" off >/dev/null; assert_eq "off all" 0 $?
assert_eq "no markers left" "" "$(ls -A "$ENABLED_DIR")"
assert_status "off again" 0 "$cmd" off

# --- markers are untrusted: orphan and hostile names ----------------------------------------
touch "$ENABLED_DIR/Gone"
assert_eq "orphan marker row" "Gone${TAB}on-queue-missing${TAB}no${TAB}-${TAB}-" "$(plain_row Gone)"
assert_contains "human status says the queue is missing" "$("$cmd" status)" "queue missing"
# A file name cannot hold a slash, so the payloads act on the current folder: run from the sandbox.
touch "$ENABLED_DIR/; touch pwned" "$ENABLED_DIR/\$(touch pwned)" "$ENABLED_DIR/\`touch pwned\`" "$ENABLED_DIR/-n" "$ENABLED_DIR/a b"
assert_eq "hostile markers exist" 6 "$(ls "$ENABLED_DIR" | wc -l | tr -d ' ')"
assert_status "status survives hostile markers" 0 sh -c 'cd "$1" && "$2" status' _ "$SANDBOX" "$cmd"
assert_status "plain status survives hostile markers" 0 sh -c 'cd "$1" && "$2" status --plain' _ "$SANDBOX" "$cmd"
assert_status "nothing executed" 1 test -e "$SANDBOX/pwned"
assert_eq "plain rows keep five fields" "" "$("$cmd" status --plain | awk -F'\t' 'NF != 5')"
assert_status "off one orphan by name" 0 "$cmd" off Gone
assert_status "orphan marker removed" 1 test -e "$ENABLED_DIR/Gone"
"$cmd" off >/dev/null; assert_eq "off clears hostile markers too" "" "$(ls -A "$ENABLED_DIR")"

# --- "on" never writes through what sits at the marker's path ---------------------------------
echo "keep me" > "$SANDBOX/victim"; ln -s "$SANDBOX/victim" "$ENABLED_DIR/Samsung_ML-2160"
"$cmd" on Samsung_ML-2160 >/dev/null 2>&1; assert_eq "on over a planted symlink" 0 $?
assert_eq "the symlink's target is intact" "keep me" "$(cat "$SANDBOX/victim")"
assert_status "the marker is a plain file now" 1 test -L "$ENABLED_DIR/Samsung_ML-2160"
assert_status "and it exists" 0 test -f "$ENABLED_DIR/Samsung_ML-2160"
"$cmd" off >/dev/null
mkdir "$ENABLED_DIR/Samsung_ML-2160"; : > "$ENABLED_DIR/Samsung_ML-2160/x"
"$cmd" on Samsung_ML-2160 >/dev/null 2>&1; assert_eq "on over a planted folder" 0 $?
assert_status "the folder became a plain marker" 0 test -f "$ENABLED_DIR/Samsung_ML-2160"
chmod 444 "$ENABLED_DIR/Samsung_ML-2160"                 # what "sudo ... on" leaves for a later plain "on"
err="$("$cmd" on 2>&1 >/dev/null)"; assert_eq "on when a marker is not ours to write" 0 $?
assert_eq "no stray error text" "" "$err"
"$cmd" off >/dev/null

# --- stray files in the folder do not keep the service alive after the last "off NAME" -------
"$cmd" on Samsung_ML-2160 >/dev/null; : > "$ENABLED_DIR/.DS_Store"
"$cmd" off Samsung_ML-2160 >/dev/null; assert_eq "off NAME with a stray file present" 0 $?
assert_eq "nothing is left to keep the service running" "" "$(ls -A "$ENABLED_DIR")"
"$cmd" on >/dev/null; : > "$ENABLED_DIR/.DS_Store"; "$cmd" off Samsung_ML-2160 >/dev/null
assert_eq "but another printer's marker is kept" "Office.Laser" "$(ls "$ENABLED_DIR")"
"$cmd" off >/dev/null

# --- a queue whose name has shell pattern characters --------------------------------------------
add_queue 'L*ser' ml2160 A4; : > "$SANDBOX/Loser"
( cd "$SANDBOX" && "$cmd" on 'L*ser' >/dev/null 2>&1 ); assert_eq "on for a queue named L*ser" 0 $?
assert_status "its own marker, not a look-alike" 0 test -f "$ENABLED_DIR/L*ser"
assert_contains "status lists it" "$(cd "$SANDBOX" && "$cmd" status --plain)" "L*ser${TAB}on${TAB}"
( cd "$SANDBOX" && "$cmd" off 'L*ser' >/dev/null ); assert_status "off removes it" 1 test -e "$ENABLED_DIR/L*ser"
rm -f "$SPLIX_CUPS_PPD_DIR/L*ser.ppd" "$SANDBOX/Loser"

# --- the tools are the system's, whatever PATH says ----------------------------------------------
evil="$(evil_path)"
PATH="$evil:$PATH" "$cmd" status >/dev/null 2>&1; assert_eq "status with impostors first in PATH" 0 $?
PATH="$evil:$PATH" "$cmd" on Samsung_ML-2160 >/dev/null 2>&1; assert_eq "on with impostors first in PATH" 0 $?
PATH="$evil:$PATH" "$cmd" off >/dev/null 2>&1
assert_status "no impostor was run" 1 test -e "$SANDBOX/pwned-path"

# --- run files left behind are not believed --------------------------------------------------
"$cmd" on Samsung_ML-2160 >/dev/null
echo 999999 > "$RUN_DIR/Samsung_ML-2160.pid"; echo 8631 > "$RUN_DIR/Samsung_ML-2160.port"
assert_eq "dead pid: not running, no port" "Samsung_ML-2160${TAB}on${TAB}no${TAB}-${TAB}Samsung ML-2160 AirPrint @ Office Mac" "$(plain_row Samsung_ML-2160)"
sleep 30 & sleeper=$!; disown
echo "$sleeper" > "$RUN_DIR/Samsung_ML-2160.pid"
assert_eq "live pid of another program: not running" "Samsung_ML-2160${TAB}on${TAB}no${TAB}-${TAB}Samsung ML-2160 AirPrint @ Office Mac" "$(plain_row Samsung_ML-2160)"
echo "12; touch \"$SANDBOX/pwned\"" > "$RUN_DIR/Samsung_ML-2160.pid"
assert_contains "garbage pid file" "$(plain_row Samsung_ML-2160)" "${TAB}on${TAB}no${TAB}-${TAB}"
assert_status "garbage pid file executed nothing" 1 test -e "$SANDBOX/pwned"
rm -f "$RUN_DIR"/Samsung_ML-2160.*; "$cmd" off >/dev/null

# --- refusals ------------------------------------------------------------------------------
chmod 555 "$ENABLED_DIR"
err="$("$cmd" on Samsung_ML-2160 2>&1 >/dev/null)"; assert_eq "not an administrator: on" 3 $?
assert_contains "says who can" "$err" "administrator"
chmod 775 "$ENABLED_DIR"; "$cmd" on Samsung_ML-2160 >/dev/null; chmod 555 "$ENABLED_DIR"
"$cmd" off >/dev/null 2>&1; assert_eq "not an administrator: off" 3 $?
chmod 775 "$ENABLED_DIR"; "$cmd" off >/dev/null

err="$(SPLIX_IPPEVEPRINTER=/nonexistent "$cmd" on 2>&1 >/dev/null)"; assert_eq "no ippeveprinter" 5 $?
assert_contains "says what is missing" "$err" "ippeveprinter"
assert_status "no ippeveprinter: nothing turned on" 1 test -e "$ENABLED_DIR/Samsung_ML-2160"
SPLIX_IPPEVEPRINTER=/nonexistent "$cmd" status >/dev/null 2>&1; assert_eq "status still works without it" 0 $?

err="$("$cmd" 2>&1 >/dev/null)"; assert_eq "no subcommand" 1 $?
assert_contains "prints usage" "$err" "usage:"
"$cmd" frobnicate >/dev/null 2>&1; assert_eq "unknown subcommand" 1 $?
"$cmd" status --frobnicate >/dev/null 2>&1; assert_eq "unknown status option" 1 $?
finish

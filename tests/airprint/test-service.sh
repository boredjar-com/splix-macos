#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The supervisor, end to end on this Mac but inside a sandbox: real ippeveprinter bridges on
# local ports with Bonjour switched off, a stand-in for lp, and jobs sent over IPP.
. "$(dirname "$0")/harness.sh"; new_sandbox
. "$TOP/macos/airprint/splix-airprint-lib.sh"
[ -x "$SPLIX_IPPEVEPRINTER" ] || { echo "$T_NAME: SKIP: no ippeveprinter on this macOS"; exit 0; }
add_queue Samsung_ML-2160 ml2160 A4; add_queue Office.Laser ml3471nd A4; add_foreign_queue HP_Foreign
mark_set_up
cmd="$TOP/macos/airprint/splix-airprint"; svc="$TOP/macos/airprint/splix-airprint-service"
TAB="$(printf '\t')"; ref_pdf="$SANDBOX/ref.pdf"; svc_pid=""; holder=""
python3 "$(dirname "$0")/make-ref-pdf.py" "$ref_pdf" 595 842
# A print job that carries a name, as jobs from an iPhone do.
cat > "$SANDBOX/named-job.test" <<'IPP'
{
	NAME "Print a named document"
	OPERATION Print-Job
	GROUP operation-attributes-tag
	ATTR charset attributes-charset utf-8
	ATTR language attributes-natural-language en
	ATTR uri printer-uri $uri
	ATTR name requesting-user-name $user
	ATTR name job-name "Secreto Fiscal 2026"
	ATTR mimeMediaType document-format application/pdf
	FILE $filename
	STATUS successful-ok
}
IPP

# start_service [VAR=value...]   runs the supervisor from the sandbox folder, as launchd would
start_service() {
  ( cd "$SANDBOX" && exec env SPLIX_AIRPRINT_INTERVAL=1 SPLIX_AIRPRINT_RESTART_DELAY=3 \
      HOME="$SERVICE_DIR/home" "$@" bash "$svc" > "$SANDBOX/service.out" 2>&1 ) &
  svc_pid=$!
}
service_gone() { ! kill -0 "$svc_pid" 2>/dev/null; }
stop_service() { kill "$svc_pid" 2>/dev/null; wait "$svc_pid" 2>/dev/null; }
spool_empty()  { [ -z "$(ls -A "$SPOOL_DIR/$1" 2>/dev/null)" ]; }
bridges()      { pgrep -f "ippeveprinter.*$SANDBOX" | wc -l | tr -d ' '; }
no_bridges()   { [ "$(bridges)" = 0 ]; }
pid_of()       { cat "$RUN_DIR/$1.pid" 2>/dev/null; }
pid_alive()    { kill -0 "$(pid_of "$1")" 2>/dev/null; }
attrs_of()     { ipptool -tv "ipp://localhost:$1/ipp/print" get-printer-attributes.test 2>/dev/null; }
test_cleanup() {
  [ -z "$svc_pid" ] || { kill "$svc_pid" 2>/dev/null; wait "$svc_pid" 2>/dev/null; }
  [ -z "$holder" ] || kill "$holder" 2>/dev/null
  pkill -f "ippeveprinter.*$SANDBOX" 2>/dev/null
}

# --- nothing on: the service does not stay around -------------------------------------------
start_service
assert_status "exits when nothing is on" 0 wait_for 5 service_gone
wait "$svc_pid"; assert_eq "and exits cleanly" 0 $?

# --- one printer on ---------------------------------------------------------------------------
touch "$ENABLED_DIR/Samsung_ML-2160"; start_service
assert_status "bridge up" 0 wait_for 10 test -s "$RUN_DIR/Samsung_ML-2160.port"
port="$(cat "$RUN_DIR/Samsung_ML-2160.port")"
assert_status "listening" 0 wait_for 5 nc -z 127.0.0.1 "$port"
assert_eq "name file" "Samsung ML-2160 AirPrint @ Office Mac" "$(cat "$RUN_DIR/Samsung_ML-2160.name")"
assert_contains "status sees it" "$("$cmd" status --plain)" "Samsung_ML-2160${TAB}on${TAB}yes${TAB}${port}${TAB}"
attrs="$(attrs_of "$port")"
assert_contains "one-sided only" "$attrs" "sides-supported (keyword) = one-sided"
assert_contains "A4 loaded" "$attrs" "media-default (keyword) = iso_a4_210x297mm"
assert_contains "accepts PDF" "$attrs" "application/pdf"
assert_contains "advertised name" "$attrs" "Samsung ML-2160 AirPrint @ Office Mac"
assert_eq "spool folder is private" 700 "$(mode_of "$SPOOL_DIR")"
assert_eq "this printer's spool is private" 700 "$(mode_of "$SPOOL_DIR/Samsung_ML-2160")"
# ippeveprinter's built-in web page would let anyone on the network change the paper it reports.
curl -s -o /dev/null --max-time 5 "http://localhost:$port/media?size0=na_letter_8.5x11in&type0=stationery&submit=Apply"
curl -s -o /dev/null --max-time 5 "http://localhost:$port/media?size0=&type0="
assert_contains "the paper it reports cannot be changed from the network" "$(attrs_of "$port")" "media-ready (keyword) = iso_a4_210x297mm"

ipptool -tv -f "$ref_pdf" "ipp://localhost:$port/ipp/print" "$SANDBOX/named-job.test" >/dev/null
assert_status "job forwarded" 0 wait_for 10 test -f "$SANDBOX/lp-calls/1.args"
assert_eq "exactly one lp call" 1 "$(lp_calls)"
assert_contains "to the right queue" "$(lp_args 1)" "Samsung_ML-2160"
assert_contains "with fit-to-page" "$(lp_args 1)" "fit-to-page"
assert_status "same document" 0 cmp -s "$ref_pdf" "$SANDBOX/lp-calls/1.doc"
assert_contains "the job's name reaches the queue" "$(lp_args 1)" "Secreto Fiscal 2026"
assert_status "nothing left in the spool" 0 wait_for 5 spool_empty Samsung_ML-2160
assert_eq "no file is named after the job" "" "$(find "$SPLIX_AIRPRINT_STATE" -iname '*secreto*')"
assert_eq "no pipe or other special file left in the state folder" "" "$(find "$SPLIX_AIRPRINT_STATE" ! -type f ! -type d)"
assert_eq "no file mentions the job's name" "" "$(grep -r -D skip -i -l secreto "$SPLIX_AIRPRINT_STATE" 2>/dev/null)"

# --- a bridge that dies comes back, after the restart delay ----------------------------------
old="$(pid_of Samsung_ML-2160)"; : > "$SPOOL_DIR/Samsung_ML-2160/7-caught-by-the-crash.pdf"; kill "$old"
assert_status "dead bridge is restarted" 0 wait_for 10 sh -c 'p="$(cat "$1" 2>/dev/null)"; [ -n "$p" ] && [ "$p" != "$2" ] && kill -0 "$p"' _ "$RUN_DIR/Samsung_ML-2160.pid" "$old"

assert_status "a document caught by the crash is gone after the restart" 1 test -e "$SPOOL_DIR/Samsung_ML-2160/7-caught-by-the-crash.pdf"
assert_contains "the log says how the bridge ended" "$(cat "$LOG_FILE")" "bridge of Samsung_ML-2160 exited after"

# --- the queue's settings change: the bridge follows -----------------------------------------
old="$(pid_of Samsung_ML-2160)"
sed -i '' -E 's/^\*Default(PageSize|PageRegion|ImageableArea|PaperDimension):.*/*Default\1: Letter/' "$SPLIX_CUPS_PPD_DIR/Samsung_ML-2160.ppd"
assert_status "bridge restarted after the queue changed" 0 wait_for 10 sh -c 'p="$(cat "$1" 2>/dev/null)"; [ -n "$p" ] && [ "$p" != "$2" ] && kill -0 "$p"' _ "$RUN_DIR/Samsung_ML-2160.pid" "$old"
port="$(cat "$RUN_DIR/Samsung_ML-2160.port")"; wait_for 5 nc -z 127.0.0.1 "$port"
assert_contains "now offers Letter as loaded paper" "$(attrs_of "$port")" "media-default (keyword) = na_letter_8.5x11in"

# --- a queue file dated in the future (clock set back) must not restart the bridge forever -----
touch -t 203001010000 "$SPLIX_CUPS_PPD_DIR/Samsung_ML-2160.ppd"
sleep 3; steady="$(pid_of Samsung_ML-2160)"; sleep 4
assert_eq "bridge is not restarted again and again" "$steady" "$(pid_of Samsung_ML-2160)"
assert_status "and it is alive" 0 pid_alive Samsung_ML-2160
port="$(cat "$RUN_DIR/Samsung_ML-2160.port")"

# --- a second printer, with a real duplexer -----------------------------------------------------
touch "$ENABLED_DIR/Office.Laser"
assert_status "second bridge up" 0 wait_for 10 test -s "$RUN_DIR/Office.Laser.port"
port2="$(cat "$RUN_DIR/Office.Laser.port")"
assert_status "second bridge has its own port" 1 test "$port2" = "$port"
wait_for 5 nc -z 127.0.0.1 "$port2"
assert_contains "duplexer keeps two-sided" "$(attrs_of "$port2")" "two-sided-long-edge"

# --- off for one, the other stays -------------------------------------------------------------
gone="$(pid_of Samsung_ML-2160)"; rm "$ENABLED_DIR/Samsung_ML-2160"
assert_status "its bridge stops" 0 wait_for 5 sh -c '! kill -0 "$1" 2>/dev/null' _ "$gone"
no_run_files() { [ -z "$(ls "$RUN_DIR" | grep "^$1\.")" ]; }
assert_status "its run files are removed" 0 wait_for 5 no_run_files Samsung_ML-2160
assert_status "the other still listens" 0 nc -z 127.0.0.1 "$port2"

# --- the printer is deleted while AirPrint is on -----------------------------------------------
gone="$(pid_of Office.Laser)"; mv "$SPLIX_CUPS_PPD_DIR/Office.Laser.ppd" "$SANDBOX/Office.Laser.ppd.away"
assert_status "bridge of a deleted queue stops" 0 wait_for 5 sh -c '! kill -0 "$1" 2>/dev/null' _ "$gone"
assert_status "its marker stays" 0 test -e "$ENABLED_DIR/Office.Laser"
assert_contains "status says the queue is missing" "$("$cmd" status --plain)" "Office.Laser${TAB}on-queue-missing"
assert_status "service keeps waiting for it" 0 kill -0 "$svc_pid"
mv "$SANDBOX/Office.Laser.ppd.away" "$SPLIX_CUPS_PPD_DIR/Office.Laser.ppd"
assert_status "bridge returns with the queue" 0 wait_for 10 pid_alive Office.Laser

# --- launchd stops the service ------------------------------------------------------------------
kill "$svc_pid"; wait "$svc_pid"; assert_eq "TERM: exit status" 0 $?
assert_status "TERM: no bridge left" 0 wait_for 5 no_bridges
assert_eq "TERM: run folder empty" "" "$(ls -A "$RUN_DIR")"
rm -f "$ENABLED_DIR"/*

# --- the preferred port is taken ----------------------------------------------------------------
nc -lk 18631 >/dev/null 2>&1 & holder=$!; disown
wait_for 5 nc -z 127.0.0.1 18631
touch "$ENABLED_DIR/Samsung_ML-2160"; start_service
assert_status "bridge up despite the taken port" 0 wait_for 10 test -s "$RUN_DIR/Samsung_ML-2160.port"
assert_status "it chose another port" 1 test "$(cat "$RUN_DIR/Samsung_ML-2160.port")" = 18631
assert_status "and listens there" 0 wait_for 5 nc -z 127.0.0.1 "$(cat "$RUN_DIR/Samsung_ML-2160.port")"
stop_service; kill "$holder" 2>/dev/null; holder=""

# --- taken by a program that does not answer on 127.0.0.1 ---------------------------------------
python3 - 18631 <<'PY' &
import socket, sys, time
s = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("::", int(sys.argv[1]))); s.listen(5); time.sleep(60)
PY
holder=$!; disown; wait_for 5 nc -z ::1 18631
start_service
assert_status "IPv6-only neighbour: bridge up" 0 wait_for 10 test -s "$RUN_DIR/Samsung_ML-2160.port"
assert_status "IPv6-only neighbour: another port" 1 test "$(cat "$RUN_DIR/Samsung_ML-2160.port")" = 18631
assert_status "IPv6-only neighbour: listens there" 0 wait_for 5 nc -z 127.0.0.1 "$(cat "$RUN_DIR/Samsung_ML-2160.port")"
stop_service; kill "$holder" 2>/dev/null; holder=""

# --- a port that looks free but on which the bridge cannot start: move on, do not insist ----------
cat > "$SANDBOX/stubs/picky-ippeveprinter" <<STUB
#!/bin/sh
# Dies at once on port 18631, as a bridge does when it cannot bind; otherwise the real thing.
prev=""; for a in "\$@"; do [ "\$prev" = "-p" ] && [ "\$a" = 18631 ] && exit 1; prev="\$a"; done
exec "$SPLIX_IPPEVEPRINTER" "\$@"
STUB
chmod +x "$SANDBOX/stubs/picky-ippeveprinter"
start_service SPLIX_IPPEVEPRINTER="$SANDBOX/stubs/picky-ippeveprinter"
assert_status "unusable port: after dying there twice, the bridge ends up on another one" 0 wait_for 20 sh -c 'p="$(cat "$1" 2>/dev/null)"; [ -n "$p" ] && [ "$p" != 18631 ] && nc -z 127.0.0.1 "$p"' _ "$RUN_DIR/Samsung_ML-2160.port"
stop_service

# A stand-in that can never start, used below and in the crash-loop section.
cat > "$SANDBOX/stubs/crashing-ippeveprinter" <<STUB
#!/bin/sh
[ "\$1" = "--help" ] && exit 0          # the service asks once what the tool supports; not a start
echo start >> "$SANDBOX/starts"
exit 1
STUB
chmod +x "$SANDBOX/stubs/crashing-ippeveprinter"

# --- every printer keeps its address ---------------------------------------------------------------
# An iPhone remembers a printer by its address (this Mac and the port), not by its name. If two
# printers swapped ports after a restart, a phone that remembers "the Samsung" would print on
# the other one. So a port, once given to a printer, stays its own.
port_of() { cat "$RUN_DIR/$1.port" 2>/dev/null; }
rm -f "$ENABLED_DIR"/* "$SERVICE_DIR"/ports/*
kept_port() { cat "$SERVICE_DIR/ports/$1" 2>/dev/null; }
port_is_kept() { [ -n "$(port_of "$1")" ] && [ "$(port_of "$1")" = "$(kept_port "$1")" ]; }   # read afresh on every poll
touch "$ENABLED_DIR/Samsung_ML-2160"; start_service
wait_for 10 pid_alive Samsung_ML-2160; first="$(port_of Samsung_ML-2160)"
assert_status "the port is remembered once the bridge has stayed up" 0 wait_for 12 port_is_kept Samsung_ML-2160
stop_service
touch "$ENABLED_DIR/Office.Laser"; start_service            # sorts before the Samsung
assert_status "two printers up" 0 wait_for 10 sh -c 'test -s "$1/Office.Laser.port" && test -s "$1/Samsung_ML-2160.port"' _ "$RUN_DIR"
assert_eq "the first printer kept its port when another one was added" "$first" "$(port_of Samsung_ML-2160)"
assert_status "the new printer got a different one" 1 test "$(port_of Office.Laser)" = "$first"
second="$(port_of Office.Laser)"; wait_for 12 port_is_kept Office.Laser
stop_service; rm -f "$ENABLED_DIR/Samsung_ML-2160"            # the Samsung is turned off for now
add_queue Third_Laser ml2160 A4; touch "$ENABLED_DIR/Third_Laser"; start_service
assert_status "third printer up" 0 wait_for 10 test -s "$RUN_DIR/Third_Laser.port"
assert_status "a port that belongs to a printer that is off is not handed to another" 1 test "$(port_of Third_Laser)" = "$first"
assert_eq "and the second printer still has its own" "$second" "$(port_of Office.Laser)"
stop_service; rm -f "$ENABLED_DIR"/*; rm -f "$SPLIX_CUPS_PPD_DIR/Third_Laser.ppd"
# its own port is taken by another program: it has to move, and the move is remembered
nc -lk "$first" >/dev/null 2>&1 & holder=$!; disown; wait_for 5 nc -z 127.0.0.1 "$first"
touch "$ENABLED_DIR/Samsung_ML-2160"; start_service
assert_status "moved off a port another program took" 0 wait_for 10 sh -c 'p="$(cat "$1" 2>/dev/null)"; [ -n "$p" ] && [ "$p" != "$2" ]' _ "$RUN_DIR/Samsung_ML-2160.port" "$first"
moved="$(port_of Samsung_ML-2160)"
assert_status "the move is remembered once the bridge has stayed up there" 0 wait_for 12 port_is_kept Samsung_ML-2160
assert_eq "what is remembered is the new port" "$moved" "$(kept_port Samsung_ML-2160)"
stop_service; kill "$holder" 2>/dev/null; holder=""
start_service; wait_for 10 pid_alive Samsung_ML-2160
assert_eq "and stays on the new port afterwards" "$moved" "$(port_of Samsung_ML-2160)"
stop_service

# One early death must not cost a printer its address: a bridge can die at once for reasons that
# have nothing to do with the port (the Mac is still starting up, say).
cat > "$SANDBOX/stubs/dies-once-ippeveprinter" <<STUB
#!/bin/sh
[ "\$1" = "--help" ] && exec "$SPLIX_IPPEVEPRINTER" --help
if [ ! -e "$SANDBOX/died-once" ]; then : > "$SANDBOX/died-once"; exit 1; fi
exec "$SPLIX_IPPEVEPRINTER" "\$@"
STUB
chmod +x "$SANDBOX/stubs/dies-once-ippeveprinter"
start_service SPLIX_IPPEVEPRINTER="$SANDBOX/stubs/dies-once-ippeveprinter"
assert_status "after one early death the bridge comes back" 0 wait_for 12 sh -c 'p="$(cat "$1" 2>/dev/null)"; [ -n "$p" ] && nc -z 127.0.0.1 "$p"' _ "$RUN_DIR/Samsung_ML-2160.port"
assert_status "it did die once" 0 test -e "$SANDBOX/died-once"
assert_eq "on the same port" "$moved" "$(port_of Samsung_ML-2160)"
assert_eq "and its remembered port is untouched" "$moved" "$(kept_port Samsung_ML-2160)"
stop_service
# A bridge that cannot start at all must not walk the printer's remembered port away either.
start_service SPLIX_IPPEVEPRINTER="$SANDBOX/stubs/crashing-ippeveprinter"
sleep 9
assert_eq "a bridge that never starts leaves the remembered port alone" "$moved" "$(kept_port Samsung_ML-2160)"
stop_service; rm -f "$SERVICE_DIR"/ports/* "$SANDBOX/starts"

# --- ippeveprinter keeps dying: restarts are spaced out -------------------------------------------
start_service SPLIX_IPPEVEPRINTER="$SANDBOX/stubs/crashing-ippeveprinter"
sleep 7
starts="$(wc -l < "$SANDBOX/starts" | tr -d ' ')"
assert_status "crash loop: retried ($starts starts)" 0 test "$starts" -ge 2
assert_status "crash loop: at most 3 starts in 7 s ($starts)" 0 test "$starts" -le 3
assert_status "crash loop: service still alive" 0 kill -0 "$svc_pid"
stop_service

# --- stale run files and hostile markers -----------------------------------------------------------
echo 999999 > "$RUN_DIR/Samsung_ML-2160.pid"; echo 1 > "$RUN_DIR/Samsung_ML-2160.port"
echo 999999 > "$RUN_DIR/Samsung_ML-2160.started"       # as if started long "after" this run began
touch "$ENABLED_DIR/; touch pwned" "$ENABLED_DIR/\$(touch pwned)" "$ENABLED_DIR/-rf" "$ENABLED_DIR/HP_Foreign" "$ENABLED_DIR/.DS_Store"
start_service
assert_status "stale files: bridge comes up anyway" 0 wait_for 10 pid_alive Samsung_ML-2160
assert_status "stale files: pid file is fresh" 1 test "$(pid_of Samsung_ML-2160)" = 999999
sleep 2
assert_eq "hostile and foreign markers get no bridge" 1 "$(bridges)"
assert_status "hostile markers executed nothing" 1 test -e "$SANDBOX/pwned"
assert_status "the valid bridge still listens" 0 nc -z 127.0.0.1 "$(cat "$RUN_DIR/Samsung_ML-2160.port")"

# --- a queue whose name has shell pattern characters ---------------------------------------------------
add_queue 'L*ser' ml2160 A4; : > "$SANDBOX/Loser"; touch "$ENABLED_DIR/L*ser"
assert_status "L*ser: bridge up" 0 wait_for 10 pid_alive 'L*ser'
star="$(pid_of 'L*ser')"; rm -f "$ENABLED_DIR/L*ser"
assert_status "L*ser: turned off like any other" 0 wait_for 5 sh -c '! kill -0 "$1" 2>/dev/null' _ "$star"
assert_status "the other bridge is untouched" 0 pid_alive Samsung_ML-2160

# --- everything off: the service leaves ---------------------------------------------------------------
"$cmd" off >/dev/null
assert_status "service exits when the last marker goes" 0 wait_for 5 service_gone
wait "$svc_pid"; assert_eq "with status 0" 0 $?
assert_status "no bridge left behind" 0 wait_for 5 no_bridges
svc_pid=""
finish

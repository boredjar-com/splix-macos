#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The job handler: what it passes to lp for each thing an iPhone can ask, and what it refuses.
# Every IPP_* value comes from the network, so several cases feed it hostile text.
. "$(dirname "$0")/harness.sh"; new_sandbox
. "$TOP/macos/airprint/splix-airprint-lib.sh"
add_queue Samsung_ML-2160 ml2160 A4; add_queue Office.Laser ml3471nd A4; add_foreign_queue HP_Foreign
mark_set_up
splix_make_bridge_ppd "$SPLIX_CUPS_PPD_DIR/Samsung_ML-2160.ppd" "$PPD_DIR/Samsung_ML-2160.ppd"
splix_make_bridge_ppd "$SPLIX_CUPS_PPD_DIR/Office.Laser.ppd" "$PPD_DIR/Office.Laser.ppd"
handler="$TOP/macos/airprint/splix-airprint-job"
doc="$SANDBOX/in/doc.pdf"
P2160="PPD=$PPD_DIR/Samsung_ML-2160.ppd"; P3471="PPD=$PPD_DIR/Office.Laser.ppd"
Q2160="SPLIX_AIRPRINT_QUEUE=Samsung_ML-2160"; Q3471="SPLIX_AIRPRINT_QUEUE=Office.Laser"
PDF="CONTENT_TYPE=application/pdf"

# job VAR=value...   runs the handler the way ippeveprinter does; sets $status, $err and $n
job() {
  mkdir -p "$SANDBOX/in"; printf '%%PDF-1.4\n%% test document\n' > "$doc"
  : > "$SANDBOX/in/doc.prn"       # ippeveprinter's capture of the handler's output, named after the job
  err="$(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin SANDBOX="$SANDBOX" \
        SPLIX_AIRPRINT_STATE="$SPLIX_AIRPRINT_STATE" SPLIX_CUPS_PPD_DIR="$SPLIX_CUPS_PPD_DIR" \
        SPLIX_LP="$SPLIX_LP" SPLIX_LPOPTIONS="$SPLIX_LPOPTIONS" SPLIX_COMPUTER_NAME="$SPLIX_COMPUTER_NAME" \
        "$@" "$handler" "$doc" 2>&1 >/dev/null)"
  status=$?; n="$(lp_calls)"
}
arg_after() { lp_args "$1" | awk -v f="$2" 'p { print; exit } $0 == f { p = 1 }'; }   # value following a flag
has_opt()   { lp_args "$1" | grep -qFx -- "$2"; }

job "$PDF" "$Q2160"
assert_eq "basic: status" 0 "$status"
assert_eq "basic: lp arguments" "-d
Samsung_ML-2160
-n
1
-t
AirPrint
-o
fit-to-page
--
$SANDBOX/in/doc.pdf" "$(lp_args 1)"
assert_status "basic: document deleted" 1 test -e "$doc"
assert_status "basic: output capture deleted too" 1 test -e "$SANDBOX/in/doc.prn"
assert_contains "basic: log" "$(cat "$LOG_FILE")" "job Samsung_ML-2160 application/pdf"
assert_contains "basic: log says ok" "$(tail -1 "$LOG_FILE")" " ok"
assert_eq "basic: nothing on stderr" "" "$err"

hostile='Informe; touch "$SANDBOX/pwned" $(id) `id`'
job "$PDF" "$Q2160" "IPP_JOB_NAME=$hostile" IPP_COPIES=2
assert_eq "hostile name: status" 0 "$status"
assert_eq "hostile name: passed literally" "$hostile" "$(arg_after "$n" -t)"
assert_eq "hostile name: copies" 2 "$(arg_after "$n" -n)"
assert_status "hostile name: nothing executed" 1 test -e "$SANDBOX/pwned"
assert_not_contains "job name never logged" "$(cat "$LOG_FILE")" "Informe"

job "$PDF" "$Q2160" "IPP_JOB_NAME=-o raw"
assert_eq "title starting with a dash stays the title" "-o raw" "$(arg_after "$n" -t)"
assert_eq "dash title: still ten arguments" 10 "$(lp_args "$n" | wc -l | tr -d ' ')"
job "$PDF" "$Q2160" "IPP_JOB_NAME=$(printf 'x%.0s' $(seq 1 300))"
assert_eq "long title cut to 255" 255 "$(arg_after "$n" -t | tr -d '\n' | wc -c | tr -d ' ')"
job "$PDF" "$Q2160" "IPP_JOB_NAME=$(printf 'Line one\nLine\ttwo')"
assert_eq "control characters removed from the title" "Line oneLinetwo" "$(arg_after "$n" -t)"
assert_eq "control characters: still ten arguments" 10 "$(lp_args "$n" | wc -l | tr -d ' ')"

for c in "2; touch x" 0 1000 -1 ""; do
  job "$PDF" "$Q2160" "IPP_COPIES=$c"
  assert_eq "copies '$c' becomes 1" 1 "$(arg_after "$n" -n)"
done
job "$PDF" "$Q2160" IPP_COPIES=999
assert_eq "copies 999 allowed" 999 "$(arg_after "$n" -n)"

media() { echo "IPP_MEDIA_COL={media-size={x-dimension=$1 y-dimension=$2} media-right-margin=379 media-left-margin=379 media-top-margin=529 media-bottom-margin=529}"; }
job "$PDF" "$Q2160" "$P2160" "$(media 20990 29704)"
assert_eq "A4: full argument list" "-d
Samsung_ML-2160
-n
1
-t
AirPrint
-o
fit-to-page
-o
media=A4
--
$SANDBOX/in/doc.pdf" "$(lp_args "$n")"
job "$PDF" "$Q2160" "$P2160" "$(media 21590 27940)"; assert_status "Letter" 0 has_opt "$n" "media=Letter"
job "$PDF" "$Q2160" "$P2160" "$(media 29704 20990)"; assert_status "A4 given sideways" 0 has_opt "$n" "media=A4"
job "$PDF" "$Q2160" "$P2160" "$(media 12345 23456)"; assert_not_contains "unknown size: no media" "$(lp_args "$n")" "media="
job "$PDF" "$Q2160" "$(media 20990 29704)";           assert_not_contains "no PPD: no media" "$(lp_args "$n")" "media="
job "$PDF" "$Q2160" "$P2160" 'IPP_MEDIA_COL={media-size={x-dimension=1;id y-dimension=$(id)}}'
assert_eq "hostile media: status" 0 "$status"; assert_not_contains "hostile media: no media" "$(lp_args "$n")" "media="

job "$PDF" "$Q2160" "$P2160" IPP_SIDES=two-sided-long-edge
assert_not_contains "no duplexer: sides not forwarded" "$(lp_args "$n")" "sides="
job "$PDF" "$Q3471" "$P3471" IPP_SIDES=two-sided-long-edge; assert_status "duplexer: long edge" 0 has_opt "$n" "sides=two-sided-long-edge"
job "$PDF" "$Q3471" "$P3471" IPP_SIDES=one-sided;           assert_status "duplexer: one-sided" 0 has_opt "$n" "sides=one-sided"
job "$PDF" "$Q3471" "$P3471" "IPP_SIDES=bogus;x";           assert_not_contains "bogus sides dropped" "$(lp_args "$n")" "sides="

job "$PDF" "$Q2160" IPP_PAGE_RANGES=2-3;     assert_status "page range" 0 has_opt "$n" "page-ranges=2-3"
job "$PDF" "$Q2160" IPP_PAGE_RANGES=1-2,5;   assert_status "page range list" 0 has_opt "$n" "page-ranges=1-2,5"
job "$PDF" "$Q2160" "IPP_PAGE_RANGES=1-2;rm"; assert_not_contains "bad page range dropped" "$(lp_args "$n")" "page-ranges="

job CONTENT_TYPE=image/jpeg "$Q2160"
assert_eq "JPEG: status" 0 "$status"; assert_status "JPEG: forwarded with fit-to-page" 0 has_opt "$n" "fit-to-page"

before="$n"
for t in image/urf application/postscript image/pwg-raster; do
  job "CONTENT_TYPE=$t" "$Q2160"
  assert_eq "$t: refused" 1 "$status"
  assert_contains "$t: message names the type" "$err" "$t"
  case "$err" in ERROR:*) ok;; *) fail "$t: message starts with ERROR:" "$err";; esac
  assert_status "$t: document deleted" 1 test -e "$doc"
done
job CONTENT_TYPE= "$Q2160"
assert_eq "no type: refused" 1 "$status"
case "$err" in ERROR:*) ok;; *) fail "no type: message starts with ERROR:" "$err";; esac
assert_eq "refused jobs never reach lp" "$before" "$n"
assert_status "refused job: output capture deleted" 1 test -e "$SANDBOX/in/doc.prn"
assert_contains "refused job is logged as failed" "$(tail -1 "$LOG_FILE")" " failed"

job "$PDF" "$Q2160" STUB_LP_EXIT=1
assert_eq "lp failure: status" 1 "$status"
case "$err" in ERROR:*) ok;; *) fail "lp failure: message starts with ERROR:" "$err";; esac
assert_status "lp failure: document deleted" 1 test -e "$doc"
case "$(tail -1 "$LOG_FILE")" in *" failed") ok;; *) fail "lp failure: log line ends in failed" "$(tail -1 "$LOG_FILE")";; esac

evil="$(evil_path)"
job "$PDF" "$Q2160" "$P2160" "$(media 20990 29704)" "PATH=$evil:/usr/bin:/bin"
assert_eq "impostors first in PATH: status" 0 "$status"
assert_status "impostors first in PATH: still maps the paper" 0 has_opt "$n" "media=A4"
assert_status "impostors first in PATH: none was run" 1 test -e "$SANDBOX/pwned-path"

job "$PDF" "$P2160"
assert_eq "queue from the PPD name" "Samsung_ML-2160" "$(arg_after "$n" -d)"
before="$n"
job "$PDF";                                   assert_eq "no queue at all: refused" 1 "$status"
job "$PDF" SPLIX_AIRPRINT_QUEUE=HP_Foreign;   assert_eq "foreign queue: refused" 1 "$status"
job "$PDF" "SPLIX_AIRPRINT_QUEUE=../../etc";  assert_eq "path as queue: refused" 1 "$status"
assert_eq "refused queues never reach lp" "$before" "$n"
assert_status "refused queue: document deleted" 1 test -e "$doc"
finish

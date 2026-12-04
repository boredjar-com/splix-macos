# SPDX-License-Identifier: GPL-2.0-only
# Shared settings and helpers for the SpliX AirPrint bridge. Sourced by splix-airprint,
# splix-airprint-service and splix-airprint-job; not meant to be run on its own.
#
# Every SPLIX_* setting keeps a value already present in the environment. That is how the
# tests point the scripts at a sandbox instead of /Library, /etc/cups and the system tools.
# Written for /bin/bash 3.2 (no associative arrays, no mapfile).

# The scripts call the system's own tools by name. Pin where they come from: "sudo" keeps the
# caller's PATH on macOS, and a Homebrew or personal folder there must not supply them.
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH

: "${SPLIX_AIRPRINT_STATE:=/Library/Application Support/SpliX/AirPrint}"
: "${SPLIX_CUPS_PPD_DIR:=/etc/cups/ppd}"
: "${SPLIX_LAUNCHD_DIR:=/Library/LaunchDaemons}"
: "${SPLIX_IPPEVEPRINTER:=/usr/bin/ippeveprinter}"
: "${SPLIX_LP:=/usr/bin/lp}"
: "${SPLIX_LPOPTIONS:=/usr/bin/lpoptions}"
: "${SPLIX_LAUNCHCTL:=/bin/launchctl}"
: "${SPLIX_AIRPRINT_DNSSD:=_print,_universal}"   # the _universal subtype is what makes it AirPrint
# First port tried for a printer that has none yet. (8631 was used by early test builds; a
# device that met one of those remembers that address under the test's name.)
: "${SPLIX_AIRPRINT_BASE_PORT:=8632}"
: "${SPLIX_AIRPRINT_INTERVAL:=3}"                # seconds between supervisor passes
: "${SPLIX_AIRPRINT_RESTART_DELAY:=10}"          # minimum seconds between starts of one bridge
if [ -z "${SPLIX_COMPUTER_NAME:-}" ]; then
  SPLIX_COMPUTER_NAME="$(/usr/sbin/scutil --get ComputerName 2>/dev/null)"
  [ -n "$SPLIX_COMPUTER_NAME" ] || SPLIX_COMPUTER_NAME="$(hostname -s 2>/dev/null)"
fi

SPLIX_LABEL=com.boredjar.splix-macos.airprint
SPLIX_FILTER_MARK='Printers/SpliX/rastertoqpdl'   # a queue is ours when its PPD names this filter
ENABLED_DIR="$SPLIX_AIRPRINT_STATE/enabled"       # one marker file per printer that is "on"
SERVICE_DIR="$SPLIX_AIRPRINT_STATE/service"       # root's; the folders inside are the service account's
RUN_DIR="$SERVICE_DIR/run"                        # what each bridge is doing, for "status"
PPD_DIR="$SERVICE_DIR/ppd"                        # the PPD copies the bridges advertise
SPOOL_DIR="$SERVICE_DIR/spool"                    # documents in transit; private
PORT_DIR="$SERVICE_DIR/ports"                     # the port each printer was given, kept for good
LOG_DIR="$SERVICE_DIR/log"
LOG_FILE="$LOG_DIR/service.log"
SPLIX_LOG_MAX=262144

EX_USAGE=1; EX_NOQUEUE=2; EX_NOTADMIN=3; EX_NEEDROOT=4; EX_NOIPPEVE=5

# splix_queues: names of the print queues that use the SpliX driver, sorted, one per line.
splix_queues() {
  local ppd
  for ppd in "$SPLIX_CUPS_PPD_DIR"/*.ppd; do
    [ -f "$ppd" ] || continue
    grep -qs "$SPLIX_FILTER_MARK" "$ppd" || continue
    basename "$ppd" .ppd
  done | LC_ALL=C sort
}

# splix_is_queue NAME: true only for an existing SpliX queue. Names come from marker files and
# from the command line, so anything that could escape the PPD folder is refused first.
splix_is_queue() {
  case "${1:-}" in ""|*/*|.*|-*) return 1;; esac
  [ -f "$SPLIX_CUPS_PPD_DIR/$1.ppd" ] || return 1
  grep -qs "$SPLIX_FILTER_MARK" "$SPLIX_CUPS_PPD_DIR/$1.ppd" || return 1
}

# The queue's description as CUPS reports it. lpoptions prints "name=value" pairs in name order
# and wraps a value in single quotes when it has a space, without escaping quotes inside it, so
# the value is taken as everything up to the pair that always follows it.
splix__printer_info() {
  local out info
  out="$("$SPLIX_LPOPTIONS" -p "$1" 2>/dev/null)" || return 0
  info="$(printf '%s\n' "$out" | sed -n 's/.*printer-info=\(.*\) printer-is-accepting-jobs=.*/\1/p')"
  case "$info" in "'"*"'") info="${info#?}"; info="${info%?}" ;; esac
  printf '%s\n' "$info"
}

# splix_bridge_name QUEUE: the name iPhones see, "<printer> AirPrint @ <Mac>". "AirPrint" tells
# this entry apart from the same printer where it is also listed directly (on a Mac, by its
# own or its AirPort's name); the Mac's name keeps two Macs sharing the same model apart.
# Bonjour allows at most 63 bytes, so a long name is cut and a character broken by the cut
# is dropped.
splix_bridge_name() {
  local queue="$1" info printer name
  info="$(splix__printer_info "$queue")"
  if [ -n "$info" ] && [ "$info" != "$queue" ]; then
    printer="$info"
  else
    # Queues made by the installer have no description of their own, only the underscored name.
    printer="$(sed -n 's/^\*ModelName:[[:space:]]*"\(.*\)".*/\1/p' "$SPLIX_CUPS_PPD_DIR/$queue.ppd" 2>/dev/null | head -1)"
    [ -n "$printer" ] || printer="$(printf '%s' "$queue" | tr '_' ' ')"
  fi
  # The name is ippeveprinter's last argument: it must not look like one of its options.
  while :; do case "$printer" in -*|" "*) printer="${printer#?}" ;; *) break ;; esac; done
  [ -n "$printer" ] || printer="Printer"
  case "$printer" in *[Aa]ir[Pp]rint*) ;; *) printer="$printer AirPrint" ;; esac
  name="$printer"
  [ -z "$SPLIX_COMPUTER_NAME" ] || name="$printer @ $SPLIX_COMPUTER_NAME"
  if [ "$(printf '%s' "$name" | wc -c)" -gt 63 ]; then
    name="$(printf '%s' "$name" | head -c 63 | iconv -c -f UTF-8 -t UTF-8 2>/dev/null | sed 's/[[:space:]]*$//')"
  fi
  printf '%s\n' "$name"
}

# splix_log MESSAGE: one timestamped line in the service log, which is kept small.
splix_log() {
  [ -d "$LOG_DIR" ] || return 0
  if [ -f "$LOG_FILE" ] && [ "$(wc -c < "$LOG_FILE")" -gt "$SPLIX_LOG_MAX" ]; then
    mv -f "$LOG_FILE" "$LOG_FILE.1" 2>/dev/null
  fi
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null
  return 0
}

# splix_make_bridge_ppd SRC DST: the PPD a bridge shows to iPhones. ippeveprinter offers
# two-sided printing whenever the PPD has a Duplex option, and SpliX PPDs have one even for
# printers that can only do it by hand (marked ManualDuplex "On"). For those the option is
# removed, so the iPhone does not offer what the printer cannot do. Other PPDs are copied as is.
splix_make_bridge_ppd() {
  local src="$1" dst="$2"
  [ -r "$src" ] || return 1
  if grep -q '^\*QPDL ManualDuplex: "On"' "$src"; then
    awk '
      /^\*OpenUI \*Duplex/                 { skip = 1 }
      skip                                 { if ($0 ~ /^\*CloseUI: \*Duplex/) skip = 0; next }
      /^\*DefaultDuplex/                   { next }
      /^\*(Non)?UIConstraints:.*\*Duplex/  { next }
                                           { print }
    ' "$src" > "$dst"
  else
    cp "$src" "$dst"
  fi
}

# splix__dir PATH OWNER MODE: PATH becomes a real folder with that owner and mode. Anything else
# found at PATH (a symlink, a file) is removed first. Nothing inside an existing folder is touched.
splix__dir() {
  if [ -L "$1" ] || { [ -e "$1" ] && [ ! -d "$1" ]; }; then rm -f -- "$1" || return 1; fi
  if [ ! -d "$1" ]; then mkdir "$1" || return 1; fi
  chown -h "$2" "$1" && chmod "$3" "$1"
}

# splix_prepare_state STATE_OWNER ENABLED_OWNER SERVICE_OWNER: the state folders, made by root.
# The service account owns only fixed folders inside a root-owned one, and root sets each of
# them up by name: it never walks into what that account can write, so a link or a swapped
# entry planted there cannot make root change something else. Safe to repeat.
splix_prepare_state() {
  local parent
  parent="$(dirname "$SPLIX_AIRPRINT_STATE")"
  mkdir -p "$parent" || return 1
  splix__dir "$parent"               "$1" 755 || return 1
  splix__dir "$SPLIX_AIRPRINT_STATE" "$1" 755 || return 1
  splix__dir "$ENABLED_DIR"          "$2" 775 || return 1    # administrators turn printers on and off
  splix__dir "$SERVICE_DIR"          "$1" 755 || return 1    # root's, so its entries cannot be swapped
  splix__dir "$SERVICE_DIR/home"     "$3" 700 || return 1    # the bridges' TLS keychain
  splix__dir "$SPOOL_DIR"            "$3" 700 || return 1    # documents in transit: no other account reads them
  splix__dir "$PPD_DIR"              "$3" 755 || return 1
  splix__dir "$RUN_DIR"              "$3" 755 || return 1
  splix__dir "$PORT_DIR"             "$3" 755 || return 1
  splix__dir "$LOG_DIR"              "$3" 755 || return 1
}

#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Library for saving and restoring SpliX print queues across a Homebrew upgrade (which runs the
# uninstaller first). Sourced, never run; installed as /Library/Printers/SpliX/splix-queues.sh.
# Queue names and saved values are data: nothing here sources, evals or expands them as code.
# lpstat is never parsed (macOS localizes it); ipptool is the source for live attributes.

: "${SPLIX_CUPS_PPD_DIR:=/etc/cups/ppd}"
: "${SPLIX_QUEUES_DIR:=/Library/Application Support/SpliX/queues}"
: "${SPLIX_IPPTOOL:=/usr/bin/ipptool}"
: "${SPLIX_LPADMIN:=/usr/sbin/lpadmin}"
: "${SPLIX_LPOPTIONS:=/usr/bin/lpoptions}"
# cupsd's domain socket. launchd starts cupsd when something connects to it; TCP port 631 is
# open only while cupsd runs, and cupsd exits after a while idle, so a request to localhost
# would often find nothing listening.
SQ_CUPS_URI='ipp://%2Fprivate%2Fvar%2Frun%2Fcupsd'

# sq_valid_name NAME   a queue name that is safe to use in a path
sq_valid_name() { printf '%s' "$1" | LC_ALL=C grep -qE '^[A-Za-z0-9_.-]+$' && [ "${1#.}" = "$1" ]; }

# sq_list   names of the queues whose PPD names the SpliX filter, one per line
sq_list() {
  local ppd q
  for ppd in "$SPLIX_CUPS_PPD_DIR"/*.ppd; do
    [ -f "$ppd" ] || continue
    grep -qs 'Printers/SpliX/rastertoqpdl' "$ppd" || continue
    q="$(basename "$ppd" .ppd)"
    sq_valid_name "$q" && printf '%s\n' "$q"
  done
  return 0
}

# _sq_ipptool URI OPERATION [ATTR]   runs one IPP request through a throwaway test file
_sq_ipptool() {
  local f rc
  f="$(mktemp "${TMPDIR:-/tmp}/splix-ipp.XXXXXX")" || return 1
  cat > "$f" <<IPPTEST
{
  OPERATION $2
  GROUP operation-attributes-tag
  ATTR charset attributes-charset utf-8
  ATTR language attributes-natural-language en
  ATTR uri printer-uri \$uri
  ${3:-}
}
IPPTEST
  "$SPLIX_IPPTOOL" -t -v "$1" "$f" 2>/dev/null; rc=$?
  rm -f "$f"
  return $rc
}

# _sq_pick ATTR   reads ipptool output on stdin, prints the first value of ATTR. ipptool -v puts
# a backslash before every \, " and [ in a value (and before nothing else), so each \X becomes X.
_sq_pick() {
  LC_ALL=C sed -n -E "s/^ +$1 \\([^)]*\\) = //p" | head -1 | LC_ALL=C sed 's/\\\(.\)/\1/g' | tr -d '\r\n'
}

# sq_attr QUEUE ATTR   value of one printer attribute of a live queue; empty if absent
sq_attr() {
  local out
  sq_valid_name "$1" || return 0
  out="$(_sq_ipptool "$SQ_CUPS_URI/printers/$1" Get-Printer-Attributes 2>/dev/null)"
  printf '%s\n' "$out" | _sq_pick "$2"; echo
  return 0
}

# sq_is_server_default QUEUE   exit 0 when CUPS's default printer is QUEUE
sq_is_server_default() {
  local d
  d="$(_sq_ipptool "$SQ_CUPS_URI/" CUPS-Get-Default "ATTR keyword requested-attributes printer-name" 2>/dev/null |
       _sq_pick printer-name)"
  [ -n "$d" ] && [ "$d" = "$1" ]
}

# sq_save_all DIR   per SpliX queue: DIR/<q>.ppd (byte copy, mode 644) and DIR/<q>.conf (mode
# 600, private by default). The record holds what CUPS reports: device-uri (CUPS may leave out
# a user name and password in it), printer-info, printer-location, printer-is-shared,
# printer-error-policy and whether it is the default. Nothing else is kept: no
# auth-info-required, no paused or rejecting state (a restored queue is enabled and accepting).
# Fails (and keeps any earlier saved files of that queue) if a queue's live attributes cannot be
# read or it has no device-uri: a record without a uri is useless, so the caller must not go on.
sq_save_all() {
  local dir="$1" q out uri shared def tmp
  mkdir -p "$dir" && chmod 755 "$dir" || return 1
  while IFS= read -r q; do
    [ -n "$q" ] || continue
    out="$(_sq_ipptool "$SQ_CUPS_URI/printers/$q" Get-Printer-Attributes 2>/dev/null)" || return 1
    uri="$(printf '%s\n' "$out" | _sq_pick device-uri)"
    [ -n "$uri" ] || return 1
    shared="$(printf '%s\n' "$out" | _sq_pick printer-is-shared)"; [ "$shared" = true ] || shared=false
    if sq_is_server_default "$q"; then def=yes; else def=no; fi
    tmp="$dir/.$q.$$"
    cp "$SPLIX_CUPS_PPD_DIR/$q.ppd" "$tmp.ppd" && chmod 644 "$tmp.ppd" || { rm -f "$tmp.ppd"; return 1; }
    # umask 077 in a subshell: the .conf is created mode 600, never readable by others.
    ( umask 077; rm -f "$tmp.conf"
      {
        printf 'uri=%s\n' "$uri"
        printf 'info=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-info)"
        printf 'location=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-location)"
        printf 'shared=%s\n' "$shared"
        printf 'error_policy=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-error-policy)"
        printf 'server_default=%s\n' "$def"
      } > "$tmp.conf"
    ) || { rm -f "$tmp.ppd" "$tmp.conf"; return 1; }
    mv -f "$tmp.ppd" "$dir/$q.ppd" && mv -f "$tmp.conf" "$dir/$q.conf" || return 1
  done <<EOQ
$(sq_list)
EOQ
  return 0
}

# sq_uri_owner URI   prints the name of a SpliX queue whose device-uri is URI; exit 1 if none
sq_uri_owner() {
  local q
  [ -n "$1" ] || return 1
  while IFS= read -r q; do
    [ -n "$q" ] || continue
    if [ "$(sq_attr "$q" device-uri)" = "$1" ]; then printf '%s\n' "$q"; return 0; fi
  done <<EOQ
$(sq_list)
EOQ
  return 1
}

# sq_restore_all DIR   recreates the queues saved in DIR (see sq_save_all). Reports one line per
# record through the caller's say function. A record is consumed when its queue is restored or
# is not needed; it is kept when lpadmin fails, so the next install tries again.
# Needed only if no queue has that name (PPD or live device-uri) and the saved printer has no
# SpliX queue among those that existed when this started.
sq_restore_all() {
  local dir="$1" conf q ppd line uri info location shared policy def start q2 owner
  [ -d "$dir" ] || return 0
  start=""
  while IFS= read -r q2; do
    [ -n "$q2" ] || continue
    start="$start$(sq_attr "$q2" device-uri) $q2
"
  done <<EOQ
$(sq_list)
EOQ
  for conf in "$dir"/*.conf; do
    [ -f "$conf" ] || continue
    q="$(basename "$conf" .conf)"
    sq_valid_name "$q" || continue
    ppd="$dir/$q.ppd"
    [ -f "$ppd" ] || continue
    uri=""; info=""; location=""; shared=""; policy=""; def=""
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        uri=*) uri="${line#uri=}";;
        info=*) info="${line#info=}";;
        location=*) location="${line#location=}";;
        shared=*) shared="${line#shared=}";;
        error_policy=*) policy="${line#error_policy=}";;
        server_default=*) def="${line#server_default=}";;
      esac
    done < "$conf"
    if [ -z "$uri" ]; then say "saved queue $q not restored: its record has no printer address"; continue; fi
    if [ -f "$SPLIX_CUPS_PPD_DIR/$q.ppd" ] || [ -n "$(sq_attr "$q" device-uri)" ]; then
      say "saved queue $q not restored: a queue with that name exists"
      rm -f "$conf" "$ppd"; continue
    fi
    owner=""
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      if [ "${line% *}" = "$uri" ]; then owner="${line##* }"; break; fi
    done <<EOS
$start
EOS
    if [ -n "$owner" ]; then
      say "saved queue $q not restored: that printer already has queue $owner"
      rm -f "$conf" "$ppd"; continue
    fi
    [ "$shared" = true ] || shared=false
    # lpadmin splits an -o value on whitespace, so only CUPS's four policies are passed on.
    case "$policy" in abort-job|retry-job|retry-current-job|stop-printer) ;; *) policy=retry-job;; esac
    if "$SPLIX_LPADMIN" -p "$q" -E -v "$uri" -P "$ppd" -D "$info" -L "$location" \
         -o "printer-is-shared=$shared" -o "printer-error-policy=$policy" >/dev/null 2>&1; then
      [ "$def" != yes ] || "$SPLIX_LPADMIN" -d "$q" >/dev/null 2>&1
      say "restored queue $q -> $uri"
      rm -f "$conf" "$ppd"
    else
      say "restoring queue $q failed; its saved settings are kept"
    fi
  done
  return 0
}

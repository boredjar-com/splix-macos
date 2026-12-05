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

# _sq_pick ATTR   reads ipptool output on stdin, prints the first value of ATTR
_sq_pick() { sed -n -E "s/^ +$1 \\([^)]*\\) = //p" | head -1 | tr -d '\r\n'; }

# sq_attr QUEUE ATTR   value of one printer attribute of a live queue; empty if absent
sq_attr() {
  local out
  sq_valid_name "$1" || return 0
  out="$(_sq_ipptool "ipp://localhost/printers/$1" Get-Printer-Attributes 2>/dev/null)"
  printf '%s\n' "$out" | _sq_pick "$2"; echo
  return 0
}

# sq_is_server_default QUEUE   exit 0 when CUPS's default printer is QUEUE
sq_is_server_default() {
  local d
  d="$(_sq_ipptool "ipp://localhost/" CUPS-Get-Default "ATTR keyword requested-attributes printer-name" 2>/dev/null |
       sed -n -E 's/^ +printer-name \([^)]*\) = //p' | head -1 | tr -d '\r\n')"
  [ -n "$d" ] && [ "$d" = "$1" ]
}

# sq_save_all DIR   per SpliX queue: DIR/<q>.ppd (byte copy) and DIR/<q>.conf
# Fails (and keeps any earlier saved files of that queue) if a queue's live attributes cannot be
# read or it has no device-uri: a record without a uri is useless, so the caller must not go on.
sq_save_all() {
  local dir="$1" q out uri shared def tmp
  mkdir -p "$dir" && chmod 755 "$dir" || return 1
  while IFS= read -r q; do
    [ -n "$q" ] || continue
    out="$(_sq_ipptool "ipp://localhost/printers/$q" Get-Printer-Attributes 2>/dev/null)" || return 1
    uri="$(printf '%s\n' "$out" | _sq_pick device-uri)"
    [ -n "$uri" ] || return 1
    shared="$(printf '%s\n' "$out" | _sq_pick printer-is-shared)"; [ "$shared" = true ] || shared=false
    if sq_is_server_default "$q"; then def=yes; else def=no; fi
    tmp="$dir/.$q.$$"
    cp "$SPLIX_CUPS_PPD_DIR/$q.ppd" "$tmp.ppd" || { rm -f "$tmp.ppd"; return 1; }
    {
      printf 'uri=%s\n' "$uri"
      printf 'info=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-info)"
      printf 'location=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-location)"
      printf 'shared=%s\n' "$shared"
      printf 'error_policy=%s\n' "$(printf '%s\n' "$out" | _sq_pick printer-error-policy)"
      printf 'server_default=%s\n' "$def"
    } > "$tmp.conf" || { rm -f "$tmp.ppd" "$tmp.conf"; return 1; }
    chmod 600 "$tmp.conf"
    mv -f "$tmp.ppd" "$dir/$q.ppd" && mv -f "$tmp.conf" "$dir/$q.conf" || return 1
  done <<EOQ
$(sq_list)
EOQ
  return 0
}

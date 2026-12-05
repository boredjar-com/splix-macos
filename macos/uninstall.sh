#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Removes SpliX for macOS completely: print queues that use it, the filter, the PPDs, the
# AirPrint bridge (service, settings, certificate) and the installer receipt. Works both from the repo and as the installed copy:
#     sudo /Library/Printers/SpliX/splix-uninstall.sh
# With --keep-settings it first saves every SpliX print queue (and leaves the settings folder
# alone), so that a later install can bring the queues back; Homebrew's upgrade uses it. A queue
# whose name cannot be saved is then left in place rather than removed.
set -uo pipefail
usage() { echo "usage: sudo splix-uninstall.sh [--keep-settings]" >&2; }
main() {
  local keep=0
  case "$#" in
    0) ;;
    1) if [ "$1" = "--keep-settings" ]; then keep=1; else usage; exit 2; fi ;;
    *) usage; exit 2 ;;
  esac
  [ "$(id -u)" -eq 0 ] || { echo "run with sudo"; exit 1; }
  if [ "$keep" -eq 1 ]; then
    . "$(dirname "$0")/splix-queues.sh" || { echo "cannot load splix-queues.sh"; exit 1; }
    # Nothing is deleted if the queues could not be saved.
    sq_save_all "$SPLIX_QUEUES_DIR" || { echo "could not save the print queues; nothing was removed"; exit 1; }
  fi
  # Locale-independent: find queues by their installed PPD, not by parsing lpstat text.
  for ppd in /etc/cups/ppd/*.ppd; do
    [ -f "$ppd" ] || continue
    if grep -qs 'Printers/SpliX/rastertoqpdl' "$ppd"; then
      q="$(basename "$ppd" .ppd)"
      # sq_save_all saves only queues whose name is safe as a file name; keep the others.
      if [ "$keep" -eq 1 ] && ! sq_valid_name "$q"; then
        echo "kept print queue $q: its name cannot be saved; it works again after the reinstall"
        continue
      fi
      lpadmin -x "$q" && echo "removed print queue $q"
    fi
  done
  # AirPrint bridge: stop and unregister the service, then drop which printers were shared
  # and the bridge's certificate. Each step is fine if AirPrint was never turned on.
  launchctl bootout system/com.boredjar.splix-macos.airprint 2>/dev/null || true
  rm -f /Library/LaunchDaemons/com.boredjar.splix-macos.airprint.plist
  [ "$keep" -eq 1 ] || rm -rf "/Library/Application Support/SpliX"
  rm -rf /Library/Printers/SpliX /Library/Printers/PPDs/Contents/Resources/SpliX \
         /Library/Printers/PPDs/Contents/Resources/SpliX-*.ppd.gz
  pkgutil --forget com.boredjar.splix-macos >/dev/null 2>&1 || true
  launchctl kickstart -k system/org.cups.cupsd
  echo "SpliX for macOS uninstalled"
}
main "$@"

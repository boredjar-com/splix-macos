#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Builds the double-click installer: build/SpliX-macOS-<ver>.pkg
#   component pkg (files + postinstall) wrapped by productbuild with welcome / license /
#   conclusion panes. The postinstall runs splix-autosetup.sh so users never need Terminal.
# Sign + notarize afterwards with macos/sign-notarize.sh (needs a Developer ID Installer cert).
set -euo pipefail
TOP="$(cd "$(dirname "$0")/.." && pwd)"
# VERSION is this package's own number: X.Y.Z for a release, X.Y.Z-label for a test or
# development build. With no argument it is the newest CHANGELOG.md heading plus "-dev".
if [ $# -ge 1 ]; then
  VER="$1"
else
  first="$(grep -m1 '^## ' "$TOP/CHANGELOG.md")"
  VER="$(printf '%s\n' "$first" | sed -n 's/^## \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\([^0-9.].*\)\{0,1\}$/\1/p')"
  [ -n "$VER" ] || { echo "the first '## ' heading in CHANGELOG.md does not start with X.Y.Z ('$first'); give the version as an argument" >&2; exit 1; }
  VER="$VER-dev"
fi
if ! printf '%s\n' "$VER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$'; then
  echo "version '$VER' is not in the expected format X.Y.Z (release) or X.Y.Z-label (test build), e.g. 3.0.0" >&2; exit 1
fi
PKGVER="${VER%%-*}"        # Installer wants a numeric version, e.g. 3.0.0
SPLIXVER="$(basename "$(ls -d "$TOP"/third_party/splix-[0-9]* | head -1)")"; SPLIXVER="${SPLIXVER#splix-}"
STAGE="$TOP/build/pkgroot"; SCRIPTS="$TOP/build/pkgscripts"; RES="$TOP/build/pkgres"
# A checkout inside iCloud Drive (or a Finder "duplicate") can bring files back into build/ppds
# as "name 2.ppd.gz" after the folder was wiped and rebuilt. Every file there becomes a driver
# in the package, so anything that is not a plain model name stops the build.
for p in "$TOP/build/ppds/"*.ppd.gz; do
  case "$(basename "$p")" in
    *[!A-Za-z0-9._-]*) echo "unexpected file in build/ppds: '$(basename "$p")' (an iCloud or Finder duplicate?). Remove it and run again." >&2; exit 1 ;;
  esac
done
rm -rf "$STAGE" "$SCRIPTS" "$RES"
mkdir -p "$STAGE/Library/Printers/SpliX" "$STAGE/Library/Printers/PPDs/Contents/Resources" "$SCRIPTS" "$RES"
# cp -X: no extended attributes. (Under a process with com.apple.provenance tracking, i.e. apps
# launched from Finder, macOS re-adds that xattr and pkgbuild stores harmless ._ entries; a plain
# Terminal or CI build is clean.)
cp -X "$TOP/build/rastertoqpdl" "$STAGE/Library/Printers/SpliX/rastertoqpdl"
cp -X "$TOP/macos/splix-autosetup.sh" "$STAGE/Library/Printers/SpliX/splix-autosetup.sh"
cp -X "$TOP/macos/uninstall.sh" "$STAGE/Library/Printers/SpliX/splix-uninstall.sh"
cp -X "$TOP/macos/splix-queues.sh" "$STAGE/Library/Printers/SpliX/splix-queues.sh"
cp -X "$TOP/assets/SpliX.icns" "$STAGE/Library/Printers/SpliX/SpliX.icns"
# AirPrint bridge. Only files in the driver's folder: the LaunchDaemon is registered by the
# first "splix-airprint on", never by installing, so a Mac that does not use it gets nothing.
AIRPRINT_PLIST=com.boredjar.splix-macos.airprint.plist
for f in splix-airprint splix-airprint-service splix-airprint-job splix-airprint-lib.sh "$AIRPRINT_PLIST"; do
  cp -X "$TOP/macos/airprint/$f" "$STAGE/Library/Printers/SpliX/$f"
done
# The signed program launchd starts; it runs splix-airprint-service (see macos/airprint/launcher.c).
cp -X "$TOP/build/splix-airprint-launcher" "$STAGE/Library/Printers/SpliX/splix-airprint-launcher"
# Which release this is, one line; build/VERSION is the same text (release.yml uses it as the title).
echo "SpliX for macOS $VER (SpliX $SPLIXVER)" > "$TOP/build/VERSION"
cp -X "$TOP/build/VERSION" "$STAGE/Library/Printers/SpliX/VERSION"
chmod 755 "$STAGE/Library/Printers/SpliX/"*
chmod 644 "$STAGE/Library/Printers/SpliX/VERSION"
chmod 644 "$STAGE/Library/Printers/SpliX/$AIRPRINT_PLIST"
# Flat layout: Apple's cups-driverd ignores subfolders, "Select Software…" would not list them.
for p in "$TOP/build/ppds/"*.ppd.gz; do cp -X "$p" "$STAGE/Library/Printers/PPDs/Contents/Resources/SpliX-$(basename "$p")"; done
chmod 644 "$STAGE/Library/Printers/PPDs/Contents/Resources/"SpliX-*.ppd.gz
cat > "$SCRIPTS/postinstall" <<'POST'
#!/bin/bash
chown -R root:wheel /Library/Printers/SpliX /Library/Printers/PPDs/Contents/Resources/SpliX-*.ppd.gz
chmod 755 /Library/Printers/SpliX/rastertoqpdl /Library/Printers/SpliX/splix-autosetup.sh /Library/Printers/SpliX/splix-uninstall.sh /Library/Printers/SpliX/splix-queues.sh
chmod 755 /Library/Printers/SpliX/splix-airprint /Library/Printers/SpliX/splix-airprint-service /Library/Printers/SpliX/splix-airprint-job /Library/Printers/SpliX/splix-airprint-lib.sh /Library/Printers/SpliX/splix-airprint-launcher
chmod 644 /Library/Printers/SpliX/SpliX.icns /Library/Printers/SpliX/VERSION /Library/Printers/SpliX/com.boredjar.splix-macos.airprint.plist
rm -rf /Library/Printers/PPDs/Contents/Resources/SpliX   # legacy subfolder layout
launchctl kickstart -k system/org.cups.cupsd || true
sleep 2
/Library/Printers/SpliX/splix-autosetup.sh || true
# AirPrint bridge: a fresh install registers nothing. Where it was set up before (an upgrade,
# or a Homebrew upgrade, which uninstalls first), register the service again so it stays on.
if [ -d "/Library/Application Support/SpliX/AirPrint/enabled" ]; then
  /Library/Printers/SpliX/splix-airprint register || true
fi
exit 0
POST
chmod 755 "$SCRIPTS/postinstall"
pkgbuild --root "$STAGE" --scripts "$SCRIPTS" --identifier com.boredjar.splix-macos --version "$PKGVER" \
  --install-location / --ownership recommended "$TOP/build/SpliX-component.pkg"
cp -X "$TOP/macos/pkg/welcome.html" "$TOP/macos/pkg/conclusion.html" "$TOP/macos/pkg/license.txt" "$TOP/macos/pkg/background.png" "$RES/"
sed "s/__VERSION__/$PKGVER/" "$TOP/macos/pkg/distribution.xml" > "$TOP/build/distribution.xml"
productbuild --distribution "$TOP/build/distribution.xml" --resources "$RES" --package-path "$TOP/build" \
  "$TOP/build/SpliX-macOS-$VER.pkg"
rm -f "$TOP/build/SpliX-component.pkg"
echo "built $TOP/build/SpliX-macOS-$VER.pkg (unsigned; run macos/sign-notarize.sh to sign + notarize)"

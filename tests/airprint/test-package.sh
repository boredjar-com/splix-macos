#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Packaging: the installer carries the AirPrint bridge but registers nothing on a fresh install,
# an upgrade carries AirPrint across, and the uninstaller removes all of it.
. "$(dirname "$0")/harness.sh"; new_sandbox
VER=0.0.0-test; PKG="$TOP/build/SpliX-macOS-$VER.pkg"
LABEL=com.boredjar.splix-macos.airprint
# make-pkg.sh rewrites build/VERSION; it is put back afterwards (or removed if there was none),
# so a test run after sign-notarize.sh does not leave publish.sh a VERSION that is not the
# signed package's.
if [ -f "$TOP/build/VERSION" ]; then cp -p "$TOP/build/VERSION" "$SANDBOX/VERSION.before"; else : > "$SANDBOX/VERSION.absent"; fi
test_cleanup() {
  rm -f "$PKG" "$TOP/build/ppds/ml2160 2.ppd.gz"
  if [ -f "$SANDBOX/VERSION.before" ]; then cp -p "$SANDBOX/VERSION.before" "$TOP/build/VERSION"
  elif [ -f "$SANDBOX/VERSION.absent" ]; then rm -f "$TOP/build/VERSION"; fi
}
[ -x "$TOP/build/rastertoqpdl" ] || { echo "$T_NAME: build first: ./macos/build.sh"; exit 1; }

# This checkout may live in iCloud Drive, which brings files back as "name 2.ext" after a build
# folder is wiped and rebuilt. Such a copy must stop the packaging, not ship as an extra driver.
cp "$TOP/build/ppds/ml2160.ppd.gz" "$TOP/build/ppds/ml2160 2.ppd.gz"
out="$("$TOP/macos/make-pkg.sh" "$VER" 2>&1)"; assert_status "a stray duplicate PPD stops the packaging" 1 test $? -eq 0
assert_contains "and says which file" "$out" "ml2160 2.ppd.gz"
assert_status "no package was produced" 1 test -e "$PKG"
rm -f "$TOP/build/ppds/ml2160 2.ppd.gz"

for bad in 3.0 v3.0.0; do
  out="$("$TOP/macos/make-pkg.sh" "$bad" 2>&1)"; assert_status "version '$bad' is refused" 1 test $? -eq 0
  assert_contains "'$bad': says the expected format" "$out" "X.Y.Z"
  assert_status "'$bad': no package was produced" 1 test -e "$TOP/build/SpliX-macOS-$bad.pkg"
done

assert_status "package builds" 0 "$TOP/macos/make-pkg.sh" "$VER"
pkgutil --expand-full "$PKG" "$SANDBOX/expanded" >/dev/null 2>&1
payload="$(find "$SANDBOX/expanded" -type d -name Payload | head -1)"
postinstall="$(find "$SANDBOX/expanded" -type f -name postinstall | head -1)"
dir="$payload/Library/Printers/SpliX"
mode() { stat -f %Lp "$1" 2>/dev/null; }
line_of() { grep -n -F -- "$2" "$1" | head -1 | cut -d: -f1; }       # line number of the first match
before() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]; }

for f in splix-airprint splix-airprint-service splix-airprint-job splix-airprint-lib.sh; do
  assert_eq "payload: $f is there, mode 755" 755 "$(mode "$dir/$f")"
  assert_status "payload: $f matches the source" 0 cmp -s "$TOP/macos/airprint/$f" "$dir/$f"
done
assert_eq "payload: splix-queues.sh is there, mode 755" 755 "$(mode "$dir/splix-queues.sh")"
assert_status "payload: splix-queues.sh matches the source" 0 cmp -s "$TOP/macos/splix-queues.sh" "$dir/splix-queues.sh"
assert_eq "postinstall: splix-queues.sh is made executable" 1 "$(grep -c "chmod 755 .*splix-queues.sh" "$postinstall")"
assert_eq "payload: service definition is there, mode 644" 644 "$(mode "$dir/$LABEL.plist")"
assert_eq "payload: VERSION says which release this is" "SpliX for macOS 0.0.0-test (SpliX 2.0.1)" "$(cat "$dir/VERSION" 2>/dev/null)"
assert_eq "payload: VERSION is mode 644" 644 "$(mode "$dir/VERSION")"
assert_contains "installer: Distribution carries the numeric version" "$(cat "$SANDBOX/expanded/Distribution")" 'version="0.0.0"'
assert_eq "payload: the filter is still 755" 755 "$(mode "$dir/rastertoqpdl")"

# The program launchd starts is a small compiled launcher, so that it can carry the project's
# code signature and macOS can say whose background item this is. A script cannot be signed
# that way.
launcher="$dir/splix-airprint-launcher"
assert_eq "payload: launcher is there, mode 755" 755 "$(mode "$launcher")"
archs="$(lipo -archs "$launcher" 2>/dev/null)"
assert_contains "launcher: runs on Apple silicon" "$archs" "arm64"
assert_contains "launcher: runs on Intel" "$archs" "x86_64"
assert_status "launcher: signature verifies" 0 codesign --verify --strict "$launcher"
assert_contains "launcher: signed under the service's identifier" "$(codesign -dv "$launcher" 2>&1)" "Identifier=$LABEL"
assert_eq "service definition starts the launcher" "/Library/Printers/SpliX/splix-airprint-launcher" \
  "$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$dir/$LABEL.plist" 2>/dev/null)"
assert_eq "service definition starts nothing else" 1 "$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments' "$dir/$LABEL.plist" 2>/dev/null | grep -c /)"
# What it does: become "bash <its own folder>/splix-airprint-service", environment included.
mkdir "$SANDBOX/lf"; cp "$launcher" "$SANDBOX/lf/"
printf '#!/bin/bash\necho "ran as $0 with [$*] HOME=$HOME MARK=$MARK shell=$BASH_VERSION" > "%s/launched"\n' "$SANDBOX" > "$SANDBOX/lf/splix-airprint-service"
( cd / && HOME=/some/home MARK=kept "$SANDBOX/lf/splix-airprint-launcher" ); assert_eq "launcher: exit status is the service's" 0 $?
assert_contains "launcher: ran the service beside it" "$(cat "$SANDBOX/launched" 2>/dev/null)" "ran as $SANDBOX/lf/splix-airprint-service with []"
assert_contains "launcher: environment passed through" "$(cat "$SANDBOX/launched" 2>/dev/null)" "HOME=/some/home MARK=kept"
rm -f "$SANDBOX/lf/splix-airprint-service"
"$SANDBOX/lf/splix-airprint-launcher" 2>/dev/null; assert_status "launcher: fails when the service is missing" 1 test $? -eq 0
assert_status "payload: registers no LaunchDaemon" 1 test -e "$payload/Library/LaunchDaemons"
assert_status "payload: creates no state folder" 1 test -e "$payload/Library/Application Support"

assert_status "postinstall parses" 0 bash -n "$postinstall"
auto="$(line_of "$postinstall" 'splix-autosetup.sh ||')"
cond="$(line_of "$postinstall" 'if [ -d "/Library/Application Support/SpliX/AirPrint/enabled" ]')"
reg="$(line_of "$postinstall" '/Library/Printers/SpliX/splix-airprint register')"
assert_status "postinstall: re-registers only where AirPrint was set up" 0 before "$cond" "$reg"
assert_status "postinstall: after the printers are set up" 0 before "$auto" "$cond"
assert_contains "postinstall: a failed registration does not fail the install" "$(sed -n "${reg:-1}p" "$postinstall")" "|| true"
assert_eq "postinstall: service definition is not left executable" 1 "$(grep -c "chmod 644 .*$LABEL.plist" "$postinstall")"

un="$TOP/macos/uninstall.sh"
wipe="$(line_of "$un" 'rm -rf /Library/Printers/SpliX')"
assert_status "uninstall: stops the service first" 0 before "$(line_of "$un" "launchctl bootout system/$LABEL")" "$wipe"
assert_status "uninstall: removes the LaunchDaemon" 0 before "$(line_of "$un" "/Library/LaunchDaemons/$LABEL.plist")" "$wipe"
assert_status "uninstall: removes the state" 0 before "$(line_of "$un" '"/Library/Application Support/SpliX"')" "$wipe"

for f in splix-airprint splix-airprint-service splix-airprint-job splix-airprint-lib.sh "$LABEL.plist"; do
  assert_status "install.sh installs $f" 0 grep -qE "install -o root -g wheel .*airprint/$f\" " "$TOP/macos/install.sh"
done
assert_status "install.sh installs the launcher" 0 grep -qE 'install -o root -g wheel -m 755 .*build/splix-airprint-launcher" ' "$TOP/macos/install.sh"
assert_status "sign-notarize.sh checks the launcher's signature" 0 grep -q 'codesign --verify --strict --verbose=2 "$TOP/build/splix-airprint-launcher"' "$TOP/macos/sign-notarize.sh"
assert_eq "postinstall: launcher is executable" 1 "$(grep -c "chmod 755 .*splix-airprint-launcher" "$postinstall")"
for s in make-pkg.sh install.sh uninstall.sh; do assert_status "$s parses" 0 bash -n "$TOP/macos/$s"; done

assert_contains "installer's last pane tells how to turn it on" "$(cat "$TOP/macos/pkg/conclusion.html")" "sudo /Library/Printers/SpliX/splix-airprint on"
for w in build.yml release.yml; do
  y="$TOP/.github/workflows/$w"
  assert_status "$w runs the AirPrint tests after the smoke test" 0 before "$(line_of "$y" './tests/smoke.sh')" "$(line_of "$y" './tests/airprint.sh')"
done
for w in build.yml release.yml; do
  assert_status "$w runs the queue tests" 0 test -n "$(line_of "$TOP/.github/workflows/$w" './tests/queues.sh')"
done
assert_status "install.sh installs splix-queues.sh" 0 grep -qE 'install -o root -g wheel -m 755 .*macos/splix-queues.sh" ' "$TOP/macos/install.sh"
finish

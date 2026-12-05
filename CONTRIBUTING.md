# Contributing

## Report a tested printer

Open an issue with the template "Printer report" (or a PR editing
`docs/SUPPORTED-PRINTERS.md`). Include macOS version, Mac chip, printer model, connection
type (USB / AirPort Express / Time Capsule / raw IP), the PPD you picked and whether the
page printed correctly (margins, density, blank pages).

## Report a bug

```bash
cupsctl --debug-logging
# reproduce once, then:
grep -a "Job $(lpstat -W completed -o | tail -1 | cut -d- -f2 | awk '{print $1}')" /var/log/cups/error_log > splix-debug.log
cupsctl --no-debug-logging
```

Attach `splix-debug.log` (scrub user names if you care), `sw_vers`, `uname -m` and
`lpoptions -p <queue>`.

## Code

* `third_party/` is vendored upstream code. Do **not** patch it in place; put macOS-specific
  changes in `macos/` (build flags, PPD rewriting) so upstream can be swapped later. A fix to
  SpliX itself goes in `macos/patches/<file>.cpp.patch`, which the build applies to a copy.
* Run `./macos/build.sh` and the tests before a PR. None needs a printer or root, and none
  touches your print queues:
  * `./tests/smoke.sh`: a test page through all 82 PPDs, offline
  * `./tests/duplex.sh`: manual two-sided jobs of 30 to 50 pages finish, in the right page order
  * `./tests/cache-race.sh`: the page cache race, with AddressSanitizer
  * `./tests/airprint.sh`: the AirPrint bridge, in a sandbox, nothing advertised
  * `./tests/queues.sh`: saving and restoring print queues, against stand-ins for CUPS

  The build workflow (`.github/workflows/build.yml`) runs all of them on a GitHub macOS runner.
* Shell scripts: `bash -n` clean and `set -euo pipefail` where it makes sense.
* Commits: plain English, imperative mood.

## Release process (maintainers)

SpliX for macOS has its own version number, `X.Y.Z` (README, "Versions"); the tag is `vX.Y.Z`.
The `-macosN` counter ended with 2.0.1-macos5.

1. The top heading of `CHANGELOG.md` names the version. Between releases it reads
   `## X.Y.Z — unreleased`, and a package built without a version argument (as the CI build
   does: `./macos/make-pkg.sh`) is named `X.Y.Z-dev` after it. For the release, replace
   `unreleased` with the date (`## X.Y.Z — YYYY-MM-DD`) and commit.
2. `git tag -a vX.Y.Z -m "SpliX for macOS X.Y.Z" && git push origin main vX.Y.Z`. CI builds,
   tests and publishes a GitHub release with an **unsigned** package (no signing secrets live
   in CI).
3. On a Mac with the Bored Jar Developer ID certificates and the `splix-notary` notarytool
   profile: `./macos/sign-notarize.sh X.Y.Z`, then
   `gh release upload vX.Y.Z build/SpliX-macOS-X.Y.Z.pkg build/SHA256SUMS.txt --clobber`.
   Apple requires the filter signed with Developer ID Application + hardened runtime + timestamp
   and the package with Developer ID Installer; the script does all of it and staples the ticket.
4. Update the Homebrew cask in `boredjar-com/homebrew-tap` (version and sha256). Its
   `uninstall` stanza must carry `launchctl: "com.boredjar.splix-macos.airprint"` and delete
   `/Library/LaunchDaemons/com.boredjar.splix-macos.airprint.plist`, and its `script` must stay
   `executable: "/bin/bash"` with the inline guard: run
   `/Library/Printers/SpliX/splix-uninstall.sh --keep-settings` only when the installed script
   contains `--keep-settings` (older ones ignore the option and would remove everything), and
   delete the SpliX queues itself only when it does not. If that script fails (a queue could not
   be saved), delete nothing more: the queues stay and work again once SpliX is installed again
   (`brew upgrade` does that right away). Only the `zap` stanza may delete
   `/Library/Application Support/SpliX`; never list that folder under `uninstall`: `brew upgrade`
   runs `uninstall` first, and the folder holds the saved queues and the AirPrint settings that
   the next install brings back.
5. Right after the release, put `## X.Y.Z — unreleased` for the next version on top of
   `CHANGELOG.md` (after 3.0.0, `## 3.0.1 — unreleased`) and commit, so CI builds are named
   after the next version (`3.0.1-dev`), not the released one.

## License

By contributing you agree your changes are licensed under GPL-2.0-only, like the rest of the
repository.

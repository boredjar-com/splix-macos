# Changelog

## 3.0.0 — 2026-12-08

* **Homebrew upgrades keep your print queues.** They are saved before the old version is
  removed and restored by the installer, even when the printer is off. This protects upgrades
  from 3.0.0 on.
* **No second queue for the same printer.** The installer no longer adds a queue for a printer
  when a SpliX queue with the same printer address already exists under another name.
* **Its own version number.** From 3.0.0 on, SpliX for macOS is numbered `X.Y.Z` and shown as
  `SpliX for macOS 3.0.0 (SpliX 2.0.1)`; the `-macosN` counter is retired. The installer carries a
  `VERSION` file, `splix-airprint --version` prints it, and each autosetup run logs it first.
* **A fix to SpliX's page cache for manual two-sided jobs of 31 pages or more.** SpliX keeps 30
  pages in memory and swaps the rest to files in `/tmp`; in a manual two-sided job it then lost
  track of a page on disk and waited for it forever. That happens wherever SpliX can write
  those files, for example when the filter runs outside the print service, as in the new test
  `./tests/duplex.sh`. Upstream SpliX has the same limit (`CACHESIZE=30`). Inside the macOS
  print service it did not show, as far as checked (macOS 27.2.1): the service refuses the
  swap files, SpliX keeps every page in memory, and the 2.0.1-macos5 filter run with the swap
  files refused finishes such jobs too
  ([issue #5](https://github.com/boredjar-com/splix-macos/issues/5)). The fix is in
  `macos/patches/cache.cpp.patch`. In an offline comparison with 2.0.1-macos5 the filter's
  output is byte-identical for jobs that printed before (a test page through all 82 PPDs; the
  ML-2160 one-sided at 1, 5 and 40 pages and manual two-sided at 5, 29 and 30 pages; see
  `docs/TESTING.md`).

## 2.0.1-macos5 — 2026-12-05

* **Print from iPhone and iPad.** A Mac that prints through SpliX can now share its printer
  over AirPrint: `sudo /Library/Printers/SpliX/splix-airprint on` (`off`, `status`). Off by
  default; installing the driver registers no background service. See `docs/AIRPRINT.md`.
* The bridge uses macOS's own `ippeveprinter`, runs under the printing service account, offers
  the iPhone the paper sizes of the print queue, keeps no copy of what is printed and does
  not log job names. Two-sided printing is offered only for printers with a duplexer.
* Each shared printer keeps the same port for good: iPhones remember a printer by its address.
* The installer carries the setting across upgrades; the uninstaller removes the service and
  its state. New tests: `./tests/airprint.sh` (no printer, no root, nothing advertised).
* The release's `SHA256SUMS.txt` lists the bare file name, so `shasum -c` works next to the
  downloaded package.
* **Fixed an occasional crash of the filter** (`Filter failed`), present in every earlier
  release: two threads of SpliX's page cache could use a page's cache entry after the other
  had freed it. In our tests it hit about once in 5,000 one-page jobs run 16 at a time. The
  fix is a patch applied at build time (`macos/patches/cache.cpp.patch`; `third_party/` stays
  unmodified). OpenPrinting's SpliX has half of it since January 2026 (issue #15). New test:
  `./tests/cache-race.sh`.

## 2.0.1-macos4 — 2026-10-17

* Icon: printers added with a SpliX PPD show the SpliX icon in System Settings
  (`*APPrinterIconPath`), and the installer shows it too.
* Upgrading refreshes the PPD of queues that already use SpliX (keeps the page size).
* README rewritten around "Keep your printer. Upgrade your Mac."; PPD validation on CI now
  checks the referenced filter and icon against a staged root.

## 2.0.1-macos3 — 2026-10-17

* The package now installs `/Library/Printers/SpliX/splix-uninstall.sh`; the installer's last
  pane and the README document how to uninstall (script, Homebrew cask, or repo checkout).
* Homebrew cask: `brew install --cask boredjar-com/tap/splix-macos`.

## 2.0.1-macos2 — 2026-10-16

* Double-click installer for people who never open Terminal: welcome / license / conclusion
  panes, and a post-install step (`splix-autosetup.sh`) that detects Samsung printers over USB
  or Bonjour, creates the queue with the right SpliX PPD, picks Letter/A4 from the locale, sets
  the default printer, and repairs queues that still use the Intel-only Samsung driver.
* Release package signed with Developer ID (BORED JAR SL) and notarized by Apple: plain
  double-click install, no Gatekeeper warning. `macos/sign-notarize.sh` rebuilds the filter with
  hardened runtime + secure timestamp, signs the package and staples the notarization ticket.
* Package identifier `com.boredjar.splix-macos`; numeric Installer version derived from the tag.

## 2.0.1-macos1 — 2026-10-16

* First release. SpliX 2.0.1 `rastertoqpdl` built as a universal arm64 + x86_64 macOS binary,
  JBIG-KIT 2.1 linked statically.
* 82 PPDs rewritten for macOS: Apple `cgpdftoraster` → `rastertoqpdl`, absolute filter path,
  `(SpliX)` NickName, `*1284DeviceID` for Samsung models so Add Printer auto-matches.
* Installer scripts, `.pkg` builder, offline smoke test, CI workflow.
* PPDs installed flat as `Resources/SpliX-<model>.ppd.gz`: Apple's `cups-driverd` does not
  scan subfolders, so a subfolder layout is invisible to "Select Software…".
* Verified: Samsung ML-2160 over USB and via AirPort Express (socket://) on macOS 27.0.1
  (Apple Silicon); install, upgrade and uninstall cycles; see `docs/TESTING.md`.
* Documented: why Samsung's driver dies on macOS 27, why toner levels are unavailable.

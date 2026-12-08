# Verification log

What was actually exercised on macOS 27.0.1 (26A434), Apple Silicon, CUPS 2.3.4, with a
Samsung ML-2160 (QPDL v3). Add your own runs via the "Printer report" issue template.

| Scenario | How | Result |
|----------|-----|--------|
| Vendor driver on macOS 27 (baseline) | queue with Samsung PPD, `lp test.pdf` | `Filter failed`, `com.apple.badarch-error` |
| Offline pipeline, all 82 PPDs | `./tests/smoke.sh` (PDF → `cgpdftoraster` → `rastertoqpdl`) | 82 / 82 pass, valid PJL/QPDL framing |
| PPD validity | `cupstestppd -W all` on every generated PPD | all pass |
| AirPort Express, raw port 9100 | `socket://AirPort-Express.local:9100` | page printed, job `completed`, 1 sheet, 14 s |
| USB direct | `usb://Samsung/ML-2160%20Series?serial=…` | page printed, job `completed`, 8 s |
| AirPort Express, Apple protocol | `dnssd://…_riousbprint._tcp.local./` (resolves to `riousbprint://AirPort-Express.local.:10000/…`) | page printed, job `completed`, 1 sheet, 10 s |
| Script install | `sudo ./macos/install.sh --add-printer …` | filter + 82 PPDs installed, queue created |
| Package install / upgrade | `installer -pkg build/SpliX-macOS-2.0.1.pkg -target /` | success, `cups-driverd` lists all 82 `(SpliX)` models |
| Uninstall | `sudo ./macos/uninstall.sh` | filter, PPDs and SpliX queues removed |
| Installer auto-setup, clean machine | no queues, printer on AirPort, `installer -pkg …macos2.pkg` | queue `Samsung_ML-2160` created with `SpliX-ml2160.ppd.gz`, A4 (es_ES locale), set as default; test page printed |
| Installer repairs vendor queue | queue created with the Samsung PPD, then install | queue switched to the SpliX PPD, logged in `/Library/Printers/SpliX/autosetup.log` |
| "Select Software…" visibility | `lpinfo -m \| grep '(SpliX)'` | 82 entries **only with the flat layout**; a `Resources/SpliX/` subfolder is ignored by Apple's `cups-driverd` |
| Add Printer auto-match | plug USB printer with Samsung driver still installed | macOS auto-picks the **vendor** PPD (broken). Choose the `(SpliX)` one manually, or uninstall the Samsung driver |
| Supply levels, AirPort and USB | raw PJL + CUPS command filter probe | not available on this engine, see `SUPPLY-LEVELS.md` |

Caveats worth knowing:

* The AirPort Express accepts a single TCP connection to port 9100 (`qtotal=1`) and resets
  back-to-back connections. CUPS copes (`printer-error-policy=retry-job`), hand-written
  tools must pace themselves (≥ 12 s between connections).
* Debug logging (`cupsctl --debug-logging`) is the only way to see the filter's `DEBUG:`
  lines in `/var/log/cups/error_log`.


## AirPrint bridge

### Proven by hand before the bridge was written (2026-12-04)

macOS 27.2.1, an iPhone, the Samsung ML-2160 behind an AirPort Express. Each run used a
temporary `ippeveprinter` started by hand, forwarding to the existing queue with `lp`.

| Scenario | Result |
|----------|--------|
| iPhone finds an `ippeveprinter` advertised with `-r _print,_universal` | found, connects over `ipps://` |
| A document from the iPhone | arrives as `application/pdf`; printed, matches the preview |
| A photo from the Photos app | arrives as `application/pdf`; printed correctly |
| No printer details given to `ippeveprinter` | it advertises US Letter and iOS lays the page out as Letter; with `-P <queue PPD>` it is A4 |
| The same, run by launchd as `_lp` with its own `HOME` | works: TLS, Bonjour, job queued as `_lp` |
| PPD copy without the Duplex option | "double-sided" no longer offered on the iPhone |
| 2 pages per sheet, forwarded with plain `lp` | iOS sends a landscape page; printed unrotated and cut off |
| 2 pages per sheet, forwarded with `lp -o fit-to-page` | rotated, matches the preview |

### Automated

`./tests/airprint.sh` (run by both CI workflows; passes on macOS 27.2.1 and on GitHub's macOS 26 runner): the command's state handling, the job handler (including
hostile job names and values), the PPD copy for all 82 PPDs, a real `ippeveprinter` bridge on a
local port receiving a job over IPP, the supervisor (port taken, printer deleted, bridge
crashing, stale files), the package contents, and a guard that Apple's `cgpdftoraster` still
rotates a landscape page with `fit-to-page` without resizing it.

### Acceptance of the packaged bridge

Run on 2026-12-04: macOS 27.2.1 (Apple silicon, FileVault on), an iPhone, a Samsung ML-2160 behind an AirPort Express, package built from this branch with the Developer ID binaries. Empty results were not run.

| Case | Expected | Result |
|------|----------|--------|
| Fresh install | Printer not visible on the iPhone; no service, no state folder, no background item | pass: package installed as an upgrade; no LaunchDaemon, no `/Library/Application Support/SpliX`, no bridge process; `status` says `off` |
| First `on` | Asks for the administrator password once | pass: without root it exits 4 and creates nothing; with the password it creates the state folders (`enabled` root:admin 775; `service` root:wheel 755 with `home` and `spool` _lp 700, `log`, `ppd`, `run` _lp 755), registers the LaunchDaemon and the bridge is up in under 6 s as `_lp`, started by the signed launcher, on port 8631, advertised with `_universal`, TLS answering |
| Background-item notice shown by macOS at first `on` | Record its exact text and how the item is named under Login Items | macOS 27.2.1, Spanish: "Actividad en segundo plano de las apps. El software de BORED JAR SL puede ejecutarse en segundo plano. Puedes gestionar la actividad en segundo plano en el panel «Ítems de inicio y extensiones»." The launcher's Developer ID signature is what names it |
| Print a document | Matches the preview | pass: two documents printed from the iPhone through the installed bridge (queue jobs 110 and 111, one A4 sheet each, forwarded with `fit-to-page` and `media=A4`); reported as matching the preview |
| `off`, then `on` again | No password | pass, no password: `off` leaves no marker, no process and nothing advertised (launchd: not running, last exit 0); `on` brings the bridge back in under 6 s |
| 2 pages per sheet | Rotated, matches the preview | reported fine; not identifiable in the queue's records (the iPhone lays the sheet out itself). Confirmed on paper earlier the same day with the same forwarding (`fit-to-page`) |
| A photo | Matches the preview | reported fine: two large PDFs (6.2 MB and 0.6 MB), one sheet each (jobs 112 and 113), from the iPhone and an iPad |
| 2 copies | Two sheets | pass: the iPhone sends `copies=2`; the Mac's queue got it and printed two sheets (job 119) |
| Pages 2–3 of a longer document | Only those pages | pass: an 8-page document printed whole on 8 sheets (job 117), then pages 2–3 as 2 sheets (job 118). The iPhone sends no page range: it cuts the PDF itself. Which pages came out was checked by eye |
| Change the queue's default paper with `lpadmin -p QUEUE -o PageSize=Letter`, print, and set it back | The iPhone lays the page out for the new paper within seconds | pass (bridge side): after `lpadmin … -o PageSize=Letter` the bridge reported `na_letter_8.5x11in` within 7 s, and A4 again after setting it back. Not printed from the iPhone in Letter |
| Name shown on a device that had used another printer at the same address | (found during this run) | An iPhone and an iPad that had used the morning's hand-started test printer on port 8631 kept showing its name, "Samsung ML-2160 (prueba SpliX)", after selecting the new one; the bridge itself reported only the new name. With the bridge moved to port 8632 both showed "Samsung ML-2160 AirPrint". iOS keys a remembered printer by address. Consequence: each printer now keeps its port for good, and the default first port is 8632 |
| Rename the printer in Printers & Scanners (try a name with an apostrophe), `off` and `on` | The iPhone shows the new name in full | pass (name side), done with `lpadmin -D` and a description holding an apostrophe and an accented letter: `lpoptions` prints it wrapped in single quotes with the apostrophe unescaped, and the bridge's name keeps it whole. Not checked on the iPhone; description restored |
| Restart the Mac, log in, log out, then print | Printer visible at the login window, prints | pass: after the restart the service started on its own, on the same port (8632) and with no early exits in the log, and a job from the iPhone printed. The iPhone first said this was not the printer it knew and asked whether to trust it: the full uninstall and reinstall earlier in this run had deleted the bridge's certificate, and a new one was made on the first encrypted connection afterwards. The certificate stays the same when the service is stopped and started; whether it also survives a restart of the Mac was not checked separately |
| Remove the programs and queues the way the Homebrew cask's `uninstall` does, then install the package | Still on afterwards | pass: service unregistered, queue, receipt and files removed, state folder left alone; after installing again the installer re-created the queue (same device URI, PPD identical) and re-registered the service, and the printer was shared again on the same port and under the same name without anyone running `on` |
| `off` | Printer gone from the iPhone within seconds; no bridge process left | pass on the Mac: within 4 s no marker, no process, nothing advertised. Not watched on the iPhone |
| Upgrade the package while on | Still on afterwards | pass: still on, service restarted on the new scripts within 1 s, new name advertised and the old one gone |
| Uninstall | No service, no files, not visible | pass, run with the bridge on: no driver folder, no PPDs, no LaunchDaemon, no state folder, launchd no longer knows the service, no process, nothing advertised, port closed, receipt gone, queue removed |
| Idle cost with one printer shared | A few MB per process, 0.0% CPU | supervisor 2.0 MB resident and 0.02 s of CPU in 60 s; bridge 3.1 MB and no CPU |

### Release 2.0.1-macos5 (2026-12-05)

Same Mac (macOS 27.2.1), iPhone and printer. The package is the signed and notarized one that
was published.

| Case | Expected | Result |
|------|----------|--------|
| Install the package over the earlier test build, with AirPrint on | Patched filter in place, still on | pass: the installed filter is byte-identical to the package's; still on, same port (8632), same certificate |
| One page from the Mac (Chrome), one-sided | Prints | pass (job 121) |
| One page from the iPhone through the bridge | Prints | pass (job 122, A4, `fit-to-page`) |
| Two-sided (manual duplex) on paper | Prints | not run. Covered offline only: the filter's output is byte-identical before and after the cache fix for manual-duplex jobs |
| `brew upgrade --cask splix-macos` from 2.0.1-macos3, AirPrint on, the AirPort Express advertising no printer at that moment | Still on afterwards | partial: the upgrade succeeded, but the old cask's `uninstall` removed the queue and the installer, finding no printer, did not create it again; `status` said `on (queue missing)`. After `sudo /Library/Printers/SpliX/splix-autosetup.sh`, with the printer advertised again, the queue came back (A4) and the service started the bridge within 3 s, on port 8632 and with the same certificate, without running `on` |

## Release 3.0.0

### Filter output compared with 2.0.1-macos5 (offline, 2026-12-05)

macOS 27.2.1, Apple silicon, no printer. The 2.0.1-macos5 filter was built from the tag
`v2.0.1-macos5` (its PPDs are the same as 3.0.0's). Each pair of filters ran on the same CUPS
raster file with the same arguments and the same PPD, and their output was compared with `cmp`.

| Case | Reference | Result |
|------|-----------|--------|
| Jobs that printed before: the one-page test page through all 82 PPDs (A4); the ML-2160 one-sided at 1, 5 and 40 pages (A4); the ML-2160 manual two-sided at 5, 29 and 30 pages (A4, `Duplex=DuplexNoTumble`) | the 2.0.1-macos5 filter | byte-identical: 88 identical, 0 different; every run of both filters exited 0 |
| Jobs that hung before: the ML-2160 manual two-sided at 31, 32, 33, 50 and 70 pages | the 2.0.1-macos5 sources built with `CACHESIZE=100`, so that no page is swapped to disk (the 2.0.1-macos5 filter itself hangs at 31, 32, 33 and 50 pages under `./tests/duplex.sh`) | byte-identical: the fixed filter, which keeps 30 pages in memory and swaps the rest, prints what the unlimited cache prints |

### Install and print over USB on an Intel Mac (2026-12-08)

macOS 26.7.3 (25G342), Intel (x86_64), Samsung ML-2160 on a USB cable. The development package
`SpliX-macOS-3.0.0-dev.pkg`, unsigned, was built from the 3.0.0 development tree on an Apple
silicon Mac that cannot run Intel programs, so this is the first time the x86_64 half of the
filter ran. Before the install the Mac had no SpliX and no Samsung driver, and two print
queues: an office AirPrint printer and the same ML-2160 as shared by another Mac.

| Scenario | How | Result |
|----------|-----|--------|
| Package install | `sudo installer -pkg SpliX-macOS-3.0.0-dev.pkg -target /` | receipt `com.boredjar.splix-macos` 3.0.0, 82 PPDs; `VERSION`, `splix-airprint --version` and the first line of `autosetup.log` say `SpliX for macOS 3.0.0-dev (SpliX 2.0.1)` |
| Installer auto-setup over USB | printer connected and on before the install | queue `Samsung_ML-2160` created for `usb://Samsung/ML-2160%20Series?serial=…` with `SpliX-ml2160.ppd.gz`, A4 (`en_ES` locale) |
| Queues that were already there | `lpstat -v` and each queue's PPD, before and after | both unchanged |
| Print over USB | `lp -d Samsung_ML-2160` with the one-page test PDF | page printed correctly, job `completed` |
| Uninstall | `sudo /Library/Printers/SpliX/splix-uninstall.sh` | queue `Samsung_ML-2160` removed; the two earlier queues still there |

Seen in the same run:

* Auto-setup also counted the AirPrint bridge of another Mac on the network as a Samsung
  printer (`no SpliX PPD for Samsung 'ML-2160 (SpliX)'` in the log). It made no queue for it
  (issue #2).
* The default printer that `lpstat -d` shows to the user was the shared queue before the
  install, the new queue after the install and the print, and none after the uninstall.
  Whether the installer or macOS's "last printer used" setting moved it was not established
  (issue #3).

Not tried on Intel: manual two-sided printing, the AirPrint bridge, a signed package opened
with a double-click, Homebrew.

### Long jobs through the print service (2026-12-08)

macOS 27.2.1 (26B131), Apple silicon, the signed 3.0.0 package installed, no printer: a
temporary queue with the ML-2160 PPD and a `socket://127.0.0.1` address, with `nc` writing what
arrives to a file.

| Case | Result |
|------|--------|
| 40 pages, manual two-sided (`Duplex=DuplexNoTumble`) | job `completed`, 40 impressions; the bytes received are the same as the filter produces outside the print service for the same file, where the page order is checked (even pages from 40 down to 2, then odd pages from 1 up) |
| 40 pages, one-sided | job `completed`, 40 impressions; same bytes as outside the print service |
| SpliX's swap files (`/tmp/splixV2-page*`) | refused by the print service in both jobs: `SpliX Cannot swap a page into disk (1)` in the CUPS error log, 9 times in the two-sided job and 4 times in the one-sided one, and no such file was seen. SpliX keeps those pages in memory (issue #5) |

What this means for the manual two-sided fix of 3.0.0: the hang needs a page on disk, so it
does not show inside the print service on this macOS. Each filter was also run by hand on
manual two-sided jobs with writes to `/tmp` refused (`sandbox-exec`), which gives the same 9
errors for the 40-page job as the print service did:

| Filter | Swap files | Result |
|--------|------------|--------|
| 2.0.1-macos5, from the published package | refused | 31, 40 and 50 pages finish, 3 runs each, with the same bytes as 3.0.0 |
| 3.0.0 | refused | 31, 40 and 50 pages finish, with the same bytes as with swap files allowed |
| 2.0.1-macos5 | allowed | 40 pages: hangs (stopped after 30 s) |
| 3.0.0 | allowed | 31, 40 and 50 pages finish in the right page order (what `tests/duplex.sh` checks) |

Not checked: whether macOS 12 to 26 refuse the swap files too, the 2.0.1-macos5 filter inside
the print service itself, and paper.

# Troubleshooting

## Read the real error

```bash
cupsctl --debug-logging
lp -d <queue> somefile.pdf        # or print anything from any app
grep -a "Job $(lpstat -W completed -o | tail -1 | awk '{print $1}' | sed 's/.*-//')" /var/log/cups/error_log | grep -iE 'SpliX|rastertoqpdl|ERROR|CRIT|badarch|insecure'
cupsctl --no-debug-logging
```

## Symptoms and fixes

| Symptom | Cause | Fix |
|---------|-------|-----|
| `Filter failed`, `com.apple.badarch-error` | Queue still uses the Samsung (Intel) PPD | Delete the queue, re-add it choosing a **(SpliX)** PPD |
| `File ... has insecure permissions` | Filter not root-owned or group/world writable | `sudo chown root:wheel /Library/Printers/SpliX/rastertoqpdl && sudo chmod 755 ...` |
| `Unable to locate printer` / `Connecting to printer…` forever | Hostname or port wrong | `lpinfo -v`; for AirPort use `socket://AirPort-Express.local:9100` or the `dnssd://...riousbprint...` URI |
| Printer busy for one job, next job stuck | AirPort allows a single connection (`qtotal=1`) | Wait; CUPS retries. `lpadmin -p Q -o printer-error-policy=retry-job` |
| Page cut on one side / shifted | Paper size mismatch | Set `PageSize` in the queue to match the tray: `lpadmin -p Q -o PageSize=A4` |
| Black page or garbage | Wrong QPDL version for the model | Try the sibling PPD (e.g. `ml2165` vs `ml2160`); report it |
| SpliX model missing in *Select Software…* | cupsd PPD cache stale | `sudo launchctl kickstart -k system/org.cups.cupsd` |
| Supply Levels: "Information not available" | Expected, see `docs/SUPPLY-LEVELS.md` | — |

## AirPrint (iPhone and iPad)

Start with `/Library/Printers/SpliX/splix-airprint status`. Background: [AIRPRINT.md](AIRPRINT.md).

| Symptom | Cause | Fix |
|---------|-------|-----|
| The printer is not in the iPhone's list, `status` says `off` | AirPrint is not turned on | `sudo /Library/Printers/SpliX/splix-airprint on` |
| Not in the list, `status` says `on` | The Mac is asleep, or the iPhone is on another network (guest Wi-Fi, mobile data) | Wake the Mac; put both on the same network |
| `status` says `on (not running)` for more than a few seconds | The background item was switched off in macOS, or the bridge cannot start (the log says `exited after 0s`) | **System Settings → General → Login Items & Extensions**: switch the **BORED JAR SL** item back on, then `splix-airprint off` and `on` |
| `status` says `on (queue missing)` | The printer was removed from the Mac | Add it back under the same name, or `splix-airprint off` |
| The iPhone says the job was sent, nothing prints | The job is waiting in the Mac's print queue (printer off, out of paper, jammed) | **System Settings → Printers & Scanners**, open the printer's queue |
| The iPhone reports an error when printing | The Mac's queue refused the job, or the format is not PDF or JPEG | Look at the last lines of `/Library/Application Support/SpliX/AirPrint/service/log/service.log`. A title longer than about 245 bytes is refused: rename and print again |
| The iPhone shows the printer under an old name, even after selecting it again | iOS remembers a printer by its address and keeps the name it first saw there | On the iPhone: ⓘ next to the printer → Forget This Printer, then select it again |
| The iPhone says this is not the usual printer and asks whether to trust it | The bridge's certificate changed, which happens after a full uninstall and reinstall | Accept once. If it appears without having reinstalled, check that nobody else on the network shares a printer under the same name |
| `on` says this macOS has no `ippeveprinter` | The macOS version does not ship the tool the bridge needs | Not supported on that macOS |
| The page comes out in the wrong paper size | The queue's default paper is not the paper in the tray | `sudo lpadmin -p QUEUE -o PageSize=A4` (or `Letter`…); the bridge follows within seconds |

## Offline test without a printer

```bash
./tests/smoke.sh
```

Runs PDF → `cgpdftoraster` → `rastertoqpdl` for every PPD and checks the PJL/QPDL framing.

## Manually run the filter on a file

```bash
export PPD=/tmp/ml2160.ppd; gunzip -c /Library/Printers/PPDs/Contents/Resources/SpliX-ml2160.ppd.gz > $PPD
/usr/libexec/cups/filter/cgpdftoraster 1 me test 1 "PageSize=A4" file.pdf > /tmp/job.ras
/Library/Printers/SpliX/rastertoqpdl 1 me test 1 "PageSize=A4" /tmp/job.ras > /tmp/job.qpdl
nc AirPort-Express.local 9100 < /tmp/job.qpdl        # sends the raw job to the printer
```

# Print from iPhone and iPad (AirPrint)

iPhones and iPads cannot install printer drivers. They print only to AirPrint printers, and the
printers this project supports are not AirPrint printers. A Mac that already prints to one of
them through SpliX can stand in between: it appears on the network as an AirPrint printer,
takes the job from the iPhone and passes it to its own print queue.

This is **off by default**. Nothing is shared, and nothing runs, until you turn it on.

## What you need

- A Mac with a printer that uses the SpliX driver (it shows as **Samsung … (SpliX)** in
  Printers & Scanners).
- That Mac **switched on and awake**. When it sleeps or is off, the printer disappears from
  the iPhone.
- The iPhone or iPad on the same network as the Mac.

## Turn it on, off, and check it

```bash
sudo /Library/Printers/SpliX/splix-airprint on        # share every SpliX printer
/Library/Printers/SpliX/splix-airprint status         # what is shared, and under which name
/Library/Printers/SpliX/splix-airprint off            # stop sharing
```

To share only one printer, name its queue: `splix-airprint on Samsung_ML-2160`. The queue names
are the first column of `status`.

**The first time** on each Mac the command needs `sudo` and your password once: that is when
it registers its background service with macOS. macOS shows a notice that software from
BORED JAR SL can run in the background; it is listed, and can be switched off, under
System Settings → General → Login Items & Extensions. From then on an administrator account
can run `on` and `off` without `sudo`.

After `on`, open the print dialog on the iPhone (Share → Print) and choose the printer. It
takes a few seconds to appear.

`status` shows one line per printer:

```
PRINTER                    AIRPRINT             IPHONE AND IPAD SEE
Samsung_ML-2160            on                   Samsung ML-2160 AirPrint @ Office Mac
```

| AIRPRINT column | Meaning |
|---|---|
| `on` | Shared and running |
| `on (not running)` | Marked as shared, but its bridge is not running: see [Troubleshooting](TROUBLESHOOTING.md) |
| `on (queue missing)` | You shared a printer and later removed it from the Mac. Sharing resumes if you add it back under the same name; `off` clears it |
| `off` | Not shared |

## The name iPhones see

`<printer> AirPrint @ <name of the Mac>`, for example `Samsung ML-2160 AirPrint @ Office Mac`.
"AirPrint" tells this entry apart from the same printer where it is also listed directly (on a
Mac, under its own name); the Mac's name is there so that two Macs sharing the same model can
be told apart.

`<printer>` is the name you gave the printer in Printers & Scanners, or its model when you
never renamed it. After renaming a printer, turn AirPrint off and on again to update the name.
The iPhone's own list leaves out the `@ …` part and shows `Samsung ML-2160 AirPrint`.

An iPhone or iPad remembers a printer by its address (this Mac and a port number), not by its
name, and keeps showing the name the printer had when it first used it. So after you rename a
printer or the Mac, a device that had already printed to it goes on showing the old name, and
selecting the printer again does not change that. On that device, tap ⓘ next to the printer in
the list, choose Forget This Printer, and select it again.

## Limits

- **Anyone on your network can print** to a shared printer, without a password, for as long as
  it is on. This is the same exposure as macOS's own Printer Sharing. Do not turn it on on a
  network you do not trust.
- **The Mac must be on and awake.** On a Mac with FileVault, someone must also unlock the disk
  after a restart; after that it keeps working even if they log out.
- **iPhone and iPad only.** Other devices may find the printer, but nothing is done or tested
  for them.
- **PDF and JPEG only.** In the tests the iPhone sent PDF for documents and for photos; JPEG
  is accepted as well. A job in any other format is refused with a message.
- **Very long titles.** A job whose title is longer than about 245 bytes is refused before it
  reaches the print queue (a limit of `ippeveprinter`). Rename the document or page and print
  again.
- **Two-sided printing** is offered only for printers that have a duplexer. That path has not
  been tested on a real duplex printer.
- **Print quality** chosen on the iPhone is ignored; the printer's own settings on the Mac
  apply.
- **No toner level or printer status** on the iPhone. If the printer is off or jammed, the job
  waits in the Mac's print queue, exactly like a job printed from the Mac.
- **Tested on macOS 27.2.1 only.** The bridge relies on `/usr/bin/ippeveprinter`, which Apple
  ships with macOS; on a macOS without it, `splix-airprint on` says so and does nothing.
- If the macOS firewall is set to block incoming connections, iPhones may see the printer and
  fail to print. This has not been tested.

## What it costs the Mac

Nothing until you turn it on: no background service is registered by installing the driver.
While a printer is shared, two small processes run (a supervisor and one bridge per printer),
a few megabytes each, with no measurable CPU use when idle. Turning every printer off stops
them.

## How it works

`splix-airprint on` writes a marker for the printer in
`/Library/Application Support/SpliX/AirPrint/enabled`. A background service, run by macOS under
the printing service account (`_lp`, never root) and started through a small program signed
with the project's Developer ID so that macOS can show whose it is, watches that folder and keeps one
`/usr/bin/ippeveprinter` running per marker. Each one announces the printer over Bonjour as an
AirPrint printer and listens on a TCP port from 8632 upward; a printer keeps the port it was
first given, so that the devices that remember it keep finding the same printer there. When a job arrives it runs
`splix-airprint-job`, which hands the document to the print queue with `lp`; from there it is
an ordinary print job on the Mac.

The bridge tells the iPhone the paper sizes and the default paper of the print queue, so the
iPhone lays the page out for the paper the queue expects. The installer sets that default to
A4 or Letter from the Mac's region. If it is not the paper in the tray, change the queue's
default with `sudo lpadmin -p QUEUE -o PageSize=A4` (or `Letter`…); the bridge follows within a
few seconds.

The bridge keeps no copy of what you print, and while a document is in transit no other
account on the Mac can read it. The service log,
`/Library/Application Support/SpliX/AirPrint/service/log/service.log`, records the time,
format, size, printer and result of each job, and never its name. The job's title is passed to
the Mac's print queue, where it shows like the title of any job printed from the Mac.

## Homebrew

From the first release that includes the bridge, `brew upgrade` keeps your AirPrint setting. `brew uninstall --cask splix-macos` removes the
programs and the service but leaves the setting in `/Library/Application Support/SpliX`;
`brew uninstall --zap --cask splix-macos` removes that too.

## The trust question on the iPhone

Each Mac's bridge has its own certificate for the encrypted connection, made the first time
a device connects. An iPhone or iPad remembers it. If the certificate changes, the device
says this is not the printer it knows and asks whether to trust it; answer yes once. This
happens after you uninstall SpliX completely and install it again, because uninstalling
deletes the certificate. Upgrading, and turning AirPrint off and on, keep it.

## Uninstall

`sudo /Library/Printers/SpliX/splix-uninstall.sh` removes the driver and everything described
here: the service, the settings and the bridge's certificate. To keep the driver and only stop
sharing, `splix-airprint off` is enough.

# Testing Checklist

## PC Turn-Up (once per computer)

- [ ] Setup-System.cmd requests elevation.
- [ ] AC sleep is set to Never before the first Windows Update scan.
- [ ] AC display timeout is set to 60 minutes before the first update scan.
- [ ] All applicable, non-hidden Windows updates are discovered.
- [ ] Software and driver updates download and install without prompts.
- [ ] Update titles, results, HRESULTs, and reboot flags are logged.
- [ ] A required reboot occurs automatically.
- [ ] Setup resumes as SYSTEM after a reboot.
- [ ] Repeated scans continue until no applicable updates remain.
- [ ] The 12-pass safety limit prevents an endless update/reboot loop.
- [ ] Chrome installs machine-wide when absent.
- [ ] A machine-wide Chrome installation is detected when already installed.
- [ ] Chrome capability registry path is found.
- [ ] All Chrome-advertised associations are enumerated.
- [ ] XML is generated.
- [ ] DISM import succeeds.
- [ ] AC sleep is Never.
- [ ] AC display timeout is 60 minutes.
- [ ] Battery/DC sleep remains unchanged.
- [ ] Battery/DC display timeout remains unchanged.
- [ ] System-Setup-Report.txt lists completed, warning, and update results.
- [ ] A persistent PC Turn-Up report shortcut is created on the initiating administrator's actual Desktop.
- [ ] Report opens immediately when the initiating administrator is signed in at completion.
- [ ] Report opens at next sign-in when the initiating administrator is signed out at completion.
- [ ] Temporary resume task and state file are removed after completion.
- [ ] System-Setup.log is created.
- [ ] Re-running PC Turn-Up is safe.

## Account boundary

- [ ] PC Turn-Up finishes before final local-user creation or domain-user sign-in.
- [ ] Local-user creation remains manual.
- [ ] Domain join remains manual.

## User Setup (once per intended user account)

- [ ] Setup-User.cmd runs without administrator elevation.
- [ ] Settings apply to the signed-in local or domain user.
- [ ] Machine-wide Chrome installation is verified.
- [ ] Photos screen saver is selected for the current user.
- [ ] Screen saver timeout is 45 minutes.
- [ ] Sign-in on screen saver resume is required.
- [ ] Windows' effective screen saver timeout reports 2700 seconds after setup.
- [ ] Windows' effective secure-resume state reports enabled after setup.
- [ ] User report includes before/after screen saver and policy diagnostics.
- [ ] Existing explicit default-app choices are not forcibly bypassed.
- [ ] Chrome default-app status is verified without editing UserChoice hashes.
- [ ] User-Setup-Report.txt explains Chrome-default verification when needed.
- [ ] User-Setup-Report.txt includes system-phase details when available.
- [ ] User-Setup-Report.txt opens in Notepad.
- [ ] Manual list includes printers, antivirus, remote access, and mass-install tasks.
- [ ] Existing taskbar layout is not damaged.
- [ ] User-Setup.log is created.
- [ ] User Setup is run separately while signed in as each intended user.
- [ ] Re-running User Setup is safe.

## Failure cases

- [ ] Internet unavailable and Chrome absent produces clear failure.
- [ ] winget missing triggers sensible fallback.
- [ ] Chrome MSI failure is logged clearly.
- [ ] DISM failure is logged clearly.
- [ ] Update download/install failure is logged and does not create a reboot loop.
- [ ] Missing system report is identified in the final user report.
- [ ] User report is still created when practical.

## GitHub bootstrap

- [ ] Downloads release ZIP to disk.
- [ ] Downloads expected checksum.
- [ ] Rejects checksum mismatch.
- [ ] Does not extract/execute failed verification.
- [ ] Handles existing install folder predictably.
- [ ] Launches setup elevated.
- [ ] Does not execute unverified remote content directly from memory.

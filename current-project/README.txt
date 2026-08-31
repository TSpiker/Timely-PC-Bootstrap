TIMELY PC BOOTSTRAP
===================
Version 0.12

This package is run after the normal Windows 11 out-of-box experience. It is
split at the point where the intended local or domain user is established.


PC TURN-UP - RUN ONCE PER COMPUTER
----------------------------------
Run Setup-System.cmd from an administrator account before creating the final
local user or joining/signing in to the domain account.

PC Turn-Up:

1. Installs every applicable, non-hidden update returned by Windows Update.
2. Reboots and resumes automatically until scans are clean.
3. Stops after 12 passes if Windows Update never settles.
4. On Dell computers, installs/uses Dell Command Update to apply Dell drivers,
   firmware, BIOS, and application updates with automatic reboot/resume.
5. Repeats Dell scans until clean, with a four-pass safety limit.
6. Runs a final Windows Update verification after vendor updates.
7. Installs Google Chrome machine-wide.
8. Dynamically discovers Chrome's registered associations.
9. Imports those associations with DISM for subsequently created profiles.
10. Sets AC sleep to Never and AC display timeout to 60 minutes.
11. Leaves all battery/DC values unchanged.
12. Writes System-Setup-Report.txt, System-Setup.log, and Dell results/logs.
13. Opens the report once in Notepad when the initiating administrator next
    signs in, clearly showing completion, warnings, or errors.

Keep the package in the same location until PC Turn-Up finishes because a
temporary SYSTEM startup task uses it after reboots.

The Windows Update scope includes applicable software and driver updates. It may
include optional, preview, driver, or firmware updates when Windows Update offers
them. Hidden updates are excluded.


ACCOUNT BOUNDARY
----------------
After PC Turn-Up:

1. Create the intended local user or join the computer to the domain.
2. Sign in as each intended user.
3. Run Setup-User.cmd once from each user's desktop session.

Domain join and local-user creation are not currently automated.


USER SETUP - RUN ONCE PER INTENDED USER
---------------------------------------
Setup-User.cmd does not request administrator elevation. It applies settings to
the user who launches it.

It can also be launched securely from a normal PowerShell window with:

    irm https://get.timelyep.com/user | iex

User Setup affects only the account that launches it. Run it separately for
every intended local or domain user.

User Setup:

- Verifies the machine-wide Chrome installation.
- Enables the Photos screen saver.
- Sets its timeout to 45 minutes.
- Requires sign-in on resume.
- Refreshes Windows' live screen saver settings, verifies the effective active,
  timeout, and secure-resume values, and records before/after and policy
  diagnostics in the user report.
- Checks common Chrome web/file associations without bypassing Windows'
  protected UserChoice mechanism.
- Writes and opens User-Setup-Report.txt in Notepad.
- Creates a persistent shortcut to the report on the current user's actual
  Desktop, including redirected or OneDrive-managed Desktop folders.
- Includes the PC Turn-Up details in the final report when available.


INITIAL MANUAL LIST
-------------------
- Printers
- Antivirus
- Remote access
- Chrome taskbar pin
- Edge taskbar unpin
- Chrome default-app selection if Windows did not apply it
- Customer-specific or mass-install applications


GENERATED FILES
---------------
System-Setup.log
System-Setup-State.json (temporary)
System-Setup-Report.txt
Chrome-All-Defaults.xml
Dell-Command-Update.log (Dell computers)
%LOCALAPPDATA%\Timely-PC-Bootstrap\User-Setup.log
%LOCALAPPDATA%\Timely-PC-Bootstrap\User-Setup-Report.txt


SECURITY
--------
No passwords, tokens, product keys, customer data, or other secrets belong in
this public project or its release artifacts.

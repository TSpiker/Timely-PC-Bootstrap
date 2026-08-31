TIMELY PC BOOTSTRAP
===================
Version 0.7

This package is run after the normal Windows 11 out-of-box experience. It is
split at the point where the intended local or domain user is established.


PHASE 1 - SYSTEM SETUP
----------------------
Run Setup-System.cmd from an administrator account before creating the final
local user or joining/signing in to the domain account.

The system phase:

1. Installs every applicable, non-hidden update returned by Windows Update.
2. Reboots and resumes automatically until scans are clean.
3. Stops after 12 passes if Windows Update never settles.
4. Installs Google Chrome machine-wide.
5. Dynamically discovers Chrome's registered associations.
6. Imports those associations with DISM for subsequently created profiles.
7. Sets AC sleep to Never and AC display timeout to 60 minutes.
8. Leaves all battery/DC values unchanged.
9. Writes System-Setup-Report.txt and System-Setup.log.
10. Opens the report once in Notepad when the initiating administrator next
    signs in, clearly showing completion, warnings, or errors.

Keep the package in the same location until the system phase finishes because a
temporary SYSTEM startup task uses it after reboots.

The Windows Update scope includes applicable software and driver updates. It may
include optional, preview, driver, or firmware updates when Windows Update offers
them. Hidden updates are excluded.


ACCOUNT BOUNDARY
----------------
After the system phase:

1. Create the intended local user or join the computer to the domain.
2. Sign in as the intended user.
3. Run Setup-User.cmd from that user's desktop session.

Domain join and local-user creation are not currently automated.


PHASE 2 - USER SETUP
--------------------
Setup-User.cmd does not request administrator elevation. It applies settings to
the user who launches it.

The user phase:

- Verifies the machine-wide Chrome installation.
- Enables the Photos screen saver.
- Sets its timeout to 45 minutes.
- Requires sign-in on resume.
- Checks common Chrome web/file associations without bypassing Windows'
  protected UserChoice mechanism.
- Writes and opens User-Setup-Report.txt in Notepad.
- Includes the system-phase details in the final report when available.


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
User-Setup.log
User-Setup-Report.txt


SECURITY
--------
No passwords, tokens, product keys, customer data, or other secrets belong in
this public project or its release artifacts.

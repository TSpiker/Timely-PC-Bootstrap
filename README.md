# Timely PC Bootstrap

Timely PC Bootstrap is a conservative, repeatable Windows 11 post-OOBE setup
toolkit. It separates machine-wide preparation from configuration of the final
local or domain user.

## Quick start

After the short endpoint and first GitHub Release are published, open an
Administrator PowerShell window and run:

```powershell
irm https://get.timelyep.com/pc | iex
```

The endpoint contains a small bootstrap. It downloads the latest approved
release and its SHA-256 file from this repository, verifies the ZIP before
extraction, installs it under `C:\Timely-PC-Bootstrap`, and starts PC Turn-Up.

## PC Turn-Up and User Setup

1. Complete the normal Windows 11 out-of-box experience.
2. Run PC Turn-Up (`Setup-System.cmd`) from the local administrator account.
3. Let Windows Update and automatic reboots finish.
4. Create the intended local user or join the domain.
5. Sign in as each intended user and run User Setup (`Setup-User.cmd`) once for
   that account.
6. Review the final Notepad report.

PC Turn-Up prevents AC sleep before installing Windows updates, Chrome machine-wide, Chrome default
associations for subsequently created profiles, and AC power settings. User
Setup must be run once for each intended account; it configures that user's
Photos screen saver, verifies common Chrome associations, and produces the
final manual-work list.

See [deployment and DNS instructions](docs/DEPLOYMENT.md) and the detailed
[package README](current-project/README.txt).

## Security model

- Public repository with no secrets or customer-specific data.
- Versioned GitHub Release ZIPs rather than arbitrary source snapshots.
- SHA-256 verification before release extraction or execution.
- Exact repository owner/name and exact asset names in the bootstrap.
- No passwords or tokens stored for reboot continuation.
- Update continuation runs under the built-in SYSTEM account.
- Runtime logs, reports, state, generated XML, artifacts, and conversation
  uploads are excluded from Git.

SHA-256 protects release integrity in transit. Protect the GitHub account and
`timelyep.com` with strong multifactor authentication because they are the trust
anchors for the short bootstrap command.

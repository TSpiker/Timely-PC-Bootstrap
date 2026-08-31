# Deployment, GitHub Pages, and DNS

## Trust model

The memorable command is:

```powershell
irm https://get.timelyep.com/pc | iex
```

The short endpoint is intentionally limited to bootstrap logic. The bootstrap
selects a published, non-prerelease GitHub Release from the fixed repository
`TSpiker/Timely-PC-Bootstrap`. It downloads the versioned ZIP and matching
`.sha256` asset, compares SHA-256 values, checks ZIP paths and required files,
and only then extracts and launches `Setup-System.cmd`.

The domain, GitHub account, main branch, and published releases are trust
anchors. Protect the GoDaddy and GitHub accounts with multifactor authentication.
Verify `timelyep.com` in GitHub Pages, avoid wildcard DNS, protect `main`, and
enable immutable releases after the release workflow has been proven.

## One-time GitHub Pages configuration

Perform this before adding the DNS record, which reduces subdomain-takeover risk:

1. Push the repository to `TSpiker/Timely-PC-Bootstrap`.
2. Open **Settings → Pages**.
3. Under **Build and deployment**, select **Deploy from a branch**.
4. Select branch **main** and folder **/docs**, then save.
5. Under **Custom domain**, enter `get.timelyep.com` and save.
6. Wait for GitHub to recognize the custom domain.

The committed `docs/CNAME` file contains `get.timelyep.com`. The committed
`docs/.nojekyll` file ensures that the extensionless `docs/pc` endpoint is
published without Jekyll processing.

## GoDaddy DNS configuration

The authoritative nameservers observed for `timelyep.com` are GoDaddy's
`ns07.domaincontrol.com` and `ns08.domaincontrol.com`.

1. Sign in to GoDaddy.
2. Open **Domain Portfolio → timelyep.com → DNS**.
3. Add a record with:
   - Type: `CNAME`
   - Name/Host: `get`
   - Value/Points to: `TSpiker.github.io`
   - TTL: `1 hour` (the default is fine)
4. Do not create a wildcard record.
5. Do not point the CNAME to the repository path; use exactly `TSpiker.github.io`.

DNS changes can take up to 24 hours, though they are often visible sooner.

## HTTPS and endpoint verification

After DNS resolves:

1. Return to **GitHub Settings → Pages**.
2. Enable **Enforce HTTPS**. GitHub may need time to issue the certificate.
3. From PowerShell, verify DNS:

   ```powershell
   Resolve-DnsName get.timelyep.com -Type CNAME
   ```

4. Inspect the endpoint without executing it:

   ```powershell
   irm https://get.timelyep.com/pc
   ```

5. Confirm that the response starts with the Timely PC Bootstrap PowerShell
   source and contains no HTML error page.

Only after these checks should the one-line execution command be used.

## Building a release

Run from the repository root:

```powershell
.\tools\Build-Release.ps1 -Version v0.6.0
```

The command creates two ignored local artifacts:

- `artifacts/Timely-PC-Bootstrap-v0.6.0.zip`
- `artifacts/Timely-PC-Bootstrap-v0.6.0.zip.sha256`

It refuses to overwrite an existing version.

## Publishing the first release

1. Commit and push the tested source.
2. Open **Releases → Draft a new release** in GitHub.
3. Create tag `v0.6.0` from `main`.
4. Title it `Timely PC Bootstrap v0.6.0`.
5. Upload both generated artifacts using their exact filenames.
6. Leave **Set as latest release** enabled.
7. Do not mark it as a prerelease.
8. Publish it.

The bootstrap rejects drafts, prereleases, malformed version tags, duplicate or
missing assets, checksum mismatches, unsafe ZIP paths, and packages missing the
four required launch/script files.

## Maintaining the short endpoint

The canonical bootstrap is `bootstrap/Get-TimelyPCBootstrap.ps1`. After editing
it, synchronize the extensionless Pages copy:

```powershell
.\tools\Sync-PagesBootstrap.ps1
```

Review and commit both files together. Before every release, parse both scripts
and confirm that `docs/pc` is byte-for-byte identical to the canonical bootstrap.

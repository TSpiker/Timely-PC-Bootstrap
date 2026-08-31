# Get-TimelyPCUserBootstrap.ps1
# Public, non-elevated bootstrap for User Setup; run once per intended account.

[CmdletBinding()]
param(
    [string]$Version = "latest",
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA "Timely-PC-Bootstrap\Releases")
)

$ErrorActionPreference = "Stop"
$RepositoryOwner = "TSpiker"
$RepositoryName = "Timely-PC-Bootstrap"
$RequiredFiles = @("Setup-User.cmd", "Setup-User.ps1")
$temporaryRoot = Join-Path $env:TEMP ("TimelyPCUserBootstrap-" + [guid]::NewGuid().ToString("N"))
$logRoot = Join-Path $env:LOCALAPPDATA "Timely-PC-Bootstrap"
$logFile = Join-Path $logRoot "User-Bootstrap.log"
$transcriptStarted = $false

function Test-Administrator {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-ZipEntrySafety([string]$ZipPath) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName.Replace("/", "\")
            if ([System.IO.Path]::IsPathRooted($name) -or $name -match "(^|\\)\.\.(\\|$)") {
                throw "Release ZIP contains an unsafe path: $($entry.FullName)"
            }
        }
    } finally {
        $archive.Dispose()
    }
}

try {
    if (Test-Administrator) {
        throw "Run the user setup from a normal, non-elevated PowerShell window for the intended user."
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $temporaryRoot -Force | Out-Null
    Start-Transcript -Path $logFile -Append | Out-Null
    $transcriptStarted = $true

    $headers = @{ "User-Agent" = "Timely-PC-Bootstrap"; "Accept" = "application/vnd.github+json" }
    if ($Version -eq "latest") {
        $releaseUrl = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/releases/latest"
    } else {
        if ($Version -notmatch '^v\d+\.\d+\.\d+$') { throw "Version must look like v0.9.0 or be latest." }
        $releaseUrl = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/releases/tags/$Version"
    }

    Write-Host "Resolving approved GitHub Release..." -ForegroundColor Cyan
    $release = Invoke-RestMethod -Uri $releaseUrl -Headers $headers -UseBasicParsing
    $tag = [string]$release.tag_name
    if ($tag -notmatch '^v\d+\.\d+\.\d+$') { throw "Release returned an invalid version tag: $tag" }
    if ($release.draft -or $release.prerelease) { throw "Draft and prerelease builds are not accepted by this bootstrap." }

    $zipName = "Timely-PC-Bootstrap-$tag.zip"
    $checksumName = "$zipName.sha256"
    $zipAsset = @($release.assets | Where-Object { $_.name -eq $zipName })
    $checksumAsset = @($release.assets | Where-Object { $_.name -eq $checksumName })
    if ($zipAsset.Count -ne 1 -or $checksumAsset.Count -ne 1) {
        throw "Release $tag does not contain exactly one $zipName and one $checksumName asset."
    }

    $zipPath = Join-Path $temporaryRoot $zipName
    $checksumPath = Join-Path $temporaryRoot $checksumName
    Invoke-WebRequest -Uri $zipAsset[0].browser_download_url -Headers $headers -OutFile $zipPath -UseBasicParsing
    Invoke-WebRequest -Uri $checksumAsset[0].browser_download_url -Headers $headers -OutFile $checksumPath -UseBasicParsing

    $checksumText = (Get-Content -Raw $checksumPath).Trim()
    if ($checksumText -notmatch '^(?<hash>[A-Fa-f0-9]{64})(\s+\*?.+)?$') {
        throw "Checksum asset has an invalid format."
    }
    $expectedHash = $Matches.hash.ToUpperInvariant()
    $actualHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actualHash -ne $expectedHash) {
        throw "SECURITY STOP: release checksum mismatch. Nothing was extracted or executed."
    }
    Write-Host "SHA-256 verified: $actualHash" -ForegroundColor Green

    Test-ZipEntrySafety $zipPath
    $stagingPath = Join-Path $temporaryRoot "extracted"
    Expand-Archive -Path $zipPath -DestinationPath $stagingPath -Force
    foreach ($requiredFile in $RequiredFiles) {
        if (-not (Test-Path (Join-Path $stagingPath $requiredFile) -PathType Leaf)) {
            throw "Verified release is missing required file: $requiredFile"
        }
    }

    $versionPath = Join-Path $InstallRoot $tag
    $markerPath = Join-Path $versionPath ".release-sha256"
    if (Test-Path $versionPath) {
        $installedHash = if (Test-Path $markerPath) { (Get-Content -Raw $markerPath).Trim() } else { "" }
        if ($installedHash -ne $actualHash) {
            throw "Install path already exists but does not match the verified $tag release: $versionPath"
        }
        Write-Host "Verified release $tag is already installed; reusing it." -ForegroundColor Yellow
    } else {
        New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null
        Move-Item -Path $stagingPath -Destination $versionPath
        Set-Content -Path $markerPath -Value $actualHash -Encoding ASCII
    }

    $userLauncher = Join-Path $versionPath "Setup-User.cmd"
    Write-Host "Launching Timely PC user setup $tag..." -ForegroundColor Green
    Start-Process -FilePath $userLauncher -WorkingDirectory $versionPath -Wait
} catch {
    Write-Host "USER BOOTSTRAP ERROR: $($_.Exception.Message)" -ForegroundColor Red
    throw
} finally {
    if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch {} }
    if (Test-Path $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

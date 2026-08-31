# Build a versioned deployment ZIP and matching SHA-256 asset.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v\d+\.\d+\.\d+$')]
    [string]$Version,
    [string]$SourceDirectory = (Join-Path $PSScriptRoot "..\current-project"),
    [string]$OutputDirectory = (Join-Path $PSScriptRoot "..\artifacts")
)

$ErrorActionPreference = "Stop"
$requiredFiles = @(
    "Setup-System.cmd", "Setup-System.ps1", "Show-SystemReport.ps1", "Setup-User.cmd", "Setup-User.ps1",
    "README.txt", "CHANGELOG.txt"
)
$source = [System.IO.Path]::GetFullPath($SourceDirectory)
$output = [System.IO.Path]::GetFullPath($OutputDirectory)
$zipName = "Timely-PC-Bootstrap-$Version.zip"
$zipPath = Join-Path $output $zipName
$checksumPath = "$zipPath.sha256"
$temporaryRoot = Join-Path $env:TEMP ("TimelyRelease-" + [guid]::NewGuid().ToString("N"))

try {
    foreach ($file in $requiredFiles) {
        if (-not (Test-Path (Join-Path $source $file) -PathType Leaf)) { throw "Required release file is missing: $file" }
    }
    if ((Test-Path $zipPath) -or (Test-Path $checksumPath)) {
        throw "Release assets already exist. Refusing to overwrite $Version."
    }

    New-Item -ItemType Directory -Path $output -Force | Out-Null
    New-Item -ItemType Directory -Path $temporaryRoot -Force | Out-Null
    foreach ($file in $requiredFiles) {
        Copy-Item -LiteralPath (Join-Path $source $file) -Destination (Join-Path $temporaryRoot $file)
    }

    Compress-Archive -Path (Join-Path $temporaryRoot "*") -DestinationPath $zipPath -CompressionLevel Optimal
    $hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -Path $checksumPath -Value "$hash  $zipName" -Encoding ASCII

    Write-Host "Release assets created:" -ForegroundColor Green
    Write-Host "  $zipPath"
    Write-Host "  $checksumPath"
    Write-Host "  SHA-256: $hash"
}
finally {
    if (Test-Path $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force }
}

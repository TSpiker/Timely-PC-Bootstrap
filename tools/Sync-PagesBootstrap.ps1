# Keep the extensionless GitHub Pages endpoint identical to the canonical bootstrap.
[CmdletBinding()]
param()

$source = Join-Path $PSScriptRoot "..\bootstrap\Get-TimelyPCBootstrap.ps1"
$destination = Join-Path $PSScriptRoot "..\docs\pc"
Copy-Item -LiteralPath $source -Destination $destination -Force
Write-Host "Updated docs/pc from bootstrap/Get-TimelyPCBootstrap.ps1"

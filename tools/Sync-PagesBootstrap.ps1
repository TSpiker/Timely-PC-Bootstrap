# Keep the extensionless GitHub Pages endpoint identical to the canonical bootstrap.
[CmdletBinding()]
param()

$mappings = @(
    @{ Source = "..\bootstrap\Get-TimelyPCBootstrap.ps1"; Destination = "..\docs\pc" },
    @{ Source = "..\bootstrap\Get-TimelyPCUserBootstrap.ps1"; Destination = "..\docs\user" }
)
foreach ($mapping in $mappings) {
    $source = Join-Path $PSScriptRoot $mapping.Source
    $destination = Join-Path $PSScriptRoot $mapping.Destination
    Copy-Item -LiteralPath $source -Destination $destination -Force
    Write-Host "Updated $destination from $source"
}

# Opens the completed system report once in the initiating user's session.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ReportPath,
    [Parameter(Mandatory = $true)][string]$TaskName
)

$ErrorActionPreference = "SilentlyContinue"
if (Test-Path -LiteralPath $ReportPath -PathType Leaf) {
    $desktop = [Environment]::GetFolderPath("Desktop")
    if (-not $desktop) { $desktop = Join-Path $env:USERPROFILE "Desktop" }
    New-Item -ItemType Directory -Path $desktop -Force | Out-Null
    $shortcutPath = Join-Path $desktop "Timely PC Turn-Up Report.lnk"
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "$env:SystemRoot\System32\notepad.exe"
    $shortcut.Arguments = "`"$ReportPath`""
    $shortcut.WorkingDirectory = Split-Path -Parent $ReportPath
    $shortcut.Description = "Open the Timely PC Turn-Up report"
    $shortcut.IconLocation = "$env:SystemRoot\System32\notepad.exe,0"
    $shortcut.Save()
    Start-Process notepad.exe -ArgumentList "`"$ReportPath`""
}
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false

# Opens the completed system report once in the initiating user's session.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ReportPath,
    [Parameter(Mandatory = $true)][string]$TaskName
)

$ErrorActionPreference = "SilentlyContinue"
if (Test-Path -LiteralPath $ReportPath -PathType Leaf) {
    Start-Process notepad.exe -ArgumentList "`"$ReportPath`""
}
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false

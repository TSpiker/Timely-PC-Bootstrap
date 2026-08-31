# Setup-User.ps1 - Version 0.6
# Per-user phase. Run while signed in as the intended local or domain user.

[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $ScriptDir "User-Setup.log"
$ReportFile = Join-Path $ScriptDir "User-Setup-Report.txt"
$SystemReportFile = Join-Path $ScriptDir "System-Setup-Report.txt"
$completed = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]
$manual = New-Object System.Collections.Generic.List[string]

function Get-ChromeExe {
    @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function Set-PhotoScreenSaver {
    $screenSaver = Join-Path $env:SystemRoot "System32\PhotoScreensaver.scr"
    if (-not (Test-Path $screenSaver)) { throw "PhotoScreensaver.scr was not found." }

    $key = "HKCU:\Control Panel\Desktop"
    Set-ItemProperty $key ScreenSaveActive "1"
    Set-ItemProperty $key ScreenSaveTimeOut "2700"
    Set-ItemProperty $key ScreenSaverIsSecure "1"
    Set-ItemProperty $key "SCRNSAVE.EXE" $screenSaver
}

function Test-ChromeUserDefaults {
    $checks = @(
        "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http\UserChoice",
        "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice",
        "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.htm\UserChoice",
        "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.html\UserChoice"
    )

    foreach ($path in $checks) {
        if (-not (Test-Path $path)) { return $false }
        $progId = (Get-ItemProperty $path -Name ProgId -ErrorAction SilentlyContinue).ProgId
        if ($progId -notmatch "ChromeHTML") { return $false }
    }
    return $true
}

function Write-UserReport {
    $lines = @(
        "TIMELY PC BOOTSTRAP - FINAL SETUP REPORT",
        "========================================",
        "",
        "User: $([Security.Principal.WindowsIdentity]::GetCurrent().Name)",
        "Completed: $((Get-Date).ToString('o'))",
        "",
        "COMPLETED FOR THIS USER",
        "-----------------------"
    )
    if ($completed.Count -eq 0) { $lines += "[ ] No user tasks completed" }
    foreach ($item in $completed) { $lines += "[x] $item" }

    $lines += @("", "WARNINGS OR SKIPPED ITEMS", "-------------------------")
    if ($warnings.Count -eq 0) { $lines += "None" }
    foreach ($item in $warnings) { $lines += "[!] $item" }

    $lines += @("", "STILL TO DO", "-----------")
    foreach ($item in $manual) { $lines += "[ ] $item" }

    if (Test-Path $SystemReportFile) {
        $lines += @("", "SYSTEM PHASE DETAILS", "--------------------")
        $lines += Get-Content $SystemReportFile
    } else {
        $lines += @("", "[!] System-Setup-Report.txt was not found; confirm the system phase was completed.")
    }

    $lines | Set-Content $ReportFile -Encoding UTF8
}

try {
    Start-Transcript $LogFile -Append | Out-Null
    Write-Host "Timely PC Bootstrap v0.6 - User Phase" -ForegroundColor Cyan

    if (Get-ChromeExe) {
        $completed.Add("Verified that Google Chrome is installed machine-wide")
    } else {
        $warnings.Add("Google Chrome was not found in a machine-wide install location")
        $manual.Add("Install Google Chrome or rerun the system phase")
    }

    try {
        Set-PhotoScreenSaver
        $completed.Add("Enabled the Photos screen saver at 45 minutes with sign-in required")
    } catch {
        $warnings.Add("Screen saver setup failed: $($_.Exception.Message)")
        $manual.Add("Configure the Photos screen saver for 45 minutes with sign-in required")
    }

    if (Test-ChromeUserDefaults) {
        $completed.Add("Verified Chrome for the user's common web associations")
    } else {
        $manual.Add("Open Settings > Apps > Default apps > Google Chrome and select Set default")
    }

    $manual.Add("Install and configure printers")
    $manual.Add("Install and configure antivirus")
    $manual.Add("Install and configure remote-access software")
    $manual.Add("Pin Google Chrome to the taskbar")
    $manual.Add("Unpin Microsoft Edge from the taskbar")
    $manual.Add("Complete any customer-specific or mass-install tasks")

    Write-UserReport
    Write-Host "User phase complete. Opening the final report." -ForegroundColor Green
} catch {
    $warnings.Add("User setup stopped: $($_.Exception.Message)")
    $manual.Add("Review User-Setup.log and finish the failed task")
    try { Write-UserReport } catch {}
    Write-Host "USER SETUP ERROR: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    try { Stop-Transcript | Out-Null } catch {}
    if (Test-Path $ReportFile) { Start-Process notepad.exe -ArgumentList "`"$ReportFile`"" }
}

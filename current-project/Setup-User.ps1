# Setup-User.ps1 - Version 0.10
# User Setup. Run once while signed in as each intended local or domain user.

[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$UserDataRoot = Join-Path $env:LOCALAPPDATA "Timely-PC-Bootstrap"
$LogFile = Join-Path $UserDataRoot "User-Setup.log"
$ReportFile = Join-Path $UserDataRoot "User-Setup-Report.txt"
$SystemReportFile = $null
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

function Find-SystemReport {
    $localReport = Join-Path $ScriptDir "System-Setup-Report.txt"
    if (Test-Path -LiteralPath $localReport -PathType Leaf) { return $localReport }
    $systemRoot = "C:\Timely-PC-Bootstrap"
    if (-not (Test-Path -LiteralPath $systemRoot -PathType Container)) { return $null }
    Get-ChildItem -LiteralPath $systemRoot -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Get-Item -LiteralPath (Join-Path $_.FullName "System-Setup-Report.txt") -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}

function New-UserReportShortcut([string]$DesktopPath = [Environment]::GetFolderPath("Desktop")) {
    if (-not $DesktopPath) { throw "The current user's Desktop folder could not be resolved." }
    New-Item -ItemType Directory -Path $DesktopPath -Force | Out-Null
    $shortcutPath = Join-Path $DesktopPath "Timely PC User Setup Report.lnk"
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "$env:SystemRoot\System32\notepad.exe"
    $shortcut.Arguments = "`"$ReportFile`""
    $shortcut.WorkingDirectory = $UserDataRoot
    $shortcut.Description = "Open the Timely PC user setup report"
    $shortcut.IconLocation = "$env:SystemRoot\System32\notepad.exe,0"
    $shortcut.Save()
    $shortcutPath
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

    if ($SystemReportFile -and (Test-Path -LiteralPath $SystemReportFile)) {
        $lines += @("", "PC TURN-UP DETAILS", "------------------")
        $lines += Get-Content $SystemReportFile
    } else {
        $lines += @("", "[!] System-Setup-Report.txt was not found; confirm PC Turn-Up was completed.")
    }

    $lines | Set-Content $ReportFile -Encoding UTF8
}

try {
    New-Item -ItemType Directory -Path $UserDataRoot -Force | Out-Null
    $SystemReportFile = Find-SystemReport
    Start-Transcript $LogFile -Append | Out-Null
    Write-Host "Timely PC Bootstrap v0.10 - User Setup (current account only)" -ForegroundColor Cyan

    if (Get-ChromeExe) {
        $completed.Add("Verified that Google Chrome is installed machine-wide")
    } else {
        $warnings.Add("Google Chrome was not found in a machine-wide install location")
        $manual.Add("Install Google Chrome or rerun PC Turn-Up")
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
    Write-Host "User Setup complete for this account. Opening the final report." -ForegroundColor Green
} catch {
    $warnings.Add("User setup stopped: $($_.Exception.Message)")
    $manual.Add("Review User-Setup.log and finish the failed task")
    try { Write-UserReport } catch {}
    Write-Host "USER SETUP ERROR: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    try { Stop-Transcript | Out-Null } catch {}
    if (Test-Path $ReportFile) {
        try {
            $shortcutPath = New-UserReportShortcut
            if (-not $completed.Contains("Created a persistent user-report shortcut on the Desktop")) {
                $completed.Add("Created a persistent user-report shortcut on the Desktop")
            }
        } catch {
            $warnings.Add("Desktop report shortcut failed: $($_.Exception.Message)")
            $manual.Add("Create a Desktop shortcut to $ReportFile")
        }
        try { Write-UserReport } catch {}
        Start-Process notepad.exe -ArgumentList "`"$ReportFile`""
    }
}

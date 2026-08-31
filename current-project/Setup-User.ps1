# Setup-User.ps1 - Version 0.12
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
$screenSaverBefore = $null
$screenSaverAfter = $null

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class TimelyDesktopSettings {
    [DllImport("user32.dll", EntryPoint = "SystemParametersInfo", SetLastError = true)]
    public static extern bool SystemParametersInfoGet(uint action, uint parameter, out uint value, uint flags);

    [DllImport("user32.dll", EntryPoint = "SystemParametersInfo", SetLastError = true)]
    public static extern bool SystemParametersInfoSet(uint action, uint parameter, IntPtr value, uint flags);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr SendMessageTimeout(
        IntPtr window, uint message, IntPtr wParam, string lParam,
        uint flags, uint timeout, out IntPtr result);
}
"@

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
    Set-ItemProperty -Path $key -Name ScreenSaveActive -Value "1"
    Set-ItemProperty -Path $key -Name ScreenSaveTimeOut -Value "2700"
    Set-ItemProperty -Path $key -Name ScreenSaverIsSecure -Value "1"
    Set-ItemProperty -Path $key -Name "SCRNSAVE.EXE" -Value $screenSaver

    $updateAndBroadcast = 0x0003
    if (-not [TimelyDesktopSettings]::SystemParametersInfoSet(0x000F, 2700, [IntPtr]::Zero, $updateAndBroadcast)) {
        throw "Windows rejected the 45-minute screen saver timeout (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
    }
    if (-not [TimelyDesktopSettings]::SystemParametersInfoSet(0x0011, 1, [IntPtr]::Zero, $updateAndBroadcast)) {
        throw "Windows rejected screen saver activation (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
    }
    if (-not [TimelyDesktopSettings]::SystemParametersInfoSet(0x0077, 1, [IntPtr]::Zero, $updateAndBroadcast)) {
        throw "Windows rejected secure screen saver resume (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
    }

    $broadcastResult = [IntPtr]::Zero
    [void][TimelyDesktopSettings]::SendMessageTimeout(
        [IntPtr]0xffff, 0x001A, [IntPtr]::Zero, "Control Panel\Desktop",
        0x0002, 5000, [ref]$broadcastResult)
}

function Get-ScreenSaverState {
    $desktop = Get-ItemProperty "HKCU:\Control Panel\Desktop"
    [uint32]$effectiveTimeout = 0
    [uint32]$effectiveActive = 0
    [uint32]$effectiveSecure = 0
    $timeoutRead = [TimelyDesktopSettings]::SystemParametersInfoGet(0x000E, 0, [ref]$effectiveTimeout, 0)
    $activeRead = [TimelyDesktopSettings]::SystemParametersInfoGet(0x0010, 0, [ref]$effectiveActive, 0)
    $secureRead = [TimelyDesktopSettings]::SystemParametersInfoGet(0x0076, 0, [ref]$effectiveSecure, 0)
    $policyPaths = @(
        "HKCU:\Software\Policies\Microsoft\Windows\Control Panel\Desktop",
        "HKLM:\Software\Policies\Microsoft\Windows\Control Panel\Desktop"
    )
    $policyDetails = foreach ($policyPath in $policyPaths) {
        if (Test-Path $policyPath) {
            $policy = Get-ItemProperty $policyPath
            "$policyPath => Active=$($policy.ScreenSaveActive); Timeout=$($policy.ScreenSaveTimeOut); Secure=$($policy.ScreenSaverIsSecure); Saver=$($policy.'SCRNSAVE.EXE')"
        }
    }
    if (-not $policyDetails) { $policyDetails = @("None detected") }

    [pscustomobject]@{
        RegistryActive = [string]$desktop.ScreenSaveActive
        RegistryTimeout = [string]$desktop.ScreenSaveTimeOut
        RegistrySecure = [string]$desktop.ScreenSaverIsSecure
        RegistrySaver = [string]$desktop.'SCRNSAVE.EXE'
        EffectiveActive = if ($activeRead) { [int]$effectiveActive } else { "Read failed" }
        EffectiveTimeout = if ($timeoutRead) { [int]$effectiveTimeout } else { "Read failed" }
        EffectiveSecure = if ($secureRead) { [int]$effectiveSecure } else { "Read failed" }
        Policies = @($policyDetails)
    }
}

function Get-ScreenSaverStateReportLines([string]$Label, $State) {
    $result = @("", $Label, ("-" * $Label.Length))
    if ($null -eq $State) {
        return $result + "Not captured"
    }
    $result += @(
        "Registry active: $($State.RegistryActive)",
        "Registry timeout: $($State.RegistryTimeout) seconds",
        "Registry secure resume: $($State.RegistrySecure)",
        "Registry screen saver: $($State.RegistrySaver)",
        "Effective active: $($State.EffectiveActive)",
        "Effective timeout: $($State.EffectiveTimeout) seconds",
        "Effective secure resume: $($State.EffectiveSecure)",
        "Policy values:"
    )
    foreach ($policy in $State.Policies) { $result += "  $policy" }
    $result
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

    $lines += Get-ScreenSaverStateReportLines "SCREEN SAVER BEFORE USER SETUP" $screenSaverBefore
    $lines += Get-ScreenSaverStateReportLines "SCREEN SAVER AFTER USER SETUP" $screenSaverAfter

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
    Write-Host "Timely PC Bootstrap v0.12 - User Setup (current account only)" -ForegroundColor Cyan

    if (Get-ChromeExe) {
        $completed.Add("Verified that Google Chrome is installed machine-wide")
    } else {
        $warnings.Add("Google Chrome was not found in a machine-wide install location")
        $manual.Add("Install Google Chrome or rerun PC Turn-Up")
    }

    try {
        $screenSaverBefore = Get-ScreenSaverState
        Set-PhotoScreenSaver
        $screenSaverAfter = Get-ScreenSaverState
        if ($screenSaverAfter.RegistryActive -ne "1" -or
            $screenSaverAfter.RegistryTimeout -ne "2700" -or
            $screenSaverAfter.RegistrySecure -ne "1" -or
            $screenSaverAfter.EffectiveActive -ne 1 -or
            $screenSaverAfter.EffectiveTimeout -ne 2700 -or
            $screenSaverAfter.EffectiveSecure -ne 1) {
            throw "Screen saver verification failed. Review the before/after and policy values in the report."
        }
        $completed.Add("Enabled the Photos screen saver at 45 minutes with sign-in required")
    } catch {
        try { $screenSaverAfter = Get-ScreenSaverState } catch {}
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

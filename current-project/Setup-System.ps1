# Setup-System.ps1 - Version 0.7
# Machine-wide phase. Run after Windows OOBE from an administrator account.

[CmdletBinding()]
param([switch]$Resume)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $ScriptDir "System-Setup.log"
$ReportFile = Join-Path $ScriptDir "System-Setup-Report.txt"
$AssocXml = Join-Path $ScriptDir "Chrome-All-Defaults.xml"
$StateFile = Join-Path $ScriptDir "System-Setup-State.json"
$ResumeTaskName = "Timely-PC-Bootstrap-System-Resume"
$ReportTaskName = "Timely-PC-Bootstrap-System-Report"
$ReportLauncher = Join-Path $ScriptDir "Show-SystemReport.ps1"
$MaximumUpdatePasses = 12
$script:TranscriptStarted = $false

function Test-Admin {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Step([string]$Text) {
    Write-Host ""
    Write-Host "==== $Text ====" -ForegroundColor Cyan
}

function Save-State([psobject]$State) {
    $State | ConvertTo-Json -Depth 8 | Set-Content $StateFile -Encoding UTF8
}

function Add-StateItem {
    param([psobject]$State, [ValidateSet("CompletedItems", "Warnings")][string]$List, [string]$Text)
    $items = @($State.$List)
    if ($items -notcontains $Text) { $State.$List = @($items + $Text) }
}

function New-SystemState {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    [PSCustomObject]@{
        Version = "0.7"; UpdatePass = 0; StartedAt = (Get-Date).ToString("o"); CompletedAt = $null
        InitiatingUser = $identity.Name; Outcome = "In progress"
        CompletedItems = @(); Warnings = @(); UpdateResults = @()
    }
}

function Register-ResumeTask {
    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Resume"
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 8)
    Register-ScheduledTask -TaskName $ResumeTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}

function Remove-ResumeTask {
    if (Get-ScheduledTask $ResumeTaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask $ResumeTaskName -Confirm:$false
    }
}

function Register-ReportTask([psobject]$State) {
    if (-not $State.InitiatingUser) { throw "The initiating user was not recorded." }
    if (-not (Test-Path $ReportLauncher -PathType Leaf)) { throw "Report launcher not found: $ReportLauncher" }
    if (Get-ScheduledTask $ReportTaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask $ReportTaskName -Confirm:$false
    }
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ReportLauncher`" -ReportPath `"$ReportFile`" -TaskName `"$ReportTaskName`""
    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $arguments
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $State.InitiatingUser
    # The initiating account is an administrator (enforced at startup). Highest
    # lets the one-time helper remove its own administrator-created task.
    $principal = New-ScheduledTaskPrincipal -UserId $State.InitiatingUser -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $ReportTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}

function Invoke-WindowsUpdatePass([psobject]$State) {
    Write-Step "Windows Update pass $($State.UpdatePass + 1) of $MaximumUpdatePasses"
    $systemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
    if ($systemInfo.RebootRequired) {
        Write-Host "A restart is pending before the next scan." -ForegroundColor Yellow
        return [PSCustomObject]@{ UpdatesFound = 1; RebootRequired = $true }
    }

    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = "Timely-PC-Bootstrap-System"
    $search = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0")
    if ($search.Updates.Count -eq 0) {
        return [PSCustomObject]@{ UpdatesFound = 0; RebootRequired = $false }
    }

    $updates = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($update in $search.Updates) {
        Write-Host "Found: $($update.Title)"
        if (-not $update.EulaAccepted) { $update.AcceptEula() }
        [void]$updates.Add($update)
    }

    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $updates
    $downloadResult = $downloader.Download()
    Write-Host "Download result code: $($downloadResult.ResultCode)"

    $installable = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($update in $updates) {
        if ($update.IsDownloaded) { [void]$installable.Add($update) }
        else { Add-StateItem $State Warnings "Update did not download: $($update.Title)" }
    }
    if ($installable.Count -eq 0) { throw "Updates were found, but none downloaded successfully." }

    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $installable
    $installer.ForceQuiet = $true
    $installResult = $installer.Install()
    for ($index = 0; $index -lt $installable.Count; $index++) {
        $update = $installable.Item($index)
        $itemResult = $installResult.GetUpdateResult($index)
        $status = switch ($itemResult.ResultCode) {
            2 { "Succeeded" }; 3 { "SucceededWithErrors" }; 4 { "Failed" }; 5 { "Aborted" }; default { "NotStarted" }
        }
        $State.UpdateResults = @(@($State.UpdateResults) + [PSCustomObject]@{
            Pass = $State.UpdatePass + 1; Title = $update.Title; Status = $status
            HResult = ("0x{0:X8}" -f ($itemResult.HResult -band 0xffffffffL)); Reboot = [bool]$itemResult.RebootRequired
        })
        if ($status -notin @("Succeeded", "SucceededWithErrors")) {
            Add-StateItem $State Warnings "Update $status`: $($update.Title)"
        }
        Write-Host "$status`: $($update.Title)"
    }

    $systemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
    [PSCustomObject]@{
        UpdatesFound = $search.Updates.Count
        RebootRequired = ([bool]$installResult.RebootRequired -or [bool]$systemInfo.RebootRequired)
    }
}

function Invoke-WindowsUpdatePhase([psobject]$State) {
    while ($State.UpdatePass -lt $MaximumUpdatePasses) {
        $result = Invoke-WindowsUpdatePass $State
        $State.UpdatePass++
        Save-State $State
        if ($result.UpdatesFound -eq 0) {
            Add-StateItem $State CompletedItems "Installed all applicable Windows updates"
            return
        }
        if ($result.RebootRequired) {
            Write-Host "Restarting; system setup will resume automatically." -ForegroundColor Yellow
            if ($script:TranscriptStarted) { Stop-Transcript | Out-Null; $script:TranscriptStarted = $false }
            Restart-Computer -Force
            exit
        }
        Start-Sleep -Seconds 10
    }
    Add-StateItem $State Warnings "Windows Update reached the $MaximumUpdatePasses-pass safety limit; check for remaining updates manually"
}

function Get-ChromeExe {
    @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function Install-Chrome {
    if (Get-ChromeExe) { return }
    Write-Step "Installing Google Chrome machine-wide"
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
        & winget.exe install --id Google.Chrome --exact --scope machine --silent --accept-package-agreements --accept-source-agreements
        Start-Sleep -Seconds 3
        if (Get-ChromeExe) { return }
    }
    $msi = Join-Path $env:TEMP "googlechromestandaloneenterprise64.msi"
    Invoke-WebRequest "https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi" -OutFile $msi -UseBasicParsing
    $process = Start-Process msiexec.exe -ArgumentList "/i", "`"$msi`"", "/qn", "/norestart", "ALLUSERS=1" -Wait -PassThru
    Remove-Item $msi -Force -ErrorAction SilentlyContinue
    if ($process.ExitCode -notin 0, 1641, 3010) { throw "Chrome MSI failed with exit code $($process.ExitCode)." }
    if (-not (Get-ChromeExe)) { throw "Chrome installed, but its machine-wide executable was not found." }
}

function Get-ChromeCapabilitiesPath {
    foreach ($location in @("HKLM:\SOFTWARE\RegisteredApplications", "HKLM:\SOFTWARE\WOW6432Node\RegisteredApplications")) {
        if (-not (Test-Path $location)) { continue }
        $properties = Get-ItemProperty $location
        foreach ($name in $properties.PSObject.Properties.Name) {
            if ($name -notmatch "^Google Chrome") { continue }
            foreach ($root in @("HKLM:\SOFTWARE\", "HKLM:\SOFTWARE\WOW6432Node\")) {
                $candidate = $root + $properties.$name
                if (Test-Path $candidate) { return $candidate }
            }
        }
    }
    @(
        "HKLM:\SOFTWARE\Clients\StartMenuInternet\Google Chrome\Capabilities",
        "HKLM:\SOFTWARE\WOW6432Node\Clients\StartMenuInternet\Google Chrome\Capabilities"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
}

function Get-AssociationValues([string]$RegistryPath) {
    if (-not (Test-Path $RegistryPath)) { return @() }
    @((Get-ItemProperty $RegistryPath).PSObject.Properties | Where-Object { $_.Name -notmatch "^PS" -and $_.Value } | ForEach-Object {
        [PSCustomObject]@{ Identifier = $_.Name; ProgId = [string]$_.Value }
    })
}

function Set-ChromeDefaultAssociations {
    Write-Step "Importing machine-wide Chrome default associations"
    $capabilities = Get-ChromeCapabilitiesPath
    if (-not $capabilities) { throw "Chrome capabilities were not found." }
    $all = @((Get-AssociationValues (Join-Path $capabilities "FileAssociations")) + (Get-AssociationValues (Join-Path $capabilities "URLAssociations"))) | Sort-Object Identifier -Unique
    if ($all.Count -eq 0) { throw "Chrome reported no associations." }

    $settings = New-Object System.Xml.XmlWriterSettings
    $settings.Indent = $true
    $settings.Encoding = New-Object System.Text.UTF8Encoding($false)
    $writer = [System.Xml.XmlWriter]::Create($AssocXml, $settings)
    try {
        $writer.WriteStartDocument(); $writer.WriteStartElement("DefaultAssociations")
        foreach ($association in $all) {
            $writer.WriteStartElement("Association")
            $writer.WriteAttributeString("Identifier", $association.Identifier)
            $writer.WriteAttributeString("ProgId", $association.ProgId)
            $writer.WriteAttributeString("ApplicationName", "Google Chrome")
            $writer.WriteEndElement()
        }
        $writer.WriteEndElement(); $writer.WriteEndDocument()
    } finally { $writer.Close() }

    $dism = Start-Process dism.exe -ArgumentList "/Online", "/Import-DefaultAppAssociations:`"$AssocXml`"" -Wait -PassThru -NoNewWindow
    if ($dism.ExitCode -ne 0) { throw "DISM failed with exit code $($dism.ExitCode)." }
}

function Set-PowerPreferences {
    powercfg.exe /change standby-timeout-ac 0 | Out-Null
    powercfg.exe /change monitor-timeout-ac 60 | Out-Null
}

function Write-SystemReport([psobject]$State) {
    $lines = @(
        "TIMELY PC BOOTSTRAP - SYSTEM SETUP REPORT", "=========================================", "",
        "STATUS: $($State.Outcome.ToUpperInvariant())", "", "Started: $($State.StartedAt)", "Completed: $($State.CompletedAt)", "", "COMPLETED ITEMS", "---------------"
    )
    foreach ($item in $State.CompletedItems) { $lines += "[x] $item" }
    $lines += @("", "WARNINGS", "--------")
    if (@($State.Warnings).Count -eq 0) { $lines += "None" } else { foreach ($item in $State.Warnings) { $lines += "[!] $item" } }
    $lines += @("", "NEXT STEP", "---------", "[ ] Create the intended local user or join the domain", "[ ] Sign in as that user and run Setup-User.cmd", "", "WINDOWS UPDATE RESULTS", "----------------------")
    if (@($State.UpdateResults).Count -eq 0) { $lines += "No updates were installed during this run." }
    foreach ($item in $State.UpdateResults) { $lines += "[$($item.Status)] $($item.Title) (pass $($item.Pass), $($item.HResult), reboot=$($item.Reboot))" }
    $lines | Set-Content $ReportFile -Encoding UTF8
}

try {
    if (-not (Test-Admin)) { throw "System setup must be run as Administrator." }
    Start-Transcript $LogFile -Append | Out-Null
    $script:TranscriptStarted = $true
    Write-Host "Timely PC Bootstrap v0.7 - System Phase" -ForegroundColor Cyan

    if ($Resume) {
        if (-not (Test-Path $StateFile)) { throw "System resume state not found: $StateFile" }
        $state = Get-Content -Raw $StateFile | ConvertFrom-Json
        Start-Sleep -Seconds 60
    } else {
        $state = New-SystemState
        Save-State $state
        Register-ResumeTask
    }

    Invoke-WindowsUpdatePhase $state
    try {
        Install-Chrome
        Add-StateItem $state CompletedItems "Installed Google Chrome machine-wide"
        Set-ChromeDefaultAssociations
        Add-StateItem $state CompletedItems "Imported Chrome defaults for subsequently created user profiles"
    } catch { Add-StateItem $state Warnings "Chrome setup failed: $($_.Exception.Message)" }
    try {
        Set-PowerPreferences
        Add-StateItem $state CompletedItems "Set AC sleep to Never and AC display timeout to 60 minutes"
    } catch { Add-StateItem $state Warnings "Power settings failed: $($_.Exception.Message)" }

    $state.CompletedAt = (Get-Date).ToString("o")
    $state.Outcome = if (@($state.Warnings).Count -eq 0) { "Completed" } else { "Completed with warnings" }
    Save-State $state
    Write-SystemReport $state
    try {
        Register-ReportTask $state
    } catch {
        Add-StateItem $state Warnings "Could not schedule the next-logon report: $($_.Exception.Message)"
        $state.Outcome = "Completed with warnings"
        Save-State $state
        Write-SystemReport $state
    }
    Remove-ResumeTask
    Remove-Item $StateFile -Force -ErrorAction SilentlyContinue
    Write-Host "System phase complete. Next, create/join the user and run Setup-User.cmd." -ForegroundColor Green
} catch {
    Write-Host "SYSTEM SETUP ERROR: $($_.Exception.Message)" -ForegroundColor Red
    if ($null -ne $state) {
        Add-StateItem $state Warnings "System setup stopped: $($_.Exception.Message)"
        $state.CompletedAt = (Get-Date).ToString("o")
        $state.Outcome = "Stopped with errors"
        Save-State $state
        Write-SystemReport $state
        try { Register-ReportTask $state } catch {}
    }
    try { Remove-ResumeTask } catch {}
    exit 1
} finally {
    if ($script:TranscriptStarted) { try { Stop-Transcript | Out-Null } catch {} }
}

# Setup-System.ps1 - Version 0.13
# PC Turn-Up. Run once after Windows OOBE from an administrator account.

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
$MaximumDellPasses = 4
$DellLogFile = Join-Path $ScriptDir "Dell-Command-Update.log"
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
        Version = "0.13"; UpdatePass = 0; DellPass = 0; StartedAt = (Get-Date).ToString("o"); CompletedAt = $null
        InitiatingUser = $identity.Name; Outcome = "In progress"
        CompletedItems = @(); Warnings = @(); UpdateResults = @(); DellResults = @()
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

function Test-UserInteractiveSession([string]$UserName) {
    $target = $UserName.Trim().ToLowerInvariant()
    foreach ($process in @(Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue)) {
        try {
            $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwner -ErrorAction Stop
            if ($owner.ReturnValue -eq 0) {
                $candidate = "$($owner.Domain)\$($owner.User)".ToLowerInvariant()
                if ($candidate -eq $target) { return $true }
            }
        } catch {}
    }
    return $false
}

function Start-ReportTaskForInteractiveUser([psobject]$State) {
    if (Test-UserInteractiveSession $State.InitiatingUser) {
        Start-ScheduledTask -TaskName $ReportTaskName
        Write-Host "The initiating administrator is signed in; opening the report now." -ForegroundColor Green
    } else {
        Write-Host "The report will open when the initiating administrator next signs in." -ForegroundColor Yellow
    }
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
            return $true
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
    return $false
}

function Get-ComputerManufacturer {
    [string](Get-CimInstance -ClassName Win32_ComputerSystem).Manufacturer
}

function Get-DellCommandUpdateCli {
    @(
        "$env:ProgramFiles\Dell\CommandUpdate\dcu-cli.exe",
        "${env:ProgramFiles(x86)}\Dell\CommandUpdate\dcu-cli.exe"
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
}

function Install-DellCommandUpdate {
    if (Get-DellCommandUpdateCli) { return }
    Write-Step "Installing Dell Command Update"
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) { throw "Dell Command Update is not installed and winget is unavailable." }

    foreach ($packageId in @("Dell.CommandUpdate", "Dell.CommandUpdate.Universal")) {
        & $winget.Source install --id $packageId --exact --scope machine --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
        if (Get-DellCommandUpdateCli) { return }
    }
    throw "Dell Command Update could not be installed or its CLI was not found after installation."
}

function Add-DellResult {
    param([psobject]$State, [string]$Operation, [int]$ExitCode, [string]$Result, [bool]$Reboot)
    $State.DellResults = @(@($State.DellResults) + [PSCustomObject]@{
        Pass = $State.DellPass; Operation = $Operation; ExitCode = $ExitCode; Result = $Result; Reboot = $Reboot
    })
    Save-State $State
}

function Restart-ForResume([psobject]$State, [string]$Reason) {
    Write-Host "$Reason Restarting; system setup will resume automatically." -ForegroundColor Yellow
    Save-State $State
    if ($script:TranscriptStarted) { Stop-Transcript | Out-Null; $script:TranscriptStarted = $false }
    Restart-Computer -Force
    exit
}

function Invoke-DellCommand([string]$Cli, [string[]]$Arguments) {
    $process = Start-Process -FilePath $Cli -ArgumentList $Arguments -Wait -PassThru -NoNewWindow
    [int]$process.ExitCode
}

function Invoke-DellUpdatePhase([psobject]$State) {
    $manufacturer = Get-ComputerManufacturer
    if ($manufacturer -notmatch "Dell") {
        Add-StateItem $State CompletedItems "Dell Command Update not applicable (manufacturer: $manufacturer)"
        Save-State $State
        return
    }

    Install-DellCommandUpdate
    $cli = Get-DellCommandUpdateCli
    if (-not $cli) { throw "Dell Command Update CLI is unavailable." }

    while ($State.DellPass -lt $MaximumDellPasses) {
        $State.DellPass++
        Write-Step "Dell Command Update pass $($State.DellPass) of $MaximumDellPasses"
        $scanCode = Invoke-DellCommand $cli @("/scan", "-silent", "-outputLog=`"$DellLogFile`"")
        switch ($scanCode) {
            500 {
                Add-DellResult $State "Scan" $scanCode "No Dell updates found" $false
                Add-StateItem $State CompletedItems "Installed all applicable Dell driver, firmware, BIOS, and application updates"
                Save-State $State
                return
            }
            0 { Add-DellResult $State "Scan" $scanCode "Dell updates found" $false }
            1 {
                Add-DellResult $State "Scan" $scanCode "Reboot required" $true
                Restart-ForResume $State "Dell Command Update scan requires a reboot."
            }
            5 {
                Add-DellResult $State "Scan" $scanCode "Previous reboot pending" $true
                Restart-ForResume $State "Dell Command Update found a pending reboot."
            }
            default {
                Add-DellResult $State "Scan" $scanCode "Failed" $false
                throw "Dell Command Update scan failed with exit code $scanCode."
            }
        }

        $applyCode = Invoke-DellCommand $cli @("/applyUpdates", "-silent", "-reboot=disable", "-autoSuspendBitLocker=enable", "-outputLog=`"$DellLogFile`"")
        switch ($applyCode) {
            0 { Add-DellResult $State "Apply" $applyCode "Updates applied" $false }
            1 {
                Add-DellResult $State "Apply" $applyCode "Updates applied; reboot required" $true
                Restart-ForResume $State "Dell updates require a reboot."
            }
            5 {
                Add-DellResult $State "Apply" $applyCode "Previous reboot pending" $true
                Restart-ForResume $State "Dell Command Update found a pending reboot."
            }
            default {
                Add-DellResult $State "Apply" $applyCode "Failed" $false
                throw "Dell Command Update installation failed with exit code $applyCode."
            }
        }
    }
    throw "Dell Command Update reached the $MaximumDellPasses-pass safety limit; Dell updates may remain."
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
        "TIMELY PC BOOTSTRAP - PC TURN-UP REPORT", "=======================================", "",
        "STATUS: $($State.Outcome.ToUpperInvariant())", "", "Started: $($State.StartedAt)", "Completed: $($State.CompletedAt)", "", "COMPLETED ITEMS", "---------------"
    )
    foreach ($item in $State.CompletedItems) { $lines += "[x] $item" }
    $lines += @("", "WARNINGS", "--------")
    if (@($State.Warnings).Count -eq 0) { $lines += "None" } else { foreach ($item in $State.Warnings) { $lines += "[!] $item" } }
    $lines += @("", "NEXT STEP", "---------", "[ ] Create the intended local user or join the domain", "[ ] Sign in as each intended user and run User Setup once for that account", "[ ] Command: irm https://get.timelyep.com/user | iex", "", "WINDOWS UPDATE RESULTS", "----------------------")
    if (@($State.UpdateResults).Count -eq 0) { $lines += "No updates were installed during this run." }
    foreach ($item in $State.UpdateResults) { $lines += "[$($item.Status)] $($item.Title) (pass $($item.Pass), $($item.HResult), reboot=$($item.Reboot))" }
    $lines += @("", "DELL COMMAND UPDATE RESULTS", "---------------------------")
    if (@($State.DellResults).Count -eq 0) { $lines += "No Dell update operations were required." }
    foreach ($item in $State.DellResults) { $lines += "[$($item.Result)] $($item.Operation) (pass $($item.Pass), exit=$($item.ExitCode), reboot=$($item.Reboot))" }
    if (Test-Path -LiteralPath $DellLogFile) { $lines += "Dell detail log: $DellLogFile" }
    $lines | Set-Content $ReportFile -Encoding UTF8
}

try {
    if (-not (Test-Admin)) { throw "System setup must be run as Administrator." }
    Start-Transcript $LogFile -Append | Out-Null
    $script:TranscriptStarted = $true
    Write-Host "Timely PC Bootstrap v0.13 - PC Turn-Up (once per computer)" -ForegroundColor Cyan

    if ($Resume) {
        if (-not (Test-Path $StateFile)) { throw "System resume state not found: $StateFile" }
        $state = Get-Content -Raw $StateFile | ConvertFrom-Json
    } else {
        $state = New-SystemState
        Save-State $state
        Register-ResumeTask
    }

    try {
        Set-PowerPreferences
        Add-StateItem $state CompletedItems "Set AC sleep to Never before updates and AC display timeout to 60 minutes"
    } catch { Add-StateItem $state Warnings "Power settings failed: $($_.Exception.Message)" }
    Save-State $state
    if ($Resume) { Start-Sleep -Seconds 60 }

    [void](Invoke-WindowsUpdatePhase $state)
    Save-State $state
    Invoke-DellUpdatePhase $state
    Write-Step "Final Windows Update verification after vendor updates"
    $finalWindowsClean = Invoke-WindowsUpdatePhase $state
    if ($finalWindowsClean) {
        Add-StateItem $state CompletedItems "Completed final Windows Update verification after vendor updates"
    } else {
        Add-StateItem $state Warnings "Final Windows Update verification did not reach a clean scan"
    }
    Save-State $state
    try {
        Install-Chrome
        Add-StateItem $state CompletedItems "Installed Google Chrome machine-wide"
        Set-ChromeDefaultAssociations
        Add-StateItem $state CompletedItems "Imported Chrome defaults for subsequently created user profiles"
    } catch { Add-StateItem $state Warnings "Chrome setup failed: $($_.Exception.Message)" }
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
    if (Get-ScheduledTask $ReportTaskName -ErrorAction SilentlyContinue) {
        try {
            Start-ReportTaskForInteractiveUser $state
        } catch {
            Add-StateItem $state Warnings "Could not open the report immediately; it remains scheduled for next sign-in: $($_.Exception.Message)"
            $state.Outcome = "Completed with warnings"
            Save-State $state
            Write-SystemReport $state
        }
    }
    Remove-ResumeTask
    Remove-Item $StateFile -Force -ErrorAction SilentlyContinue
    Write-Host "PC Turn-Up complete. Run User Setup once while signed in as each intended user." -ForegroundColor Green
} catch {
    Write-Host "SYSTEM SETUP ERROR: $($_.Exception.Message)" -ForegroundColor Red
    if ($null -ne $state) {
        Add-StateItem $state Warnings "System setup stopped: $($_.Exception.Message)"
        $state.CompletedAt = (Get-Date).ToString("o")
        $state.Outcome = "Stopped with errors"
        Save-State $state
        Write-SystemReport $state
        try {
            Register-ReportTask $state
            Start-ReportTaskForInteractiveUser $state
        } catch {}
    }
    try { Remove-ResumeTask } catch {}
    exit 1
} finally {
    if ($script:TranscriptStarted) { try { Stop-Transcript | Out-Null } catch {} }
}

[CmdletBinding()]
param(
    [ValidateSet('Menu','Preview','Install','Repair','Restore','Uninstall','Diagnose','CheckUpdate','Update')]
    [string]$Action = 'Menu',
    [string]$Installation = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$Components,
    [string]$File,
    [switch]$IncludeCourseOverrides
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Modules\Pack.psm1') -Force
. (Join-Path $PSScriptRoot 'Modules\OperationLog.ps1')

. (Join-Path $PSScriptRoot 'Modules\Update.ps1')
$script:manifest = Get-PackManifest
if ($Action -in 'CheckUpdate','Update') {
    $available = Get-PackUpdate $script:manifest.version
    if (!$available) { Write-Host "No newer stable release for v$($script:manifest.version)."; return }
    if ($Action -eq 'CheckUpdate') { $available | Select-Object Version, Size, Url; return }
    Install-PackUpdate $available $PSScriptRoot $script:manifest.version
    return
}
$script:bundle = Join-Path $PSScriptRoot 'Assets\Bundled'
$script:defaultSelection = @($script:manifest.components | Where-Object default | ForEach-Object id)
$script:courseSelection = $script:defaultSelection + 'Courses'

function Read-BundleIndex {
    if (!(Test-Path -LiteralPath $script:bundle -PathType Container)) {
        throw 'Use the complete pack ZIP from GitHub Releases, or place this installer update in an extracted pack folder.'
    }
    $index = @(Import-Csv -LiteralPath (Join-Path $PSScriptRoot 'Assets\Bundle.csv'))
    if (!$index.Count) { throw 'The bundled asset manifest is empty.' }
    $index
}

function Write-InstallContext($Install) {
    Write-Host "$($script:manifest.name) $($script:manifest.version)" -ForegroundColor Cyan
    if ($Install.Version) { Write-Host "Retro Rewind $($Install.Version) at $($Install.RetroRoot)" }
    else { Write-Host "Retro Rewind version.txt was not found at $($Install.RetroRoot)." -ForegroundColor Yellow }
    if ($Install.WiiDetected) { Write-Host "WiiCompiled setup $($Install.SetupVersion)" }
    if ($Install.Version -eq '6.14.3') {
        Write-Host '6.14.3 builds the MKDD race HUD from the pack and keeps the installed language files.'
    } elseif ($Install.Version -in $script:manifest.raceHudVersions) {
        Write-Host "The $($Install.Version) profile keeps the current race HUD and repairs the MKDD item-box placement."
    }
}

function Read-AddonPlan($Install, [string[]]$Selection, $TemporaryFiles, [object[]]$ScannedAssets, [switch]$AssetsOnly) {
    $planArgs = @{
        Install = $Install; Components = $Selection; Bundle = $script:bundle
        TemporaryFiles = $TemporaryFiles; AssetsOnly = $AssetsOnly
    }
    if ($null -ne $ScannedAssets) { $planArgs['ScannedAssets'] = $ScannedAssets }
    else { $planArgs['Index'] = @(Read-BundleIndex) }
    try {
        Write-Progress -Id 1 -Activity 'Scanning pack files' -Status 'Checking installation and asset manifest'
        Get-AddonPlan @planArgs -Scan {
            param($Path, $Done, $Total)
            Write-Progress -Id 1 -Activity 'Scanning pack files' -Status "$Done of $Total files checked" -CurrentOperation $Path -PercentComplete ([int](100 * $Done / $Total))
        }
    } finally { Write-Progress -Id 1 -Activity 'Scanning pack files' -Completed }
}

function Invoke-InstallerAction {
    param($Install, [string]$Mode, [string[]]$Selection, [string]$Target, [object[]]$ScannedAssets, [switch]$Page)
    $log = New-PackOperationLog $Install $Mode $Selection $Target
    $result = [pscustomobject]@{
        Mode = $Mode; Log = $log; Files = [Collections.Generic.List[object]]::new()
        Changed = 0; Skipped = 0; Failed = 0; Unprocessed = 0; BackedUp = 0; Error = $null; Lines = @()
    }
    if ($Mode -eq 'Diagnose') {
        try {
            $diagnosticRoot = if ($Install.LaunchXml) {
                Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Install.LaunchXml))
            } else { $Install.Location }
            $result.Lines = @(& (Join-Path $PSScriptRoot 'Tools\Check-RetroRewind-Routing.ps1') -WheelWizardRoot $diagnosticRoot -RetroRewindRoot $Install.RetroRoot)
            foreach ($line in $result.Lines) { Write-PackLog $log 'DIAGNOSE' $line }
            if ($Page) { return $result }
            $result.Lines
        } catch {
            $result.Error = $_.Exception.Message
            Write-PackLog $log 'ERROR' $result.Error
            if ($Page) { return $result }
            throw
        } finally {
            $log.Writer.Dispose()
            if (!$Page) { Write-Host "Log: $($log.Path)" }
        }
        return
    }
    $readOnly = $Mode -eq 'Preview' -or ($Mode -eq 'Restore' -and !$Target)
    $temporaryFiles = [Collections.Generic.List[string]]::new()
    $plan = @()
    try {
        if (!$Install.Version) { throw 'Specify a valid CT-MKWII or RetroRewind6 folder.' }
        if (!$readOnly) { Assert-PackIdle }
        $restore = $Mode -in @('Restore','Uninstall')
        if ($restore) {
            $plan = @(Get-PackRestorePlan $Install)
            if ($Mode -eq 'Restore' -and $Target) {
                $relative = $Target.Replace('\','/')
                $plan = @($plan | Where-Object { $_.RelativePath -eq $relative -or $_.Key -eq $relative })
            }
        } else {
            $plan = @(Read-AddonPlan $Install $Selection $temporaryFiles $ScannedAssets)
        }
        if (!$plan.Count) {
            $result.Lines = @('No matching files are tracked for this operation.')
            Write-PackLog $log 'PLAN' $result.Lines[0]
            if ($Page) { return $result }
            Write-Host $result.Lines[0]
            return
        }
        if ($readOnly) {
            foreach ($row in $plan) {
                $reason = if ($row.Status -eq 'Skipped') {
                    $result.Skipped++
                    Get-PackSkipReason $row.Action
                } else { $row.Action }
                Add-PackResultRow $result $row $row.Status $reason $true
            }
            if ($Page) { return $result }
            $result.Files | Format-Table Status, Component, RelativePath, Reason -AutoSize | Out-Host
            return
        }
        if ($Mode -eq 'Uninstall') {
            $blocked = $plan | Where-Object {
                $_.Status -eq 'Skipped' -and $_.Component -in @('Routing','LauncherRouting') -and
                (Test-AddonConfigured $Install $_.Component $_.RelativePath)
            } | Select-Object -First 1
            if ($blocked) {
                throw "Routing was edited after installation at $($blocked.TargetPath). Repair it against the current build before uninstalling."
            }
        }
        $total = $plan.Count
        $ready = @($plan | Where-Object Status -eq 'Ready').Count
        $summary = "$ready changes ready, $($total - $ready) skipped during preview."
        Write-Host $summary
        Write-PackLog $log 'PLAN' $summary
        try {
            Invoke-PackPlan $Install $plan -Restore:$restore -StopOnFailure -Report {
                param($Row, $Status, $Message, $Done)
                switch ($Status) {
                    'Skipped' { $result.Skipped++; $Message = Get-PackSkipReason $Message }
                    'Backed up' { $result.BackedUp++ }
                    'Patched' { $result.Changed++ }
                    'Restored' { $result.Changed++ }
                    'Failed' { $result.Failed++ }
                }
                Add-PackResultRow $result $Row $Status $Message $Done
                $processed = $result.Files.Count
                $detail = "$Status $($Row.RelativePath) - $Message"
                if ($Status -eq 'Failed') { Write-Warning $detail }
                else { Write-Verbose $detail }
                Write-Progress -Id 2 -Activity "$Mode pack" -Status "$processed of $total files processed" -CurrentOperation $detail -PercentComplete ([int](100 * $processed / $total))
            }
        } finally { Write-Progress -Id 2 -Activity "$Mode pack" -Completed }
        if ($Page) { return $result }
        Write-Host "Finished. Changed $($result.Changed) files, skipped $($result.Skipped)."
        foreach ($group in $result.Files | Where-Object Status -eq 'Skipped' | Group-Object Reason) {
            Write-Host "  $($group.Count)  $($group.Name)"
        }
    } catch {
        $result.Error = $_.Exception.Message
        Write-PackLog $log 'ERROR' $result.Error
        if ($Page) { return $result }
        throw
    } finally {
        if (!$readOnly -and $result.Error -and $plan.Count) {
            $processedKeys = @{}
            foreach ($row in $result.Files) { $processedKeys[$row.Key] = $true }
            foreach ($row in $plan) {
                if (!$processedKeys.ContainsKey($row.Key)) {
                    $result.Unprocessed++
                    Add-PackResultRow $result $row 'Not run' 'The operation stopped before this file was processed.' $true
                }
            }
        }
        Write-PackLog $log 'SUMMARY' "Changed $($result.Changed) | Backed up $($result.BackedUp) | Skipped $($result.Skipped) | Failed $($result.Failed) | Not run $($result.Unprocessed)"
        foreach ($group in $result.Files | Where-Object Status -eq 'Skipped' | Group-Object Reason) {
            Write-PackLog $log 'SKIP TOTAL' "$($group.Count) | $($group.Name)"
        }
        $log.Writer.Dispose()
        if (!$Page) { Write-Host "Log: $($log.Path)" }
        foreach ($temp in $temporaryFiles) {
            if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        }
    }
}

if ($Action -eq 'Menu') {
    . (Join-Path $PSScriptRoot 'Modules\ConsoleMenu.ps1')
    Start-PackMenu $Installation
    return
}

$install = Find-PackInstall $Installation
$selection = @(if ($Components) { $Components.Split(',') | ForEach-Object Trim | Where-Object { $_ } }
    else { $script:defaultSelection })
if ($IncludeCourseOverrides -and 'Courses' -notin $selection) { $selection += 'Courses' }
$valid = @($script:manifest.components | ForEach-Object id)
if (!$selection -or @($selection | Where-Object { $_ -notin $valid }).Count) {
    throw "Use a comma-separated list from $($valid -join ', ')."
}
if ($Action -ne 'Diagnose') { Write-InstallContext $install }
Invoke-InstallerAction -Install $install -Mode $Action -Selection $selection -Target $File

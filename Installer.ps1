[CmdletBinding()]
param(
    [ValidateSet('Preview','Install','Repair','Restore','Uninstall','Diagnose')]
    [string]$Action = 'Preview',
    [string]$Installation = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$Components,
    [string]$File,
    [switch]$IncludeCourseOverrides
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Modules\Pack.psm1') -Force

$manifest = Get-PackManifest
$install = Find-PackInstall $Installation
if ($Action -eq 'Diagnose') {
    $diagnosticRoot = if ($install.LaunchXml) {
        Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $install.LaunchXml))
    } else { $Installation }
    & (Join-Path $PSScriptRoot 'Tools\Check-RetroRewind-Routing.ps1') -WheelWizardRoot $diagnosticRoot -RetroRewindRoot $install.RetroRoot
    return
}
if (!$install.Version) {
    throw "Retro Rewind version.txt was not found at $($install.RetroRoot). Use -Installation to select the CT-MKWII or RetroRewind6 folder."
}
Write-Host "$($manifest.name) $($manifest.version)"
Write-Host "Retro Rewind $($install.Version) at $($install.RetroRoot)"
if ($install.WiiDetected) { Write-Host "WiiCompiled setup $($install.SetupVersion)" }
Write-Host "Recovery store: $(Get-RecoveryFolder $install)"

$temporaryFiles = [Collections.Generic.List[string]]::new()
try {
    $restore = $Action -in @('Restore','Uninstall')
    if ($restore) {
        $plan = @(Get-PackRestorePlan $install)
        if ($Action -eq 'Restore' -and $File) {
            $relative = $File.Replace('\','/')
            $plan = @($plan | Where-Object { $_.RelativePath -eq $relative -or $_.Key -eq $relative })
        }
    } else {
        $selection = @(if ($Components) { $Components.Split(',') | ForEach-Object Trim | Where-Object { $_ } }
            else { $manifest.components | Where-Object default | ForEach-Object id })
        if ($IncludeCourseOverrides -and 'Courses' -notin $selection) { $selection += 'Courses' }
        $valid = @($manifest.components | ForEach-Object id)
        if (!$selection -or @($selection | Where-Object { $_ -notin $valid }).Count) {
            throw "Use a comma-separated list from $($valid -join ', ')."
        }
        $bundle = Join-Path $PSScriptRoot 'Assets\Bundled'
        if (!(Test-Path -LiteralPath $bundle -PathType Container)) {
            throw "Download the complete v$($manifest.version) pack ZIP from GitHub Releases. It includes the installer and the assets."
        }
        $index = @(Import-Csv -LiteralPath (Join-Path $PSScriptRoot 'Assets\Bundle.csv'))
        if (!$index.Count) { throw 'The bundled asset manifest is empty.' }
        $plan = @(Get-AddonPlan $install $bundle $index $selection $temporaryFiles)
    }

    if (!$plan.Count) {
        Write-Host 'No matching files are tracked for this operation.'
        return
    }
    $plan | Format-Table Component, RelativePath, Action, Status -AutoSize
    if ($Action -eq 'Preview') {
        Write-Host 'Run Start-Installer.cmd -Action Install to apply this plan.'
        return
    }
    if ($Action -eq 'Restore' -and !$File) {
        Write-Host 'Use -File with a displayed relative path to restore one file, or -Action Uninstall to restore the pack.'
        return
    }

    if ($Action -eq 'Uninstall') {
        $blocked = $plan | Where-Object {
            $_.Status -eq 'Skipped' -and $_.Component -in @('Routing','LauncherRouting') -and
            (Test-AddonConfigured $install $_.Component $_.RelativePath)
        } | Select-Object -First 1
        if ($blocked) {
            throw "Routing was edited after installation at $($blocked.TargetPath). Preview and repair it against the current build before uninstalling."
        }
    }

    $total = $plan.Count
    $progress = @{ Done = 0; Changed = 0; Skipped = 0 }
    Invoke-PackPlan $install $plan -Restore:$restore -StopOnFailure -Report {
        param($Row, $Status, $Message, $Done)
        if ($Done) {
            $progress.Done++
            if ($Status -eq 'Skipped') { $progress.Skipped++ }
            if ($Status -in @('Patched','Restored')) { $progress.Changed++ }
        }
        $suffix = if ($Message) { " ($Message)" } else { '' }
        Write-Host "[$($progress.Done)/$total] $Status $($Row.RelativePath)$suffix"
    }
    Write-Host "Finished. Changed $($progress.Changed) files, skipped $($progress.Skipped)."
} finally {
    foreach ($temp in $temporaryFiles) {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

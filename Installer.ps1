[CmdletBinding()]
param(
    [ValidateSet('Menu','Preview','Install','Repair','Restore','Uninstall','Diagnose')]
    [string]$Action = 'Menu',
    [string]$Installation = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$Components,
    [string]$File,
    [switch]$IncludeCourseOverrides
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Modules\Pack.psm1') -Force

$script:manifest = Get-PackManifest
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
    if ($Install.Version -and $script:manifest.assetHolds.PSObject.Properties[$Install.Version]) {
        Write-Host "The $($Install.Version) profile keeps the current race HUD. Older race HUD overrides are skipped."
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
    param($Install, [string]$Mode, [string[]]$Selection, [string]$Target, [object[]]$ScannedAssets)
    if ($Mode -eq 'Diagnose') {
        $diagnosticRoot = if ($Install.LaunchXml) {
            Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Install.LaunchXml))
        } else { $Install.Location }
        & (Join-Path $PSScriptRoot 'Tools\Check-RetroRewind-Routing.ps1') -WheelWizardRoot $diagnosticRoot -RetroRewindRoot $Install.RetroRoot
        return
    }
    if (!$Install.Version) { throw 'Specify a valid CT-MKWII or RetroRewind6 folder.' }
    $readOnly = $Mode -eq 'Preview' -or ($Mode -eq 'Restore' -and !$Target)
    if (!$readOnly) { Assert-PackIdle }

    $temporaryFiles = [Collections.Generic.List[string]]::new()
    try {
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
            Write-Host 'No matching files are tracked for this operation.'
            return
        }
        if ($readOnly) {
            $plan | Format-Table Component, RelativePath, Action, Status -AutoSize | Out-Host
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
        Write-Host "$ready changes ready, $($total - $ready) skipped during preview."
        $progress = @{ Done = 0; Changed = 0; Skipped = 0 }
        try {
            Invoke-PackPlan $Install $plan -Restore:$restore -StopOnFailure -Report {
                param($Row, $Status, $Message, $Done)
                if ($Done) {
                    $progress.Done++
                    if ($Status -eq 'Skipped') { $progress.Skipped++ }
                    if ($Status -in @('Patched','Restored')) { $progress.Changed++ }
                }
                $suffix = if ($Message) { " ($Message)" } else { '' }
                $detail = "$Status $($Row.RelativePath)$suffix"
                if ($Status -eq 'Failed') { Write-Warning $detail }
                else { Write-Verbose $detail }
                Write-Progress -Id 2 -Activity "$Mode pack" -Status "$($progress.Done) of $total files processed" -CurrentOperation $detail -PercentComplete ([int](100 * $progress.Done / $total))
            }
        } finally { Write-Progress -Id 2 -Activity "$Mode pack" -Completed }
        Write-Host "Finished. Changed $($progress.Changed) files, skipped $($progress.Skipped)."
    } finally {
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

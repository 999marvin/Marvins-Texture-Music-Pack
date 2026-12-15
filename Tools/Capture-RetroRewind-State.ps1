[CmdletBinding()]
param(
    [string]$OutputDirectory,
    [string]$WheelWizardRoot = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$RetroRewindRoot,
    [string]$DolphinRoot = (Join-Path $env:APPDATA 'Dolphin Emulator'),
    [string]$ReferenceManifest,
    [switch]$InventoryOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-LocalFiles([string]$Directory) {
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Directory)
    while ($pending.Count -gt 0) {
        foreach ($entry in Get-ChildItem -LiteralPath $pending.Pop() -Force) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                Write-Warning "Skipped linked path $($entry.FullName)"
                continue
            }
            if ($entry.PSIsContainer) {
                $pending.Push($entry.FullName)
            } else {
                $entry
            }
        }
    }
}

$wheelWizard = [IO.Path]::GetFullPath($WheelWizardRoot).TrimEnd('\')
$dolphin = [IO.Path]::GetFullPath($DolphinRoot).TrimEnd('\')
$recomp = Join-Path $wheelWizard 'Recomp'
$userData = Join-Path $recomp 'UserData'
$runtime = Join-Path $recomp 'Install\RetroRewind'
$gameFiles = Join-Path $recomp 'Install\GameAssets\DATA\files'
$launch = Join-Path $wheelWizard 'RetroRewind\riivolution'
$config = Join-Path $userData 'Config.toml'

if (!$RetroRewindRoot) {
    $RetroRewindRoot = Join-Path $wheelWizard 'RetroRewind\RetroRewind6'
    if (Test-Path -LiteralPath $config -PathType Leaf) {
        $setting = Select-String -LiteralPath $config -Pattern '^\s*retro_rewind_root\s*=\s*(?<path>"(?:\\.|[^"\\])*"|''[^'']*'')' | Select-Object -First 1
        if ($setting) {
            $literal = $setting.Matches[0].Groups['path'].Value
            $configured = if ($literal.StartsWith('"')) { $literal | ConvertFrom-Json } else { $literal.Trim("'") }
            if ($configured -and (Test-Path -LiteralPath $configured -PathType Container)) {
                $RetroRewindRoot = $configured
            } elseif ($configured) {
                Write-Warning "The configured Retro Rewind path is unavailable. Checking the default location."
            }
        }
    }
}
$pack = [IO.Path]::GetFullPath($RetroRewindRoot).TrimEnd('\')
$versionFile = Join-Path $pack 'version.txt'
$rrVersion = if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
    (Get-Content -LiteralPath $versionFile -Raw).Trim()
}
$build = Join-Path $runtime 'build-fingerprint.json'
$setupVersion = if (Test-Path -LiteralPath $build -PathType Leaf) {
    $info = Get-Content -LiteralPath $build -Raw | ConvertFrom-Json
    if ($info.PSObject.Properties['SetupVersion']) { [string]$info.SetupVersion }
}
if (!(Test-Path -LiteralPath $pack -PathType Container)) {
    Write-Warning "Retro Rewind pack folder is unavailable at $pack"
}
if (!$InventoryOnly -and @(Get-Process -Name WheelWizardWindows,WheelWizard,Dolphin,RetroRewind,RetroRewind-Nintendo-Bluetooth,WiiCompiled,WiiCompiled-Setup -ErrorAction SilentlyContinue).Count) {
    throw 'Close Wheel Wizard, Retro Rewind, WiiCompiled, and Dolphin before capturing files.'
}

if (!$OutputDirectory) {
    $name = 'RetroRewind-Snapshot-{0}-{1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd-HHmmss')
    $OutputDirectory = Join-Path ([Environment]::GetFolderPath('MyDocuments')) $name
}
$destination = [IO.Path]::GetFullPath($OutputDirectory).TrimEnd('\')
foreach ($source in @($wheelWizard, $dolphin, $pack)) {
    if ($destination.Equals($source, [StringComparison]::OrdinalIgnoreCase) -or
        $destination.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Use an output directory outside the game and emulator folders.'
    }
}
if (Test-Path -LiteralPath $destination) { throw "Choose a new output directory. This one already exists at $destination" }

$baseline = if ($ReferenceManifest) { @(Import-Csv -LiteralPath $ReferenceManifest) }
$localAllyBackups = @(Get-ChildItem -LiteralPath (Split-Path -Parent $wheelWizard) -Directory -Force -ErrorAction SilentlyContinue |
    Where-Object Name -Like ((Split-Path -Leaf $wheelWizard) + '.before-AllySetup-*') |
    Select-Object -ExpandProperty FullName)
$sources = [ordered]@{
    'RetroRewind6'         = @($pack)
    'LaunchPatches'        = @((Join-Path $launch 'RetroRewind6.xml'))
    'WheelWizardMods'      = @((Join-Path $wheelWizard 'Mods'))
    'WheelWizardSettings'  = @((Join-Path $wheelWizard 'config.json'))
    'WiiCompiledRuntime'   = @($runtime)
    'WiiCompiledGameUI'    = @((Join-Path $gameFiles 'Scene\UI'))
    'WiiCompiledSettings'  = @(Get-ChildItem -LiteralPath $userData -File -Force -ErrorAction SilentlyContinue |
        Where-Object Extension -In '.toml', '.controller', '.dat', '.ini', '.txt' |
        ForEach-Object FullName)
    'RetroRewindSave'      = @((Join-Path $launch 'save'))
    'WiiCompiledNAND'     = @((Join-Path $userData 'NAND'))
    'DolphinRiivolution'  = @((Join-Path $dolphin 'Load\Riivolution'))
    'DolphinTextures'     = @((Join-Path $dolphin 'Load\Textures'))
    'DolphinGraphicMods'  = @((Join-Path $dolphin 'Load\GraphicMods'))
    'DolphinMii'          = @((Join-Path $dolphin 'Wii\shared2\menu\FaceLib\RFL_DB.dat'))
}
$fileSets = foreach ($group in $sources.Keys) {
    foreach ($path in $sources[$group]) {
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if (!$item) { continue }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Write-Warning "Skipped linked path $($item.FullName)"
            continue
        }
        $files = if ($item.PSIsContainer) { @(Get-LocalFiles $item.FullName) } else { @($item) }
        foreach ($file in $files) {
            $relative = if ($item.PSIsContainer) {
                $file.FullName.Substring($item.FullName.TrimEnd('\').Length + 1)
            } else { $file.Name }
            [pscustomobject]@{ Group = $group; File = $file; RelativePath = $relative }
        }
    }
}
if (!$fileSets) { throw 'No Retro Rewind, WiiCompiled, or Dolphin mod files were found.' }

[void][IO.Directory]::CreateDirectory($destination)
$fileDirectory = Join-Path $destination 'Files'
$currentGroup = $null
$rows = @(foreach ($entry in $fileSets) {
    if ($currentGroup -ne $entry.Group) {
        $currentGroup = $entry.Group
        Write-Host "Reading $currentGroup..."
    }
    $sourceHash = (Get-FileHash -LiteralPath $entry.File.FullName -Algorithm SHA256).Hash
    if (!$InventoryOnly) {
        $copy = Join-Path (Join-Path $fileDirectory $entry.Group) $entry.RelativePath
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($copy))
        [IO.File]::Copy($entry.File.FullName, $copy)
        if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $sourceHash) {
            throw "Hash mismatch in $copy. Close any running updater and capture to a new directory."
        }
    }
    [pscustomobject]@{
        Group = $entry.Group
        RelativePath = $entry.RelativePath
        Bytes = $entry.File.Length
        SHA256 = $sourceHash
    }
})

if ($ReferenceManifest) {
    $compareGroups = @('RetroRewind6', 'LaunchPatches', 'WheelWizardMods', 'WiiCompiledGameUI',
        'WiiCompiledRuntime', 'DolphinRiivolution', 'DolphinTextures', 'DolphinGraphicMods')
    $before = @{}
    $after = @{}
    foreach ($row in $baseline) {
        if ($row.Group -in $compareGroups) { $before[$row.Group + '|' + $row.RelativePath] = $row }
    }
    foreach ($row in $rows) {
        if ($row.Group -in $compareGroups) { $after[$row.Group + '|' + $row.RelativePath] = $row }
    }
    $differences = @(foreach ($key in @($before.Keys) + @($after.Keys) | Sort-Object -Unique) {
        $old = $before[$key]
        $new = $after[$key]
        if ($old -and $new -and $old.SHA256 -eq $new.SHA256) { continue }
        $file = if ($new) { $new } else { $old }
        $status = if (!$old) { 'Added' } elseif (!$new) { 'Missing' } else { 'Changed' }
        [pscustomobject]@{
            Status = $status
            Group = $file.Group
            RelativePath = $file.RelativePath
            ReferenceSHA256 = $(if ($old) { $old.SHA256 })
            CurrentSHA256 = $(if ($new) { $new.SHA256 })
        }
    })
    $diffPath = Join-Path $destination 'Differences.csv'
    if ($differences.Count) {
        $differences | Export-Csv -LiteralPath $diffPath -NoTypeInformation -Encoding UTF8
    } else {
        'Status,Group,RelativePath,ReferenceSHA256,CurrentSHA256' | Set-Content -LiteralPath $diffPath -Encoding UTF8
    }
    Write-Host "$($differences.Count) file differences. Review Differences.csv."
}

[ordered]@{
    CapturedAtUtc = [DateTime]::UtcNow.ToString('o')
    Computer = $env:COMPUTERNAME
    RetroRewindRoot = $pack
    RetroRewindVersion = $rrVersion
    WiiCompiledSetupVersion = $setupVersion
    WheelWizardRoot = $wheelWizard
    DolphinRoot = $dolphin
    PreviousAllySetupFolders = $localAllyBackups
    InventoryOnly = [bool]$InventoryOnly
    FileCount = $rows.Count
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $destination 'Snapshot.json') -Encoding UTF8
$rows | Sort-Object Group, RelativePath | Export-Csv -LiteralPath (Join-Path $destination 'Manifest.csv') -NoTypeInformation -Encoding UTF8
Write-Host "Captured $($rows.Count) file hashes in $destination"

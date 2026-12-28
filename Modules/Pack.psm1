Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:spec = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\Manifest.json') -Raw | ConvertFrom-Json
$script:courseRoutes = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\Assets\CourseRoutes.json') -Raw | ConvertFrom-Json
$script:musicRoutes = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\Assets\MusicRoutes.json') -Raw | ConvertFrom-Json

function Get-PackManifest { $script:spec }

function Test-MyStuffRoute([string]$Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $xml = New-Object System.Xml.XmlDocument
        $xml.XmlResolver = $null
        $xml.Load($Path)
        $null -ne $xml.SelectSingleNode(
            "//folder[@external='/RetroRewind6/MyStuff' and @recursive='true' and (not(@disc) or @disc='/')]"
        )
    } catch { $false }
}

function Find-PackInstall {
    param([string]$Location = (Join-Path $env:APPDATA 'CT-MKWII'))
    $location = [IO.Path]::GetFullPath($Location)
    if (Test-Path -LiteralPath (Join-Path $location 'version.txt') -PathType Leaf) {
        $retro = $location
        $parent = Split-Path -Parent $retro
        $wheel = if ((Split-Path -Leaf $parent) -eq 'RetroRewind') { Split-Path -Parent $parent }
    } else {
        $wheel = $location
        $retro = Join-Path $wheel 'RetroRewind\RetroRewind6'
        $config = Join-Path $wheel 'Recomp\UserData\Config.toml'
        if (Test-Path -LiteralPath $config -PathType Leaf) {
            $setting = Select-String -LiteralPath $config -Pattern '^\s*retro_rewind_root\s*=\s*(?<path>"(?:\\.|[^"\\])*"|''[^'']*'')' |
                Select-Object -First 1
            if ($setting) {
                $literal = $setting.Matches[0].Groups['path'].Value
                $configured = if ($literal.StartsWith('"')) { $literal | ConvertFrom-Json } else { $literal.Trim("'") }
                if ($configured) { $retro = [IO.Path]::GetFullPath($configured) }
            }
        }
    }

    $versionPath = Join-Path $retro 'version.txt'
    $version = if (Test-Path -LiteralPath $versionPath -PathType Leaf) {
        (Get-Content -LiteralPath $versionPath -Raw).Trim()
    }
    $packXml = Join-Path $retro 'xml\RetroRewind6.xml'
    $launchXml = $null
    $wiiUi = $null
    $wiiDetected = $false
    $setupVersion = $null
    if ($wheel) {
        $runtime = Join-Path $wheel 'Recomp\Install\RetroRewind'
        $launchXml = Join-Path $wheel 'RetroRewind\riivolution\RetroRewind6.xml'
        $wiiUi = Join-Path $wheel 'Recomp\Install\GameAssets\DATA\files\Scene\UI'
        $wiiDetected = Test-Path -LiteralPath (Join-Path $runtime 'RetroRewind.exe') -PathType Leaf
        $fingerprint = Join-Path $runtime 'build-fingerprint.json'
        if (Test-Path -LiteralPath $fingerprint -PathType Leaf) {
            try {
                $build = Get-Content -LiteralPath $fingerprint -Raw | ConvertFrom-Json
                if ($build.PSObject.Properties['SetupVersion']) { $setupVersion = [string]$build.SetupVersion }
            } catch { Write-Verbose "Could not read the WiiCompiled build fingerprint at $fingerprint" }
        }
    }

    $compatible = $version -in $script:spec.retroRewindVersions
    $myStuff = $compatible -and (Test-MyStuffRoute $packXml)
    if ($wiiDetected) { $myStuff = $myStuff -and (Test-MyStuffRoute $launchXml) }
    [pscustomobject]@{
        Location = $location
        RetroRoot = $retro
        Version = $version
        PackXml = $packXml
        LaunchXml = $launchXml
        MyStuff = $myStuff
        RetroUI = $compatible
        WiiUI = ($compatible -and $wiiDetected -and $setupVersion -in $script:spec.wiiCompiledSetupVersions -and
            (Test-Path -LiteralPath $wiiUi -PathType Container))
        WiiRoot = $wiiUi
        WiiDetected = $wiiDetected
        SetupVersion = $setupVersion
    }
}

function Get-CheckedPath([string]$Root, [string]$Relative) {
    if ([IO.Path]::IsPathRooted($Relative) -or $Relative -match ':') { throw "Invalid relative path $Relative" }
    $segments = @($Relative -split '[/\\]')
    foreach ($segment in $segments) {
        if (!$segment -or $segment -match '[. ]$' -or
            $segment.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
            $segment -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
            throw "Invalid file name in $Relative"
        }
    }
    $path = [IO.Path]::GetFullPath((Join-Path $Root ($segments -join '\')))
    $ancestor = $path
    while ($ancestor) {
        $item = Get-Item -LiteralPath $ancestor -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Linked path requires a direct folder selection: $ancestor"
        }
        $ancestor = [IO.Path]::GetDirectoryName($ancestor)
    }
    $path
}

function Get-AssetHash([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Container) { throw "Expected a file at $Path" }
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    } else { '' }
}

function Get-TargetPath($Install, [string]$Component, [string]$Relative) {
    if ($Component -in @('Routing', 'LauncherRouting')) {
        $expected = if ($Component -eq 'Routing') { 'xml/RetroRewind6.xml' } else { 'RetroRewind6.xml' }
        if ($Relative -ne $expected) { throw 'Unrecognized routing file.' }
        $root = if ($Component -eq 'Routing') { $Install.RetroRoot } else { Split-Path -Parent $Install.LaunchXml }
        return (Get-CheckedPath $root $Relative)
    }
    if ($Relative -like 'MarvinsTextureMusicPack/*') {
        $folder = $Component
        if ($Component -eq 'Textures' -and $Relative -match '^MarvinsTextureMusicPack/Textures-(?<build>[0-9]+\.[0-9]+\.[0-9]+)/') {
            $build = $Matches['build']
            if (!$script:spec.assetHolds.PSObject.Properties[$build]) { throw "Unknown texture profile: $build" }
            $folder = "Textures-$build"
        }
        $prefix = "MarvinsTextureMusicPack/$folder/"
        if (!$Relative.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid add-on path.' }
        $asset = $Relative.Substring($prefix.Length)
        if ($Component -in @('Music', 'Textures')) {
            $extensions = if ($Component -eq 'Music') { @('.brstm', '.brsar') } else { @('.szs') }
            if ($asset -match '[/\\]' -or [IO.Path]::GetExtension($asset) -notin $extensions) {
                throw "Invalid My Stuff asset path: $Relative"
            }
        } elseif ($Component -eq 'HudLayout') {
            if (!$script:raceHudSources.Contains($asset)) { throw "Unknown HUD asset: $Relative" }
        } elseif ($Component -eq 'Dialogs') {
            if ($asset -notin $script:dialogArchives) { throw "Unknown dialog archive: $Relative" }
        } elseif ($Component -eq 'Courses') {
            if (!$script:courseRoutes.PSObject.Properties[$asset] -or $asset -match '[/\\]') {
                throw "Unknown course asset: $Relative"
            }
        } elseif ($Component -notin @('RetroUI', 'WiiUI') -or $asset -notin $script:spec.managedPaths.$Component) {
            throw "Unknown add-on asset: $Relative"
        }
        return (Get-CheckedPath (Split-Path -Parent $Install.RetroRoot) $Relative)
    }
    if ($Component -in @('Music', 'Textures')) {
        $extension = [IO.Path]::GetExtension($Relative)
        $extensions = if ($Component -eq 'Music') { @('.brstm', '.brsar') } else { @('.szs') }
        if ($Relative -notmatch '^MyStuff/[^/\\]+$' -or $extension -notin $extensions) {
            throw "Invalid My Stuff asset path: $Relative"
        }
    } elseif ($Component -notin @('RetroUI', 'WiiUI') -or $Relative -notin $script:spec.managedPaths.$Component) {
        throw "Unrecognized managed asset path: $Relative"
    }
    $root = if ($Component -eq 'WiiUI') { $Install.WiiRoot } else { $Install.RetroRoot }
    if (!$root) { throw "This installation has no destination for $Component" }
    Get-CheckedPath $root $Relative
}

function Test-Component($Install, [string]$Component, [string]$Relative) {
    if ($Component -in @('Music','Textures','Courses') -and $Relative -like 'MarvinsTextureMusicPack/*') {
        return ($Install.Version -in $script:spec.retroRewindVersions)
    }
    switch ($Component) {
        'Music' { $Install.MyStuff }
        'Textures' { $Install.MyStuff }
        'RetroUI' { $Install.RetroUI }
        'WiiUI' { $Install.WiiUI }
        'HudLayout' { $Install.Version -in $script:spec.raceHudVersions }
        'Dialogs' { $Install.Version -in $script:spec.retroRewindVersions }
        'Routing' { $Install.Version -in $script:spec.retroRewindVersions }
        'LauncherRouting' { $Install.Version -in $script:spec.retroRewindVersions }
        default { $false }
    }
}

function Get-RecoveryFolder($Install, [string]$RecoveryRoot) {
    $base = if ($RecoveryRoot) { $RecoveryRoot } else { Join-Path $env:LOCALAPPDATA 'Marvins-Texture-Music-Pack\Recovery' }
    $identity = $Install.RetroRoot.TrimEnd('\').ToUpperInvariant() + '|' + ([string]$Install.WiiRoot).ToUpperInvariant()
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($algorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace('-', '')
    } finally { $algorithm.Dispose() }
    Get-CheckedPath $base $key
}

function Read-State([string]$Folder) {
    $path = Get-CheckedPath $Folder 'State.json'
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    } else {
        [pscustomobject]@{ Entries = @(); Pending = $null }
    }
}

function Get-PackRoutingNotice($Install) {
    if (!$Install.Version) { return }
    $state = Read-State (Get-RecoveryFolder $Install)
    foreach ($entry in $state.Entries | Where-Object { $_.Component -in @('Routing', 'LauncherRouting') }) {
        $path = Get-TargetPath $Install $entry.Component $entry.RelativePath
        if ($entry.RetroVersion -ne $Install.Version -or (Get-AssetHash $path) -ne $entry.InstalledHash) {
            if ($Install.Version -in $script:spec.retroRewindVersions) {
                return 'Retro Rewind routing changed since installation. Choose Install or repair standard pack to reapply it.'
            }
            return 'Retro Rewind was updated. The installed version needs a verified routing profile.'
        }
    }
}

function Write-State([string]$Folder, $State) {
    $path = Get-CheckedPath $Folder 'State.json'
    $temp = Join-Path $Folder ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temp, ($State | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp, $path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Complete-Pending($Install, [string]$Folder, $State, [switch]$Preview) {
    $pending = $State.Pending
    if (!$pending) { return }
    $current = Get-AssetHash (Get-TargetPath $Install $pending.Component $pending.RelativePath)
    if ($current -eq $pending.NextHash) {
        $State.Entries = @($State.Entries | Where-Object Key -ne $pending.Key)
        if ($pending.Record) { $State.Entries += $pending.Record }
    } elseif ($current -ne $pending.BeforeHash) {
        throw "An interrupted operation needs review for $($pending.RelativePath). Recovery copies are at $Folder."
    }
    $State.Pending = $null
    if (!$Preview) { Write-State $Folder $State }
}

function Get-BlobPath([string]$Folder, [string]$Hash) {
    if ($Hash -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid recovery file hash.' }
    Get-CheckedPath $Folder "Files/$Hash"
}

function Save-Blob([string]$Folder, [string]$File, [string]$Hash) {
    $blob = Get-BlobPath $Folder $Hash
    if (!(Test-Path -LiteralPath $blob -PathType Leaf)) {
        $parent = [IO.Path]::GetDirectoryName($blob)
        [void][IO.Directory]::CreateDirectory($parent)
        $temp = Join-Path $parent ([guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [IO.File]::Copy($File, $temp)
            if ((Get-AssetHash $temp) -ne $Hash) { throw "File changed while making a recovery copy: $File" }
            [IO.File]::Move($temp, $blob)
        } finally {
            if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        }
    }
    if ((Get-AssetHash $blob) -ne $Hash) { throw "Recovery copy failed verification: $blob" }
    $blob
}

function New-PlanRow($Install, $State, [string]$Component, [string]$Relative, [string]$Source) {
    $target = Get-TargetPath $Install $Component $Relative
    $current = Get-AssetHash $target
    $payload = Get-AssetHash $Source
    if (!$payload) { throw "Asset is missing: $Source" }
    $key = "$Component|$Relative"
    $previous = $State.Entries | Where-Object Key -eq $key | Select-Object -First 1
    $action = if (!(Test-Component $Install $Component $Relative)) { 'Compatibility check failed' }
        elseif ($current -eq $payload) { 'Already present' }
        elseif ($previous -and $previous.InstalledHash -ne $current) { 'Reapply and back up current state' }
        elseif ($current) { 'Replace and back up' }
        else { 'Add' }
    [pscustomobject]@{
        Key = $key; Component = $Component; RelativePath = $Relative; TargetPath = $target
        Source = $Source; CurrentHash = $current; PayloadHash = $payload; Action = $action
        Status = $(if ($action -in @('Compatibility check failed', 'Already present')) { 'Skipped' } else { 'Ready' })
    }
}

function Get-PackPlan {
    param($Install, [string]$AssetFolder, [string[]]$Components, [switch]$Repair, [string]$RecoveryRoot)
    $folder = Get-RecoveryFolder $Install $RecoveryRoot
    $state = Read-State $folder
    Complete-Pending $Install $folder $state -Preview
    if ($Repair) {
        foreach ($entry in $state.Entries | Where-Object Component -In $Components) {
            $source = Get-BlobPath $folder $entry.InstalledHash
            $row = New-PlanRow $Install $state $entry.Component $entry.RelativePath $source
            if ($entry.RetroVersion -ne $Install.Version -or
                ($entry.Component -eq 'WiiUI' -and $entry.SetupVersion -ne $Install.SetupVersion)) {
                $row.Status = 'Skipped'
                $row.Action = 'Cached asset is for a different build'
            }
            $row
        }
        return
    }
    if (!(Test-Path -LiteralPath $AssetFolder -PathType Container)) { throw 'Select an extracted asset folder first.' }
    $root = (Get-Item -LiteralPath $AssetFolder).FullName
    $retroSource = $root
    $myStuff = $null
    if ((Split-Path -Leaf $root) -eq 'MyStuff') {
        $myStuff = $root
    } else {
        foreach ($candidate in @('RetroRewind6', 'RetroRewind')) {
            $path = Join-Path $root $candidate
            if (Test-Path -LiteralPath $path -PathType Container) {
                $retroSource = $path
                break
            }
        }
        $myStuff = Join-Path $retroSource 'MyStuff'
    }
    if (($Components -contains 'Music' -or $Components -contains 'Textures') -and
        (Test-Path -LiteralPath $myStuff -PathType Container)) {
        foreach ($file in Get-ChildItem -LiteralPath $myStuff -File | Sort-Object Name) {
            $component = switch ($file.Extension) {
                '.brstm' { 'Music' }
                '.brsar' { 'Music' }
                '.szs' { 'Textures' }
            }
            if ($component -and $component -in $Components) {
                $source = Get-CheckedPath $myStuff $file.Name
                New-PlanRow $Install $state $component ("MyStuff/" + $file.Name) $source
            }
        }
    }
    if ($Components -contains 'RetroUI') {
        foreach ($relative in $script:spec.managedPaths.RetroUI) {
            $source = Get-CheckedPath $retroSource $relative
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                New-PlanRow $Install $state 'RetroUI' $relative $source
            }
        }
    }
    if ($Components -contains 'WiiUI' -and $Install.WiiRoot) {
        $sourceRoot = Join-Path $root 'WiiCompiledGameUI'
        if (!(Test-Path -LiteralPath $sourceRoot -PathType Container)) {
            $sourceRoot = Join-Path $root 'Vanilla\Scene\UI'
        }
        foreach ($relative in $script:spec.managedPaths.WiiUI) {
            $source = Get-CheckedPath $sourceRoot $relative
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                New-PlanRow $Install $state 'WiiUI' $relative $source
            }
        }
    }
}

function Get-PackRestorePlan {
    param($Install, [string]$RecoveryRoot)
    $folder = Get-RecoveryFolder $Install $RecoveryRoot
    $state = Read-State $folder
    Complete-Pending $Install $folder $state -Preview
    $ordered = $state.Entries | Sort-Object @{Expression={ if ($_.Component -in @('Routing','LauncherRouting')) { 0 } else { 1 } }}
    foreach ($entry in $ordered) {
        $target = Get-TargetPath $Install $entry.Component $entry.RelativePath
        $current = Get-AssetHash $target
        $managed = $entry.Component -in @('RetroUI', 'WiiUI')
        $versionChanged = $managed -and ($entry.RetroVersion -ne $Install.Version -or
            ($entry.Component -eq 'WiiUI' -and $entry.SetupVersion -ne $Install.SetupVersion))
        $action = if ($versionChanged) { 'Installed build changed' }
            elseif ($current -ne $entry.InstalledHash) { 'Changed outside installer' }
            elseif ($entry.OriginalHash) { 'Restore backup' } else { 'Remove added file' }
        [pscustomobject]@{
            Key = $entry.Key; Component = $entry.Component; RelativePath = $entry.RelativePath; TargetPath = $target
            Action = $action; CurrentHash = $current; PayloadHash = $entry.OriginalHash
            Status = $(if ($action -in @('Restore backup', 'Remove added file')) { 'Ready' } else { 'Skipped' })
        }
    }
}

function Set-Asset([string]$Target, [string]$Blob, [string]$BeforeHash, [string]$NextHash) {
    $parent = [IO.Path]::GetDirectoryName($Target)
    [void][IO.Directory]::CreateDirectory($parent)
    $temp = Join-Path $parent ('.marvin-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        if ($Blob) {
            [IO.File]::Copy($Blob, $temp)
            if ((Get-AssetHash $temp) -ne $NextHash) { throw "Staged file failed verification: $Target" }
        }
        if ((Get-AssetHash $Target) -ne $BeforeHash) { throw "Destination changed since preview: $Target" }
        if (!$Blob) { [IO.File]::Delete($Target) }
        elseif ($BeforeHash) { [IO.File]::Replace($temp, $Target, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Target) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Assert-PackIdle {
    $running = @(Get-Process -Name WheelWizardWindows,WheelWizard,Dolphin,RetroRewind,
        RetroRewind-Nintendo-Bluetooth,WiiCompiled,WiiCompiled-Setup -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty ProcessName -Unique)
    if ($running.Count) { throw "Close these apps before applying file changes: $($running -join ', ')." }
}

function Invoke-PackPlan {
    param($Install, [object[]]$Plan, [switch]$Restore, [switch]$StopOnFailure,
        [string]$RecoveryRoot, [scriptblock]$Report = {})
    Assert-PackIdle
    $fresh = Find-PackInstall $Install.Location
    if ($fresh.RetroRoot -ne $Install.RetroRoot -or $fresh.Version -ne $Install.Version -or
        $fresh.SetupVersion -ne $Install.SetupVersion -or $fresh.WiiRoot -ne $Install.WiiRoot) {
        throw 'The installation changed since preview. Detect it again before continuing.'
    }
    $folder = Get-RecoveryFolder $Install $RecoveryRoot
    [void][IO.Directory]::CreateDirectory($folder)
    $lock = [IO.File]::Open((Get-CheckedPath $folder 'Operation.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $state = Read-State $folder
        Complete-Pending $fresh $folder $state
        if (!$Restore) {
            foreach ($row in $Plan | Where-Object { $_.PSObject.Properties['BasePath'] }) {
                if ((Get-AssetHash $row.BasePath) -ne $row.BaseHash) {
                    throw "The source archive changed since preview: $($row.BasePath)"
                }
            }
        }
        foreach ($row in $Plan) {
            if ($row.Status -ne 'Ready') {
                & $Report $row 'Skipped' $row.Action $true
                continue
            }
            try {
                $target = Get-TargetPath $fresh $row.Component $row.RelativePath
                $current = Get-AssetHash $target
                if ($target -ne $row.TargetPath -or $current -ne $row.CurrentHash) {
                    throw 'The destination changed after preview. Run the preview again.'
                }
                $record = $state.Entries | Where-Object Key -eq $row.Key | Select-Object -First 1
                if ($Restore) {
                    if (!$record -or $record.InstalledHash -ne $current -or $record.OriginalHash -ne $row.PayloadHash) {
                        throw 'The recovery receipt changed after preview.'
                    }
                    $next = $record.OriginalHash
                    $blob = if ($next) { Get-BlobPath $folder $next }
                    if ($next -and (Get-AssetHash $blob) -ne $next) { throw 'The original backup failed verification.' }
                    $nextRecord = $null
                } else {
                    if (!(Test-Component $fresh $row.Component $row.RelativePath)) { throw 'The compatibility check changed after preview.' }
                    $beforeSource = Get-AssetHash $row.Source
                    if ($beforeSource -ne $row.PayloadHash) { throw 'The imported asset changed after preview.' }
                    $next = $row.PayloadHash
                    $blob = Save-Blob $folder $row.Source $next
                    $original = $current
                    if ($record -and $record.InstalledHash -eq $current -and
                        $record.RetroVersion -eq $fresh.Version -and $record.SetupVersion -eq $fresh.SetupVersion) {
                        $original = $record.OriginalHash
                    } elseif ($row.PSObject.Properties['CleanSource'] -and $row.CleanSource) {
                        [void](Save-Blob $folder $row.CleanSource $row.CleanHash)
                        $original = $row.CleanHash
                    }
                    $nextRecord = [pscustomobject]@{
                        Key = $row.Key; Component = $row.Component; RelativePath = $row.RelativePath
                        InstalledHash = $next; OriginalHash = $original
                        RetroVersion = $fresh.Version; SetupVersion = $fresh.SetupVersion
                    }
                }
                if ($current) {
                    $backup = Save-Blob $folder $target $current
                    & $Report $row 'Backed up' "Verified recovery copy at $backup" $false
                }
                $state.Pending = [pscustomobject]@{
                    Key = $row.Key; Component = $row.Component; RelativePath = $row.RelativePath
                    BeforeHash = $current; NextHash = $next; Record = $nextRecord
                }
                Write-State $folder $state
                Set-Asset $target $blob $current $next
                Complete-Pending $fresh $folder $state
                $status = if ($Restore) { 'Restored' } else { 'Patched' }
                $detail = if ($next) { "Verified SHA-256 $next" } else { 'Removed the file added by the installer.' }
                & $Report $row $status $detail $true
            } catch {
                $message = $_.Exception.Message
                & $Report $row 'Failed' $message $true
                Complete-Pending $fresh $folder $state
                if ($StopOnFailure) { throw }
            }
        }
    } finally { $lock.Dispose() }
}

. (Join-Path $PSScriptRoot 'Routing.ps1')
. (Join-Path $PSScriptRoot 'RaceHud.ps1')
. (Join-Path $PSScriptRoot 'Dialogs.ps1')
Export-ModuleMember -Function Get-PackManifest,Find-PackInstall,Get-PackPlan,Get-PackRestorePlan,Invoke-PackPlan,Get-RecoveryFolder,Get-PackRoutingNotice,Get-AddonPlan,Test-AddonConfigured,Assert-PackIdle

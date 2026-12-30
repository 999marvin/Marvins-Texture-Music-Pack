# Windows PowerShell 5.1. Only stable releases of this repository are eligible.
$script:releaseRepo = '999marvin/Marvins-Texture-Music-Pack'

function Get-UpdateFiles {
    @(
        'Manifest.json','Installer.ps1','Start-Installer.cmd','README.md','CHANGELOG.md','LICENSE','credits.md',
        'Assets/Bundle.csv','Assets/CourseRoutes.json','Assets/MusicRoutes.json','Assets/Extras.csv',
        'Modules/ConsoleMenu.ps1','Modules/Dialogs.ps1','Modules/OperationLog.ps1','Modules/Pack.psm1',
        'Modules/RaceHud.ps1','Modules/RaceHudArchive.cs','Modules/Routing.ps1','Modules/Update.ps1',
        'Tools/Check-RetroRewind-Routing.ps1','Tools/Capture-RetroRewind-State.ps1','Tools/Start-Capture.cmd'
    )
}

function Get-PackUpdate([string]$Current) {
    $headers = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'Marvins-Pack-Installer' }
    $releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$script:releaseRepo/releases?per_page=30" -Headers $headers -TimeoutSec 6 -ErrorAction Stop
    $release = $releases | Where-Object {
        !$_.draft -and !$_.prerelease -and $_.tag_name -cmatch '^v[0-9]+\.[0-9]+\.[0-9]+$'
    } | Sort-Object { [version]$_.tag_name.Substring(1) } -Descending | Select-Object -First 1
    if (!$release) { return }
    $version = $release.tag_name.Substring(1)
    if ([version]$version -le [version]$Current) { return }
    $name = "Marvins-Installer-Update-v$version.zip"
    $files = @($release.assets | Where-Object name -CEQ $name)
    if ($files.Count -ne 1 -or !$files[0].PSObject.Properties["digest"] -or $files[0].digest -cnotmatch '^sha256:([a-f0-9]{64})$') {
        throw "The v$version update ZIP or its GitHub checksum is unavailable."
    }
    $digest = $Matches[1]
    if ($digest.Length -ne 64) { throw 'Invalid checksum.' }
    $url = "https://github.com/$script:releaseRepo/releases/download/v$version/$name"
    if ($files[0].browser_download_url -cne $url -or $files[0].size -lt 1 -or $files[0].size -gt 256MB) {
        throw 'Unexpected release download address or size.'
    }
    [pscustomobject]@{Version=$version; Url=$url; Size=[long]$files[0].size; Hash=$digest}
}

function Get-UpdateTarget([string]$Root, [string]$Name) {
    if ($Name -imatch '/(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\.') { throw 'Invalid device filename.' }
    if ($Name -cnotin (Get-UpdateFiles) -and $Name -cnotmatch '^Assets/Bundled/Textures/[A-Za-z0-9_-]+\.szs$') {
        throw "Unexpected update path: $Name"
    }
    $path = $Root
    foreach ($segment in $Name.Split('/')) {
        $path = Join-Path $path $segment
        if (Test-Path -LiteralPath $path) {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
                throw "Linked update target: $Name"
            }
        }
    }
    $path
}

function Expand-PackUpdate($Release, [string]$Archive, [string]$Stage) {
    if ((Get-Item -LiteralPath $Archive).Length -ne $Release.Size -or
        (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash -ne $Release.Hash) {
        throw 'Update download failed SHA-256 verification.'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        $seen = @{}
        $bytes = 0L
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName
            $dest = Get-UpdateTarget $Stage $name
            $bytes += $entry.Length
            if ($seen.ContainsKey($name) -or $bytes -gt 512MB) { throw 'Duplicate or oversized update.' }
            $seen[$name] = $true
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest)
        }
        foreach ($name in Get-UpdateFiles) {
            if (!$seen.ContainsKey($name)) { throw "Incomplete installer update: $name" }
        }
    } finally { $zip.Dispose() }
    $spec = Get-Content -LiteralPath "$Stage/Manifest.json" -Raw | ConvertFrom-Json
    if ($spec.version -cne $Release.Version) { throw 'Manifest and release versions disagree.' }
}

function Get-UpdatePlan([string]$Root,[string]$Stage) {
    $old = @{}
    $index = Get-UpdateTarget $Root 'Assets/Bundle.csv'
    foreach ($item in Import-Csv -LiteralPath $index) { $old[$item.Path] = $item }
    $known = @{}
    foreach ($row in Import-Csv -LiteralPath "$Stage/Assets/Bundle.csv") {
        $key = $row.Path
        if ($known.ContainsKey($key)) { throw "Duplicate index entry: $key" }
        $known[$key] = $true
        $previous = $old[$key]
        if ($previous -and $previous.Path -cne $key) { throw "Asset case changed: $key" }
        if ($previous -and $previous.SHA256 -eq $row.SHA256 -and $row.Component -eq $previous.Component) { continue }
        if ($row.Component -cne 'Textures' -or $key -cnotmatch '^Textures/[A-Za-z0-9_-]+\.szs$') {
            throw "New base pack needed for $key. Keep your current pack until you have the new bundle."
        }
        $relative = "Assets/Bundled/$key"
        $from = Get-UpdateTarget $Stage $relative
        $target = Get-UpdateTarget $Root $relative
        if (!(Test-Path -LiteralPath $from -PathType Leaf) -or (Get-FileHash -LiteralPath $from).Hash -ne $row.SHA256) {
            throw "Missing or invalid texture: $key"
        }
        if (Test-Path -LiteralPath $target) {
            $hash = (Get-FileHash -LiteralPath $target).Hash
            if ($hash -eq $row.SHA256) { continue }
            if (!$previous -or $previous.SHA256 -ne $hash) { throw "Keep your custom texture safe: move $key before updating." }
        }
        $relative
    }
    if (!$known.Count -or @($old.Keys | Where-Object { !$known.ContainsKey($_) }).Count) {
        throw 'This update requires a different base bundle.'
    }
    # Publish the version last. Keep the current script in memory until the menu exits.
    Get-UpdateFiles | Where-Object { $_ -ne 'Manifest.json' }
    'Manifest.json'
}

function Apply-PackUpdate([string]$Root,[string]$Stage,[string[]]$Names,[string]$Backup) {
    $changed = [Collections.Generic.List[string]]::new()
    try {
        foreach ($name in $Names) {
            $target = Get-UpdateTarget $Root $name
            $new = Get-UpdateTarget $Stage $name
            $old = Join-Path $Backup $name
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                if ((Get-FileHash -LiteralPath $target).Hash -eq (Get-FileHash -LiteralPath $new).Hash) { continue }
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($old))
                [IO.File]::Replace($new, $target, $old)
            } else {
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
                [IO.File]::Move($new, $target)
            }
            $changed.Add($name)
        }
    } catch {
        $reason = $_.Exception.Message
        $changed.Reverse()
        foreach ($name in $changed) {
            $target = Join-Path $Root $name
            $saved = Join-Path $Backup $name
            if ([IO.File]::Exists($saved)) { [IO.File]::Copy($saved, $target, $true) }
            else { [IO.File]::Delete($target) }
        }
        throw "Update rolled back: $reason"
    }
}

function Save-PackDownload($Release, [string]$Archive) {
    Add-Type -AssemblyName System.Net.Http
    $client = New-Object Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromMinutes(5)
    $client.MaxResponseContentBufferSize = $Release.Size
    try {
        $client.DefaultRequestHeaders.UserAgent.ParseAdd('Marvins-Pack-Installer')
        $bytes = $client.GetByteArrayAsync([uri]$Release.Url).GetAwaiter().GetResult()
        [IO.File]::WriteAllBytes($archive, $bytes)
    } finally { $client.Dispose() }
}

function Install-PackUpdate($Release, [string]$Root, [string]$Current) {
    Assert-PackIdle
    if (Test-Path -LiteralPath "$Root/.git") { throw 'Use an extracted pack for updates. Update a developer checkout with Git.' }
    if (!(Test-Path -LiteralPath "$Root/Assets/Bundled" -PathType Container)) {
        throw 'Run this from your extracted full pack.'
    }
    if ((Get-Item -LiteralPath $Root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Use an extracted folder instead of an installer link.'
    }
    $lock = [IO.FileStream]::new("$Root/.pack-update.lock", 'OpenOrCreate', 'ReadWrite', 'None', 1, [IO.FileOptions]::DeleteOnClose)
    $scratch = Join-Path $Root ('.update-' + [guid]::NewGuid().ToString('N'))
    try {
        $installed = Get-Content -LiteralPath "$Root/Manifest.json" -Raw | ConvertFrom-Json
        if ($installed.version -ne $Current -or [version]$Release.Version -le [version]$Current) {
            throw 'The installer version changed. Reopen the menu.'
        }
        $stage = Join-Path $scratch 'stage'
        [void][IO.Directory]::CreateDirectory($stage)
        $archive = Join-Path $scratch 'download.zip'
        Write-Host "Downloading v$($Release.Version) and checking its SHA-256..."
        Save-PackDownload $Release $archive
        Expand-PackUpdate $Release $archive $stage
        $plan = @(Get-UpdatePlan $Root $stage)
        $backup = Join-Path $Root ('Update-backups\v' + $Current + '-' + [guid]::NewGuid().ToString('N'))
        Assert-PackIdle
        Apply-PackUpdate $Root $stage $plan $backup
        Write-Host "Updated to v$($Release.Version). Previous files: $backup" -ForegroundColor Green
        Write-Host 'Reopen Start-Installer.cmd and use the same profile to apply changes to Retro Rewind.'
    } finally {
        $lock.Dispose()
        if ([IO.Directory]::Exists($scratch)) { [IO.Directory]::Delete($scratch,$true) }
    }
}

function Request-PackUpdate([switch]$Manual) {
    $root = Split-Path -Parent $PSScriptRoot
    if (!$Manual -and (Test-Path -LiteralPath "$root/.git")) { return $false }
    try {
        $release = Get-PackUpdate $script:manifest.version
        if (!$release) {
            if ($Manual) { Write-Host "No newer stable release. Current: $($script:manifest.version)." }
            return $false
        }
        Write-Host ("GitHub update: {0} -> {1} ({2:N0} KB)" -f $script:manifest.version, $release.Version, ($release.Size / 1KB)) -ForegroundColor Cyan
        if ($Manual -or !(Test-Path -LiteralPath "$root/.auto-update" -PathType Leaf)) {
            if ((Read-Host 'Update this pack folder now? [y/N]') -ne 'y') { return $false }
        }
        Install-PackUpdate $release $root $script:manifest.version
        return $true
    } catch {
        Write-Warning "Update unavailable: $($_.Exception.Message) You can continue with the local pack."
        return $false
    }
}

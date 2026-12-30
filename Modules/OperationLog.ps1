function Get-PackLogFolder {
    Join-Path $env:LOCALAPPDATA 'Marvins-Texture-Music-Pack\Logs'
}

function New-PackOperationLog($Install, [string]$Mode, [string[]]$Selection, [string]$Target) {
    $folder = Get-PackLogFolder
    [void][IO.Directory]::CreateDirectory($folder)
    $filename = 'Marvin-Pack-{0:yyyyMMdd-HHmmssfff}-{1}-{2}.log' -f (Get-Date), $Mode, ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $path = Join-Path $folder $filename
    $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
    $writer.AutoFlush = $true
    $log = [pscustomobject]@{ Path = $path; Writer = $writer; WriteFailed = $false }
    Write-PackLog $log 'START' "$($script:manifest.name) $($script:manifest.version) | $Mode"
    Write-PackLog $log 'SETUP' "Retro Rewind $($Install.Version) | WiiCompiled setup $($Install.SetupVersion)"
    Write-PackLog $log 'SETUP' "Retro Rewind folder: $($Install.RetroRoot)"
    Write-PackLog $log 'SETUP' "Recovery store: $(Get-RecoveryFolder $Install)"
    if ($Mode -in @('Install', 'Repair', 'Preview')) {
        Write-PackLog $log 'SETUP' "Components: $($Selection -join ', ')"
        $courseProfile = if ('Courses' -in $Selection) { 'offline test' } else { 'course overrides off' }
        Write-PackLog $log 'SETUP' "Course profile: $courseProfile"
    }
    if ($Target) { Write-PackLog $log 'SETUP' "Requested file: $Target" }
    $log
}

function Write-PackLog($Log, [string]$Event, [string]$Message) {
    if ($Log.WriteFailed) { return }
    try {
        $line = $Message -replace '[\r\n]+', ' '
        $Log.Writer.WriteLine(('{0:yyyy-MM-dd HH:mm:ss zzz} [{1}] {2}' -f [DateTimeOffset]::Now, $Event, $line))
    } catch {
        $Log.WriteFailed = $true
        Write-Warning "Could not continue writing the operation log at $($Log.Path): $($_.Exception.Message)"
    }
}

function Get-PackSkipReason([string]$Action) {
    switch -Wildcard ($Action) {
        'Already present' { 'The destination already matches the bundled file (SHA-256 verified).' }
        'Keep * race HUD' { 'This raw race archive is held back. Check the generated HudLayout rows for the active HUD.' }
        'Keep * localized UI' { 'The installed Retro Rewind language archive takes priority over this older texture.' }
        'Compatibility check failed' { 'The detected installation does not support this component.' }
        'Installed build changed' { 'The installed build differs from the version recorded in the recovery receipt.' }
        'Changed outside installer' { 'The destination has changed outside the installer; the newer file was kept.' }
        'Cached asset is for a different build' { 'The cached asset was prepared for a different game build.' }
        default { $Action }
    }
}

function Add-PackResultRow($Result, $Row, [string]$Status, [string]$Reason, [bool]$Final) {
    Write-PackLog $Result.Log ($Status.ToUpperInvariant()) "$($Row.Component) | $($Row.RelativePath) | $Reason"
    if (!$Final) { return }
    $Result.Files.Add([pscustomobject]@{
        Key = $Row.Key; Component = $Row.Component; RelativePath = $Row.RelativePath
        Status = $Status; Reason = $Reason; TargetPath = $Row.TargetPath
    })
}

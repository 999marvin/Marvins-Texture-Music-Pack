function Read-ComponentSelection {
    $choices = @($script:manifest.components)
    Write-Host ''
    for ($index = 0; $index -lt $choices.Count; $index++) {
        $choice = $choices[$index]
        $mark = if ($choice.id -eq 'Courses') { ' (offline races only)' } else { '' }
        Write-Host ("  {0}. {1}{2}" -f ($index + 1), $choice.label, $mark)
    }
    $answer = Read-Host 'Enter component numbers separated by commas, or press Enter to go back'
    if (!$answer) { return }
    foreach ($number in ($answer -split ',')) {
        $index = 0
        if (![int]::TryParse($number.Trim(), [ref]$index) -or $index -lt 1 -or $index -gt $choices.Count) {
            throw 'Choose the numbered components shown above.'
        }
        $choices[$index - 1].id
    }
}

function Show-PackPages {
    param([string]$Title, [object[]]$Items, [switch]$SelectFile)
    if (!$Items.Count) {
        Write-Host "`n$Title"
        Write-Host 'No entries.'
        [void](Read-Host 'Press Enter to go back')
        return
    }
    $pageSize = 10
    $page = 0
    $pageCount = [int][Math]::Ceiling($Items.Count / $pageSize)
    while ($true) {
        Write-Host "`n$Title  [$($page + 1)/$pageCount]" -ForegroundColor Cyan
        $start = $page * $pageSize
        $end = [Math]::Min($start + $pageSize, $Items.Count)
        for ($index = $start; $index -lt $end; $index++) {
            $item = $Items[$index]
            if ($item -is [string]) { Write-Host $item; continue }
            $number = if ($SelectFile -and $item.Status -eq 'Ready') { "[$($index + 1)] " } else { '' }
            Write-Host "$number$($item.Status)  $($item.RelativePath)"
            Write-Host "    $($item.Reason)"
        }
        $prompt = 'P Previous | N Next | B Back'
        if ($SelectFile) { $prompt += ' | File number to restore' }
        $answer = Read-Host $prompt
        if (!$answer -or $answer -eq 'b') { return }
        if ($answer -eq 'p') { $page = [Math]::Max(0, $page - 1); continue }
        if ($answer -eq 'n') { $page = [Math]::Min($pageCount - 1, $page + 1); continue }
        $number = 0
        if ($SelectFile -and [int]::TryParse($answer, [ref]$number) -and $number -gt $start -and
            $number -le $end -and $Items[$number - 1].Status -eq 'Ready') { return $Items[$number - 1].Key }
    }
}

function Show-PackLog([string]$Path) {
    Show-PackPages -Title ([IO.Path]::GetFileName($Path)) -Items @(Get-Content -LiteralPath $Path -Encoding UTF8)
}

function Show-RecentPackLogs {
    $logs = @(Get-ChildItem -LiteralPath (Get-PackLogFolder) -Filter 'Marvin-Pack-*.log' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 10)
    if (!$logs.Count) { Show-PackPages -Title 'Recent logs'; return }
    while ($true) {
        Write-Host "`nRecent logs" -ForegroundColor Cyan
        for ($index = 0; $index -lt $logs.Count; $index++) {
            Write-Host "  $($index + 1)  $($logs[$index].Name)"
        }
        $answer = Read-Host 'Log number | B Back'
        if (!$answer -or $answer -eq 'b') { return }
        $number = 0
        if ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $logs.Count) {
            Show-PackLog $logs[$number - 1].FullName
        }
    }
}

function Show-PackResult($Result) {
    do {
        Write-Host "`n$($Result.Mode) results" -ForegroundColor Cyan
        if ($Result.Error) { Write-Warning $Result.Error }
        $ready = @($Result.Files | Where-Object Status -eq 'Ready').Count
        if ($ready) { Write-Host "Ready: $ready" }
        if ($Result.Files.Count) {
            Write-Host "Changed: $($Result.Changed)   Backed up: $($Result.BackedUp)   Skipped: $($Result.Skipped)   Failed: $($Result.Failed)   Not run: $($Result.Unprocessed)"
            foreach ($group in $Result.Files | Where-Object Status -eq 'Skipped' | Group-Object Reason) {
                Write-Host "  $($group.Count)  $($group.Name)"
            }
        }
        if ($Result.Lines.Count -le 6) { $Result.Lines | ForEach-Object { Write-Host $_ } }
        Write-Host "Log: $($Result.Log.Path)"
        if ($Result.Log.WriteFailed) { Write-Warning 'This log is incomplete.' }
        $answer = Read-Host 'F File results | S Skipped files | D Details | L Full log | B Menu'
        switch ($answer) {
            'f' { Show-PackPages -Title 'File results' -Items $Result.Files.ToArray() }
            's' { Show-PackPages -Title 'Skipped files' -Items @($Result.Files | Where-Object Status -eq 'Skipped') }
            'd' { Show-PackPages -Title 'Details' -Items $Result.Lines }
            'l' { Show-PackLog $Result.Log.Path }
        }
    } while ($answer -and $answer -ne 'b')
}

function Start-PackMenu([string]$Location) {
    try {
        $Host.UI.RawUI.WindowTitle = "Marvin's Texture & Music Pack"
        $Host.UI.RawUI.BackgroundColor = 'DarkBlue'
        $Host.UI.RawUI.ForegroundColor = 'White'
        Clear-Host
    } catch { Write-Verbose 'This terminal controls its own color scheme.' }
    Write-Host "Windows PowerShell $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"
    Write-Host ''

    if (Request-PackUpdate) { return }
    $autoFile = Join-Path (Split-Path -Parent $PSScriptRoot) '.auto-update'
    $install = $null
    $scanned = $null
    $rescan = $true
    while ($true) {
        if ($rescan) {
            $rescan = $false
            $scanned = $null
            $install = $null
            try {
                Write-Host 'Searching for Retro Rewind and WiiCompiled...'
                $install = Find-PackInstall $Location
                Write-InstallContext $install
                $notice = Get-PackRoutingNotice $install
                if ($notice) { Write-Warning $notice }
                if ($install.Version) {
                    $scanned = @(Read-AddonPlan $install $script:courseSelection $null $null -AssetsOnly)
                    $ready = @($scanned | Where-Object Status -eq 'Ready').Count
                    Write-Host "Scan complete. $($scanned.Count) bundled files verified, $ready changes available."
                    Write-Host 'Preview or Install also checks generated HUD and GCN dialog overlays.'
                }
            } catch { Write-Warning $_.Exception.Message }
        }
        if ($install) {
            $routingFiles = @(@($install.PackXml, $install.LaunchXml) | Where-Object {
                $_ -and (Test-Path -LiteralPath $_ -PathType Leaf)
            })
            $courseRoutes = if ($routingFiles.Count) {
                Select-String -LiteralPath $routingFiles -SimpleMatch 'MarvinsTextureMusicPack-Courses' -List
            }
            if ($courseRoutes) {
                Write-Host 'Course routes present in XML. Choose Standard before online play.' -ForegroundColor Yellow
            } else { Write-Host 'Course overrides are off.' }
        }
        Write-Host ''
        Write-Host '  1  Install or repair standard pack       Courses off'
        Write-Host '  2  Install or repair offline test pack   Includes 32 courses'
        Write-Host '  3  Choose individual components'
        Write-Host '  4  Preview files for a profile'
        Write-Host '  5  Diagnose the latest launch'
        Write-Host '  6  Restore an individual file'
        Write-Host '  7  Uninstall the pack'
        Write-Host '  8  View recent logs'
        $autoMode = if (Test-Path -LiteralPath $autoFile -PathType Leaf) { 'ON' } else { 'OFF' }
        Write-Host '  U  Check GitHub for updates'
        Write-Host "  A  Automatic installs on launch         $autoMode"
        Write-Host '  C  Change installation folder'
        Write-Host '  R  Rescan'
        Write-Host '  0  Exit'
        $answer = Read-Host 'Choose an option'
        if ($null -eq $answer -or $answer -eq '0') { return }
        if ($answer -eq '8') { Show-RecentPackLogs; continue }
        if ($answer -eq 'u') {
            if (Request-PackUpdate -Manual) { return }
            continue
        }
        if ($answer -eq 'a') {
            try {
                if ($autoMode -eq 'ON') { [IO.File]::Delete($autoFile) }
                elseif ((Read-Host 'Automatically install verified releases in this folder on launch? [y/N]') -eq 'y') {
                    [IO.File]::WriteAllText($autoFile, 'Enabled')
                }
            } catch { Write-Warning $_.Exception.Message }
            continue
        }
        if ($answer -eq 'r') { $rescan = $true; continue }
        if ($answer -eq 'c') {
            $path = Read-Host 'Enter the CT-MKWII or RetroRewind6 folder'
            if ($path) { $Location = $path.Trim('"'); $rescan = $true }
            continue
        }
        if (!$install) { Write-Warning 'Choose an installation folder first.'; continue }

        $selection = $script:defaultSelection
        $target = $null
        $mode = $null
        try {
            switch ($answer) {
                '1' { $mode = 'Install' }
                '2' { $mode = 'Install'; $selection = $script:courseSelection }
                '3' {
                    $selection = @(Read-ComponentSelection | Select-Object -Unique)
                    if ($selection.Count) { $mode = 'Install' }
                }
                '4' {
                    $profile = Read-Host 'Preview standard (1) or offline test (2)'
                    if ($profile -eq '2') { $selection = $script:courseSelection }
                    if ($profile -in @('1','2')) { $mode = 'Preview' }
                }
                '5' { $mode = 'Diagnose' }
                '6' {
                    $preview = Invoke-InstallerAction -Install $install -Mode 'Restore' -Page
                    if ($preview.Error -or !$preview.Files.Count) { Show-PackResult $preview; continue }
                    $target = Show-PackPages -Title 'Restore an individual file' -Items $preview.Files.ToArray() -SelectFile
                    if ($target) { $mode = 'Restore' }
                }
                '7' { $mode = 'Uninstall' }
                default { Write-Host 'Choose one of the displayed options.' }
            }
            if (!$mode) { continue }
            if ($mode -in @('Install','Restore','Uninstall')) {
                $rescan = $true
            }
            if ($mode -eq 'Install' -and 'Courses' -in $selection) {
                Write-Host 'Offline test: choose option 1 here before starting online play.' -ForegroundColor Yellow
            }
            $result = Invoke-InstallerAction -Install $install -Mode $mode -Selection $selection -Target $target -ScannedAssets $scanned -Page
            Show-PackResult $result
        } catch { Write-Warning $_.Exception.Message }
    }
}

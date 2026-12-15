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

function Start-PackMenu([string]$Location) {
    try {
        $Host.UI.RawUI.WindowTitle = "Marvin's Texture & Music Pack"
        $Host.UI.RawUI.BackgroundColor = 'DarkBlue'
        $Host.UI.RawUI.ForegroundColor = 'White'
        Clear-Host
    } catch { Write-Verbose 'This terminal controls its own color scheme.' }
    Write-Host "Windows PowerShell $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"
    Write-Host ''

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
                if ($install.Version) {
                    $scanned = @(Read-AddonPlan $install $script:courseSelection $null $null -AssetsOnly)
                    $ready = @($scanned | Where-Object Status -eq 'Ready').Count
                    Write-Host "Scan complete. $($scanned.Count) files verified, $ready changes available."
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
        Write-Host '  C  Change installation folder'
        Write-Host '  R  Rescan'
        Write-Host '  0  Exit'
        $answer = Read-Host 'Choose an option'
        if ($null -eq $answer -or $answer -eq '0') { return }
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
                    Invoke-InstallerAction -Install $install -Mode 'Restore'
                    $target = Read-Host 'Enter a displayed relative path, or press Enter to go back'
                    if ($target) { $mode = 'Restore' }
                }
                '7' { $mode = 'Uninstall' }
                default { Write-Host 'Choose one of the displayed options.' }
            }
            if (!$mode) { continue }
            if ($mode -in @('Install','Restore','Uninstall')) {
                Assert-PackIdle
                $rescan = $true
            }
            if ($mode -eq 'Install' -and 'Courses' -in $selection) {
                Write-Host 'Offline test: choose option 1 here before starting online play.' -ForegroundColor Yellow
            }
            Invoke-InstallerAction -Install $install -Mode $mode -Selection $selection -Target $target -ScannedAssets $scanned
        } catch { Write-Warning $_.Exception.Message }
    }
}

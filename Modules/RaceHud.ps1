$script:raceHudSources = [ordered]@{
    'RaceAssets.szs' = 'Assets/RaceAssets.szs'
    'RaceAssets_AS.szs' = 'Language/SPA(NTSC)/Assets/RaceAssets.szs'
    'RaceAssets_C.szs' = 'Language/CZE/Assets/RaceAssets.szs'
    'RaceAssets_D.szs' = 'Language/DUT/Assets/RaceAssets.szs'
    'RaceAssets_ES.szs' = 'Language/SPA(EU)/Assets/RaceAssets.szs'
    'RaceAssets_F.szs' = 'Language/FRA/Assets/RaceAssets.szs'
    'RaceAssets_FI.szs' = 'Language/FIN/Assets/RaceAssets.szs'
    'RaceAssets_G.szs' = 'Language/GER/Assets/RaceAssets.szs'
    'RaceAssets_I.szs' = 'Language/ITA/Assets/RaceAssets.szs'
    'RaceAssets_J.szs' = 'Language/JPN/Assets/RaceAssets.szs'
    'RaceAssets_K.szs' = 'Language/KOR/Assets/RaceAssets.szs'
    'RaceAssets_R.szs' = 'Language/RUS/Assets/RaceAssets.szs'
    'RaceAssets_T.szs' = 'Language/TUR/Assets/RaceAssets.szs'
}

function Get-RaceHudPlan($Install, $State, [string]$Bundle, $TemporaryFiles) {
    $donor = Get-CheckedPath $Bundle 'RetroUI/Assets/RaceAssets.szs'
    if (!('MarvinRaceHudArchive' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'RaceHudArchive.cs')
    }
    if ($Install.Version -eq '6.14.3') {
        $classic = [MarvinRaceHudArchive+ClassicHud]::new($donor)
    } else {
        $controller = [MarvinRaceHudArchive]::ReadSavedController($donor)
    }
    foreach ($name in $script:raceHudSources.Keys) {
        $relative = "$script:addonId/HudLayout/$name"
        $base = Get-CheckedPath $Install.RetroRoot $script:raceHudSources[$name]
        $baseHash = Get-AssetHash $base
        $skip = $null
        if ($baseHash) {
            $temp = [IO.Path]::GetTempFileName()
            $TemporaryFiles.Add($temp)
            try {
                if ($Install.Version -eq '6.14.3') {
                    if (!$classic.WriteOverlay($base, $temp)) {
                        $skip = 'Unrecognized race HUD. Preserving the installed archive.'
                    }
                } elseif (![MarvinRaceHudArchive]::WriteFixedArchive($base, $temp, $controller)) {
                    $skip = 'The installed archive has an unrecognized item-box layout.'
                }
            } catch {
                $skip = "The installed HUD archive could not be read. $($_.Exception.GetBaseException().Message)"
            }
        } else {
            $skip = 'This Retro Rewind race archive is absent from the installation.'
        }
        if ($skip) {
            [pscustomobject]@{
                Key = "HudLayout|$relative"; Component = 'HudLayout'; RelativePath = $relative
                TargetPath = Get-TargetPath $Install 'HudLayout' $relative
                Status = 'Skipped'; Action = $skip; RouteAllowed = $false
            }
            continue
        }
        if ((Get-AssetHash $base) -ne $baseHash) { throw "The race archive changed while preparing the plan: $base" }
        $row = New-PlanRow $Install $State 'HudLayout' $relative $temp
        $row | Add-Member -NotePropertyName RouteAllowed -NotePropertyValue $true
        $row | Add-Member -NotePropertyName BasePath -NotePropertyValue $base
        $row | Add-Member -NotePropertyName BaseHash -NotePropertyValue $baseHash
        $row
    }
}

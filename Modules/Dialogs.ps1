$script:dialogMenus = @('Channel.szs','Event.szs','Globe.szs','MenuMulti.szs','MenuOther.szs','MenuSingle.szs','Race.szs','Title.szs')
# Keep 0.2.6 entries valid for recovery only.
$script:dialogArchives = $script:dialogMenus + @('Award.szs','Present.szs')


function Get-DialogPlan($Install, $State, [object[]]$Rows, $TemporaryFiles) {
    # Mirror the loader's priority. Filename overrides in Textures are applied
    # after the direct UI mappings. Never use a race archive held for another build.
    $sources = @{}
    $globe = $null
    foreach ($group in 'WiiUI','RetroUI','Textures') {
        foreach ($row in $Rows | Where-Object { $_.Component -eq $group -and $_.RouteAllowed }) {
            $name = [IO.Path]::GetFileName($row.RelativePath)
            if ($group -eq 'RetroUI' -and $row.RelativePath -notlike '*/RetroUI/UI/*') { continue }
            if ($name -in $script:dialogMenus) { $sources[$name] = $row }
            if ($group -eq 'RetroUI' -and $name -eq 'Globe.szs') { $globe = $row }
        }
    }
    if (!$globe -or (Get-AssetHash $globe.Source) -ne $globe.PayloadHash) {
        throw 'The verified RetroUI Globe archive is required for GCN dialogs.'
    }
    if (!('MarvinRaceHudArchive' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'RaceHudArchive.cs')
    }
    $theme = [MarvinRaceHudArchive+DialogTheme]::new($globe.Source)
    $xml = Read-RoutingXml $Install.PackXml
    foreach ($name in $script:dialogMenus) {
        $relative = "$script:addonId/Dialogs/$name"
        $base = $null
        $selected = $sources[$name]
        if ($selected) {
            $base = $selected.Source
        } else {
            $mapping = $xml.SelectSingleNode("/wiidisc/patch[@id='RRLoadPack']/file[@disc='/Scene/UI/$name']")
            if ($mapping) {
                if ($mapping.GetAttribute('external') -eq "/RetroRewind6/UI/$name") {
                    $base = Get-CheckedPath $Install.RetroRoot "UI/$name"
                }
            } elseif ($Install.WiiUI) {
                $base = Get-CheckedPath $Install.WiiRoot $name
            }
        }
        $baseHash = if ($base) { Get-AssetHash $base }
        $skip = $null
        if (!$baseHash) {
            $skip = 'No compatible source archive was found for this dialog.'
        } elseif ($selected -and $baseHash -ne $selected.PayloadHash) {
            throw "Bundled UI changed after the scan: $base"
        } else {
            $temp = [IO.Path]::GetTempFileName()
            $TemporaryFiles.Add($temp)
            if (!$theme.WriteOverlay($base, $temp)) {
                $skip = 'The dialog is already themed or differs from the verified original. Keeping the current archive.'
            }
        }
        if ($skip) {
            [pscustomobject]@{
                Key = "Dialogs|$relative"; Component = 'Dialogs'; RelativePath = $relative
                TargetPath = Get-TargetPath $Install 'Dialogs' $relative
                Status = 'Skipped'; Action = $skip; RouteAllowed = $false
            }
            continue
        }
        if ((Get-AssetHash $base) -ne $baseHash) { throw "UI changed while preparing the dialog overlay: $base" }
        $dialog = New-PlanRow $Install $State 'Dialogs' $relative $temp
        $dialog | Add-Member -NotePropertyName RouteAllowed -NotePropertyValue $true
        $dialog | Add-Member -NotePropertyName BasePath -NotePropertyValue $base
        $dialog | Add-Member -NotePropertyName BaseHash -NotePropertyValue $baseHash
        $dialog
    }
}

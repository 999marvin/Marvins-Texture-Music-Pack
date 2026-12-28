$script:addonId = 'MarvinsTextureMusicPack'

function Get-AddonComponentFolder($Install, [string]$Component) {
    if ($Component -eq 'Textures' -and $script:spec.assetHolds.PSObject.Properties[$Install.Version]) {
        return "Textures-$($Install.Version)"
    }
    $Component
}

function Read-RoutingXml([string]$Path) {
    $settings = New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create($Path, $settings)
    try {
        $xml = New-Object Xml.XmlDocument
        $xml.PreserveWhitespace = $true
        $xml.XmlResolver = $null
        $xml.Load($reader)
        $xml
    } finally { $reader.Dispose() }
}

function Save-TemporaryXml($Xml, $TemporaryFiles) {
    $temp = [IO.Path]::GetTempFileName()
    $TemporaryFiles.Add($temp)
    $Xml.Save($temp)
    $temp
}

function Add-PatchFile($Document, $Patch, [string]$Disc, [string]$External, [switch]$ExistingOnly) {
    $route = $Document.CreateElement('file')
    $route.SetAttribute('disc', $Disc)
    $route.SetAttribute('external', $External)
    $route.SetAttribute('create', $(if ($ExistingOnly) { 'false' } else { 'true' }))
    [void]$Patch.AppendChild($route)
}

function Get-OverlayDiscPaths($Xml, $Row, [string]$Asset) {
    $name = [IO.Path]::GetFileName($Asset)
    if ($Row.Component -eq 'Music') {
        if ($name.EndsWith('.brsar', [StringComparison]::OrdinalIgnoreCase)) { return "/sound/$name" }
        $matching = @($Xml.SelectNodes('/wiidisc/patch/file') | Where-Object {
            $_.GetAttribute('external') -ieq "/RetroRewind6/MyStuff/$name" -and
            $_.GetAttribute('disc').StartsWith('/sound/strm/')
        } | ForEach-Object { $_.GetAttribute('disc') } | Sort-Object -Unique)
        if ($matching.Count) { return $matching }
        $known = $script:musicRoutes.PSObject.Properties[$name]
        if (!$known) { throw "No verified music route for $name" }
        return $known.Value
    }
    if ($Row.Component -in @('WiiUI','Dialogs')) { return "/Scene/UI/$name" }
    if ($Row.Component -eq 'HudLayout') { return "/$name" }
    if ($Row.Component -eq 'Courses') {
        $course = $script:courseRoutes.PSObject.Properties[$name].Value
        if ($course.namedDisc -ne "/Race/Course/$name" -or $course.retroSlot -notmatch '^\d+\.szs$') {
            throw "Unexpected course routes for $name"
        }
        return @($course.namedDisc, "/Race/Course/$($course.retroSlot)")
    }
    if ($Row.Component -ne 'RetroUI') { return }

    $target = "/RetroRewind6/$Asset"
    $matching = @($Xml.SelectNodes('/wiidisc/patch/file') | Where-Object {
        $from = $_.GetAttribute('external')
        $from -ieq $target -or ($Asset.StartsWith('UI/') -and $from -ieq "/RetroRewind6/MyStuff/$name")
    } | ForEach-Object { $_.GetAttribute('disc') })
    if ($Asset.StartsWith('UI/')) { $matching += "/Scene/UI/$name" }
    if ($Asset.StartsWith('Assets/')) { $matching += "/$name" }
    $matching | Where-Object { $_ } | Sort-Object -Unique
}

function New-RoutingPlan($Install, $State, [string]$Component, [string]$Relative, [object[]]$Assets, $TemporaryFiles) {
    $target = Get-TargetPath $Install $Component $Relative
    $xml = Read-RoutingXml $target
    $section = $xml.SelectSingleNode("/wiidisc[@version='1']/options/section[option[@name='Pack'] and option[@name='My Stuff']]")
    if (!$section -or !$xml.SelectSingleNode("/wiidisc/id[@game='RMC']") -or
        !$xml.SelectSingleNode("/wiidisc/patch[@id='RRLoadPack']")) {
        throw "Retro Rewind routing format needs review at $target"
    }
    $ownedOptions = @($xml.SelectNodes("/wiidisc/options/section/option[@id='$script:addonId']"))
    $ownedPatches = @($xml.SelectNodes("/wiidisc/patch[starts-with(@id, '$script:addonId-')]"))
    foreach ($node in ($ownedOptions + $ownedPatches)) { [void]$node.ParentNode.RemoveChild($node) }
    $clean = if ($ownedOptions.Count -or $ownedPatches.Count) { Save-TemporaryXml $xml $TemporaryFiles }

    $option = $xml.CreateElement('option')
    $option.SetAttribute('id', $script:addonId)
    $option.SetAttribute('name', "Marvin's Texture and Music Pack")
    $option.SetAttribute('default', '1')
    $choice = $xml.CreateElement('choice')
    $choice.SetAttribute('name', 'Enabled')
    [void]$option.AppendChild($choice)
    [void]$section.AppendChild($option)
    foreach ($group in @('WiiUI','RetroUI','Textures','HudLayout','Dialogs','Courses','Music')) {
        $selected = @($Assets | Where-Object Component -eq $group)
        if (!$selected.Count) { continue }
        $folderName = Get-AddonComponentFolder $Install $group
        if ($group -eq 'Courses' -and !$xml.SelectSingleNode(
                "/wiidisc/patch[@id='RRLoadPack']/folder[@external='/RetroRewind6/Tracks' and @disc='/Race/Course']")) {
            throw "The numbered Retro Rewind track layout needs review at $target"
        }
        $id = "$script:addonId-$group"
        $patch = $xml.CreateElement('patch')
        $patch.SetAttribute('id', $id)
        $reference = $xml.CreateElement('patch')
        $reference.SetAttribute('id', $id)
        [void]$choice.AppendChild($reference)
        [void]$xml.DocumentElement.AppendChild($patch)
        foreach ($row in $selected) {
            $asset = $row.RelativePath.Substring("$script:addonId/$folderName/".Length)
            $targets = @(Get-OverlayDiscPaths $xml $row $asset)
            if ($group -eq 'Textures') {
                $targets = @($xml.SelectNodes('/wiidisc/patch/file') | Where-Object {
                    $_.GetAttribute('external') -ieq "/RetroRewind6/MyStuff/$asset"
                } | ForEach-Object { $_.GetAttribute('disc') } | Where-Object { $_ } | Sort-Object -Unique)
            }
            if ($group -eq 'RetroUI' -and !$targets.Count) { throw "No verified destination for $asset in $target" }
            foreach ($disc in $targets) {
                Add-PatchFile $xml $patch $disc "/$($row.RelativePath)" -ExistingOnly:($group -in @('Courses','Dialogs'))
            }
        }
        if ($group -eq 'Textures') {
            $folder = $xml.CreateElement('folder')
            $folder.SetAttribute('external', "/$script:addonId/$folderName")
            $folder.SetAttribute('recursive', 'true')
            [void]$patch.AppendChild($folder)
        }
    }
    $from = Save-TemporaryXml $xml $TemporaryFiles
    $row = New-PlanRow $Install $State $Component $Relative $from
    if ($clean) {
        $row | Add-Member -NotePropertyName CleanSource -NotePropertyValue $clean
        $row | Add-Member -NotePropertyName CleanHash -NotePropertyValue (Get-AssetHash $clean)
    }
    $row
}

function Test-AddonConfigured($Install, [string]$Component, [string]$Relative) {
    $target = Get-TargetPath $Install $Component $Relative
    if (!(Test-Path -LiteralPath $target -PathType Leaf)) { return $false }
    $xml = Read-RoutingXml $target
    [bool]$xml.SelectSingleNode("/wiidisc/options/section/option[@id='$script:addonId']")
}

function Get-AddonPlan {
    param($Install, [string]$Bundle, [object[]]$Index, [string[]]$Components, $TemporaryFiles, [string]$RecoveryRoot,
        [switch]$AssetsOnly, [object[]]$ScannedAssets, [scriptblock]$Scan = {})
    if ($Install.Version -notin $script:spec.retroRewindVersions) {
        throw "Retro Rewind $($Install.Version) needs a verified routing profile. Supported: $($script:spec.retroRewindVersions -join ', ')."
    }
    if (!(Test-Path -LiteralPath $Install.PackXml -PathType Leaf)) {
        throw "The installed Retro Rewind routing XML is missing: $($Install.PackXml)"
    }
    $folder = Get-RecoveryFolder $Install $RecoveryRoot
    $state = Read-State $folder
    Complete-Pending $Install $folder $state -Preview
    $profileHolds = $script:spec.assetHolds.PSObject.Properties[$Install.Version]
    $heldAssets = if ($profileHolds) { @($profileHolds.Value) } else { @() }
    if ($PSBoundParameters.ContainsKey('ScannedAssets')) {
        $rows = @($ScannedAssets | Where-Object Component -In $Components)
    } else {
        $assets = @($Index | Where-Object Component -In $Components)
        $position = 0
        $rows = @(foreach ($item in $assets) {
            & $Scan $item.Path $position $assets.Count
            $source = Get-CheckedPath $Bundle $item.Path
            $componentFolder = Get-AddonComponentFolder $Install $item.Component
            $name = $item.Path.Substring($item.Component.Length + 1)
            $row = New-PlanRow $Install $state $item.Component "$script:addonId/$componentFolder/$name" $source
            if ($row.PayloadHash -ne $item.SHA256) { throw "Pack asset failed SHA-256 verification: $($item.Path)" }
            $allowed = Test-Component $Install $row.Component $row.RelativePath
            if ($item.Path -in $heldAssets) {
                $row.Status = 'Skipped'
                $row.Action = if ($item.Path -like 'Textures/UIAssets_*.szs') {
                    "Keep $($Install.Version) localized UI"
                } else { "Keep $($Install.Version) race HUD" }
                $allowed = $false
            }
            $row | Add-Member -NotePropertyName RouteAllowed -NotePropertyValue $allowed
            $position++
            $row
        })
    }
    if ($AssetsOnly) { return $rows }
    if ($Install.Version -in $script:spec.raceHudVersions -and 'RetroUI' -in $Components) {
        $rows += @(Get-RaceHudPlan $Install $state $Bundle $TemporaryFiles)
    }
    if ('RetroUI' -in $Components) {
        $rows += @(Get-DialogPlan $Install $state $rows $TemporaryFiles)
    }
    $routed = @($rows | Where-Object RouteAllowed)
    if (!$routed.Count) { throw 'None of the selected components passed compatibility checks.' }
    foreach ($row in $routed | Where-Object Component -eq 'Courses') {
        $name = [IO.Path]::GetFileName($row.RelativePath)
        $course = $script:courseRoutes.PSObject.Properties[$name].Value
        $original = Get-CheckedPath $Install.RetroRoot "Tracks/$($course.retroSlot)"
        if ((Get-AssetHash $original) -ne $course.stockSha256) {
            throw "Offline course slot $($course.retroSlot) differs from the verified original for $name. Use the standard profile."
        }
    }
    $packRow = New-RoutingPlan $Install $state 'Routing' 'xml/RetroRewind6.xml' $routed $TemporaryFiles
    $launcherRow = if ($Install.LaunchXml -and (Test-Path -LiteralPath $Install.LaunchXml -PathType Leaf)) {
        New-RoutingPlan $Install $state 'LauncherRouting' 'RetroRewind6.xml' $routed $TemporaryFiles
    }
    $rows
    $packRow
    if ($launcherRow) { $launcherRow }
}

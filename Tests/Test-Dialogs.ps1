# Read-only integration check for a standard Retro Rewind 6.14.3 / WiiCompiled installation.
[CmdletBinding()]
param(
    [string]$Installation = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$Bundle = (Join-Path $PSScriptRoot '..\Assets\Bundled')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'Modules\Pack.psm1') -Force
$install = Find-PackInstall $Installation
if ($install.Version -ne '6.14.3' -or !$install.WiiUI) { throw 'Expected Retro Rewind 6.14.3 and a supported WiiCompiled installation.' }
$temps = [Collections.Generic.List[string]]::new()
try {
    $argsPlan = @{
        Install = $install; Bundle = $Bundle; Components = @('Textures','RetroUI','WiiUI')
        TemporaryFiles = $temps
    }
    $assets = @(Get-AddonPlan @argsPlan -Index (Import-Csv "$root\Assets\Bundle.csv") -AssetsOnly)
    $plan = @(Get-AddonPlan @argsPlan -ScannedAssets $assets)
    # HUD verification uses actual archives from the installed language set.
    $hud = @($plan | Where-Object Component -eq 'HudLayout')
    if ($hud.Count -ne 13 -or @($hud | Where-Object RouteAllowed).Count -ne 13) {
        throw 'Expected all 13 MKDD race HUD overlays on a stock 6.14.3 installation.'
    }
    foreach ($row in $hud) {
        if ($row.PayloadHash -eq $row.BaseHash) { throw "Unchanged race HUD: $($row.RelativePath)" }
    }
    $expected = @{
        'Race.szs' = Join-Path $install.WiiRoot 'Race.szs'
        'Title.szs' = Join-Path $Bundle 'RetroUI\UI\Title.szs'
        'Channel.szs' = Join-Path $Bundle 'Textures\Channel.szs'
        'Event.szs' = Join-Path $Bundle 'Textures\Event.szs'
        'Globe.szs' = Join-Path $Bundle 'Textures\Globe.szs'
        'MenuMulti.szs' = Join-Path $Bundle 'Textures\MenuMulti.szs'
        'MenuOther.szs' = Join-Path $Bundle 'Textures\MenuOther.szs'
        'MenuSingle.szs' = Join-Path $Bundle 'Textures\MenuSingle.szs'
    }
    $overlays = @($plan | Where-Object { $_.Component -eq 'Dialogs' -and $_.RouteAllowed })
    if ($overlays.Count -ne $expected.Count) { throw 'Expected eight generated dialog overlays.' }
    $theme = [MarvinRaceHudArchive+DialogTheme]::new((Join-Path $Bundle 'RetroUI\UI\Globe.szs'))
    $checkDir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($checkDir)
    foreach ($other in 'Award.szs','Present.szs') {
        if ($theme.WriteOverlay((Join-Path $install.WiiRoot $other), (Join-Path $checkDir $other))) {
            throw "Unexpected override for $other"
        }
    }
    foreach ($row in $overlays) {
        $name = Split-Path -Leaf $row.RelativePath
        if ($row.BasePath -ne [IO.Path]::GetFullPath($expected[$name])) { throw "Incorrect base for $name" }
        $again = Join-Path $checkDir $name
        [IO.File]::Copy($row.Source, $again)
        $temps.Add($again)
        if ($row.PayloadHash -eq $row.BaseHash -or $theme.WriteOverlay($again, $row.Source)) {
            throw "Unexpected theme output for $name"
        }
    }
    $routes = @($plan | Where-Object Component -in 'Routing','LauncherRouting')
    if ($routes.Count -ne 2) { throw 'Expected both XML files.' }
    foreach ($route in $routes) {
        [xml]$xml = Get-Content -LiteralPath $route.Source -Raw
        foreach ($row in $hud) {
            $name = Split-Path -Leaf $row.RelativePath
            $files = $xml.SelectNodes("/wiidisc/patch[@id='MarvinsTextureMusicPack-HudLayout']/file[@disc='/$name' and @external='/$($row.RelativePath)']")
            if ($files.Count -ne 1) { throw "Invalid MKDD HUD route for $name" }
        }
        $choice = $xml.SelectSingleNode("/wiidisc/options/section/option[@id='MarvinsTextureMusicPack']/choice")
        if (!$choice.SelectSingleNode("patch[@id='MarvinsTextureMusicPack-Textures']/following-sibling::patch[@id='MarvinsTextureMusicPack-Dialogs']")) {
            throw 'The dialog patch must load after filename overrides.'
        }
        if ($xml.SelectNodes("/wiidisc/patch[@id='MarvinsTextureMusicPack-Dialogs']/file").Count -ne $expected.Count) {
            throw 'Unexpected extra dialog route.'
        }
        foreach ($name in $expected.Keys) {
            $files = $xml.SelectNodes("/wiidisc/patch[@id='MarvinsTextureMusicPack-Dialogs']/file[@disc='/Scene/UI/$name' and @external='/MarvinsTextureMusicPack/Dialogs/$name' and @create='false']")
            if ($files.Count -ne 1) { throw "Invalid dialog route for $name" }
        }
    }
    'MKDD race HUD, GCN dialog overlays and both XML routes passed.'
} finally {
    foreach ($temp in $temps) { [IO.File]::Delete($temp) }
    if (Test-Path variable:checkDir) { [IO.Directory]::Delete($checkDir) }
}

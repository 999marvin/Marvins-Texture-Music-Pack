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
    $expected = @{
        'Race.szs' = Join-Path $install.WiiRoot 'Race.szs'
        'Present.szs' = Join-Path $install.WiiRoot 'Present.szs'
        'Title.szs' = Join-Path $Bundle 'RetroUI\UI\Title.szs'
        'Award.szs' = Join-Path $Bundle 'Textures\Award.szs'
        'MenuMulti.szs' = Join-Path $Bundle 'Textures\MenuMulti.szs'
    }
    $overlays = @($plan | Where-Object { $_.Component -eq 'Dialogs' -and $_.RouteAllowed })
    if ($overlays.Count -ne $expected.Count) { throw 'Expected five generated dialog overlays.' }
    $theme = [MarvinRaceHudArchive+DialogTheme]::new((Join-Path $Bundle 'RetroUI\UI\Globe.szs'))
    $unused = [IO.Path]::GetTempFileName()
    $temps.Add($unused)
    foreach ($row in $overlays) {
        $name = Split-Path -Leaf $row.RelativePath
        if ($row.BasePath -ne [IO.Path]::GetFullPath($expected[$name])) { throw "Incorrect base for $name" }
        if ($row.PayloadHash -eq $row.BaseHash -or $theme.WriteOverlay($row.Source, $unused)) {
            throw "Unexpected theme output for $name"
        }
    }
    $routes = @($plan | Where-Object Component -in 'Routing','LauncherRouting')
    if ($routes.Count -ne 2) { throw 'Expected both XML files.' }
    foreach ($route in $routes) {
        [xml]$xml = Get-Content -LiteralPath $route.Source -Raw
        $choice = $xml.SelectSingleNode("/wiidisc/options/section/option[@id='MarvinsTextureMusicPack']/choice")
        if (!$choice.SelectSingleNode("patch[@id='MarvinsTextureMusicPack-Textures']/following-sibling::patch[@id='MarvinsTextureMusicPack-Dialogs']")) {
            throw 'The dialog patch must load after filename overrides.'
        }
        foreach ($name in $expected.Keys) {
            $files = $xml.SelectNodes("/wiidisc/patch[@id='MarvinsTextureMusicPack-Dialogs']/file[@disc='/Scene/UI/$name' and @external='/MarvinsTextureMusicPack/Dialogs/$name' and @create='false']")
            if ($files.Count -ne 1) { throw "Invalid dialog route for $name" }
        }
    }
    'GCN dialog sources, generated overlays and both XML routes passed.'
} finally {
    foreach ($temp in $temps) { [IO.File]::Delete($temp) }
}

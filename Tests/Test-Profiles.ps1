# Run with Windows PowerShell. Uses only synthetic files, never the active installation.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'Modules\Pack.psm1') -Force
$folder = Join-Path ([IO.Path]::GetTempPath()) ('marvin-test-' + [guid]::NewGuid().ToString('N'))
$retro = Join-Path $folder 'RetroRewind\RetroRewind6'
$runtime = Join-Path $folder 'Recomp\Install\RetroRewind'
$bundle = Join-Path $folder 'Bundle'
$temps = [Collections.Generic.List[string]]::new()

function Write-Fixture([string]$Path, [string]$Content) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Content)
}

function Get-TestPlan {
    $install = Find-PackInstall $folder
    Get-AddonPlan -Install $install -Bundle $bundle -Index $index -Components Textures,WiiUI `
        -TemporaryFiles $temps -RecoveryRoot (Join-Path $folder 'Recovery')
}

try {
    $xml = '<wiidisc version="1"><id game="RMC"/><options><section><option name="Pack"/><option name="My Stuff"/></section></options><patch id="RRLoadPack"/></wiidisc>'
    Write-Fixture "$retro\xml\RetroRewind6.xml" $xml
    Write-Fixture "$folder\RetroRewind\riivolution\RetroRewind6.xml" $xml
    Write-Fixture "$runtime\RetroRewind.exe" ''
    Write-Fixture "$runtime\build-fingerprint.json" '{"SetupVersion":"0.9.15"}'
    Write-Fixture "$folder\Recomp\Install\GameAssets\DATA\files\Scene\UI\Event.szs" 'base'
    $index = foreach ($path in 'Textures/Common.szs','Textures/Race.szs','Textures/UIAssets_G.szs','WiiUI/Event.szs') {
        Write-Fixture "$bundle\$path" $path
        [pscustomobject]@{ Component = $path.Split('/')[0]; Path = $path; SHA256 = (Get-FileHash "$bundle\$path").Hash }
    }

    foreach ($version in '6.13.5','6.14.0','6.14.3') {
        Write-Fixture "$retro\version.txt" $version
        if (!(Find-PackInstall $folder).WiiUI) { throw "Expected WiiCompiled fallback support for $version" }
        $rows = @(Get-TestPlan)
        $allowed = @($rows | Where-Object { $_.Component -eq 'Textures' -and $_.RouteAllowed })
        $expected = switch ($version) { '6.13.5' { 3 } '6.14.0' { 2 } '6.14.3' { 1 } }
        if ($allowed.Count -ne $expected -or $allowed[0].RelativePath -notlike '*/Common.szs') { throw "Wrong texture holds for $version" }
        $name = if ($version -eq '6.13.5') { 'Textures' } else { "Textures-$version" }
        $routes = @($rows | Where-Object Component -in 'Routing','LauncherRouting')
        if ($routes.Count -ne 2) { throw 'Expected both routing files.' }
        foreach ($route in $routes) {
            [xml]$result = Get-Content -LiteralPath $route.Source -Raw
            if (!$result.SelectSingleNode("/wiidisc/patch[@id='MarvinsTextureMusicPack-Textures']/folder[@external='/MarvinsTextureMusicPack/$name']")) {
                throw "Incorrect texture folder for $version"
            }
            if ($result.SelectSingleNode("//patch[@id='MarvinsTextureMusicPack-Courses']")) { throw 'Unexpected offline course routes.' }
        }
    }
    Write-Fixture "$retro\version.txt" '9.9.9'
    try { $null = Get-TestPlan; throw 'Unknown version accepted.' }
    catch { if ($_.Exception.Message -notlike '*needs a verified routing profile*') { throw } }

    # Keep diagnostics deterministic and offline.
    function Invoke-RestMethod { "6.14.0 first`n6.14.3 last`n" }
    $diagnose = Join-Path $root 'Tools\Check-RetroRewind-Routing.ps1'
    Write-Fixture "$retro\version.txt" '6.14.0'
    Write-Fixture "$retro\Binaries\Code.pul" 'old'
    $hash = (Get-FileHash "$retro\Binaries\Code.pul").Hash
    Write-Fixture "$runtime\build-fingerprint.json" (@{CodePulSha256 = $hash} | ConvertTo-Json)
    $report = & $diagnose -WheelWizardRoot $folder
    if (!($report -match '22010') -or !($report -match 'matches the installed Code')) { throw 'Expected an outdated pack with a matching build.' }
    Write-Fixture "$retro\version.txt" '6.14.3'
    Write-Fixture "$retro\Binaries\Code.pul" 'new'
    $report = & $diagnose -WheelWizardRoot $folder
    if (($report -match '22010') -or !($report -match 'built for a different Code')) { throw 'Expected a current pack with a stale build.' }
    function Invoke-RestMethod { throw 'offline' }
    $report = & $diagnose -WheelWizardRoot $folder
    if (!($report -match 'unavailable') -or !($report -match 'built for a different Code')) { throw 'Local checks must work offline.' }
    'Profile and diagnostic checks passed.'
} finally {
    foreach ($temp in $temps) { [IO.File]::Delete($temp) }
    if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder, $true) }
}

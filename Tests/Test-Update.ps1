# Local fixtures only. No network calls, real game directories or bundled assets.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
. "$root/Modules/Update.ps1"
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
function Expect-Error([scriptblock]$Run,[string]$Pattern) {
    try { & $Run } catch { if ($_.Exception.Message -like $Pattern) { return }; throw }
    throw "Expected an error matching $Pattern"
}
function Invoke-RestMethod { $script:releases }
try {
    $source = Join-Path $work 'source'
    $local = Join-Path $work 'pack'
    $stage = Join-Path $work 'stage'
    foreach ($path in @((Get-UpdateFiles)) + @('Tools/Build-Update.ps1')) {
        foreach ($target in $source,$local) {
            $to = Join-Path $target $path
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $to))
            [IO.File]::Copy((Join-Path $root $path),$to)
        }
    }
    $ver = (Get-Content "$source/Manifest.json" -Raw | ConvertFrom-Json).version
    [void][IO.Directory]::CreateDirectory("$local/Assets/Bundled/Textures")
    [void][IO.Directory]::CreateDirectory("$source/Updates/Textures")
    $texture = "$source/Updates/Textures/test_kart.szs"
    [IO.File]::WriteAllText($texture,'fixture texture')
    [IO.File]::WriteAllText("$local/Installer.ps1",'prior installer')
    [IO.File]::WriteAllText("$local/Manifest.json",'{"version":"0.0.1"}')
    & "$source/Tools/Build-Update.ps1"
    $zip = Get-ChildItem "$source/dist/*.zip" | Select-Object -First 1
    $v = "v$ver"
    $asset = [pscustomobject]@{
        name=$zip.Name; size=$zip.Length; digest='sha256:'+(Get-FileHash $zip.FullName).Hash.ToLowerInvariant()
        browser_download_url="https://github.com/$script:releaseRepo/releases/download/$v/$($zip.Name)"
    }
    $script:releases = @(
        @{draft=$false;prerelease=$true;tag_name='v99.0.0'},
        @{draft=$true;prerelease=$false;tag_name='v100.0.0'},
        @{draft=$false;prerelease=$false;tag_name=$v;assets=@($asset)}
    )
    if (Get-PackUpdate $ver) { throw 'Same version returned an update' }
    if (Get-PackUpdate '10.0.0') { throw 'Downgrade offered' }
    $release = Get-PackUpdate '0.0.1'
    if ($release.Version -ne $ver) { throw 'Unexpected release' }
    $asset.browser_download_url = 'https://example.org/other.zip'
    Expect-Error { Get-PackUpdate '0.0.1' } '*address*'
    [void][IO.Directory]::CreateDirectory($stage)
    $bad = $release.PSObject.Copy()
    $bad.Hash = '0' * 64
    Expect-Error { Expand-PackUpdate $bad $zip.FullName $stage } '*SHA-256*'
    foreach ($name in '../outside','C:\x','Modules/surprise.ps1','Assets/Bundled/Textures/../bad.szs','Assets/Bundled/Textures/con.szs') {
        Expect-Error { Get-UpdateTarget $stage $name } '*'
    }
    Expand-PackUpdate $release $zip.FullName $stage
    $added = "$local/Assets/Bundled/Textures/test_kart.szs"
    [IO.File]::WriteAllText($added,'personal changes')
    Expect-Error { Get-UpdatePlan $local $stage } '*custom texture*'
    [IO.File]::Delete($added)
    $plan = @(Get-UpdatePlan $local $stage)
    if ($plan[-1] -ne 'Manifest.json') { throw 'Version must be written last' }
    Apply-PackUpdate $local $stage $plan "$work/backup"
    if ((Get-FileHash $texture).Hash -ne (Get-FileHash $added).Hash -or
        [IO.File]::ReadAllText("$work/backup/Installer.ps1") -ne 'prior installer' -or
        (Get-FileHash "$local/Installer.ps1").Hash -ne (Get-FileHash "$source/Installer.ps1").Hash) {
        throw 'Update or backup verification failed.'
    }
    # Force a failure after one replacement and verify the original was restored.
    [IO.File]::WriteAllText("$stage/Installer.ps1",'next installer')
    Expect-Error { Apply-PackUpdate $local $stage @('Installer.ps1','Manifest.json') "$work/rollback" } '*rolled back*'
    if ((Get-FileHash "$local/Installer.ps1").Hash -ne (Get-FileHash "$source/Installer.ps1").Hash) {
        throw 'Rollback failed.'
    }
    # Exercise the exclusive lock, staging, backup and cleanup as one operation.
    function Assert-PackIdle {}
    function Save-PackDownload($Release, $Archive) { [IO.File]::Copy($zip.FullName,$Archive) }
    [IO.File]::WriteAllText("$local/Manifest.json",'{"version":"0.0.1"}')
    Install-PackUpdate $release $local '0.0.1'
    if ((Get-Content "$local/Manifest.json" -Raw | ConvertFrom-Json).version -ne $ver -or
        (Test-Path -LiteralPath "$local/.pack-update.lock") -or @(Get-ChildItem $local -Force -Filter '.update-*').Count) {
        throw 'Update transaction did not finish cleanly.'
    }
    'Stable release selection, download checks, content merge, backups and rollback passed.'
} finally { [IO.Directory]::Delete($work,$true) }

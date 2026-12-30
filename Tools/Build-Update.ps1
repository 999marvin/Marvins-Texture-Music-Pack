# Run in a checkout, without any of the private base pack.
[CmdletBinding()]
param([string]$OutputDirectory = (Join-Path $PSScriptRoot '..\dist'))

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Modules\Update.ps1')
$manifest = Get-Content -LiteralPath "$root/Manifest.json" -Raw | ConvertFrom-Json
$version = $manifest.version
if ($version -cnotmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw 'Use a numeric major.minor.patch version.' }
$rows = @{}
foreach ($item in Import-Csv -LiteralPath "$root/Assets/Bundle.csv") {
    if ($rows.ContainsKey($item.Path)) { throw "Duplicate base asset: $($item.Path)" }
    $rows[$item.Path] = $item
}
$source = Join-Path $root 'Updates\Textures'
$files = @(if (Test-Path -LiteralPath $source) {
    Get-ChildItem -LiteralPath $source -Force | Where-Object Name -ne 'README.md'
})
$held = @($manifest.assetHolds.PSObject.Properties | ForEach-Object Value)
$size = 0L
foreach ($file in $files) {
    $key = "Textures/$($file.Name)"
    if ($file.PSIsContainer -or $file.Name -cnotmatch '^[A-Za-z0-9_-]+\.szs$' -or
        $file.Length -lt 1 -or $file.Length -gt 90MB -or $key -in $held) {
        throw "Only compatible, top-level .szs textures are supported: $key"
    }
    $null = Get-UpdateTarget $root "Assets/Bundled/$key"
    if ($rows[$key] -and $rows[$key].Path -cne $key) { throw "Match the original case: $key" }
    $size += $file.Length
    $rows[$key] = [pscustomobject]@{
        Path = $key; Component = 'Textures'; Bytes = $file.Length
        SHA256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
}
if ($size -gt 230MB) { throw 'Texture payload too large for the small update channel.' }

$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$stage = Join-Path $work 'release'
[void][IO.Directory]::CreateDirectory($stage)
try {
    foreach ($path in Get-UpdateFiles) {
        $target = Join-Path $stage $path
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.File]::Copy((Join-Path $root $path),$target)
    }
    if ($files.Count) {
        [void][IO.Directory]::CreateDirectory("$stage/Assets/Bundled/Textures")
        foreach ($file in $files) {
            [IO.File]::Copy($file.FullName, "$stage/Assets/Bundled/Textures/$($file.Name)")
        }
        $rows.Values | Sort-Object Path | Export-Csv -LiteralPath "$stage/Assets/Bundle.csv" -NoTypeInformation -Encoding UTF8
    }
    [void][IO.Directory]::CreateDirectory($OutputDirectory)
    $out = Join-Path $OutputDirectory "Marvins-Installer-Update-v$version.zip"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = Join-Path $work 'update.zip'
    $zip = [IO.Compression.ZipFile]::Open($archive,'Create')
    try {
        foreach ($part in Get-ChildItem -LiteralPath $stage -File -Recurse) {
            $name = $part.FullName.Substring($stage.Length + 1).Replace('\','/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$part.FullName,$name)
        }
    } finally { $zip.Dispose() }
    $info = [pscustomobject]@{
        Version=$version; Hash=(Get-FileHash -LiteralPath $archive).Hash; Size=(Get-Item $archive).Length
    }
    if ($info.Size -gt 256MB) { throw 'Update exceeds 256 MiB.' }
    $check = Join-Path $work 'verify'
    [void][IO.Directory]::CreateDirectory($check)
    Expand-PackUpdate $info $archive $check
    $null = @(Get-UpdatePlan $root $check)
    [IO.File]::Copy($archive,$out,$true)
    Write-Host "Built $out ($($files.Count) texture overrides). SHA-256: $($info.Hash)"
} finally {
    [IO.Directory]::Delete($work,$true)
}

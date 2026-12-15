[CmdletBinding()]
param(
    [string]$WheelWizardRoot = (Join-Path $env:APPDATA 'CT-MKWII'),
    [string]$RetroRewindRoot,
    [string]$LogRoot,
    [ValidateRange(1, 10)][int]$Sessions = 2
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Read-Xml([string]$Path) {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try {
        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.Load($reader)
        $document
    } finally { $reader.Dispose() }
}

$wheel = [IO.Path]::GetFullPath($WheelWizardRoot)
$retro = Join-Path $wheel 'RetroRewind\RetroRewind6'
$userData = Join-Path $wheel 'Recomp\UserData'
$runtimeConfig = Join-Path $userData 'Config.toml'
if (!$LogRoot) { $LogRoot = Join-Path $userData 'Logs' }

if ($RetroRewindRoot) {
    $retro = [IO.Path]::GetFullPath($RetroRewindRoot)
} elseif (Test-Path -LiteralPath $runtimeConfig -PathType Leaf) {
    $setting = Select-String -LiteralPath $runtimeConfig -Pattern '^\s*retro_rewind_root\s*=\s*(?<path>"(?:\\.|[^"\\])*"|''[^'']*'')' |
        Select-Object -First 1
    if ($setting) {
        $literal = $setting.Matches[0].Groups['path'].Value
        $configured = if ($literal.StartsWith('"')) { $literal | ConvertFrom-Json } else { $literal.Trim("'") }
        if ($configured) {
            $retro = if ([IO.Path]::IsPathRooted($configured)) {
                [IO.Path]::GetFullPath($configured)
            } else {
                [IO.Path]::GetFullPath((Join-Path $userData $configured))
            }
        }
    }
}

$version = Join-Path $retro 'version.txt'
$versionText = if (Test-Path -LiteralPath $version -PathType Leaf) {
    (Get-Content -LiteralPath $version -Raw).Trim()
} else { 'unknown' }
"Computer              $env:COMPUTERNAME"
"Retro Rewind version  $versionText"
"Configured pack root  $retro"
"Runtime log folder    $LogRoot"

$myStuff = Join-Path $retro 'MyStuff'
if (Test-Path -LiteralPath $myStuff -PathType Container) {
    $files = @(Get-ChildItem -LiteralPath $myStuff -File -Recurse -Force)
    $types = $files | Group-Object Extension | ForEach-Object { "$($_.Count) $($_.Name)" }
    "MyStuff files         $($files.Count) ($($types -join ', '))"
} else { 'MyStuff folder missing at the configured pack root.' }
$courseRoot = Join-Path (Split-Path -Parent $retro) 'MarvinsTextureMusicPack\Courses'
$courseFiles = @(Get-ChildItem -LiteralPath $courseRoot -Filter '*.szs' -File -ErrorAction SilentlyContinue)
"Add-on course files   $($courseFiles.Count)"

$logs = @(Get-ChildItem -LiteralPath $LogRoot -Filter console.log -File -Recurse -ErrorAction SilentlyContinue |
    Where-Object { $_.DirectoryName -match '[/\\]retro[_-]?rewind(?:[/\\]|[_-]|$)' } |
    Sort-Object LastWriteTime -Descending | Select-Object -First $Sessions)
$observedXml = @()
$routePattern = '\[riivolution\]\s+(?<path>.+?\.xml):\s+\d+ active patch\(es\),\s+\d+ mapping\(s\)'
$signal = @(
    $routePattern,
    '\[riivolution\].*overlay root \(',
    '\[riivolution\].*skipped \d+ mapping\(s\)',
    '\[riivolution\].*WARNING:.*(option|patch)',
    '\[dvd\].*replaced \d+ disc file\(s\) by filename'
)
if (!$logs.Count) { 'No Retro Rewind console.log was found.' }
foreach ($log in $logs) {
    ''
    'Launch log {0:yyyy-MM-dd HH:mm:ss} {1}' -f $log.LastWriteTime, $log.Directory.Name
    $matched = @(Select-String -LiteralPath $log.FullName -Pattern $signal)
    if (!$matched.Count) { '  No routing or filename replacement entries in this log.' }
    foreach ($match in $matched) {
        '  {0}' -f $match.Line.Trim()
        if ($match.Line -match $routePattern) { $observedXml += $Matches['path'] }
    }
}

$candidates = @(
    (Join-Path $retro 'xml\RetroRewind6.xml'),
    (Join-Path $wheel 'RetroRewind\riivolution\RetroRewind6.xml')
) + $observedXml
foreach ($path in ($candidates | ForEach-Object { $_.Replace('/','\') } | Select-Object -Unique)) {
    ''
    "XML $path"
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { '  File unavailable.'; continue }
    try {
        $xml = Read-Xml $path
        $option = $xml.SelectSingleNode("/wiidisc/options/section/option[@name='My Stuff']")
        if ($option) {
            $choices = @($option.SelectNodes('choice'))
            $number = 0
            $default = $option.GetAttribute('default')
            $label = if ([int]::TryParse($default, [ref]$number) -and $number -ge 1 -and $number -le $choices.Count) {
                $choices[$number - 1].GetAttribute('name')
            } else { 'no enabled XML default' }
            "  My Stuff default: $default ($label)"
            $rrChoice = $option.SelectSingleNode("choice[@name='RR']/patch")
            if ($rrChoice) {
                $id = $rrChoice.GetAttribute('id')
                $folder = $xml.SelectNodes('/wiidisc/patch') | Where-Object { $_.GetAttribute('id') -eq $id } |
                    ForEach-Object { $_.SelectNodes("folder[@external='/RetroRewind6/MyStuff']") }
                "  RR patch: $id; filename route: $([bool]($folder | Where-Object { $_.GetAttribute('recursive') -eq 'true' -and !$_.GetAttribute('disc') }))"
            }
        } else { '  My Stuff option absent.' }
        $addon = $xml.SelectSingleNode("/wiidisc/options/section/option[@id='MarvinsTextureMusicPack']")
        if ($addon) { "  Marvin add-on default: $($addon.GetAttribute('default'))" }
        $courseRoutes = $xml.SelectNodes("/wiidisc/patch[@id='MarvinsTextureMusicPack-Courses']/file")
        if ($courseRoutes.Count) { "  Course add-on routes: $($courseRoutes.Count)" }
        '  SHA-256: ' + (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    } catch { "  XML could not be inspected: $($_.Exception.Message)" }
}

$settingsDirs = @(
    (Join-Path (Split-Path -Parent $retro) 'riivolution\config'),
    (Join-Path $retro 'riivolution\config')
) | Select-Object -Unique
foreach ($dir in $settingsDirs) {
    foreach ($file in Get-ChildItem -LiteralPath $dir -Filter 'RMC?.xml' -File -ErrorAction SilentlyContinue) {
        try {
            $save = Read-Xml $file.FullName
            $options = @($save.SelectNodes('//option') | Where-Object {
                $_.GetAttribute('id') -match 'my\s*stuff|MarvinsTextureMusicPack'
            })
            foreach ($option in $options) {
                "Saved selection $($file.Name)  $($option.OuterXml)"
            }
        } catch { "Could not read saved selection $($file.FullName)" }
    }
}

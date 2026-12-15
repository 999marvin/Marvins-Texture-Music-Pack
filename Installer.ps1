[CmdletBinding()]
param([switch]$ValidateOnly)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    throw 'Start the installer with Start-Installer.cmd, which opens Windows PowerShell in STA mode.'
}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
$modulePath = Join-Path $PSScriptRoot 'Modules\Pack.psm1'
Import-Module -Name $modulePath -Force
$manifest = Get-PackManifest

$xmlPath = Join-Path $PSScriptRoot 'Assets\Installer.xaml'
$reader = [Xml.XmlReader]::Create($xmlPath)
try { $window = [Windows.Markup.XamlReader]::Load($reader) }
finally { $reader.Dispose() }

$ui = @{}
$names = @('Compatibility','InstallPath','AssetPath','BrowseInstall','FindInstall','BrowseAssets','Components',
    'PreviewInstall','PreviewRepair','PreviewRestore','PlanTitle','Files','Log','Technical','Progress','ProgressText',
    'Apply','RestoreSelected','Uninstall','MascotTrack','Linus')
foreach ($name in $names) {
    $ui[$name] = $window.FindName($name)
    if (!$ui[$name]) { throw "The installer is missing a control: $name" }
}
$ui.InstallPath.Text = Join-Path $env:APPDATA 'CT-MKWII'
$localAssets = Join-Path $PSScriptRoot 'Assets\Local'
if (Test-Path -LiteralPath $localAssets -PathType Container) { $ui.AssetPath.Text = $localAssets }

$choices = @{}
foreach ($component in $manifest.components) {
    $checkbox = New-Object Windows.Controls.CheckBox
    $checkbox.Content = $component.label
    $checkbox.IsChecked = [bool]$component.default
    [void]$ui.Components.Children.Add($checkbox)
    $choices[$component.id] = $checkbox
}

$script:currentInstall = $null
$script:plan = @()
$script:previewMode = ''
$script:worker = $null
$table = New-Object System.Data.DataTable
foreach ($column in @('Key','RelativePath','TargetPath','Component','Action','Status')) {
    [void]$table.Columns.Add($column, [string])
}
$table.PrimaryKey = @($table.Columns['Key'])
$ui.Files.ItemsSource = $table.DefaultView

function Write-Log([string]$Message) {
    $ui.Log.AppendText(('{0:HH:mm:ss}  {1}' -f (Get-Date), $Message) + [Environment]::NewLine)
    $ui.Log.ScrollToEnd()
}

function Set-Buttons {
    $busy = [bool]$script:worker
    $restore = $script:previewMode -eq 'Restore'
    $hasReady = @($script:plan | Where-Object Status -eq 'Ready').Count -gt 0
    foreach ($name in @('InstallPath','AssetPath','BrowseInstall','FindInstall','BrowseAssets','Components',
            'PreviewInstall','PreviewRepair','PreviewRestore','Files')) {
        $ui[$name].IsEnabled = !$busy
    }
    $ui.Apply.IsEnabled = !$busy -and !$restore -and $hasReady
    $ui.RestoreSelected.IsEnabled = !$busy -and $restore -and [bool]($ui.Files.SelectedItems.Count)
    $ui.Uninstall.IsEnabled = !$busy -and $restore -and $hasReady
}

function Show-Plan([object[]]$Rows, [string]$Mode) {
    $script:plan = @($Rows)
    $script:previewMode = $Mode
    $table.Rows.Clear()
    foreach ($row in $Rows) {
        [void]$table.Rows.Add($row.Key, $row.RelativePath, $row.TargetPath, $row.Component, $row.Action, $row.Status)
    }
    $ui.PlanTitle.Text = switch ($Mode) {
        'Install' { 'Import preview' }
        'Repair' { 'Repair preview' }
        'Restore' { 'Restore preview' }
        default { 'Files' }
    }
    $ui.Apply.Content = if ($Mode -eq 'Repair') { '_Apply repair' } else { '_Install preview' }
    $ui.Progress.Value = 0
    $ui.ProgressText.Text = if ($Rows.Count) { "$($Rows.Count) files in preview" } else { 'Ready' }
    Set-Buttons
}

function Detect-Installation([switch]$Quiet) {
    if (!$ui.InstallPath.Text.Trim()) { throw 'Enter the Wheel Wizard or Retro Rewind folder.' }
    $script:currentInstall = Find-PackInstall $ui.InstallPath.Text.Trim()
    $install = $script:currentInstall
    $retroLabel = if ($install.Version) { "Retro Rewind $($install.Version)" } else { 'Retro Rewind version unavailable' }
    $wiiLabel = if ($install.WiiDetected) {
        if ($install.SetupVersion) { "WiiCompiled $($install.SetupVersion)" } else { 'WiiCompiled build unverified' }
    } else { 'WiiCompiled not detected' }
    $myStuffLabel = if ($install.MyStuff) { 'My Stuff compatible' } else { 'My Stuff unavailable for this build or patch route' }
    $ui.Compatibility.Text = "$retroLabel   /   $wiiLabel   /   $myStuffLabel"
    $ui.Technical.Text = @(
        "Installer $($manifest.version)"
        "Retro Rewind data  $($install.RetroRoot)"
        "Pack routing XML  $($install.PackXml)"
        "Launcher routing XML  $($install.LaunchXml)"
        "WiiCompiled UI folder  $($install.WiiRoot)"
        "Recovery store  $(Get-RecoveryFolder $install)"
    ) -join [Environment]::NewLine
    if (!$Quiet) { Write-Log "$retroLabel. $wiiLabel. $myStuffLabel." }
}

function Choose-Folder([string]$Title, [string]$Initial) {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    try {
        $dialog.Description = $Title
        $dialog.ShowNewFolderButton = $false
        if (Test-Path -LiteralPath $Initial -PathType Container) { $dialog.SelectedPath = $Initial }
        if ($dialog.ShowDialog() -eq 'OK') { $dialog.SelectedPath }
    } finally { $dialog.Dispose() }
}

function Preview-Files([string]$Mode) {
    Show-Plan @() ''
    try {
        $window.Cursor = [Windows.Input.Cursors]::Wait
        Detect-Installation -Quiet
        if (!$script:currentInstall.Version) { throw 'Select an installation containing Retro Rewind version.txt.' }
        $components = @($manifest.components | Where-Object { $choices[$_.id].IsChecked } | ForEach-Object id)
        if ($Mode -eq 'Restore') {
            $rows = @(Get-PackRestorePlan $script:currentInstall)
        } else {
            if (!$components.Count) { throw 'Select at least one component.' }
            $rows = @(Get-PackPlan $script:currentInstall $ui.AssetPath.Text.Trim() $components -Repair:($Mode -eq 'Repair'))
        }
        Show-Plan $rows $Mode
        $ready = @($rows | Where-Object Status -eq 'Ready').Count
        $message = if ($rows.Count) { "$Mode preview has $ready ready and $($rows.Count - $ready) skipped." }
            elseif ($Mode -eq 'Restore') { 'This installer has no active recovery receipts for the selected installation.' }
            elseif ($Mode -eq 'Repair') { 'No cached assets match the selected components for this installation.' }
            else { 'No matching assets found. Select an extracted MyStuff folder or pack export.' }
        Write-Log $message
    } catch { Write-Log $_.Exception.Message }
    finally { $window.Cursor = [Windows.Input.Cursors]::Arrow }
}

$queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(100)
$timer.Add_Tick({
    $event = $null
    while ($queue.TryDequeue([ref]$event)) {
        $row = $table.Rows.Find($event.Key)
        if ($row) { $row['Status'] = $event.Status }
        if ($event.Done) {
            $ui.Progress.Value++
            if ($event.Status -eq 'Failed') { $script:worker.Failures++ }
        }
        $suffix = if ($event.Detail) { " ($($event.Detail))" } else { '' }
        Write-Log "$($event.Status)  $($event.File)$suffix"
        $ui.ProgressText.Text = "$([int]$ui.Progress.Value) of $([int]$ui.Progress.Maximum) files processed"
    }
    if ($script:worker -and $script:worker.Handle.IsCompleted -and $queue.IsEmpty) {
        $timer.Stop()
        try {
            [void]$script:worker.Pipeline.EndInvoke($script:worker.Handle)
            $ui.ProgressText.Text = if ($script:worker.Failures) {
                "Finished with $($script:worker.Failures) failed. See the log."
            } else { 'Finished' }
        } catch {
            Write-Log $_.Exception.Message
            $ui.ProgressText.Text = 'Stopped. See the log.'
        } finally {
            $script:worker.Pipeline.Dispose()
            $script:worker = $null
            $script:plan = @()
            Set-Buttons
        }
    }
})

function Move-Linus {
    $span = [Math]::Max(0, $ui.MascotTrack.ActualWidth - $ui.Linus.Width)
    [Windows.Controls.Canvas]::SetLeft($ui.Linus, $span * ($ui.Progress.Value / $ui.Progress.Maximum))
}
$ui.Progress.Add_ValueChanged({ Move-Linus })
$ui.MascotTrack.Add_SizeChanged({ Move-Linus })

function Start-Operation([object[]]$Rows, [switch]$Restore, [string]$ConfirmMessage) {
    if (!$Rows.Count -or !@($Rows | Where-Object Status -eq 'Ready').Count) {
        Write-Log 'No files are ready to change.'
        return
    }
    if ($ConfirmMessage) {
        $response = [Windows.MessageBox]::Show($window, $ConfirmMessage, $window.Title, 'YesNo', 'Question')
        if ($response -ne 'Yes') { return }
    }
    $pipeline = [PowerShell]::Create()
    try {
        [void]$pipeline.AddScript({
            param($Module, $Install, $Rows, $Queue, $Restore)
            $ErrorActionPreference = 'Stop'
            Import-Module $Module -Force
            Invoke-PackPlan $Install $Rows -Restore:$Restore -Report {
                param($Row, $Status, $Message, $Done)
                $Queue.Enqueue([pscustomobject]@{
                    Key = $Row.Key; File = $Row.RelativePath; Status = $Status; Detail = $Message; Done = $Done
                })
            }
        }.ToString()).AddArgument($modulePath).AddArgument($script:currentInstall).AddArgument($Rows).AddArgument($queue).AddArgument([bool]$Restore)
        $ui.Progress.Maximum = $Rows.Count
        $ui.Progress.Value = 0
        $ui.ProgressText.Text = "0 of $($Rows.Count) files processed"
        $script:worker = @{ Pipeline = $pipeline; Handle = $pipeline.BeginInvoke(); Failures = 0 }
        Set-Buttons
        $timer.Start()
    } catch {
        $pipeline.Dispose()
        $script:worker = $null
        Write-Log $_.Exception.Message
        Set-Buttons
    }
}

$ui.FindInstall.Add_Click({
    try { Show-Plan @() ''; Detect-Installation }
    catch { Write-Log $_.Exception.Message }
})
$ui.BrowseInstall.Add_Click({
    $path = Choose-Folder 'Select the CT-MKWII or RetroRewind6 folder.' $ui.InstallPath.Text
    if ($path) {
        $ui.InstallPath.Text = $path
        try { Detect-Installation }
        catch { Write-Log $_.Exception.Message }
    }
})
$ui.BrowseAssets.Add_Click({
    $path = Choose-Folder 'Select the extracted pack or MyStuff folder.' $ui.AssetPath.Text
    if ($path) { $ui.AssetPath.Text = $path }
})
$ui.InstallPath.Add_TextChanged({ if ($script:currentInstall) { Show-Plan @() '' } })
$ui.AssetPath.Add_TextChanged({ Show-Plan @() '' })
foreach ($checkbox in $choices.Values) {
    $checkbox.Add_Checked({ Show-Plan @() '' })
    $checkbox.Add_Unchecked({ Show-Plan @() '' })
}
$ui.Files.Add_SelectionChanged({ Set-Buttons })
$ui.PreviewInstall.Add_Click({ Preview-Files 'Install' })
$ui.PreviewRepair.Add_Click({ Preview-Files 'Repair' })
$ui.PreviewRestore.Add_Click({ Preview-Files 'Restore' })
$ui.Apply.Add_Click({ Start-Operation $script:plan })
$ui.RestoreSelected.Add_Click({
    $keys = @($ui.Files.SelectedItems | ForEach-Object { $_['Key'] })
    Start-Operation @($script:plan | Where-Object Key -In $keys) -Restore
})
$ui.Uninstall.Add_Click({
    Start-Operation $script:plan -Restore -ConfirmMessage 'Restore all eligible originals and remove files added by the installer?'
})
$window.Add_Closing({
    param($sender, $eventArgs)
    if ($script:worker) {
        $eventArgs.Cancel = $true
        Write-Log 'Wait for the current file operation to finish before closing.'
    }
})

Detect-Installation
Set-Buttons
if ($ValidateOnly) {
    "Installer $($manifest.version) loaded successfully. $($ui.Compatibility.Text)"
    return
}
[void]$window.ShowDialog()

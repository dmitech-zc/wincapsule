# WinCapsule status window: last result, schedule, target disk - and where to back up.
# Pick a USB disk or a network share and the volumes to include; the choice is saved to
# config.json through Set-BackupTarget.ps1 (keep both scripts in the same folder).
# Asks for elevation (UAC) on start: reading the SYSTEM task and changing the target need it.
# Nothing is installed; close the window to exit.
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\Status-UI.ps1 [-Brand 'Contoso']
[CmdletBinding()]
param(
  [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
  [string]$Brand = 'WinCapsule',
  [ValidateRange(5, 3600)]
  [int]$RefreshSeconds = 15,
  # Internal: set on the elevated relaunch to avoid a relaunch loop.
  [switch]$Relaunched
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
$isSta = [Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA'
if ((-not $isAdmin -or -not $isSta) -and -not $Relaunched) {
  $exe = (Get-Process -Id $PID).Path
  $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`" -Brand `"$Brand`" -RefreshSeconds $RefreshSeconds -Relaunched"
  try {
    if ($isAdmin) { Start-Process $exe -ArgumentList $argLine -WindowStyle Hidden }
    else { Start-Process $exe -ArgumentList $argLine -Verb RunAs -WindowStyle Hidden }
    exit 0
  } catch {
    if (-not $isSta) { Write-Error "WPF needs an STA thread and the relaunch failed: $($_.Exception.Message)"; exit 1 }
    # UAC was declined: carry on read-only.
  }
}
if (-not $isSta) { Write-Error 'WPF needs an STA thread: run with powershell.exe -STA.'; exit 1 }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$dir = Join-Path $env:ProgramData "$Brand\Backup"
$statusPath = Join-Path $dir 'last-status.json'
$logPath = Join-Path $dir 'backup.log'
$cfgPath = Join-Path $dir 'config.json'
$setScript = Join-Path $PSScriptRoot 'Set-BackupTarget.ps1'

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="WinCapsule" Width="580" SizeToContent="Height"
        WindowStartupLocation="CenterScreen" ResizeMode="CanMinimize"
        Background="#F5F6F8" FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="TextBlock">
      <Setter Property="Foreground" Value="#1B1F24"/>
    </Style>
    <Style x:Key="Caption" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#6B7280"/>
      <Setter Property="FontSize" Value="11"/>
    </Style>
  </Window.Resources>
  <StackPanel Margin="20">

    <!-- State badge -->
    <Border x:Name="Badge" CornerRadius="8" Padding="16,12" Background="#6B7280">
      <StackPanel>
        <TextBlock x:Name="StateText" FontSize="24" FontWeight="SemiBold" Foreground="White" Text="..."/>
        <TextBlock x:Name="StateDetail" Foreground="#F3F4F6" TextWrapping="Wrap" Margin="0,4,0,0"/>
      </StackPanel>
    </Border>

    <!-- Facts -->
    <Grid Margin="0,16,0,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0">
        <TextBlock Text="Last backup" Style="{StaticResource Caption}"/>
        <TextBlock x:Name="LastRun" FontWeight="SemiBold" Text="-"/>
        <TextBlock Text="Next scheduled run" Style="{StaticResource Caption}" Margin="0,10,0,0"/>
        <TextBlock x:Name="NextRun" FontWeight="SemiBold" Text="-"/>
      </StackPanel>
      <StackPanel Grid.Column="1">
        <TextBlock Text="Backing up to" Style="{StaticResource Caption}"/>
        <TextBlock x:Name="TargetDisk" FontWeight="SemiBold" Text="-" TextWrapping="Wrap"/>
        <TextBlock Text="Image size on target" Style="{StaticResource Caption}" Margin="0,10,0,0"/>
        <TextBlock x:Name="ImageSize" FontWeight="SemiBold" Text="-"/>
      </StackPanel>
    </Grid>

    <!-- Where to back up -->
    <Expander x:Name="TargetExpander" Header="Where to back up" Margin="0,16,0,0">
      <Border Background="White" CornerRadius="6" Padding="12" Margin="0,6,0,0">
        <StackPanel>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="ModeDisk" Content="USB / local disk" GroupName="Mode" IsChecked="True" Margin="0,0,16,0"/>
            <RadioButton x:Name="ModeShare" Content="Network share" GroupName="Mode"/>
          </StackPanel>

          <StackPanel x:Name="DiskPanel" Margin="0,10,0,0">
            <DockPanel>
              <Button x:Name="Rescan" DockPanel.Dock="Right" Content="Rescan" Padding="10,3" Margin="8,0,0,0"/>
              <ComboBox x:Name="DiskList" DisplayMemberPath="Text"/>
            </DockPanel>
            <CheckBox x:Name="ShowAll" Content="Also show non-USB disks" Margin="0,6,0,0"/>
            <TextBlock Text="Volume label (the disk is found by it; letters may change)" Style="{StaticResource Caption}" Margin="0,10,0,2"/>
            <TextBox x:Name="LabelBox" MaxLength="32"/>
            <TextBlock x:Name="DiskNote" Foreground="#B45309" TextWrapping="Wrap" Margin="0,6,0,0"/>
          </StackPanel>

          <StackPanel x:Name="SharePanel" Margin="0,10,0,0" Visibility="Collapsed">
            <TextBlock Text="UNC path, e.g. \\nas\backup" Style="{StaticResource Caption}" Margin="0,0,0,2"/>
            <TextBox x:Name="ShareBox"/>
            <TextBlock Foreground="#B45309" TextWrapping="Wrap" Margin="0,6,0,0"
                       Text="wbadmin keeps only the LATEST image on a share, and the task runs as SYSTEM: the share must allow writes from this computer's account."/>
          </StackPanel>

          <TextBlock Text="Volumes to back up (system volumes are always added)" Style="{StaticResource Caption}" Margin="0,10,0,2"/>
          <TextBox x:Name="IncludeBox"/>

          <Button x:Name="SaveTarget" Content="Save target" Padding="12,5" Margin="0,12,0,0" HorizontalAlignment="Right"/>
        </StackPanel>
      </Border>
    </Expander>

    <!-- Log tail -->
    <GroupBox Header="Log (last lines)" Margin="0,16,0,0">
      <TextBox x:Name="LogBox" Height="150" IsReadOnly="True" VerticalScrollBarVisibility="Auto"
               FontFamily="Consolas" FontSize="11" Background="White" BorderThickness="0"
               TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto"/>
    </GroupBox>

    <DockPanel Margin="0,12,0,0">
      <TextBlock x:Name="Refreshed" Style="{StaticResource Caption}" VerticalAlignment="Center"/>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
        <Button x:Name="RunNow" Content="Run backup now" Padding="12,5" Margin="0,0,8,0"/>
        <Button x:Name="OpenFolder" Content="Open log folder" Padding="12,5"/>
      </StackPanel>
    </DockPanel>
    <TextBlock x:Name="Hint" Style="{StaticResource Caption}" Margin="0,10,0,0" TextWrapping="Wrap"/>
  </StackPanel>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
foreach ($n in 'Badge','StateText','StateDetail','LastRun','NextRun','TargetDisk','ImageSize','LogBox',
               'Refreshed','RunNow','OpenFolder','Hint','TargetExpander','ModeDisk','ModeShare','DiskPanel',
               'SharePanel','DiskList','Rescan','ShowAll','LabelBox','DiskNote','ShareBox','IncludeBox','SaveTarget') {
  Set-Variable -Name $n -Value $win.FindName($n)
}

$brush = New-Object Windows.Media.BrushConverter
$colors = @{
  ok      = '#15803D'   # green
  running = '#1D4ED8'   # blue
  failed  = '#B91C1C'   # red
  skipped = '#B45309'   # amber
  unknown = '#6B7280'   # grey
}
$labelRx = '^[^*?/\\|.,;:+=\[\]<>"]{1,32}$'

function Get-Config {
  if (Test-Path $cfgPath) { try { return Get-Content $cfgPath -Raw | ConvertFrom-Json } catch { } }
  return $null
}

function Get-IncludeList {
  @(($IncludeBox.Text -split '[\s,;]+') | Where-Object { $_ } | ForEach-Object {
    $d = $_.Trim().ToUpper()
    if ($d -match '^[A-Z]$') { $d += ':' }
    $d
  } | Select-Object -Unique)
}

# Volumes with a drive letter that could hold the image. USB disks by default;
# "Also show non-USB disks" adds internal/eSATA/UAS disks that report another bus type.
function Update-DiskList {
  $usb = @{}
  try {
    Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -eq 'USB' } |
      Get-Partition -ErrorAction SilentlyContinue |
      Where-Object { [string]$_.DriveLetter -match '^[A-Za-z]$' } |
      ForEach-Object { $usb[[string]$_.DriveLetter] = $true }
  } catch { }
  $sys = $env:SystemDrive.TrimEnd(':').ToUpper()
  $items = @(Get-Volume -ErrorAction SilentlyContinue |
    Where-Object { [string]$_.DriveLetter -match '^[A-Za-z]$' -and
                   ([string]$_.DriveLetter).ToUpper() -ne $sys -and
                   $_.FileSystem -notin 'CDFS', 'UDF' } |
    Where-Object { $ShowAll.IsChecked -or $usb[[string]$_.DriveLetter] } |
    Sort-Object DriveLetter |
    ForEach-Object {
      $L = ([string]$_.DriveLetter).ToUpper()
      [pscustomobject]@{
        Letter = $L
        Label  = $_.FileSystemLabel
        FS     = $_.FileSystem
        Text   = "{0}:  {1}  -  {2}, {3} of {4} GB free{5}" -f $L,
                   $(if ($_.FileSystemLabel) { $_.FileSystemLabel } else { '(no label)' }),
                   $(if ($_.FileSystem) { $_.FileSystem } else { 'unformatted' }),
                   [int]($_.SizeRemaining / 1GB), [int]($_.Size / 1GB),
                   $(if ($usb[$L]) { '  |  USB' } else { '' })
      }
    })
  $DiskList.ItemsSource = $items
  $cfg = Get-Config
  $current = $null
  if ($cfg -and $cfg.targetLabel) { $current = $items | Where-Object { $_.Label -eq $cfg.targetLabel } | Select-Object -First 1 }
  if ($current) { $DiskList.SelectedItem = $current }
  elseif ($items.Count -gt 0) { $DiskList.SelectedIndex = 0 }
  else { $DiskNote.Text = 'No USB disk with a drive letter found. Plug one in and press Rescan, or tick "Also show non-USB disks".' }
}

function Update-DiskNote {
  $it = $DiskList.SelectedItem
  if (-not $it) { return }
  $notes = @()
  if ($it.FS -ne 'NTFS') { $notes += "This volume is $(if ($it.FS) { $it.FS } else { 'not formatted' }). wbadmin needs NTFS - format it first (WinCapsule never formats disks)." }
  if ((Get-IncludeList) -contains "$($it.Letter):") { $notes += "$($it.Letter): is in the backup set itself - pick another disk." }
  $lbl = $LabelBox.Text.Trim()
  if ($lbl -and $lbl -ne $it.Label) {
    $dupes = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.FileSystemLabel -eq $lbl -and $_.DriveLetter -and ([string]$_.DriveLetter).ToUpper() -ne $it.Letter })
    if ($dupes.Count) { $notes += "Label '$lbl' is already used by $(($dupes | ForEach-Object { "$($_.DriveLetter):" }) -join ', ') - choose a unique one." }
    else { $notes += "The volume will be relabelled '$($it.Label)' -> '$lbl'. Its data is not touched." }
  }
  $DiskNote.Text = $notes -join "`n"
}

function Update-View {
  $s = $null
  if (Test-Path $statusPath) {
    try { $s = Get-Content $statusPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { $s = $null }
  }
  if ($s) {
    $StateText.Text = switch ($s.state) {
      'ok'      { 'Backup OK' }
      'running' { 'Backup running...' }
      'failed'  { 'Backup FAILED' }
      'skipped' { 'Disk not connected' }
      default   { [string]$s.state }
    }
    $StateDetail.Text = "{0}  |  {1}" -f $s.at, $s.detail
    $c = $colors[[string]$s.state]
    if (-not $c) { $c = $colors.unknown }
    $Badge.Background = $brush.ConvertFromString($c)
    $LastRun.Text = [string]$s.at
  } else {
    $StateText.Text = 'No status yet'
    $StateDetail.Text = 'last-status.json not found. Run the backup once, or check -Brand.'
    $Badge.Background = $brush.ConvertFromString($colors.unknown)
    $LastRun.Text = '-'
  }

  try {
    $ti = Get-ScheduledTaskInfo -TaskPath "\$Brand\" -TaskName 'DailyImageBackup' -ErrorAction Stop
    $NextRun.Text = [string]$ti.NextRunTime
  } catch { $NextRun.Text = $(if ($isAdmin) { 'task not installed' } else { 'unknown (not elevated)' }) }

  $cfg = Get-Config
  if ($cfg -and $cfg.targetShare) {
    $TargetDisk.Text = "$($cfg.targetShare)  (share, latest image only)"
    $ImageSize.Text = '-'
  } elseif ($cfg -and $cfg.targetLabel) {
    $vols = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.FileSystemLabel -eq $cfg.targetLabel -and $_.DriveLetter })
    if ($vols.Count -gt 1) {
      $TargetDisk.Text = "'$($cfg.targetLabel)' is on $($vols.Count) volumes - make the label unique"
      $ImageSize.Text = '-'
    } elseif ($vols.Count -eq 1) {
      $v = $vols[0]
      $TargetDisk.Text = "{0}:  {1}  -  {2} GB free" -f $v.DriveLetter, $cfg.targetLabel, [int]($v.SizeRemaining / 1GB)
      $wib = "$($v.DriveLetter):\WindowsImageBackup"
      if (Test-Path $wib) {
        $ImageSize.Text = "{0:N1} GB" -f ((Get-ChildItem $wib -Recurse -Force -File -ErrorAction SilentlyContinue |
          Measure-Object Length -Sum).Sum / 1GB)
      } else { $ImageSize.Text = 'no image yet' }
    } else {
      $TargetDisk.Text = "'$($cfg.targetLabel)' not connected"
      $ImageSize.Text = '-'
    }
  } else {
    $TargetDisk.Text = 'not set - open "Where to back up"'
    $ImageSize.Text = '-'
  }

  if (Test-Path $logPath) {
    $LogBox.Text = (Get-Content $logPath -Tail 200 -ErrorAction SilentlyContinue) -join "`n"
    $LogBox.ScrollToEnd()
  } else { $LogBox.Text = '(no log yet)' }
  $Refreshed.Text = "Updated {0:HH:mm:ss}" -f (Get-Date)
}

function Set-Mode {
  $isShare = [bool]$ModeShare.IsChecked
  $SharePanel.Visibility = $(if ($isShare) { 'Visible' } else { 'Collapsed' })
  $DiskPanel.Visibility = $(if ($isShare) { 'Collapsed' } else { 'Visible' })
}

# ---- initial state from config.json
$cfg0 = Get-Config
$IncludeBox.Text = $(if ($cfg0 -and $cfg0.include) { @($cfg0.include) -join ' ' } else { 'C:' })
if ($cfg0 -and $cfg0.targetShare) { $ModeShare.IsChecked = $true; $ShareBox.Text = [string]$cfg0.targetShare }
if (-not $cfg0 -or (-not $cfg0.targetLabel -and -not $cfg0.targetShare)) { $TargetExpander.IsExpanded = $true }
Set-Mode

# ---- events
$ModeDisk.Add_Checked({ Set-Mode })
$ModeShare.Add_Checked({ Set-Mode })
$Rescan.Add_Click({ Update-DiskList })
$ShowAll.Add_Click({ Update-DiskList })
$DiskList.Add_SelectionChanged({
  $it = $DiskList.SelectedItem
  if ($it) { $LabelBox.Text = $(if ($it.Label) { $it.Label } else { 'WinCapsule' }) }
  Update-DiskNote
})
$LabelBox.Add_TextChanged({ Update-DiskNote })
$IncludeBox.Add_TextChanged({ Update-DiskNote })

$SaveTarget.Add_Click({
  try {
    if (-not $isAdmin) { throw 'Changing the target needs elevation - restart the window and accept the UAC prompt.' }
    if (-not (Test-Path $setScript)) { throw "Set-BackupTarget.ps1 not found next to this script ($setScript)." }
    $inc = Get-IncludeList
    if (-not $inc.Count) { throw 'List at least one volume to back up, e.g. C:' }
    foreach ($d in $inc) { if ($d -notmatch '^[A-Z]:$') { throw "'$d' is not a drive letter (expected e.g. C: D:)." } }

    if ($ModeShare.IsChecked) {
      $share = $ShareBox.Text.Trim()
      $q = "Back up to the network share`n$share`n`nOnly the latest image is kept there. Continue?"
      if ([Windows.MessageBox]::Show($q, 'WinCapsule', 'YesNo', 'Question') -ne 'Yes') { return }
      $out = & $setScript -Brand $Brand -TargetShare $share -Include $inc 3>&1
    } else {
      $it = $DiskList.SelectedItem
      if (-not $it) { throw 'Pick a disk first.' }
      $lbl = $LabelBox.Text.Trim()
      if ($lbl -notmatch $labelRx) { throw 'Label: 1-32 characters, none of * ? / \ | . , ; : + = [ ] < > "' }
      $q = "Back up to $($it.Letter): with the label '$lbl'?"
      if ($lbl -ne $it.Label) { $q += "`n`nThe volume will be relabelled from '$($it.Label)'. Its files are not touched." }
      $q += "`n`nImages already on the previous target stay there."
      if ([Windows.MessageBox]::Show($q, 'WinCapsule', 'YesNo', 'Question') -ne 'Yes') { return }
      $out = & $setScript -Brand $Brand -TargetLabel $lbl -DriveLetter $it.Letter -Include $inc 3>&1
    }
    $Hint.Text = (@($out) | ForEach-Object { "$_" }) -join "`n"
    Update-DiskList
    Update-View
  } catch {
    [Windows.MessageBox]::Show($_.Exception.Message, 'WinCapsule', 'OK', 'Error') | Out-Null
  }
})

$RunNow.Add_Click({
  try {
    Start-ScheduledTask -TaskPath "\$Brand\" -TaskName 'DailyImageBackup' -ErrorAction Stop
    $Hint.Text = 'Backup started. The badge turns blue while wbadmin runs.'
  } catch { $Hint.Text = "Could not start the task: $($_.Exception.Message)" }
})
$OpenFolder.Add_Click({ if (Test-Path $dir) { Start-Process explorer.exe $dir } else { $Hint.Text = "Folder not found: $dir" } })

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds($RefreshSeconds)
$timer.Add_Tick({ Update-View })
$timer.Start()

if (-not $isAdmin) {
  $SaveTarget.IsEnabled = $false
  $RunNow.IsEnabled = $false
  $Hint.Text = 'Read-only: not elevated. Restart and accept the UAC prompt to change the target or run a backup.'
} else {
  $Hint.Text = "Status: $statusPath  |  refreshes every $RefreshSeconds s"
}
Update-DiskList
Update-View
$win.ShowDialog() | Out-Null

# WinCapsule installer: copies Backup-DailyImage.ps1 to ProgramData, locks the folder down
# (SYSTEM + Administrators write, Users read), saves the target via Set-BackupTarget.ps1,
# registers "\<Brand>\DailyImageBackup" (SYSTEM, daily) and starts a first run.
# Run elevated. Safe to re-run: the task is overwritten, and an existing target/include
# is kept unless you pass new ones.
[CmdletBinding(DefaultParameterSetName = 'Label')]
param(
  # Volume label of the USB/local target disk. Default 'Elements' on a first install.
  [Parameter(ParameterSetName = 'Label')]
  [ValidatePattern('^[^*?/\\|.,;:+=\[\]<>"]{1,32}$')]
  [string]$TargetLabel,

  # Or a network share; wbadmin keeps only the latest image there.
  [Parameter(Mandatory, ParameterSetName = 'Share')]
  [ValidatePattern('^\\\\[A-Za-z0-9._-]+(\\[^\\/:*?"<>|]+)+$')]
  [string]$TargetShare,

  # Volumes to back up (system volumes are always added). Default C: on a first install.
  [ValidatePattern('^[A-Za-z]:$')]
  [string[]]$Include,

  [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
  [string]$Brand = 'WinCapsule',

  [ValidatePattern('^([01]?\d|2[0-3]):[0-5]\d$')]
  [string]$DailyAt = '12:30',

  # Skip the immediate first run (useful when staging many machines).
  [switch]$NoStart
)
$ErrorActionPreference = 'Stop'

$root = Join-Path $env:ProgramData $Brand
$dir = Join-Path $root 'Backup'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
# The script below runs as SYSTEM: nobody but SYSTEM/Administrators may change it or its config.
& icacls.exe $root /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls failed on $root (exit $LASTEXITCODE)" }

$p = Join-Path $dir 'Backup-DailyImage.ps1'
Copy-Item (Join-Path $PSScriptRoot 'Backup-DailyImage.ps1') $p -Force

# Target and volumes live in config.json (Set-BackupTarget.ps1 checks admin rights and labels).
$t = @{ Brand = $Brand }
if ($PSBoundParameters.ContainsKey('Include')) { $t.Include = $Include }
if ($TargetShare) { $t.TargetShare = $TargetShare }
elseif ($TargetLabel) { $t.TargetLabel = $TargetLabel }
elseif (-not (Test-Path (Join-Path $dir 'config.json'))) { $t.TargetLabel = 'Elements' }
& (Join-Path $PSScriptRoot 'Set-BackupTarget.ps1') @t

# -File passes arguments literally: double quotes only (single quotes would become part of the value).
$taskArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$p`" -Brand `"$Brand`""
$a  = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $taskArgs
$tr = New-ScheduledTaskTrigger -Daily -At $DailyAt
$st = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries `
      -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 8) -MultipleInstances IgnoreNew
$pr = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskPath "\$Brand\" -TaskName 'DailyImageBackup' -Action $a -Trigger $tr `
  -Settings $st -Principal $pr -Description 'WinCapsule: daily wbadmin system image (target in config.json)' -Force | Out-Null

"Installed: \$Brand\DailyImageBackup, daily at $DailyAt."
if (-not $NoStart) {
  Start-ScheduledTask -TaskPath "\$Brand\" -TaskName 'DailyImageBackup'
  Start-Sleep 30
  & (Join-Path $PSScriptRoot 'Test-DailyImageBackup.ps1') -Brand $Brand
}

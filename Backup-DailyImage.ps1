# WinCapsule - daily bare-metal system image with wbadmin (built into Windows).
# Runs as SYSTEM from Task Scheduler "\<Brand>\DailyImageBackup".
#
# Where the image goes comes from config.json (written by Set-BackupTarget.ps1),
# unless given here as a parameter:
#   - a USB/local disk found by VOLUME LABEL (the drive letter may change). Windows keeps
#     older images as shadow copies on it and deletes the oldest when space runs out;
#   - or a network share (\\server\share). wbadmin keeps ONLY the latest image there.
#
# Exit codes: 0 ok, 1 failed, 2 skipped (target disk not connected).
[CmdletBinding(DefaultParameterSetName = 'Config')]
param(
  [Parameter(ParameterSetName = 'Label')]
  [ValidatePattern('^[^*?/\\|.,;:+=\[\]<>"]{1,32}$')]
  [string]$TargetLabel,

  [Parameter(ParameterSetName = 'Share')]
  [ValidatePattern('^\\\\[A-Za-z0-9._-]+(\\[^\\/:*?"<>|]+)+$')]
  [string]$TargetShare,

  # Volumes to include, e.g. 'C:','D:'. -allCritical always adds the system volumes.
  [ValidatePattern('^[A-Za-z]:$')]
  [string[]]$Include,

  [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
  [string]$Brand = 'WinCapsule'
)

$ErrorActionPreference = 'Stop'
$labelRx = '^[^*?/\\|.,;:+=\[\]<>"]{1,32}$'
$shareRx = '^\\\\[A-Za-z0-9._-]+(\\[^\\/:*?"<>|]+)+$'
$driveRx = '^[A-Za-z]:$'

$dir = Join-Path $env:ProgramData "$Brand\Backup"
$log = Join-Path $dir 'backup.log'
$cfgPath = Join-Path $dir 'config.json'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
if ((Test-Path $log) -and (Get-Item $log).Length -gt 5MB) { Move-Item $log "$log.1" -Force }

$script:targetText = $null
$script:targetType = $null
$script:freeGB = $null

function Log($m) { "{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $m | Out-File $log -Append -Encoding utf8 }
function Write-Status($state, $detail) {
  [pscustomobject]@{
    state        = $state             # ok | running | failed | skipped
    detail       = $detail
    at           = (Get-Date).ToString('s')
    host         = $env:COMPUTERNAME
    targetType   = $script:targetType # label | share
    target       = $script:targetText
    targetFreeGB = $script:freeGB
    logPath      = $log
  } | ConvertTo-Json | Out-File (Join-Path $dir 'last-status.json') -Encoding utf8
}

try {
  # Explicit parameters win over config.json; config.json wins over defaults.
  $cfg = $null
  if (Test-Path $cfgPath) { $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json }
  $label = $TargetLabel
  $share = $TargetShare
  if (-not $label -and -not $share -and $cfg) {
    if ($cfg.targetShare) { $share = [string]$cfg.targetShare }
    elseif ($cfg.targetLabel) { $label = [string]$cfg.targetLabel }
  }
  $drives = if ($Include) { @($Include) }
            elseif ($cfg -and $cfg.include) { @($cfg.include | ForEach-Object { [string]$_ }) }
            else { @('C:') }
  $drives = @($drives | ForEach-Object { $_.ToUpper() })

  # config.json is not covered by the parameter validation above - check it here.
  if (-not $label -and -not $share) { throw "no backup target configured - run Set-BackupTarget.ps1" }
  if ($share -and $share -notmatch $shareRx) { throw "invalid targetShare '$share' in $cfgPath" }
  if ($label -and $label -notmatch $labelRx) { throw "invalid targetLabel '$label' in $cfgPath" }
  foreach ($d in $drives) { if ($d -notmatch $driveRx) { throw "invalid include '$d' (expected a drive like C:)" } }

  if ($share) {
    $script:targetType = 'share'
    $script:targetText = $share
    $target = $share
  } else {
    $script:targetType = 'label'
    $script:targetText = $label
    $vols = @(Get-Volume | Where-Object { $_.FileSystemLabel -eq $label -and $_.DriveLetter })
    if ($vols.Count -eq 0) {
      Log "SKIP: volume '$label' not connected"; Write-Status 'skipped' "volume '$label' not connected"; exit 2
    }
    if ($vols.Count -gt 1) {
      $letters = ($vols | ForEach-Object { "$($_.DriveLetter):" }) -join ', '
      throw "label '$label' is on $($vols.Count) volumes ($letters) - give the backup disk a unique label"
    }
    $vol = $vols[0]
    $target = "$($vol.DriveLetter):"
    $script:freeGB = [int]($vol.SizeRemaining / 1GB)
    if ($vol.FileSystem -ne 'NTFS') { throw "target $target is $($vol.FileSystem), NTFS required" }
    if ($drives -contains $target) { throw "target $target is also in the backup set (include: $($drives -join ','))" }
  }

  Log ("START target {0}{1} include {2}" -f $target,
    $(if ($null -ne $script:freeGB) { " free $($script:freeGB) GB" } else { '' }), ($drives -join ','))
  Write-Status 'running' "target $target"

  # Windows PowerShell 5.1 turns a native command's stderr into errors when it is
  # redirected; with 'Stop' the first stderr line would abort before the exit code
  # is read. Relax it for this one call and judge by $LASTEXITCODE instead.
  $includeArg = '-include:' + ($drives -join ',')
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $out = & wbadmin.exe start backup "-backupTarget:$target" $includeArg -allCritical -quiet 2>&1
    $rc = $LASTEXITCODE
  } finally { $ErrorActionPreference = $prevEap }

  $out | ForEach-Object { "$_" } |
    Where-Object { $_ -and $_ -notmatch '^\s*(Creating a shadow copy|Running backup|Compacting|Copied|Overall progress)' } |
    ForEach-Object { Log "  $_" }
  if ($rc -ne 0) { throw "wbadmin exit code $rc" }

  if ($script:targetType -eq 'label') {
    $script:freeGB = [int]((Get-Volume -DriveLetter $vol.DriveLetter).SizeRemaining / 1GB)
    Log "OK free after $($script:freeGB) GB"
  } else { Log "OK" }
  Write-Status 'ok' "target $target"
  exit 0
} catch {
  $msg = $_.Exception.Message
  Log "FAIL: $msg"
  try { Write-Status 'failed' $msg } catch { Log "FAIL: could not write status: $($_.Exception.Message)" }
  exit 1
}

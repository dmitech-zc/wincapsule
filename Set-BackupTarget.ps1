# WinCapsule - choose where the daily image goes and which volumes it contains.
# Writes <ProgramData>\<Brand>\Backup\config.json; the scheduled task reads it on every
# run, so no reinstall is needed. Run elevated. Never formats or erases a disk.
#
#   .\Set-BackupTarget.ps1 -TargetLabel 'Elements'                 # disk already labelled
#   .\Set-BackupTarget.ps1 -TargetLabel 'Backup' -DriveLetter E    # label volume E: first
#   .\Set-BackupTarget.ps1 -TargetShare '\\nas\backup'             # network share
#   .\Set-BackupTarget.ps1 -Include 'C:','D:'                      # keep target, change volumes
[CmdletBinding(DefaultParameterSetName = 'Keep')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Label')]
  [ValidatePattern('^[^*?/\\|.,;:+=\[\]<>"]{1,32}$')]
  [string]$TargetLabel,

  # Optional: put -TargetLabel on this volume first (it must be NTFS).
  [Parameter(ParameterSetName = 'Label')]
  [ValidatePattern('^[A-Za-z]$')]
  [string]$DriveLetter,

  [Parameter(Mandatory, ParameterSetName = 'Share')]
  [ValidatePattern('^\\\\[A-Za-z0-9._-]+(\\[^\\/:*?"<>|]+)+$')]
  [string]$TargetShare,

  [ValidatePattern('^[A-Za-z]:$')]
  [string[]]$Include,

  [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
  [string]$Brand = 'WinCapsule'
)
$ErrorActionPreference = 'Stop'

# $IsWindows is $null on Windows PowerShell 5.1 and $true on PowerShell 7 for Windows.
if ($IsWindows -ne $false) {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this elevated (as Administrator).'
  }
}

$dir = Join-Path $env:ProgramData "$Brand\Backup"
$cfgPath = Join-Path $dir 'config.json'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$old = $null
if (Test-Path $cfgPath) { $old = Get-Content $cfgPath -Raw | ConvertFrom-Json }

$inc = if ($Include) { @($Include) }
       elseif ($old -and $old.include) { @($old.include | ForEach-Object { [string]$_ }) }
       else { @('C:') }
$inc = @($inc | ForEach-Object { $_.ToUpper() } | Select-Object -Unique)

switch ($PSCmdlet.ParameterSetName) {
  'Label' { $label = $TargetLabel; $share = $null }
  'Share' { $label = $null; $share = $TargetShare }
  'Keep'  {
    if (-not $old -or (-not $old.targetLabel -and -not $old.targetShare)) {
      throw 'No target configured yet - pass -TargetLabel or -TargetShare.'
    }
    $label = [string]$old.targetLabel; $share = [string]$old.targetShare
    if (-not $label) { $label = $null }
    if (-not $share) { $share = $null }
  }
}

if ($label) {
  if ($DriveLetter) {
    $L = $DriveLetter.ToUpper()
    $v = Get-Volume -DriveLetter $L
    if ($v.FileSystem -ne 'NTFS') {
      throw "${L}: is $($v.FileSystem). wbadmin needs NTFS - format it first (WinCapsule never formats disks)."
    }
    if ($inc -contains "${L}:") { throw "${L}: is in the backup set itself - pick another disk or change -Include." }
    if ($v.FileSystemLabel -ne $label) {
      Set-Volume -DriveLetter $L -NewFileSystemLabel $label
      "Volume ${L}: relabelled '$($v.FileSystemLabel)' -> '$label'."
    }
  }
  $same = @(Get-Volume | Where-Object { $_.FileSystemLabel -eq $label -and $_.DriveLetter })
  if ($same.Count -gt 1) {
    throw ("Label '$label' is on {0} volumes ({1}). It must be unique - rename one of them." -f
      $same.Count, (($same | ForEach-Object { "$($_.DriveLetter):" }) -join ', '))
  }
  if ($same.Count -eq 0) {
    Write-Warning "No connected volume has the label '$label' yet - runs are skipped until it is plugged in."
  } elseif ($inc -contains "$($same[0].DriveLetter):") {
    throw "$($same[0].DriveLetter): is both the target and in the backup set."
  }
} else {
  Write-Warning ("Network share: wbadmin keeps ONLY the latest image there, and the task runs as SYSTEM - " +
    "the share must allow writes from this computer's account ($env:USERDOMAIN\$env:COMPUTERNAME`$).")
}

$cfg = [ordered]@{
  targetLabel = $label
  targetShare = $share
  include     = $inc
  updated     = (Get-Date).ToString('s')
}
$cfg | ConvertTo-Json | Out-File $cfgPath -Encoding utf8
"Saved $cfgPath : target " + $(if ($share) { $share } else { "label '$label'" }) + ", include $($inc -join ',')"

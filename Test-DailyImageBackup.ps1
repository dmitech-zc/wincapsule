# WinCapsule - read-only health report: target and volumes from config.json, scheduled task,
# last log lines, last-status.json, target disk free space and recent backup events.
[CmdletBinding()]
param(
  [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$')]
  [string]$Brand = 'WinCapsule'
)
$dir = Join-Path $env:ProgramData "$Brand\Backup"
$cfgPath = Join-Path $dir 'config.json'
$cfg = $null
if (Test-Path $cfgPath) { try { $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json } catch { "config.json unreadable: $($_.Exception.Message)" } }

"=== config ==="
if ($cfg) {
  if ($cfg.targetShare) { "target: share $($cfg.targetShare)  (only the latest image is kept there)" }
  else { "target: volume label '$($cfg.targetLabel)'" }
  "include: $(@($cfg.include) -join ',') + system volumes"
} else { "no config.json - run Set-BackupTarget.ps1" }

"=== task ==="
(Get-ScheduledTaskInfo -TaskPath "\$Brand\" -TaskName 'DailyImageBackup' -ErrorAction SilentlyContinue |
  Select-Object LastRunTime, NextRunTime, LastTaskResult | Format-List | Out-String).Trim()
"=== log ==="
Get-Content (Join-Path $dir 'backup.log') -Tail 15 -ErrorAction SilentlyContinue
"=== status ==="
Get-Content (Join-Path $dir 'last-status.json') -ErrorAction SilentlyContinue

"=== target ==="
if ($cfg -and $cfg.targetShare) {
  "share reachable from this session: $(Test-Path $cfg.targetShare)  (the task itself runs as SYSTEM)"
} elseif ($cfg -and $cfg.targetLabel) {
  $vols = @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.FileSystemLabel -eq $cfg.targetLabel -and $_.DriveLetter })
  if ($vols.Count -gt 1) { "WARNING: label '$($cfg.targetLabel)' is on $($vols.Count) volumes - backups will fail until it is unique" }
  foreach ($v in $vols) {
    "{0}: {1}, free {2} GB" -f $v.DriveLetter, $v.FileSystem, [int]($v.SizeRemaining / 1GB)
    $wib = "$($v.DriveLetter):\WindowsImageBackup"
    if (Test-Path $wib) {
      "WindowsImageBackup {0:N1} GB" -f ((Get-ChildItem $wib -Recurse -Force -File -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum / 1GB)
    }
  }
  if ($vols.Count -eq 0) { "volume '$($cfg.targetLabel)' not connected" }
}

"=== backup events ==="
Get-WinEvent -LogName 'Microsoft-Windows-Backup' -MaxEvents 6 -ErrorAction SilentlyContinue |
  Select-Object TimeCreated, Id, LevelDisplayName,
    @{n='Msg';e={ $m = ($_.Message -split "`n")[0]; $m.Substring(0, [Math]::Min(150, $m.Length)) }} |
  Format-Table -AutoSize -Wrap | Out-String -Width 220
"=== wbengine ==="
(Get-Process wbengine, wbadmin -ErrorAction SilentlyContinue |
  Select-Object Name, Id, @{n='CPUs';e={[int]$_.CPU}} | Format-Table | Out-String).Trim()

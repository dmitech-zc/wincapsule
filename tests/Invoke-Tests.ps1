# Behaviour tests: Get-Volume / Set-Volume / wbadmin.exe are mocked, nothing touches real disks.
# Run with PowerShell 7 on Linux/macOS, or in an elevated PowerShell on Windows:
#   pwsh -NoProfile -File tests/Invoke-Tests.ps1
$ErrorActionPreference = 'Continue'
$src = Split-Path -Parent $PSScriptRoot
$pd = Join-Path ([IO.Path]::GetTempPath()) 'wincapsule-tests'
$env:ProgramData = $pd
$env:COMPUTERNAME = 'TESTPC'
$cfgDir = Join-Path $pd 'WinCapsule/Backup'
$fails = 0
function Check($name, $cond, $info) {
  if ($cond) { "PASS  $name" } else { "FAIL  $name  -> $info"; $script:fails++ }
}
function V($letter, $label, $fs = 'NTFS') { [pscustomobject]@{ DriveLetter = $letter; FileSystemLabel = $label; FileSystem = $fs; SizeRemaining = 500GB; Size = 900GB } }

function Get-Volume { [CmdletBinding()] param($DriveLetter)
  if ($DriveLetter) { $global:VOLS | Where-Object { "$($_.DriveLetter)" -eq "$DriveLetter" } } else { $global:VOLS } }
function Set-Volume { [CmdletBinding()] param($DriveLetter, $NewFileSystemLabel)
  ($global:VOLS | Where-Object { "$($_.DriveLetter)" -eq "$DriveLetter" }).FileSystemLabel = $NewFileSystemLabel }
function wbadmin.exe {
  $global:WBARGS = $args -join ' '
  'Running backup of volume C:'
  Write-Error 'wbadmin stderr line'      # emulates native stderr under 2>&1
  $global:LASTEXITCODE = [int]$env:WBRC
}
function Status { Get-Content "$cfgDir/last-status.json" -Raw | ConvertFrom-Json }
function Run { param([hashtable]$p = @{}) $global:LASTEXITCODE = 99; & "$src/Backup-DailyImage.ps1" @p; $global:LASTEXITCODE }
function Reset { Remove-Item $pd -Recurse -Force -ErrorAction SilentlyContinue; $global:WBARGS = $null; $env:WBRC = 0 }

# 1 no target configured
Reset; $global:VOLS = @(V 'C' 'OS')
$rc = Run; Check 'no config -> exit 1' ($rc -eq 1) $rc
Check 'no config -> status failed' ((Status).state -eq 'failed') (Status | ConvertTo-Json -Compress)

# 2 target set, disk absent -> skipped
$w = & "$src/Set-BackupTarget.ps1" -TargetLabel 'Elements' 3>&1
Check 'set label without disk warns' (($w | Out-String) -match 'No connected volume') ($w | Out-String)
$rc = Run; Check 'disk absent -> exit 2' ($rc -eq 2) $rc
Check 'disk absent -> skipped' ((Status).state -eq 'skipped') ''

# 3 disk present, wbadmin writes stderr but rc 0 -> ok
$global:VOLS = @((V 'C' 'OS'), (V 'E' 'Elements'))
$rc = Run; Check 'backup ok despite stderr -> exit 0' ($rc -eq 0) "$rc / $(Get-Content $cfgDir/backup.log -Tail 3)"
Check 'status ok + free' ((Status).state -eq 'ok' -and (Status).targetFreeGB -eq 500) (Status | ConvertTo-Json -Compress)
Check 'wbadmin args' ($WBARGS -eq 'start backup -backupTarget:E: -include:C: -allCritical -quiet') $WBARGS

# 4 wbadmin fails
$env:WBRC = 5; $rc = Run; Check 'wbadmin rc 5 -> exit 1' ($rc -eq 1) $rc
Check 'failed detail' ((Status).detail -match 'exit code 5') (Status).detail; $env:WBRC = 0

# 5 duplicate label
$global:VOLS = @((V 'C' 'OS'), (V 'E' 'Elements'), (V 'F' 'Elements'))
$rc = Run; Check 'duplicate label -> exit 1' ($rc -eq 1) $rc
Check 'duplicate label message' ((Status).detail -match 'E:, F:') (Status).detail
$err = $null; try { & "$src/Set-BackupTarget.ps1" -TargetLabel 'Elements' | Out-Null } catch { $err = $_.Exception.Message }
Check 'Set-BackupTarget rejects duplicate' ($err -match 'must be unique') $err

# 6 relabel via -DriveLetter, include D: kept by -Include only call
$global:VOLS = @((V 'C' 'OS'), (V 'D' 'Data'), (V 'G' ''))
& "$src/Set-BackupTarget.ps1" -TargetLabel 'Capsule' -DriveLetter g -Include 'C:','d:' | Out-Null
Check 'relabelled G' (($VOLS | Where-Object DriveLetter -eq 'G').FileSystemLabel -eq 'Capsule') ''
$rc = Run; Check 'include C:,D: -> exit 0' ($rc -eq 0) $rc
Check 'include args' ($WBARGS -match '-backupTarget:G: -include:C:,D:') $WBARGS
& "$src/Set-BackupTarget.ps1" -Include 'C:' | Out-Null
$c = Get-Content "$cfgDir/config.json" -Raw | ConvertFrom-Json
Check 'Keep mode keeps label' ($c.targetLabel -eq 'Capsule' -and @($c.include).Count -eq 1) ($c | ConvertTo-Json -Compress)

# 7 FAT32 / target-in-include rejected
$global:VOLS = @((V 'C' 'OS'), (V 'H' 'Stick' 'FAT32'))
$err = $null; try { & "$src/Set-BackupTarget.ps1" -TargetLabel 'X' -DriveLetter H | Out-Null } catch { $err = $_.Exception.Message }
Check 'FAT32 rejected' ($err -match 'needs NTFS') $err
$global:VOLS = @((V 'C' 'OS'), (V 'D' 'Data'))
$err = $null; try { & "$src/Set-BackupTarget.ps1" -TargetLabel 'Data' -DriveLetter D -Include 'C:','D:' | Out-Null } catch { $err = $_.Exception.Message }
Check 'target in include rejected' ($err -match 'backup set') $err

# 8 share
$w = & "$src/Set-BackupTarget.ps1" -TargetShare '\\nas\backup\pcs' 3>&1
Check 'share warns latest only' (($w | Out-String) -match 'ONLY the latest') ''
$rc = Run; Check 'share -> exit 0' ($rc -eq 0) $rc
Check 'share args' ($WBARGS -match '-backupTarget:\\\\nas\\backup\\pcs ') $WBARGS
Check 'share status' ((Status).targetType -eq 'share') ''

# 9 tampered config is validated
'{"targetLabel":"a\"b","include":["C:"]}' | Set-Content "$cfgDir/config.json"
$rc = Run; Check 'bad label in config -> exit 1' ($rc -eq 1 -and (Status).detail -match 'invalid targetLabel') (Status).detail
'{"targetLabel":"Elements","include":["C: -quiet"]}' | Set-Content "$cfgDir/config.json"
$rc = Run; Check 'bad include in config -> exit 1' ($rc -eq 1 -and (Status).detail -match 'invalid include') (Status).detail

# 10 parameter validation
foreach ($case in @(
  @{ n = 'label with quote'; p = @{ TargetLabel = 'x"y' } },
  @{ n = 'share not UNC';    p = @{ TargetShare = 'C:\x' } },
  @{ n = 'brand traversal';  p = @{ TargetLabel = 'ok'; Brand = '..\Windows' } },
  @{ n = 'include junk';     p = @{ TargetLabel = 'ok'; Include = 'C: /x' } })) {
  $err = $null; try { $pp = $case.p; & "$src/Set-BackupTarget.ps1" @pp | Out-Null } catch { $err = $_.Exception.Message }
  Check "rejects $($case.n)" ($err -match 'validat|pattern') $err
}

# 11 installer: exactly how the task argument line looks
$p = 'C:\ProgramData\WinCapsule\Backup\Backup-DailyImage.ps1'; $Brand = 'WinCapsule'
$line = (Get-Content "$src/Install-DailyImageBackup.ps1" | Where-Object { $_ -match '^\$taskArgs' }) -replace '^\$taskArgs = ', ''
$taskArgs = Invoke-Expression $line
Check 'task args double-quoted' ($taskArgs -eq '-NoProfile -ExecutionPolicy Bypass -File "C:\ProgramData\WinCapsule\Backup\Backup-DailyImage.ps1" -Brand "WinCapsule"') $taskArgs

"---- $fails failed"
exit $fails

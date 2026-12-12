# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-12

### Added
- `Backup-DailyImage.ps1`: daily `wbadmin` system image. The target is a disk found by volume
  label or a network share. Includes log rotation, `last-status.json`, and exit codes
  0 ok / 1 failed / 2 disk absent.
- `Set-BackupTarget.ps1`: chooses the target (label, optional relabel of a volume, or share)
  and the volumes to include. Writes `config.json`.
- `Status-UI.ps1`: WPF status window with a disk/share picker, auto-refresh and
  "Run backup now". Asks for elevation itself.
- `Install-DailyImageBackup.ps1`: idempotent installer covering the folder ACL, `config.json`
  and the daily SYSTEM task. A re-run keeps the existing target.
- `Test-DailyImageBackup.ps1`: read-only text health report.
- `tests/Invoke-Tests.ps1`: behaviour tests with mocked `Get-Volume` and `wbadmin`.

### Safety
- A backup fails with a clear error when the target label is on more than one volume.
- The target disk must be NTFS and must not be in the backup set.
- Values read from `config.json` are validated before they reach `wbadmin`.
- Under Windows PowerShell 5.1, a stderr line from `wbadmin` no longer aborts the run;
  the exit code decides the result.

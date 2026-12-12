# Contributing

Thanks for taking the time! WinCapsule is deliberately small: the whole backup is one readable
PowerShell script. Please keep it that way, with no dependencies, no installers beyond Task
Scheduler, and nothing that phones home.

## Ground rules

- **No third-party tools.** Use only what ships with Windows: `wbadmin`, Task Scheduler,
  PowerShell and WPF. A feature that needs a dependency is probably out of scope, so open an
  issue first.
- **No telemetry.** `last-status.json` stays local unless the user opts in to sending it.
- **Never format or erase a disk.** Relabelling a volume is the most WinCapsule may change.
- **Idempotent installer.** Re-running `Install-DailyImageBackup.ps1` must always be safe and
  must keep the existing target.
- **Validate everything that reaches `wbadmin`**, including values read from `config.json`.

## Testing your change

1. Run the automated tests. They mock `Get-Volume`, `Set-Volume` and `wbadmin`, so no disk
   is touched. Use PowerShell 7 on Linux/macOS, or an elevated PowerShell on Windows:
   ```powershell
   pwsh -NoProfile -File tests/Invoke-Tests.ps1   # exit code = number of failures
   ```
   Add a test for every behaviour you change.
2. On a real Windows machine with a spare NTFS USB disk:
   - Run `Install-DailyImageBackup.ps1` twice. The second run must succeed and keep the target.
   - Unplug the disk and start the task. Expect exit code `2`, state `skipped`, no hang and no prompt.
   - Plug the disk in and run a full backup. Expect state `ok`, a valid `last-status.json` and a
     restorable `WindowsImageBackup` folder.
   - If you touched `Status-UI.ps1`, check every state (`ok`, `running`, `failed`,
     `skipped`, missing status file) and pick a disk with the picker, including an unlabelled one.

## PowerShell compatibility

Target **Windows PowerShell 5.1**, which ships with Windows 10/11. Avoid PowerShell 7-only
syntax (`??`, ternary, `ForEach-Object -Parallel`). Keep the scripts **ASCII-only**: 5.1 reads
BOM-less files in the ANSI code page.

## Pull requests

Make one focused change per PR and add a short note on how you tested it (which steps above,
on which Windows version). Screenshots are welcome for UI changes.

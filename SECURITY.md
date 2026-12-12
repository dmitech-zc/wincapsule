# Security Policy

## Scope

WinCapsule runs as `SYSTEM` from Task Scheduler and keeps its files in
`C:\ProgramData\<Brand>`. It has no network listener, stores no credentials and contains
no third-party code.

Relevant issues include injection through `config.json` or the `-Brand`, `-TargetLabel`,
`-TargetShare` and `-Include` parameters, permission problems on the ProgramData folder, and
unsafe handling of the log and status files. Please report these privately.

## Reporting

Open a **private security advisory** on GitHub
(*Security → Advisories → Report a vulnerability*). Please do not open a public issue for
security reports.

Include the affected script and line, the reproduction steps and the impact you see. You will
get an acknowledgement within a few days.

## How it is hardened

- The installer resets the ACL of `C:\ProgramData\<Brand>`. SYSTEM and Administrators get full
  control, and Users get read access only. Anyone who could write `Backup-DailyImage.ps1` or
  `config.json` would get SYSTEM execution or control over what `wbadmin` backs up, so keep
  these permissions.
- Every parameter has a strict pattern (label, UNC path, drive letters, brand). The backup
  script re-checks the same rules for values that come from `config.json`.
- `wbadmin` is called with an argument array, never through a command string.
- No passwords are stored. A network share is accessed as the computer account.

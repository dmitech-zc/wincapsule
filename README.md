<a id="readme-top"></a>

<!-- PROJECT SHIELDS -->
[![Contributors][contributors-shield]][contributors-url]
[![Forks][forks-shield]][forks-url]
[![Stargazers][stars-shield]][stars-url]
[![Issues][issues-shield]][issues-url]
[![MIT License][license-shield]][license-url]

<!-- PROJECT LOGO -->
<br />
<div align="center">
  <a href="https://github.com/dmitech-zc/wincapsule">
    <img src="images/logo.svg" alt="Logo" width="80" height="80">
  </a>

<h3 align="center">WinCapsule</h3>

  <p align="center">
    A Time Machine–style daily system image for Windows.
    <br />
    Plug in a USB disk, pick it once, and get a full bare-metal image every day. It runs on
    <code>wbadmin</code>, Task Scheduler and PowerShell only, with no agents or services and nothing to buy.
    <br />
    <a href="#usage"><strong>Explore the usage »</strong></a>
    <br />
    <br />
    <a href="https://github.com/dmitech-zc/wincapsule/issues/new?labels=bug&template=bug-report---.md">Report Bug</a>
    &middot;
    <a href="https://github.com/dmitech-zc/wincapsule/issues/new?labels=enhancement&template=feature-request---.md">Request Feature</a>
  </p>
</div>

<!-- TABLE OF CONTENTS -->
<details>
  <summary>Table of Contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About The Project</a>
      <ul>
        <li><a href="#built-with">Built With</a></li>
      </ul>
    </li>
    <li>
      <a href="#getting-started">Getting Started</a>
      <ul>
        <li><a href="#prerequisites">Prerequisites</a></li>
        <li><a href="#installation">Installation</a></li>
      </ul>
    </li>
    <li>
      <a href="#usage">Usage</a>
      <ul>
        <li><a href="#choosing-where-to-back-up">Choosing where to back up</a></li>
        <li><a href="#monitoring">Monitoring</a></li>
      </ul>
    </li>
    <li><a href="#restoring-a-machine">Restoring a Machine</a></li>
    <li><a href="#roadmap">Roadmap</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#acknowledgments">Acknowledgments</a></li>
  </ol>
</details>

<!-- ABOUT THE PROJECT -->
## About The Project

`wbadmin start backup` is a single command. The hard part is running it every day on
machines nobody is watching and knowing whether it actually worked. WinCapsule wraps that
command so it can run unattended. You can read the whole thing in five minutes.

- **Pick the disk in a window.** The window lists your USB disks; choose one and press
  *Save target*.
- **The disk is found by its volume label**, not its drive letter, so letters can change
  when other USB devices are plugged in.
- **Duplicate labels are caught.** If two connected disks share the backup label,
  WinCapsule stops with a clear error instead of picking one at random.
- **USB disk or network share.** Use a local disk with automatic history, or a
  `\\server\share` that holds the latest image.
- **Machine-readable result.** Every run writes `last-status.json`
  (`ok | running | failed | skipped`, timestamp, host, target, free space) that any
  monitoring system can read.
- **Exit codes you can trust:** `0` ok, `1` failed, `2` disk not connected (`skipped`).
  A laptop that travels simply skips the run without hanging or prompting.
- **Hardened by default.** The installer makes its ProgramData folder writable only by SYSTEM
  and Administrators (Users get read access), and every value read from `config.json` is
  validated before it reaches `wbadmin`.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Built With

Everything below already ships with Windows. There is nothing to compile and no dependency to install.

* [![PowerShell][PowerShell-shield]][PowerShell-url]
* [![Windows][Windows-shield]][Windows-url]
* [![WPF][WPF-shield]][WPF-url]

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- GETTING STARTED -->
## Getting Started

### Prerequisites

* Windows 10/11 or Windows Server 2016+. On Server, add the backup feature first:
  ```powershell
  Install-WindowsFeature Windows-Server-Backup
  ```
* An external disk formatted as **NTFS**. WinCapsule never formats or erases a disk.
* An **elevated** PowerShell for installation. The scheduled task runs as `SYSTEM`.

### Installation

1. Clone the repo, or download the ZIP:
   ```sh
   git clone https://github.com/dmitech-zc/wincapsule.git
   ```
2. From an elevated PowerShell in that folder, install the task and start a first backup:
   ```powershell
   Set-ExecutionPolicy -Scope Process Bypass -Force
   .\Install-DailyImageBackup.ps1 -TargetLabel 'Elements' -DailyAt '12:30'
   ```
   To back up to a share instead, use `-TargetShare '\\nas\backup'`. To include more volumes,
   add `-Include 'C:','D:'`. Use `-NoStart` to skip the first run.
3. Or skip the target flags and choose the disk in the window:
   ```powershell
   .\Install-DailyImageBackup.ps1 -NoStart
   .\Status-UI.ps1
   ```

You can run the installer again safely. It overwrites the task and keeps your current target
and volumes unless you pass new ones, so running it again is also how you upgrade.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- USAGE EXAMPLES -->
## Usage

| Script | What it does |
|---|---|
| `Status-UI.ps1` | Status window: badge colour, schedule, target, log tail, **disk picker**, *Run backup now*. |
| `Set-BackupTarget.ps1` | Command-line version of the disk picker. Writes `config.json`. |
| `Backup-DailyImage.ps1` | The backup itself; the scheduled task runs it, and you can also run it by hand. |
| `Install-DailyImageBackup.ps1` | Locks the folder down, saves the target and registers the daily task. |
| `Test-DailyImageBackup.ps1` | Read-only text report for SSH or remote sessions. |

### Choosing where to back up

**In the window:** run `.\Status-UI.ps1` (it asks for UAC), open *Where to back up* and pick a
disk. If the disk has no label or a different one, type the label you want. WinCapsule
relabels the volume and leaves its files untouched. Choose the volumes to back up, then press
**Save target**. The window warns you before saving if the disk isn't NTFS, is part of the
backup set, or uses a label another disk already has.

**From the command line:**

```powershell
.\Set-BackupTarget.ps1 -TargetLabel 'Elements'                # a disk that already has this label
.\Set-BackupTarget.ps1 -TargetLabel 'Capsule' -DriveLetter E  # label E: as 'Capsule' and use it
.\Set-BackupTarget.ps1 -TargetShare '\\nas\backup'            # network share
.\Set-BackupTarget.ps1 -Include 'C:','D:'                     # keep the target, change the volumes
```

The scheduled task reads `config.json` on every run, so changing the target doesn't require
reinstalling.

| | USB / local disk | Network share |
|---|---|---|
| History | Many restore points (shadow copies; the oldest go first when the disk fills up) | **Latest image only** |
| Found by | Volume label | UNC path |
| Access | Local | The share must accept writes from the computer account (`DOMAIN\PC$`), because the task runs as SYSTEM |

### Monitoring

```json
{
  "state": "ok",
  "detail": "target E:",
  "at": "2026-12-12T12:47:03",
  "host": "WS-017",
  "targetType": "label",
  "target": "Elements",
  "targetFreeGB": 812,
  "logPath": "C:\\ProgramData\\WinCapsule\\Backup\\backup.log"
}
```

Everything lives in `C:\ProgramData\WinCapsule\Backup` (`config.json`, `last-status.json`,
`backup.log`), and the task is `\WinCapsule\DailyImageBackup`. If you deploy for clients,
pass `-Brand 'Contoso'` to every script to use your own folder and task name.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- RESTORE -->
## Restoring a Machine

Boot from Windows installation media, then choose *Repair your computer* → *Troubleshoot* →
*System Image Recovery* and pick the image on the disk or share. `wbadmin` writes standard
`WindowsImageBackup\<HOST>` folders that the built-in recovery environment can read, so you
don't need anything from this repo to restore.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- ROADMAP -->
## Roadmap

- [x] Disk picker in the status window
- [x] Network share target
- [x] Volumes to include, set at install time
- [x] Fail loudly on duplicate volume labels
- [ ] Retention report (how many restore points the target holds)
- [ ] Optional webhook POST of `last-status.json` after each run
- [ ] SMART health check of the target disk before each run
- [ ] Dark theme for the status window

See the [open issues](https://github.com/dmitech-zc/wincapsule/issues) for the full
list of proposed features and known issues.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- CONTRIBUTING -->
## Contributing

Contributions are what make the open source community such an amazing place to learn, inspire,
and create. Any contributions you make are **greatly appreciated**.

If you have a suggestion that would make this better, please fork the repo and create a pull
request. You can also open an issue with the tag "enhancement".
Don't forget to give the project a star! Thanks again!

1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for the ground rules and the test checklist.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- LICENSE -->
## License

Distributed under the MIT License. See `LICENSE` for more information.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- ACKNOWLEDGMENTS -->
## Acknowledgments

* [Best-README-Template](https://github.com/othneildrew/Best-README-Template), the layout of this README
* [Microsoft Learn: wbadmin start backup](https://learn.microsoft.com/windows-server/administration/windows-commands/wbadmin-start-backup)
* [Shields.io](https://shields.io) and [md-badges](https://github.com/inttter/md-badges)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- MARKDOWN LINKS & IMAGES -->
[contributors-shield]: https://img.shields.io/github/contributors/dmitech-zc/wincapsule.svg?style=for-the-badge
[contributors-url]: https://github.com/dmitech-zc/wincapsule/graphs/contributors
[forks-shield]: https://img.shields.io/github/forks/dmitech-zc/wincapsule.svg?style=for-the-badge
[forks-url]: https://github.com/dmitech-zc/wincapsule/network/members
[stars-shield]: https://img.shields.io/github/stars/dmitech-zc/wincapsule.svg?style=for-the-badge
[stars-url]: https://github.com/dmitech-zc/wincapsule/stargazers
[issues-shield]: https://img.shields.io/github/issues/dmitech-zc/wincapsule.svg?style=for-the-badge
[issues-url]: https://github.com/dmitech-zc/wincapsule/issues
[license-shield]: https://img.shields.io/github/license/dmitech-zc/wincapsule.svg?style=for-the-badge
[license-url]: https://github.com/dmitech-zc/wincapsule/blob/main/LICENSE
[PowerShell-shield]: https://img.shields.io/badge/PowerShell-5391FE?style=for-the-badge&logo=powershell&logoColor=white
[PowerShell-url]: https://learn.microsoft.com/powershell/
[Windows-shield]: https://img.shields.io/badge/Windows-0078D6?style=for-the-badge&logo=windows&logoColor=white
[Windows-url]: https://www.microsoft.com/windows
[WPF-shield]: https://img.shields.io/badge/WPF-512BD4?style=for-the-badge&logo=dotnet&logoColor=white
[WPF-url]: https://learn.microsoft.com/dotnet/desktop/wpf/

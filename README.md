# FAI_WinOP

[![CI](https://github.com/MrFedai/FAI_WinOP/actions/workflows/ci.yml/badge.svg?branch=dev)](https://github.com/MrFedai/FAI_WinOP/actions/workflows/ci.yml)

Profile-based optimizer for Windows 11. One command after a fresh install applies your settings, apps and desktop layout.
Every change is snapshotted and can be undone.

## Quick start

Open PowerShell **as administrator**.

Menu (★ recommended rows are already marked; nothing runs until you choose **Done**):

```powershell
& ([scriptblock]::Create((irm https://github.com/MrFedai/FAI_WinOP/releases/latest/download/get.ps1)))
```

Preview the recommended set (changes nothing; drop `-DryRun` to apply it):

```powershell
& ([scriptblock]::Create((irm https://github.com/MrFedai/FAI_WinOP/releases/latest/download/get.ps1))) -Profile recommended -DryRun
```

Undo the last run:

```powershell
& ([scriptblock]::Create((irm https://github.com/MrFedai/FAI_WinOP/releases/latest/download/get.ps1))) -Undo
```

## What it does

- **★ recommended** is marked on the first start: black UI, simple taskbar, no bloatware or Edge, privacy, a few common programs
  (with the PixelPerch dock, pre-configured, and AltSnap: Alt + drag moves a window),
  Windows game settings and NVIDIA settings (Control Panel install, Low Latency Ultra, maximum performance).
  The AMD settings stay in the Graphics & gaming tab but are not marked by default.
- Menu tabs: Programs · Interface · Cleanup & privacy · System · Graphics & gaming. Keys and behaviour: [docs/MENU.md](docs/MENU.md).
- Risk colours: green Safe, yellow Caution, red Risk. Marking a row in the menu is the confirmation; only Risk (type `YES`)
  and rows marked *asks every time* are asked again.
- Tweaks that do not fit this PC are grey and cannot be selected.
- `-Undo` reverts the last run; a few things (such as the restore point) are not reverted.
- Profiles are plain JSON; `recommended` is the default, `fedai` is a personal one: [docs/PROFILES.md](docs/PROFILES.md).
- Every tweak: [docs/TWEAKS.md](docs/TWEAKS.md) · app catalog: [docs/APPS.md](docs/APPS.md).

## Safety

- The download is checked against the release's SHA-256 file and run from a folder only administrators can write to.
- SHA-256 catches corruption, not a forged release (signing is planned).
- All questions come first, then everything runs without stopping; `Risk` never runs with `-Unattended`.
- After each change the result is read back; a tweak that did not take effect is shown as `PARTIAL` with the reason.
- If you elevate with a different admin account, it stops (exit code 3); `-AllowOtherUser` overrides.

## Options

`-Profile` · `-DryRun` · `-Undo` · `-Status` · `-List` and more: [all options](docs/MENU.md#command-line-options).

## Development

Target: Windows PowerShell 5.1. Build, lint and test: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
Roadmap: [docs/ROADMAP.md](docs/ROADMAP.md) (Turkish). Inspired by [FR33THY/Ultimate](https://github.com/FR33THYFR33THY/Ultimate)
(ideas studied, no code copied). License: [MIT](LICENSE).

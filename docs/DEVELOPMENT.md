# Development

Target: Windows PowerShell 5.1. Development: local Ubuntu + pwsh 7, Pester 5, PSScriptAnalyzer.

```bash
pwsh -NoProfile -File build/Lint.ps1
pwsh -NoProfile -c 'Invoke-Pester tests/Unit'
pwsh -NoProfile -File build/Bundle.ps1
pwsh -NoProfile -File build/TweaksDoc.ps1
pwsh -NoProfile -File build/ProfileDoc.ps1
```

`TweaksDoc.ps1` regenerates [TWEAKS.md](TWEAKS.md); `ProfileDoc.ps1` regenerates the profile sections of
[PROFILES.md](PROFILES.md). CI checks both with `-Check`.

## Trying a build on Windows

Every push to `dev` runs the Windows jobs in CI (PowerShell 5.1: unit tests, bundle, action integration). To try the same
build on a real Windows PC or VM, download the `install-ps1` artifact of that CI run (GitHub > Actions > CI > the run >
Artifacts, or `gh run download <run-id> -n install-ps1`) and run it in an administrator PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Profile recommended -DryRun
```

`tools/Sync-ToWindows.sh` (copy the repo to `%USERPROFILE%\FAI_WinOP_test`, Windows Sandbox file included) works only on
WSL, not on a plain Linux machine.

Roadmap: [ROADMAP.md](ROADMAP.md) (Turkish).

# Development

Target: Windows PowerShell 5.1. Development: WSL + pwsh 7, Pester 5, PSScriptAnalyzer.

```bash
pwsh -NoProfile -File build/Lint.ps1
pwsh -NoProfile -c 'Invoke-Pester tests/Unit'
pwsh -NoProfile -File build/Bundle.ps1
pwsh -NoProfile -File build/TweaksDoc.ps1
pwsh -NoProfile -File build/ProfileDoc.ps1
```

`TweaksDoc.ps1` regenerates [TWEAKS.md](TWEAKS.md); `ProfileDoc.ps1` regenerates the profile sections of
[PROFILES.md](PROFILES.md). CI checks both with `-Check`.

Roadmap: [ROADMAP.md](ROADMAP.md) (Turkish).

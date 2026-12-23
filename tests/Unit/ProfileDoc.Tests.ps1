#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# build/ProfileDoc.ps1: docs/PROFILES.md'deki "What the <ad> profile does" bölgeleri profil / tweak / katalog verisinden üretilir;
# -Check güncel değilse 1 döner. Betik ayrı süreçte çalışır (kendi bundle'ını üretir).

BeforeAll {
    $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Script = Join-Path $script:Root 'build/ProfileDoc.ps1'
    $script:Doc = Join-Path $script:Root 'docs/PROFILES.md'
    function Invoke-ProfileDoc([string[]] $Arguments) {
        # 5.1: 2>&1 ile gelen stderr satırı ErrorRecord olur; Stop altında testi düşürmesin
        $ErrorActionPreference = 'Continue'
        # O anki kabuk (CI'da pwsh 7 ve powershell.exe 5.1; Windows'ta pwsh kurulu olmayabilir)
        $out = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $script:Script @Arguments 2>&1
        return @{ Exit = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}

Describe 'PROFILES.md profil bölümleri' {
    It '<_> bölge işaretleri var, sırayla ve bir kez' -ForEach @('recommended', 'fedai') {
        $text = Get-Content -LiteralPath $script:Doc -Raw
        ([regex]::Matches($text, [regex]::Escape("<!-- profile:${_}:begin -->"))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape("<!-- profile:${_}:end -->"))).Count | Should -Be 1
        $text.IndexOf("<!-- profile:${_}:begin -->") | Should -BeLessThan $text.IndexOf("<!-- profile:${_}:end -->")
    }

    It 'PROFILES.md güncel (-Check)' {
        $r = Invoke-ProfileDoc @('-Check')
        $r.Exit | Should -Be 0 -Because ('build/ProfileDoc.ps1 çalıştırılmalı: ' + $r.Out)
    }

    It '<Name> profilinden bir tweak çıkınca -Check 1 döner' -ForEach @(
        @{ Name = 'recommended' }
        @{ Name = 'fedai' }
    ) {
        $profilePath = Join-Path $TestDrive "$Name.json"
        $data = Get-Content -LiteralPath (Join-Path $script:Root "profiles/$Name.json") -Raw | ConvertFrom-Json
        $data.tweaks = @($data.tweaks | Where-Object { $_ -ne 'ui.widgets-off' })
        ($data | ConvertTo-Json -Depth 20) | Set-Content -LiteralPath $profilePath -Encoding UTF8
        $r = Invoke-ProfileDoc @('-Check', '-ProfilePath', $profilePath)
        $r.Exit | Should -Be 1
    }

    It 'koşul menüdeki metinle yazılır (needs an NVIDIA GPU), koşul adı görünmez' {
        $text = Get-Content -LiteralPath $script:Doc -Raw
        $text | Should -Match '\(needs an NVIDIA GPU\)'
        $text | Should -Not -Match 'HasNvidia|HasAmdGpu|IsLaptop'
    }

    It 'işaretsiz belge hata verir' {
        $path = Join-Path $TestDrive 'PROFILES.md'
        Set-Content -LiteralPath $path -Value 'no markers' -Encoding UTF8
        $r = Invoke-ProfileDoc @('-Check', '-DocPath', $path)
        $r.Exit | Should -Not -Be 0
    }
}

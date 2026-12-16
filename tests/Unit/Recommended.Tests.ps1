#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# ★ recommended kümesi, risk renkleri (RiskPolicy düzeyi) ve menü sekmeleri gerçek veriyle: kullanıcının 2026-12-12'de
# tek tek onayladığı liste. Bir satır değişirse bilerek değişsin (bu dosya da güncellenir).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')
    $script:Catalog = Import-FaiTweakCatalog -Path (Join-Path $script:FaiRepoRoot 'tweaks')
    $script:AppCatalog = ConvertTo-FaiAppCatalog -Data (ConvertFrom-JsonText (Get-Content -LiteralPath (Join-Path $script:FaiRepoRoot 'apps/catalog.json') -Raw))
    $script:Rec = Import-FaiProfileFile -Path (Join-Path $script:FaiRepoRoot 'profiles/recommended.json')

    $script:StarTweaks = @(
        'ui.widgets-off', 'ui.copilot-off', 'ui.explorer', 'ui.taskbar', 'ui.notepad-settings', 'ui.pixelperch-settings', 'ui.visual-effects',
        'ui.theme-black', 'ui.account-pictures-black', 'ui.lockscreen-black', 'ui.notifications',
        'bloat.persistence', 'bloat.remove', 'bloat.provisioned', 'bloat.edge-remove',
        'privacy.telemetry', 'privacy.search-ads', 'privacy.app-permissions',
        'setup.background-apps-off', 'setup.store-optimize', 'setup.default-browser',
        'system.restore-point', 'sound.startup-sound-off', 'sound.volume',
        'graphics.nvidia-performance', 'graphics.nvidia-control-panel', 'gaming.windows')
    $script:StarApps = @('chrome', 'telegram', 'protonvpn', 'whatsapp', 'vscode', 'steam', 'pixelperch', 'altsnap')
    # Listede ama ★ dışı (bilerek).
    # graphics.amd-settings: 16.12.2026 gerçek makine bulgusu; tek başına denenene dek ★ dışı (katalogda kalır).
    $script:NotStarTweaks = @('graphics.amd-settings', 'setup.updates-staged', 'setup.mmagent-off', 'setup.edition-pro', 'system.timer-resolution', 'power.plan', 'refresh.reboot-to-bios')
    $script:NotStarApps = @('discord', 'spotify', 'claude', 'obs', 'ollama', 'tradingview')

    # Renk = RiskPolicy düzeyi: yeşil Safe, sarı Caution, kırmızı Risk.
    $script:Caution = @('setup.mmagent-off', 'system.timer-resolution', 'power.plan', 'ui.notifications', 'bloat.edge-remove',
        'bloat.provisioned', 'setup.store-optimize', 'setup.updates-staged', 'refresh.reboot-to-bios',
        'graphics.amd-settings', 'graphics.nvidia-performance')
    $script:Risk = @('setup.edition-pro')
}

Describe '★ recommended (profiles/recommended.json)' {
    It '★ tweak listesi tam onaylanan liste (fazla / eksik yok)' {
        $ids = @($script:Rec.Tweaks | ForEach-Object { [string]$_['Id'] })
        @($ids | Sort-Object) | Should -Be @($script:StarTweaks | Sort-Object)
        $ids.Count | Should -Be 27
    }

    It 'graphics.amd-settings ★ dışı ama katalogda (menüde seçilebilir)' {
        $ids = @($script:Rec.Tweaks | ForEach-Object { [string]$_['Id'] })
        $ids | Should -Not -Contain 'graphics.amd-settings'
        $script:Catalog.ContainsKey('graphics.amd-settings') | Should -BeTrue
    }

    It '★ program listesi tam onaylanan liste; keepAutostart yok (whatsapp dahil)' {
        $ids = @($script:Rec.Apps | ForEach-Object { [string]$_['Id'] })
        @($ids | Sort-Object) | Should -Be @($script:StarApps | Sort-Object)
        foreach ($a in $script:Rec.Apps) { [bool]$a['KeepAutostart'] | Should -BeFalse -Because $a['Id'] }
    }

    It 'katalogdaki her tweak ve program ya ★ ya da bilerek ★ dışı' {
        @($script:Catalog.Keys | Sort-Object) | Should -Be @(@($script:StarTweaks + $script:NotStarTweaks) | Sort-Object)
        @($script:AppCatalog.Keys | Sort-Object) | Should -Be @(@($script:StarApps + $script:NotStarApps) | Sort-Object)
    }

    It 'ses düzeyi 15; autoConfirm yok (-Profile ile sarı satırlar koşu başında sorulur); kişisel layout yok' {
        $vol = @($script:Rec.Tweaks | Where-Object { $_['Id'] -eq 'sound.volume' })[0]
        $vol['Params']['level'] | Should -Be 15
        @($script:Rec.AutoConfirm).Count | Should -Be 0
        $script:Rec.Layout.Count | Should -Be 0
    }

    It 'gömülü profil olarak yüklenir; fedai kişisel profil olarak kalır (layout dahil)' {
        $names = Get-FaiEmbeddedProfileName
        $names | Should -Contain 'recommended'
        $names | Should -Contain 'fedai'
        (Import-FaiEmbeddedProfile -Name 'recommended').Name | Should -Be 'recommended'
        $fedai = Import-FaiEmbeddedProfile -Name 'fedai'
        $fedai.Name | Should -Be 'fedai'
        $fedai.Layout.Contains('taskbar') | Should -BeTrue
        @($fedai.Apps | Where-Object { $_['Id'] -eq 'whatsapp' })[0]['KeepAutostart'] | Should -BeTrue
    }

    It 'tarayıcı katalogdan: chrome "browser": true' {
        @($script:AppCatalog.Keys | Where-Object { $script:AppCatalog[$_].Contains('browser') -and $script:AppCatalog[$_]['browser'] }) | Should -Be @('chrome')
    }
}

Describe 'Risk düzeyleri (renk)' {
    It 'her tweak onaylanan düzeyde: sarı ve kırmızı listeler tam, gerisi Safe' {
        foreach ($id in $script:Catalog.Keys) {
            $want = 'Safe'
            if ($script:Caution -contains $id) { $want = 'Caution' }
            if ($script:Risk -contains $id) { $want = 'Risk' }
            $script:Catalog[$id].Risk | Should -Be $want -Because $id
        }
        foreach ($id in @($script:Caution + $script:Risk)) { $script:Catalog.ContainsKey($id) | Should -BeTrue -Because $id }
    }

    It 'graphics.p0-state katalogda, profillerde ve tweak belgesinde yok' {
        $script:Catalog.ContainsKey('graphics.p0-state') | Should -BeFalse
        foreach ($f in @('profiles/recommended.json', 'profiles/fedai.json', 'docs/TWEAKS.md', 'docs/MENU.md', 'docs/PROFILES.md', 'README.md')) {
            (Get-Content -LiteralPath (Join-Path $script:FaiRepoRoot $f) -Raw) | Should -Not -Match 'p0-state' -Because $f
        }
    }
}

Describe 'Menü sekmeleri (gerçek katalog)' {
    It 'ana ekranda 5 sekme sırayla: Programs · Interface · Cleanup & privacy · System · Graphics & gaming (Tools sekmesi yok)' {
        $cats = Get-FaiMenuCategory -Catalog $script:Catalog
        @($cats | ForEach-Object { $_.Label }) | Should -Be @('Interface', 'Cleanup & privacy', 'System', 'Graphics & gaming', 'Tools')
        $byName = @{}
        foreach ($c in $cats) { $byName[$c.Name] = @($c.Tweaks | ForEach-Object { $_.Category } | Select-Object -Unique) }
        $byName['ui'] | Should -Be @('ui')
        $byName['cleanup'] | Should -Be @('bloat', 'privacy')
        $byName['system'] | Should -Be @('setup', 'system', 'power', 'sound')
        $byName['graphics'] | Should -Be @('graphics', 'gaming')
        $byName['tools'] | Should -Be @('refresh')

        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive 'tabs')
        $ctx.Prompt.EnqueueKeys(@('Escape'))   # ana ekranda Esc yok sayılır; kuyruk bitince (girdi sonu) menü kapanır
        Invoke-FaiMenu -Context $ctx -Catalog $script:Catalog -AppCatalog $script:AppCatalog -StatePath '' 6>$null | Should -Be 0
        $f = $ctx.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: ★ recommended)'
        $f[1] | Should -Match '^> \[x\] ★ recommended \(\d+\)$'
        @($f[2..6] | ForEach-Object { ($_.Substring(2) -replace ' \d+/\d+ ›$', '') }) | Should -Be @('Programs', 'Interface', 'Cleanup & privacy', 'System', 'Graphics & gaming')
        $f[2] | Should -Be '  Programs 8/14 ›'
        $f[7] | Should -Be '  Other actions ›'
    }
}

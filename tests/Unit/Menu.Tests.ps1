#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# 7.8 tuşlu iki düzeyli menü (ListPicker), 7.9 son seçimin kaydı, ★ recommended kutusu, 6 sekme ve Edge koruması.
# Tuşlar FakePromptProvider kuyruğundan gelir (EnqueueKeys menüyü etkileşimli yapar); numaralı yol Cli.Tests.ps1
# 'Menü' bölümünde. Gerçek katalog / profil verisi (★ listesi, risk atamaları) Recommended.Tests.ps1'de.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')

    $script:Key = 'HKCU:\Software\FAI_WinOP_Test\Menu'
    $script:State = 'C:\Users\test\AppData\Local\FAI_WinOP\menu-selection.json'
    $script:Seq = 0

    function New-Ctx {
        param([string[]] $Keys = @(), [string[]] $Answers = @())
        $script:Seq++
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive ("menu{0}" -f $script:Seq)) -Answers $Answers
        $ctx.Prompt.EnqueueKeys($Keys)
        return $ctx
    }

    function New-T {
        param([string] $Id, [string] $Category = 'ui', [string] $Name = 'V', [object[]] $Conditions = @())
        $d = @{
            Id = $Id; Title = "Title $Id"; Description = 'test'; Category = $Category; Risk = 'Safe'
            Actions = @(@{ Type = 'Registry'; Path = $script:Key; Name = $Name; Value = 1; Kind = 'DWord' })
        }
        if ($Conditions.Count -gt 0) { $d['Conditions'] = $Conditions }
        return [Tweak]::FromHashtable($d, 'test')
    }

    function New-TestCatalog {
        $c = @{}
        foreach ($t in @(
                (New-T -Id 'ui.alpha' -Name 'Alpha'),
                (New-T -Id 'ui.beta' -Name 'Beta'),
                (New-T -Id 'privacy.gamma' -Category 'privacy' -Name 'Gamma'),
                (New-T -Id 'graphics.nv' -Category 'graphics' -Name 'Nv' -Conditions @('HasNvidia'))
            )) { $c[$t.Id] = $t }
        return $c
    }

    function New-TestAppCatalog {
        $json = '{ "apps": [ { "id": "spotify", "name": "Spotify", "source": "winget", "packageId": "Spotify.Spotify" },' +
        ' { "id": "steam", "name": "Steam", "source": "winget", "packageId": "Valve.Steam" } ] }'
        return (ConvertTo-FaiAppCatalog -Data (ConvertFrom-JsonText $json))
    }

    # ★ recommended: alpha + (koşulu tutmayan) graphics.nv + steam → seçilebilir ★ 2.
    function New-BaseProfile {
        return [Profile]::FromHashtable(@{ name = 'base'; tweaks = @('ui.alpha', 'graphics.nv'); apps = @('steam') }, 'test')
    }

    # Edge koruması: bloat.edge-remove (taklit) + chrome ("browser": true).
    function New-EdgeCatalog {
        $c = @{}
        foreach ($t in @((New-T -Id 'ui.alpha' -Name 'Alpha'), (New-T -Id 'bloat.edge-remove' -Category 'bloat' -Name 'Edge'))) { $c[$t.Id] = $t }
        return $c
    }

    function New-EdgeAppCatalog {
        $json = '{ "apps": [ { "id": "chrome", "name": "Google Chrome", "source": "winget", "packageId": "Google.Chrome", "browser": true },' +
        ' { "id": "spotify", "name": "Spotify", "source": "winget", "packageId": "Spotify.Spotify" } ] }'
        return (ConvertTo-FaiAppCatalog -Data (ConvertFrom-JsonText $json))
    }

    function Invoke-EdgeMenu([object] $Ctx, [string[]] $Tweaks, [string[]] $Apps = @()) {
        $rec = [Profile]::FromHashtable(@{ name = 'recommended'; tweaks = @($Tweaks); apps = @($Apps) }, 'test')
        return (Invoke-FaiMenu -Context $Ctx -Catalog (New-EdgeCatalog) -AppCatalog (New-EdgeAppCatalog) -Recommended $rec -StatePath $script:State 6>$null)
    }

    function Get-Confirm([object] $Ctx) { return , @($Ctx.Prompt.Asked | Where-Object { $_.Kind -eq 'Confirm' }) }

    function Invoke-Menu([object] $Ctx, [string] $StatePath = $script:State) {
        return (Invoke-FaiMenu -Context $Ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -Recommended (New-BaseProfile) -StatePath $StatePath 6>$null)
    }

    function Get-SavedData([object] $Ctx) {
        return (ConvertFrom-JsonText ([System.Text.Encoding]::UTF8.GetString($Ctx.Files.ReadBytes($script:State))))
    }

    # Tam akış (imleç ★ satırında başlar): Programs'ta spotify, Interface'te beta işaretlenir; Cleanup & privacy'de
    # işaretlenip Esc ile geri alınır; Graphics & gaming'de gri satır Space ile işaretlenemez; Done → Apply. ★ satırlar üstte.
    $script:FlowKeys = @(
        'Down', 'Enter', 'Down', 'Space', 'Enter',  # Programs: ★ Steam üstte, spotify
        'Down', 'Enter', 'Down', 'Space', 'Enter',  # Interface: ★ alpha üstte, beta
        'Down', 'Enter', 'Space', 'Escape',         # Cleanup & privacy: gamma işaretlenir, Esc geri alır
        'Down', 'Enter', 'Space', 'Enter',          # Graphics: gri satır
        'End', 'Enter', 'Down', 'Enter'             # Done → Apply
    )
}

Describe 'Tuşlu menü (7.8)' {
    It 'ana ekran: ★ satırı, Programs, sekme sayaçları x/y, Other actions, en altta Done; varsayılanlar ★' {
        $ctx = New-Ctx -Keys @('Escape')
        Invoke-Menu $ctx | Should -Be 0
        $f = $ctx.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: ★ recommended)'
        $f[1] | Should -Be '> [x] ★ recommended (2)'
        $f[2] | Should -Be '  Programs 1/2 ›'
        $f[3] | Should -Be '  Interface 1/2 ›'
        $f[4] | Should -Be '  Cleanup & privacy 0/1 ›'
        $f[5] | Should -Be '  Graphics & gaming 0/0 ›'
        $f[6] | Should -Be '  Other actions ›'
        $f[7] | Should -Be '  Done  — 2 selected'
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
    }

    It "profil verilmezse ★ gömülü 'recommended' profilinden; fedai 'Other actions'ta kalır" {
        $ctx = New-Ctx -Keys @('End', 'Up', 'Enter', 'Escape', 'Escape')
        Invoke-FaiMenu -Context $ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -StatePath '' 6>$null | Should -Be 0
        $ctx.Prompt.Frames[0][0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: ★ recommended)'
        $ctx.Prompt.Frames[0][1] | Should -BeLike '> `[*`] ★ recommended (*)'
        $other = $ctx.Prompt.Frames[3]
        $other[0] | Should -Be 'Other actions'
        $other[1] | Should -Be '> Reset the marks to ★ recommended'
        $other[2] | Should -Be "  Reset the marks to profile 'fedai'"
        @($other | Where-Object { $_ -like "*profile 'recommended'*" }).Count | Should -Be 0
        @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
    }

    It "Programs bölümü 'Which programs?' sorar; ★ satır üstte, varsayılan işaretli" {
        $ctx = New-Ctx -Keys @('Down', 'Enter', 'Escape', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $f = $ctx.Prompt.Frames[2]
        $f[0] | Should -Be 'Which programs?  · 1 selected'
        $f[1] | Should -Be '> [x] ★ Steam  — winget'
        $f[2] | Should -Be '  [ ] Spotify  — winget'
    }

    It 'koşulu tutmayan tweak gri, seçilemez, Note''ta neden; ★ sayımına girmez; NVIDIA varsa seçilebilir' {
        $ctx = New-Ctx -Keys @('End', 'Up', 'Up', 'Enter', 'Space', 'Enter', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $screen = $ctx.Prompt.Frames[4]
        $screen[1] | Should -Be '  [-] ★ Title graphics.nv  — needs an NVIDIA GPU'
        $line = @($ctx.Prompt.ScreenLog | Where-Object { $_.Op -eq 'Write' -and $_.Text -like '*graphics.nv*' })[0]
        $line['Color'] | Should -Be 'DarkGray'
        # Space işaretlemedi: sayaç hâlâ 0/0, ★ hâlâ hepsi (2).
        $ctx.Prompt.Frames[6][5] | Should -Be '> Graphics & gaming 0/0 ›'
        $ctx.Prompt.Frames[6][1] | Should -Be '  [x] ★ recommended (2)'

        $ctx2 = New-Ctx -Keys @('Escape')
        $ctx2.SystemInfo.Nvidia = $true
        Invoke-Menu $ctx2 | Should -Be 0
        $ctx2.Prompt.Frames[0][1] | Should -Be '> [x] ★ recommended (3)'
        $ctx2.Prompt.Frames[0][5] | Should -Be '  Graphics & gaming 1/1 ›'
    }

    It 'ana ekran → bölüm → işaretle → Done: Esc bölümdeki değişikliği geri alır, Done seçilenleri uygular' {
        $ctx = New-Ctx -Keys $script:FlowKeys
        Invoke-Menu $ctx | Should -Be 0
        # Done'a gelindiğinde ana ekran sayaçları.
        $f = $ctx.Prompt.Frames[$ctx.Prompt.Frames.Count - 3]
        $f[1] | Should -Be '  [x] ★ recommended (2)'
        $f[2] | Should -Be '  Programs 2/2 ›'
        $f[3] | Should -Be '  Interface 2/2 ›'
        $f[4] | Should -Be '  Cleanup & privacy 0/1 ›'
        $f[5] | Should -Be '  Graphics & gaming 0/0 ›'
        $f[7] | Should -Be '> Done  — 4 selected'
        $ctx.Registry.GetValue($script:Key, 'Alpha') | Should -Be 1
        $ctx.Registry.GetValue($script:Key, 'Beta') | Should -Be 1
        $ctx.Registry.ValueExists($script:Key, 'Gamma') | Should -BeFalse
        $ctx.Registry.ValueExists($script:Key, 'Nv') | Should -BeFalse
        $ctx.Packages.IsInstalled('Spotify.Spotify', 'winget') | Should -BeTrue
        $ctx.Packages.IsInstalled('Valve.Steam', 'winget') | Should -BeTrue
        $ctx.Prompt.Keys.Count | Should -Be 0
    }

    It 'Done → Preview yalnız dry-run (yazma yok), sonra Back ana ekrana döner, Esc çıkar' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Enter', 'Escape', 'Escape')
        Invoke-Menu $ctx -StatePath '' | Should -Be 0
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Packages.WriteCount | Should -Be 0
        $ctx.DryRun | Should -BeFalse
        $ctx.Prompt.Keys.Count | Should -Be 0
    }

    It 'hiçbir şey seçili değilse Done çalıştırmaz' {
        # Enter ★ satırında: hepsi işaretli → hepsi kalkar; Done: 'Nothing selected.'
        $ctx = New-Ctx -Keys @('Enter', 'End', 'Enter', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Frames[1][7] | Should -Be '  Done  — 0 selected'
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
    }

    It 'menüden çalışan iş hatalıysa çıkış 1' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        $ctx.Registry.FailOnName = 'Alpha'
        Invoke-Menu $ctx -StatePath '' | Should -Be 1
    }
}

Describe '★ recommended kutusu' {
    It 'üç durum: hepsi [x] → Enter hiçbiri [ ] → tek satır bazısı [~] → Space hepsi [x] → Space hiçbiri; ★ dışına dokunmaz' {
        $ctx = New-Ctx -Keys @(
            'Down', 'Down', 'Enter', 'Down', 'Space', 'Enter', 'Up', 'Up',  # Interface: beta (★ dışı) işaretlenir
            'Enter',                                                      # ★: hepsi → hiçbiri
            'Down', 'Down', 'Enter', 'Up', 'Space', 'Enter', 'Up', 'Up',  # Interface: ★ alpha → bazısı
            'Space', 'Space')                                             # bazısı → hepsi → hiçbiri; kuyruk bitince menü kapanır
        Invoke-Menu $ctx | Should -Be 0
        $main = @($ctx.Prompt.Frames | Where-Object { $_[0] -like 'FAI_WinOP*' })
        $rows = @($main | ForEach-Object { $_[1].Substring(2) })
        $rows[0] | Should -Be '[x] ★ recommended (2)'
        # beta işaretlendikten sonra ★ hâlâ hepsi; Enter → hiçbiri; alpha → bazısı; Space → hepsi; Space → hiçbiri.
        $states = @($rows | Select-Object -Unique)
        $states | Should -Be @('[x] ★ recommended (2)', '[ ] ★ recommended (2)', '[~] ★ recommended (2)')
        $last = $main[$main.Count - 1]
        $last[1] | Should -Be '> [ ] ★ recommended (2)'
        $last[2] | Should -Be '  Programs 0/2 ›'
        $last[3] | Should -Be '  Interface 1/2 ›'
        $last[7] | Should -Be '  Done  — 1 selected'
        $prev = $main[$main.Count - 2]
        $prev[1] | Should -Be '> [x] ★ recommended (2)'
        $prev[7] | Should -Be '  Done  — 3 selected'
        $ctx.Prompt.Keys.Count | Should -Be 0
    }

    It 'koşulu tutmayan ★ satır kutuyla işaretlenmez' {
        $ctx = New-Ctx -Keys @('Enter', 'Enter', 'End', 'Up', 'Up', 'Enter', 'Escape', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        # ★ iki kez: hiçbiri → hepsi; Graphics & gaming'de gri ★ satır işaretsiz.
        $ctx.Prompt.Frames[2][1] | Should -Be '> [x] ★ recommended (2)'
        $graphics = @($ctx.Prompt.Frames | Where-Object { $_[0] -like 'Graphics*' })[0]
        $graphics[1] | Should -Be '  [-] ★ Title graphics.nv  — needs an NVIDIA GPU'
        $ctx.Prompt.Frames[5][5] | Should -Be '> Graphics & gaming 0/0 ›'
    }

    It 'sekme satırında Space bütün sekmeyi işaretler / kaldırır (seçilebilir satırlar)' {
        $ctx = New-Ctx -Keys @('Down', 'Down', 'Space', 'Space', 'Down', 'Space', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Frames[3][3] | Should -Be '> Interface 2/2 ›'
        $ctx.Prompt.Frames[3][1] | Should -Be '  [x] ★ recommended (2)'
        $ctx.Prompt.Frames[4][3] | Should -Be '> Interface 0/2 ›'
        $ctx.Prompt.Frames[4][1] | Should -Be '  [~] ★ recommended (2)'
        $ctx.Prompt.Frames[6][4] | Should -Be '> Cleanup & privacy 1/1 ›'
    }

    It "'Other actions' → 'Reset the marks to ★ recommended' kayıtlı seçimin yerine ★ işaretlerini koyar" {
        $ctx = New-Ctx -Keys @('End', 'Up', 'Enter', 'Enter', 'Escape')
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.beta" ], "apps": [] }')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Frames[0][0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: your last selection)'
        # 'Other actions' sonuç satırını bırakır; ana ekran altında.
        $last = $ctx.Prompt.Frames[$ctx.Prompt.Frames.Count - 1]
        $last | Should -Contain 'FAI_WinOP — choose what to apply (defaults: ★ recommended)'
        $last | Should -Contain '  [x] ★ recommended (2)'
        $last | Should -Contain '  Programs 1/2 ›'
        $last | Should -Contain '  Interface 1/2 ›'
    }
}

Describe 'Menüde işaretlemek onaydır' {
    BeforeAll {
        function New-RiskCatalog {
            $c = @{}
            foreach ($d in @(
                    @{ Id = 'ui.caut'; Risk = 'Caution'; Name = 'Caut' },
                    @{ Id = 'ui.risk'; Risk = 'Risk'; Name = 'Danger' },
                    @{ Id = 'ui.every'; Risk = 'Caution'; Name = 'Every'; AlwaysConfirm = $true }
                )) {
                $h = @{
                    Id = $d.Id; Title = "Title $($d.Id)"; Description = 'test'; Category = 'ui'; Risk = $d.Risk; Confirm = 'sure?'
                    Actions = @(@{ Type = 'Registry'; Path = $script:Key; Name = $d.Name; Value = 1; Kind = 'DWord' })
                }
                if ($d.AlwaysConfirm) { $h['AlwaysConfirm'] = $true }
                $c[$d.Id] = [Tweak]::FromHashtable($h, 'test')
            }
            return $c
        }

        function Invoke-RiskMenu([object] $Ctx, [string[]] $Tweaks) {
            $rec = [Profile]::FromHashtable(@{ name = 'recommended'; tweaks = @($Tweaks) }, 'test')
            return (Invoke-FaiMenu -Context $Ctx -Catalog (New-RiskCatalog) -Recommended $rec -StatePath $script:State 6>$null)
        }
    }

    It 'işaretli Caution AutoConfirm''e girer, işaretsiz girmez' {
        $ctx = New-Ctx
        $sections = New-FaiMenuSection -Context $ctx -Catalog (New-RiskCatalog) -AppCatalog @{} -Star (Get-FaiMenuProfileId)
        Set-FaiMenuMark -Sections $sections -FaiProfile ([Profile]::FromHashtable(@{ name = 'x'; tweaks = @('ui.caut') }, 'test'))
        $p = New-FaiMenuRunProfile -Sections $sections
        @($p.AutoConfirm) | Should -Be @('ui.caut')
    }

    It 'Apply: Caution sorulmaz, soru açıklaması basılmaz, kayda autoConfirm sızmaz' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        Invoke-RiskMenu $ctx -Tweaks @('ui.caut') | Should -Be 0
        $ctx.Prompt.Asked.Count | Should -Be 0
        @($ctx.Prompt.Screen | Where-Object { $_['Text'] -match 'Questions first' }).Count | Should -Be 0
        $ctx.Registry.GetValue($script:Key, 'Caut') | Should -Be 1
        @((Get-SavedData $ctx)['autoConfirm']).Count | Should -Be 0
    }

    It 'Risk ve AlwaysConfirm menüden de sorulur' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter') -Answers @('YES', 'YES')
        Invoke-RiskMenu $ctx -Tweaks @('ui.caut', 'ui.risk', 'ui.every') | Should -Be 0
        $asked = @($ctx.Prompt.Asked | ForEach-Object { $_['Message'] })
        $asked.Count | Should -Be 2
        ($asked -join "`n") | Should -Match 'Title ui\.risk'
        ($asked -join "`n") | Should -Match 'Title ui\.every'
        ($asked -join "`n") | Should -Not -Match 'Title ui\.caut'
    }
}

Describe 'Edge koruması' {
    It 'tarayıcı işaretliyse uyarı yok, uygulanır' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        Invoke-EdgeMenu $ctx -Tweaks @('bloat.edge-remove') -Apps @('chrome') | Should -Be 0
        (Get-Confirm $ctx).Count | Should -Be 0
        $ctx.Registry.GetValue($script:Key, 'Edge') | Should -Be 1
    }

    It 'tarayıcı kuruluysa (IPackageProvider) uyarı yok' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        $ctx.Packages.Seed('Google.Chrome', 'winget')
        Invoke-EdgeMenu $ctx -Tweaks @('bloat.edge-remove') | Should -Be 0
        (Get-Confirm $ctx).Count | Should -Be 0
        $ctx.Registry.GetValue($script:Key, 'Edge') | Should -Be 1
    }

    It 'ikisi de yoksa uyarı + onay; varsayılan hayır: uygulanmaz, kaydedilmez, ana ekrana döner' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Escape') -Answers @('')
        Invoke-EdgeMenu $ctx -Tweaks @('bloat.edge-remove') | Should -Be 0
        $c = Get-Confirm $ctx
        $c.Count | Should -Be 1
        $c[0].Message | Should -Be 'Edge will be removed, but no other browser is marked or installed (mark Google Chrome in Programs). Remove Edge anyway?'
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
        $ctx.Prompt.Frames[$ctx.Prompt.Frames.Count - 1][0] | Should -BeLike 'FAI_WinOP*'
    }

    It 'onaylanırsa uygulanır' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter') -Answers @('Y')
        Invoke-EdgeMenu $ctx -Tweaks @('bloat.edge-remove') | Should -Be 0
        (Get-Confirm $ctx).Count | Should -Be 1
        $ctx.Registry.GetValue($script:Key, 'Edge') | Should -Be 1
    }

    It 'bloat.edge-remove işaretli değilse sorulmaz' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        Invoke-EdgeMenu $ctx -Tweaks @('ui.alpha') | Should -Be 0
        (Get-Confirm $ctx).Count | Should -Be 0
    }

    It 'numaralı menüde de aynı: onaysız çalıştırılmaz' {
        # 2: tweak seç · 2: Cleanup & privacy · 1: edge · Enter · r: çalıştır → uyarı (hayır) · Enter: geri · 0
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive 'menu-edge-numbered') -Answers @('2', '2', '1', '', 'r', '', '', '0')
        Invoke-FaiMenu -Context $ctx -Catalog (New-EdgeCatalog) -AppCatalog (New-EdgeAppCatalog) 6>$null | Should -Be 0
        (Get-Confirm $ctx).Count | Should -Be 1
        $ctx.Registry.WriteCount | Should -Be 0
    }
}

Describe 'Son seçim hatırlanır (7.9)' {
    It 'Done seçimi kullanıcı klasörüne profil biçiminde yazar (IFileProvider); sonraki açılışta varsayılan oradan' {
        $ctx = New-Ctx -Keys $script:FlowKeys
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Files.WriteLog | Should -Contain ("WriteBytes {0}" -f $script:State)
        $data = Get-SavedData $ctx
        $data['name'] | Should -Be 'menu-selection'
        @($data['tweaks']) | Should -Be @('ui.alpha', 'ui.beta')
        @($data['apps']) | Should -Be @('steam', 'spotify')
        @(Get-FaiProfileError -Data $data).Count | Should -Be 0

        $next = New-Ctx -Keys @('Escape')
        $next.Files.Seed($script:State, $ctx.Files.ReadBytes($script:State))
        Invoke-Menu $next | Should -Be 0
        $f = $next.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: your last selection)'
        $f[2] | Should -Be '  Programs 2/2 ›'
        $f[3] | Should -Be '  Interface 2/2 ›'
        $f[7] | Should -Be '  Done  — 4 selected'
        @($next.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
    }

    It 'kayıtlı seçim ★ işaretlerinden önce gelir (★ dışı satır, eksik ★ satır)' {
        $ctx = New-Ctx -Keys @('Escape')
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.beta" ], "apps": [] }')
        Invoke-Menu $ctx | Should -Be 0
        $f = $ctx.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: your last selection)'
        $f[1] | Should -Be '> [ ] ★ recommended (2)'
        $f[2] | Should -Be '  Programs 0/2 ›'
        $f[3] | Should -Be '  Interface 1/2 ›'
        $f[7] | Should -Be '  Done  — 1 selected'
    }

    It 'profildeki parametre ve keepAutostart kayıtta korunur' {
        # Done → (kayıt) → çalıştırma sorusunda Esc: hiçbir şey uygulanmaz, kayıt yine yazılır.
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Escape', 'Escape')
        $base = [Profile]::FromHashtable(@{
                name = 'base'; tweaks = @(@{ id = 'ui.alpha'; params = @{ level = 15 } }); apps = @(@{ id = 'steam'; keepAutostart = $true })
            }, 'test')
        Invoke-FaiMenu -Context $ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -Recommended $base -StatePath $script:State 6>$null | Should -Be 0
        $data = Get-SavedData $ctx
        $data['tweaks'][0]['id'] | Should -Be 'ui.alpha'
        $data['tweaks'][0]['params']['level'] | Should -Be 15
        $data['apps'][0]['keepAutostart'] | Should -BeTrue
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'bozuk ya da geçersiz kayıt: uyarı, varsayılanlar ★' -ForEach @(
        @{ Text = '{ broken' }
        @{ Text = '{ "name": "Bad Name", "tweaks": [] }' }
        @{ Text = '[1, 2]' }
    ) {
        $ctx = New-Ctx -Keys @('Escape')
        $ctx.Files.SeedText($script:State, $Text)
        Invoke-Menu $ctx | Should -Be 0
        $warn = @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' })
        $warn.Count | Should -Be 1
        $warn[0].Message | Should -BeLike 'Saved menu selection could not be read, using the profile defaults instead*'
        $f = $ctx.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: ★ recommended)'
        $f[3] | Should -Be '  Interface 1/2 ›'
    }

    It 'kayıt yoksa uyarısız ★; -DryRun ve boş yol hiçbir şey yazmaz' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        $ctx.DryRun = $true
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
        $ctx.Registry.WriteCount | Should -Be 0
        @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0

        $ctx2 = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        Invoke-Menu $ctx2 -StatePath '' | Should -Be 0
        $ctx2.Files.WriteCount | Should -Be 0
        $ctx2.Registry.GetValue($script:Key, 'Alpha') | Should -Be 1
    }

    It 'etkileşimsiz (numaralı) yol kayıtlı seçimi okumaz, yazmaz' {
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive 'menu-numbered') -Answers @('2', '1', '2', '', 'r', 'a', '', '0')
        $ctx.Files.SeedText($script:State, '{ broken')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
        @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
        $ctx.Registry.GetValue($script:Key, 'Beta') | Should -Be 1
    }
}

Describe 'Ana ekranda Esc, Other actions araçları, koşul metni' {
    BeforeAll {
        function New-ToolCatalog {
            $c = New-TestCatalog
            $d = @{
                Id = 'refresh.tool-x'; Title = 'Tool X'; Description = 'a tool'; Category = 'refresh'; Risk = 'Caution'; Tool = $true
                Actions = @(@{ Type = 'Registry'; Path = $script:Key; Name = 'ToolX'; Value = 1; Kind = 'DWord' })
            }
            $t = [Tweak]::FromHashtable($d, 'test')
            $c[$t.Id] = $t
            return $c
        }
        function Invoke-ToolMenu([object] $Ctx) {
            return (Invoke-FaiMenu -Context $Ctx -Catalog (New-ToolCatalog) -AppCatalog (New-TestAppCatalog) -Recommended (New-BaseProfile) -StatePath '' 6>$null)
        }
    }

    It 'ana ekranda Esc menüyü kapatmaz; yardım satırı Ctrl+C der; girdi bitince kapanır' {
        $ctx = New-Ctx -Keys @('Escape', 'Escape', 'Down', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Keys.Count | Should -Be 0
        $ctx.Prompt.KeysRead.Count | Should -Be 5   # 4 tuş + girdi sonu ('')
        $ctx.Prompt.Frames[0][-1] | Should -Match 'Ctrl\+C exit'
        $ctx.Prompt.Frames[0][-1] | Should -Not -Match 'Esc'
        $ctx.Prompt.CursorVisible | Should -BeTrue
    }

    It 'girdi hemen biterse menü kapanır (sonsuz döngü yok)' {
        $ctx = New-Ctx -Keys @()
        $ctx.Prompt.Interactive = $true
        Invoke-Menu $ctx | Should -Be 0
    }

    It 'alt listede Esc ana ekrana döner, ana ekran sürer' {
        $ctx = New-Ctx -Keys @('Down', 'Enter', 'Escape', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $main = @($ctx.Prompt.Frames | Where-Object { $_[0] -like 'FAI_WinOP*' })
        $main.Count | Should -BeGreaterThan 2   # alt listeden dönüşte ana ekran yeniden çizildi
        $sub = @($ctx.Prompt.Frames | Where-Object { $_[0] -like 'Which programs?*' })
        $sub.Count | Should -BeGreaterThan 0
        $sub[0][-1] | Should -Match 'Esc back'
    }

    It 'Tool tweak sekmede yok (5 sekme), Other actions listesinde başlığıyla var ve çalıştırılabilir' {
        # Other actions → son satır (Tool X) → Enter; Apply sorusunda 'Down' + Enter (Apply).
        $ctx = New-Ctx -Keys @('End', 'Up', 'Enter', 'End', 'Enter', 'Down', 'Enter')
        Invoke-ToolMenu $ctx | Should -Be 0
        $main = $ctx.Prompt.Frames[0]
        @($main | Where-Object { $_ -match 'Tools|Tool X' }).Count | Should -Be 0
        $more = @($ctx.Prompt.Frames | Where-Object { $_[0] -like 'Other actions*' })[0]
        @($more | Where-Object { $_ -match 'Tool X' }).Count | Should -Be 1
        (Get-ItemPropertyValue -Path $script:Key -Name 'ToolX' -ErrorAction SilentlyContinue) | Should -BeNullOrEmpty
        $ctx.Registry.WriteCount | Should -BeGreaterThan 0
    }

    It 'koşul notu gerekeni ve olanı söyler' {
        $sys = [FakeSystemInfoProvider]::new()
        $sys.Edition = 'Pro'
        $t = New-T -Id 'ui.home' -Conditions @(@{ Edition = 'Core' })
        $t.FirstFailedConditionNote($sys) | Should -Be 'needs Windows Home (this is Pro)'
        (New-T -Id 'g.nv' -Conditions @('HasNvidia')).FirstFailedConditionNote($sys) | Should -Be 'needs an NVIDIA GPU'
        (New-T -Id 'g.amd' -Conditions @('HasAmdGpu')).FirstFailedConditionNote($sys) | Should -Be 'needs an AMD GPU'
        (New-T -Id 'g.lap' -Conditions @('IsLaptop')).FirstFailedConditionNote($sys) | Should -Be 'needs a laptop'
        $sys.Laptop = $true
        (New-T -Id 'g.dt' -Conditions @(@{ Not = 'IsLaptop' })).FirstFailedConditionNote($sys) | Should -Be 'not for laptops'
        (New-T -Id 'g.b' -Conditions @(@{ MinBuild = 30000 })).FirstFailedConditionNote($sys) | Should -Be 'needs Windows build 30000 or newer (this is 26100)'
        (New-T -Id 'g.r' -Conditions @(@{ MinRamGB = 64 })).FirstFailedConditionNote($sys) | Should -Be 'needs at least 64 GB RAM (this PC has 32 GB)'
        (New-T -Id 'g.ok' -Conditions @(@{ Edition = 'Pro' })).FirstFailedConditionNote($sys) | Should -Be ''
    }
}

Describe 'Oyun başına ayarlar (8.6)' {
    BeforeAll {
        $script:Ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
        # Ana ekran → Other actions (★ reset · fedai · Per-game settings) → Per-game settings.
        $script:ToGames = @('End', 'Up', 'Enter', 'Down', 'Down', 'Enter')
        # Başlığı Title'a uyan kareler, başlık satırından itibaren (üstte kalan önceki listelerin sonuç satırları atılır).
        function Get-Frame([object] $Ctx, [string] $Title) {
            $out = New-Object 'System.Collections.Generic.List[object]'
            foreach ($f in $Ctx.Prompt.Frames) {
                for ($i = 0; $i -lt $f.Count; $i++) {
                    if ($f[$i] -like $Title) { $out.Add([string[]]@($f[$i..($f.Count - 1)])); break }
                }
            }
            return , $out.ToArray()
        }
        function Get-SavedGameList([object] $Ctx) {
            $d = Get-SavedData $Ctx
            if (-not $d.ContainsKey('games')) { return , @() }
            return , @($d['games'])
        }
    }

    It "Other actions'ta 'Per-game settings' satırı; oyun eklenir (exe adı, öncelik, SMT off), kaydedilir, Done gaming.per-game uygular" {
        $ctx = New-Ctx -Answers @('game') -Keys ($script:ToGames + @(
                'Enter',            # Add a game → ad: 'game' ('.exe' eklenir)
                'Enter',            # öncelik: High (ilk satır)
                'Space', 'Enter',   # çekirdek: SMT off
                'Escape',           # oyun listesi → ana ekran
                'End', 'Enter', 'Down', 'Enter'))   # Done → Apply
        Invoke-Menu $ctx | Should -Be 0
        $more = (Get-Frame $ctx 'Other actions')[0]
        $more | Should -Contain '  Per-game settings ›  — 0 games'
        $list = Get-Frame $ctx 'Per-game settings*'
        $list[0][1] | Should -Be '> Add a game'
        $list[1][1] | Should -Be '> game.exe  — High priority, SMT off'
        $list[1][2] | Should -Be '  Add a game'
        (Get-Frame $ctx 'Priority for game.exe*').Count | Should -Be 1
        (Get-Frame $ctx 'Processor cores for game.exe*').Count | Should -Be 2
        $main = Get-Frame $ctx 'FAI_WinOP*'
        $main[$main.Count - 1][7] | Should -Be '> Done  — 2 selected · 1 game'
        $ctx.Registry.GetValue("$script:Ifeo\game.exe\PerfOptions", 'CpuPriorityClass') | Should -Be 3
        $ctx.Tasks.Commands.ContainsKey('\fai_winop\gameaffinity') | Should -BeTrue
        $ctx.Registry.GetValue($script:Key, 'Alpha') | Should -Be 1
        $games = Get-SavedGameList $ctx
        $games.Count | Should -Be 1
        $games[0]['exe'] | Should -Be 'game.exe'
        $games[0]['priority'] | Should -Be 'High'
        $games[0]['smtOff'] | Should -BeTrue
        $games[0].ContainsKey('excludeCore0') | Should -BeFalse
        @(Get-FaiProfileError -Data (Get-SavedData $ctx)).Count | Should -Be 0
        $ctx.Prompt.Keys.Count | Should -Be 0
    }

    It 'kayıtlı oyun yeniden açılışta gelir; Remove listeden çıkarır, kayıtta games kalmaz' {
        $ctx = New-Ctx -Keys ($script:ToGames + @(
                'Enter', 'Down', 'Enter',     # game.exe → Remove from the list
                'Escape',                     # → ana ekran
                'End', 'Enter', 'Escape'))    # Done (kaydeder) → çalıştırma sorusunda Esc
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.alpha" ], "apps": [], "games": [ { "exe": "game.exe", "priority": "High" } ] }')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Frames[0][0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: your last selection)'
        $ctx.Prompt.Frames[0][7] | Should -Be '  Done  — 1 selected · 1 game'
        (Get-Frame $ctx 'Other actions')[0] | Should -Contain '  Per-game settings ›  — 1 game'
        $list = Get-Frame $ctx 'Per-game settings*'
        $list[0][1] | Should -Be '> game.exe  — High priority'
        $list[1][1] | Should -Be '> Add a game'
        (Get-Frame $ctx 'game.exe')[0][2] | Should -Be '  Remove from the list'
        $main = Get-Frame $ctx 'FAI_WinOP*'
        $main[$main.Count - 1][7] | Should -Be '> Done  — 1 selected'
        (Get-SavedData $ctx).ContainsKey('games') | Should -BeFalse
        @((Get-SavedData $ctx)['tweaks']) | Should -Be @('ui.alpha')
        $ctx.Registry.WriteCount | Should -Be 0
        @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
    }

    It 'Change settings: öncelik imleci kayıtlı değerde başlar; yeni değerler kaydedilir' {
        $ctx = New-Ctx -Keys ($script:ToGames + @(
                'Enter', 'Enter',             # game.exe → Change settings
                'Down', 'Enter',              # High'dan bir aşağı: Above normal
                'Space', 'Space', 'Enter',    # SMT off kalkar, yine işaretlenir (aynı satır)
                'Escape', 'End', 'Enter', 'Escape'))
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.alpha" ], "apps": [], "games": [ { "exe": "game.exe", "priority": "High", "smtOff": true } ] }')
        Invoke-Menu $ctx | Should -Be 0
        $prio = (Get-Frame $ctx 'Priority for game.exe*')[0]
        $prio[1] | Should -Be '> High'
        $prio[6] | Should -Be '  Do not change'
        $cores = (Get-Frame $ctx 'Processor cores for game.exe*')[0]
        $cores[1] | Should -Be '> [x] SMT / Hyper-Threading off (one thread per core)'
        $cores[2] | Should -Be '  [ ] Keep off core 0'
        $g = (Get-SavedGameList $ctx)[0]
        $g['priority'] | Should -Be 'AboveNormal'
        $g['smtOff'] | Should -BeTrue
        $g.ContainsKey('excludeCore0') | Should -BeFalse
    }

    It 'geçersiz ad (yol), yinelenen ad, Esc ve ayarsız oyun listeye girmez' {
        $ctx = New-Ctx -Answers @('C:\Games\game.exe', 'GAME.EXE', 'other', 'other', '') -Keys ($script:ToGames + @(
                'End', 'Enter',               # yol → reddedilir
                'End', 'Enter',               # yinelenen (büyük / küçük harf fark etmez) → reddedilir
                'End', 'Enter', 'Escape',     # other.exe: öncelikte Esc
                'End', 'Enter', 'End', 'Enter', 'Enter',  # other.exe: Do not change + çekirdek yok → eklenmez
                'End', 'Enter',               # boş ad → iptal
                'Escape', 'End', 'Enter', 'Escape'))
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.alpha" ], "apps": [], "games": [ { "exe": "game.exe", "excludeCore0": true } ] }')
        Invoke-Menu $ctx | Should -Be 0
        @($ctx.Prompt.Asked | Where-Object { $_.Kind -eq 'ReadLine' }).Count | Should -Be 5
        $games = Get-SavedGameList $ctx
        $games.Count | Should -Be 1
        $games[0]['exe'] | Should -Be 'game.exe'
        $games[0]['excludeCore0'] | Should -BeTrue
        $ctx.Prompt.Keys.Count | Should -Be 0
    }

    It 'yalnız oyun seçiliyken de Done çalışır; -DryRun kaydetmez, yazmaz' {
        $keys = @('Enter') + $script:ToGames + @('Enter', 'Enter', 'Enter', 'Escape', 'End', 'Enter', 'Down', 'Enter')
        $ctx = New-Ctx -Answers @('solo.exe') -Keys $keys
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Registry.GetValue("$script:Ifeo\solo.exe\PerfOptions", 'CpuPriorityClass') | Should -Be 3
        $ctx.Registry.ValueExists($script:Key, 'Alpha') | Should -BeFalse
        $ctx.Tasks.Commands.ContainsKey('\fai_winop\gameaffinity') | Should -BeFalse
        @((Get-SavedData $ctx)['games'])[0]['exe'] | Should -Be 'solo.exe'

        $dry = New-Ctx -Answers @('solo.exe') -Keys $keys
        $dry.DryRun = $true
        Invoke-Menu $dry | Should -Be 0
        $dry.Files.WriteCount | Should -Be 0
        $dry.Registry.WriteCount | Should -Be 0
    }

    It "★ recommended'a sıfırlamak oyun listesini de profilinkine döndürür" {
        $ctx = New-Ctx -Keys @('End', 'Up', 'Enter', 'Enter', 'End', 'Up', 'Enter', 'Escape')
        $ctx.Files.SeedText($script:State, '{ "name": "menu-selection", "tweaks": [ "ui.alpha" ], "apps": [], "games": [ { "exe": "game.exe", "priority": "High" } ] }')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Prompt.Frames[0][7] | Should -Be '  Done  — 1 selected · 1 game'
        $more = Get-Frame $ctx 'Other actions'
        $more[$more.Count - 1] | Should -Contain '  Per-game settings ›  — 0 games'
    }

    It '★ satırlar profil sırasıyla (katalog sırası değil): AMD ile NVIDIA performans art arda' {
        $c = @{}
        foreach ($t in @((New-T -Id 'graphics.amd-settings' -Category 'graphics' -Name 'A'), (New-T -Id 'graphics.nvidia-control-panel' -Category 'graphics' -Name 'B'),
                (New-T -Id 'graphics.nvidia-performance' -Category 'graphics' -Name 'C'), (New-T -Id 'graphics.other' -Category 'graphics' -Name 'D'))) { $c[$t.Id] = $t }
        $star = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($id in @('graphics.amd-settings', 'graphics.nvidia-performance', 'graphics.nvidia-control-panel')) { [void]$star.Add($id) }
        $ctx = New-Ctx
        $sections = New-FaiMenuSection -Context $ctx -Catalog $c -AppCatalog @{} -Star $star
        $gfx = @($sections | Where-Object { $_.Key -eq 'cat.graphics' })[0]
        @($gfx.Picker.Items | ForEach-Object { $_.Id }) | Should -Be @('graphics.amd-settings', 'graphics.nvidia-performance', 'graphics.nvidia-control-panel', 'graphics.other')
    }
}

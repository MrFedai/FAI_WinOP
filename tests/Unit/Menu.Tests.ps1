#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# 7.8 tuşlu iki düzeyli menü (ListPicker) ve 7.9 son seçimin kaydı. Tuşlar FakePromptProvider kuyruğundan gelir
# (EnqueueKeys menüyü etkileşimli yapar); numaralı yol Cli.Tests.ps1 'Menü' bölümünde.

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

    # Varsayılanlar: alpha + (koşulu tutmayan) graphics.nv + steam.
    function New-BaseProfile {
        return [Profile]::FromHashtable(@{ name = 'base'; tweaks = @('ui.alpha', 'graphics.nv'); apps = @('steam') }, 'test')
    }

    function Invoke-Menu([object] $Ctx, [string] $StatePath = $script:State) {
        return (Invoke-FaiMenu -Context $Ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -DefaultProfile (New-BaseProfile) -StatePath $StatePath 6>$null)
    }

    function Get-SavedData([object] $Ctx) {
        return (ConvertFrom-JsonText ([System.Text.Encoding]::UTF8.GetString($Ctx.Files.ReadBytes($script:State))))
    }

    # Tam akış: Programs'ta spotify, Interface'te beta işaretlenir; Privacy'de işaretlenip Esc ile geri alınır;
    # Graphics'te gri satır Space ile işaretlenemez; Done → Apply.
    $script:FlowKeys = @(
        'Enter', 'Space', 'Enter',                  # Programs: spotify
        'Down', 'Enter', 'Down', 'Space', 'Enter',  # Interface: beta
        'Down', 'Enter', 'Space', 'Escape',         # Privacy: gamma işaretlenir, Esc geri alır
        'Down', 'Enter', 'Space', 'Enter',          # Graphics: gri satır
        'End', 'Enter', 'Down', 'Enter'             # Done → Apply
    )
}

Describe 'Tuşlu menü (7.8)' {
    It 'ana ekran: Programs, kategori sayaçları x/y, Other actions, en altta Done; varsayılanlar profilden' {
        $ctx = New-Ctx -Keys @('Escape')
        Invoke-Menu $ctx | Should -Be 0
        $f = $ctx.Prompt.Frames[0]
        $f[0] | Should -Be "FAI_WinOP — choose what to apply (defaults: profile 'base')"
        $f[1] | Should -Be '> Programs 1/2 ›'
        $f[2] | Should -Be '  Interface 1/2 ›'
        $f[3] | Should -Be '  Privacy 0/1 ›'
        $f[4] | Should -Be '  Graphics 0/0 ›'
        $f[5] | Should -Be '  Other actions ›'
        $f[6] | Should -Be '  Done  — 2 selected'
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
    }

    It 'profil verilmezse varsayılan işaretler ilk gömülü profilden (fedai)' {
        $ctx = New-Ctx -Keys @('Escape')
        Invoke-FaiMenu -Context $ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -StatePath '' 6>$null | Should -Be 0
        $ctx.Prompt.Frames[0][0] | Should -Be "FAI_WinOP — choose what to apply (defaults: profile 'fedai')"
        @($ctx.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
    }

    It "Programs bölümü 'Which programs?' sorar; varsayılan işaretli uygulama [x]" {
        $ctx = New-Ctx -Keys @('Enter', 'Escape', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $f = $ctx.Prompt.Frames[1]
        $f[0] | Should -Be 'Which programs?  · 1 selected'
        $f[1] | Should -Be '> [ ] Spotify  — winget'
        $f[2] | Should -Be '  [x] Steam  — winget'
    }

    It 'koşulu tutmayan tweak gri, seçilemez, Note''ta neden; NVIDIA varsa seçilebilir' {
        $ctx = New-Ctx -Keys @('End', 'Up', 'Up', 'Enter', 'Space', 'Enter', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $screen = $ctx.Prompt.Frames[4]
        $screen[1] | Should -Be '  [-] Title graphics.nv  — condition not met: HasNvidia'
        $line = @($ctx.Prompt.ScreenLog | Where-Object { $_.Op -eq 'Write' -and $_.Text -like '*graphics.nv*' })[0]
        $line['Color'] | Should -Be 'DarkGray'
        # Space işaretlemedi: sayaç hâlâ 0/0.
        $ctx.Prompt.Frames[6][4] | Should -Be '> Graphics 0/0 ›'

        $ctx2 = New-Ctx -Keys @('Escape')
        $ctx2.SystemInfo.Nvidia = $true
        Invoke-Menu $ctx2 | Should -Be 0
        $ctx2.Prompt.Frames[0][4] | Should -Be '  Graphics 1/1 ›'
    }

    It 'ana ekran → bölüm → işaretle → Done: Esc bölümdeki değişikliği geri alır, Done seçilenleri uygular' {
        $ctx = New-Ctx -Keys $script:FlowKeys
        Invoke-Menu $ctx | Should -Be 0
        # Done'a gelindiğinde ana ekran sayaçları.
        $f = $ctx.Prompt.Frames[$ctx.Prompt.Frames.Count - 3]
        $f[1] | Should -Be '  Programs 2/2 ›'
        $f[2] | Should -Be '  Interface 2/2 ›'
        $f[3] | Should -Be '  Privacy 0/1 ›'
        $f[4] | Should -Be '  Graphics 0/0 ›'
        $f[6] | Should -Be '> Done  — 4 selected'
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
        $ctx = New-Ctx -Keys @('Enter', 'n', 'Enter', 'Down', 'Enter', 'n', 'Enter', 'End', 'Enter', 'Escape')
        Invoke-Menu $ctx | Should -Be 0
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Files.WriteCount | Should -Be 0
    }

    It 'menüden çalışan iş hatalıysa çıkış 1' {
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Down', 'Enter')
        $ctx.Registry.FailOnName = 'Alpha'
        Invoke-Menu $ctx -StatePath '' | Should -Be 1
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
        @($data['apps']) | Should -Be @('spotify', 'steam')
        @(Get-FaiProfileError -Data $data).Count | Should -Be 0

        $next = New-Ctx -Keys @('Escape')
        $next.Files.Seed($script:State, $ctx.Files.ReadBytes($script:State))
        Invoke-Menu $next | Should -Be 0
        $f = $next.Prompt.Frames[0]
        $f[0] | Should -Be 'FAI_WinOP — choose what to apply (defaults: your last selection)'
        $f[1] | Should -Be '> Programs 2/2 ›'
        $f[2] | Should -Be '  Interface 2/2 ›'
        $f[6] | Should -Be '  Done  — 4 selected'
        @($next.Logger.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 0
    }

    It 'profildeki parametre ve keepAutostart kayıtta korunur' {
        # Done → (kayıt) → çalıştırma sorusunda Esc: hiçbir şey uygulanmaz, kayıt yine yazılır.
        $ctx = New-Ctx -Keys @('End', 'Enter', 'Escape', 'Escape')
        $base = [Profile]::FromHashtable(@{
                name = 'base'; tweaks = @(@{ id = 'ui.alpha'; params = @{ level = 15 } }); apps = @(@{ id = 'steam'; keepAutostart = $true })
            }, 'test')
        Invoke-FaiMenu -Context $ctx -Catalog (New-TestCatalog) -AppCatalog (New-TestAppCatalog) -DefaultProfile $base -StatePath $script:State 6>$null | Should -Be 0
        $data = Get-SavedData $ctx
        $data['tweaks'][0]['id'] | Should -Be 'ui.alpha'
        $data['tweaks'][0]['params']['level'] | Should -Be 15
        $data['apps'][0]['keepAutostart'] | Should -BeTrue
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'bozuk ya da geçersiz kayıt: uyarı, varsayılanlar profilden' -ForEach @(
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
        $f[0] | Should -Be "FAI_WinOP — choose what to apply (defaults: profile 'base')"
        $f[2] | Should -Be '  Interface 1/2 ›'
    }

    It 'kayıt yoksa uyarısız profilden; -DryRun ve boş yol hiçbir şey yazmaz' {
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

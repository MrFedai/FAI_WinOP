#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# 8.5 graphics.nvidia-performance: NvidiaDrs eylemi (NVIDIA DRS genel profili) Fake sağlayıcıyla: şema, uygula → geri
# oku, geri al (kullanıcı ayarı → eski değer; ön ayar / kayıtlı değil → silme), geri okuma tutmazsa Partial, -DryRun
# yazmaz, NvAPI yok → atlandı + neden (hata değil), dizüstünde de güç yönetimi yazılır. Ayrıca gömülü native kaynak.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')
    $script:Seq = 0
    $script:PState = 0x1057EB71
    $script:PreRender = 0x007BA09E
    $script:LowLatencyState = 0x0005F543
    $script:UltraLowLatency = 0x10835000
    $script:Texture = 0x00CE2691
    $script:Gdi = 0x2072C5A3
    $script:Catalog = Import-FaiTweakCatalog -Path (Join-Path $script:FaiRepoRoot 'tweaks')
    $script:TweakId = 'graphics.nvidia-performance'

    function New-Ctx([switch] $Laptop) {
        $script:Seq++
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive ('n{0}' -f $script:Seq))
        $ctx.SystemInfo.Nvidia = $true
        $ctx.SystemInfo.Laptop = $Laptop.IsPresent
        # Caution onayı (etkileşimli kip): her çalıştırmada bir 'Y'.
        $ctx.Prompt.Enqueue([string[]]@('Y', 'Y', 'Y', 'Y'))
        return $ctx
    }
    function Act([hashtable] $Def) { return (New-FaiAction -Definition $Def) }
    function Errs([hashtable] $Def) { return @(Get-FaiActionError -Definition $Def) }
    function RoundTrip([hashtable] $Snapshot) { return [hashtable](ConvertFrom-JsonText -Json ($Snapshot | ConvertTo-Json -Depth 10)) }
    function Def([long] $Id, [long] $Value) { return @{ Type = 'NvidiaDrs'; Setting = $Id; Value = $Value; Name = 'Test setting' } }
    function Run([ExecutionContext] $Ctx) {
        $p = [Profile]::FromHashtable(@{ name = 'nvidia'; tweaks = @($script:TweakId) }, 'test')
        return (Invoke-FaiEngine -Profile $p -Context $Ctx -Catalog $script:Catalog)
    }
    function Undo([ExecutionContext] $Ctx) {
        # Oturum diskten (JSON) okunsun.
        $Ctx.Backup = [BackupStore]::new($Ctx.Backup.Root)
        return (Invoke-FaiEngine -Undo -Context $Ctx -Catalog $script:Catalog)
    }
}

Describe 'NvidiaDrsAction: şema' {
    It 'geçerli tanım; Setting / Value / Name zorunlu' {
        Errs (Def 0x1057EB71 1) | Should -BeNullOrEmpty
        Errs @{ Type = 'NvidiaDrs'; Setting = 0x1057EB71; Value = 1; Name = 'x'; ValueName = 'y' } | Should -BeNullOrEmpty
        Errs @{ Type = 'NvidiaDrs' } | Should -HaveCount 3
    }

    It 'DWORD aralığı: 0..0xFFFFFFFF (psd1 onaltılığı int32''ye taşarsa negatif de kabul), metin / taşkın reddedilir' {
        Errs @{ Type = 'NvidiaDrs'; Setting = 0xFFFFFFF6; Value = 4294967295; Name = 'x' } | Should -BeNullOrEmpty
        Errs @{ Type = 'NvidiaDrs'; Setting = '0x1057EB71'; Value = 4294967296; Name = 'x' } | Should -HaveCount 2
        Errs @{ Type = 'NvidiaDrs'; Setting = 1; Value = 1; Name = ' '; ValueName = ''; Extra = 1 } | Should -HaveCount 3
    }

    It 'negatif int32 kimlik / değer işaretsiz okunur; Describe kimliği onaltılık gösterir' {
        $a = Act @{ Type = 'NvidiaDrs'; Setting = 0xFFFFFFF6; Value = -1; Name = 'Neg'; ValueName = 'All' }
        $a.SettingId() | Should -Be 4294967286
        $a.Target() | Should -Be 4294967295
        $a.Describe() | Should -Be 'NVIDIA global profile: Neg = All (4294967295) [setting 0xFFFFFFF6]'
    }

    It 'tweak dosyası: Caution, HasNvidia, altı ayar (Ultra = üç düşük gecikme ayarı), V-Sync / kare hızı sınırı yok, koşullu eylem yok' {
        $t = $script:Catalog[$script:TweakId]
        $t | Should -Not -BeNullOrEmpty
        $t.Risk | Should -Be 'Caution'
        $t.Category | Should -Be 'graphics'
        @($t.Conditions | ForEach-Object { $_.Describe() }) | Should -Be @('HasNvidia')
        $ids = @($t.Actions | ForEach-Object { $_.SettingId() })
        $ids | Should -Be @(0x1057EB71, 0x0005F543, 0x10835000, 0x007BA09E, 0x00CE2691, 0x2072C5A3)
        @($t.Actions | ForEach-Object { $_.Target() }) | Should -Be @(1, 2, 1, 1, 20, 0)
        @($t.Actions | ForEach-Object { $_.Describe() })[1] | Should -Match 'Low Latency Mode \(panel state\) = Ultra \(2\) \[setting 0x0005F543\]'
        @($t.Actions | ForEach-Object { $_.Describe() })[2] | Should -Match 'Ultra Low Latency = On \(1\) \[setting 0x10835000\]'
        # V-Sync (VSYNCMODE 0x00A879CF) ve en yüksek kare hızı (FRL_FPS 0x10835002) yazılmaz.
        $ids | Should -Not -Contain 0x00A879CF
        $ids | Should -Not -Contain 0x10835002
        @($t.Actions | Where-Object { $_.When }) | Should -BeNullOrEmpty
    }
}

Describe 'NvidiaDrsAction: uygula / geri al (Fake)' {
    It 'kayıtlı değil → yazar, geri okur; geri almada SİLER (değer yazmaz)' {
        $ctx = New-Ctx
        $a = Act (Def $script:PreRender 1)
        $a.Test($ctx) | Should -BeFalse
        $snap = RoundTrip ($a.Snapshot($ctx))
        $snap['Present'] | Should -BeFalse
        $a.Apply($ctx)
        $a.Test($ctx) | Should -BeTrue
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Value'] | Should -Be 1
        $a.Revert($ctx, $snap)
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Present'] | Should -BeFalse
        @($ctx.Nvidia.WriteLog) | Should -Be @('Set 0x007BA09E = 1', 'Delete 0x007BA09E')
    }

    It 'kullanıcı ayarı → geri almada eski değer birebir yazılır (silinmez)' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 3, $false)
        $a = Act (Def $script:PreRender 1)
        $snap = RoundTrip ($a.Snapshot($ctx))
        $snap['UserSet'] | Should -BeTrue
        $snap['Value'] | Should -Be 3
        $a.Apply($ctx)
        $a.Revert($ctx, $snap)
        $s = $ctx.Nvidia.GetSetting($script:PreRender, '')
        '{0}|{1}' -f $s['UserSet'], $s['Value'] | Should -Be 'True|3'
        @($ctx.Nvidia.WriteLog) | Should -Be @('Set 0x007BA09E = 1', 'Set 0x007BA09E = 3')
    }

    It 'NVIDIA ön ayarı → geri almada silinir ve ön ayar değeri döner' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:Texture, 0, $true)
        $a = Act (Def $script:Texture 20)
        $snap = RoundTrip ($a.Snapshot($ctx))
        '{0}|{1}|{2}' -f $snap['Present'], $snap['UserSet'], $snap['Value'] | Should -Be 'True|False|0'
        $a.Apply($ctx)
        $ctx.Nvidia.GetSetting($script:Texture, '')['UserSet'] | Should -BeTrue
        $a.Revert($ctx, $snap)
        $s = $ctx.Nvidia.GetSetting($script:Texture, '')
        '{0}|{1}|{2}' -f $s['Present'], $s['UserSet'], $s['Value'] | Should -Be 'True|False|0'
        @($ctx.Nvidia.WriteLog)[-1] | Should -Be 'Delete 0x00CE2691'
    }

    It 'hedef değerde ise yazma yok; geri alma da yazmaz' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 1, $false)
        $a = Act (Def $script:PreRender 1)
        $a.Test($ctx) | Should -BeTrue
        $a.Revert($ctx, (RoundTrip ($a.Snapshot($ctx))))
        $ctx.Nvidia.WriteCount | Should -Be 0
    }

    It 'önizleme eski → yeni gösterir; geri alma önizlemesi silmeyi söyler' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:Texture, 0, $true)
        $a = Act @{ Type = 'NvidiaDrs'; Setting = $script:Texture; Value = 20; Name = 'Texture filtering - Quality'; ValueName = 'High performance' }
        $a.Preview($ctx) | Should -Be 'NVIDIA global profile: Texture filtering - Quality = High performance (20) [setting 0x00CE2691] [0 (NVIDIA preset) → 20]'
        $snap = $a.Snapshot($ctx)
        $a.Apply($ctx)
        $a.PreviewRevert($ctx, $snap) | Should -Match '20 \(user setting\) → setting removed'
        $ctx.Nvidia.WriteCount | Should -Be 1
    }
}

Describe 'graphics.nvidia-performance motorda' {
    It 'masaüstü: altı ayar yazılır; ikinci çalıştırma ZATEN UYGUN; -Undo başlangıç durumunu birebir getirir' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 3, $false)
        $ctx.Nvidia.Seed($script:Texture, 0, $true)
        $before = @($ctx.Nvidia.Dump()) -join "`n"

        $r = Run $ctx
        $r.Find($script:TweakId).Status | Should -Be 'Applied' -Because ($r.Render())
        $ctx.Nvidia.GetSetting($script:PState, '')['Value'] | Should -Be 1
        $ctx.Nvidia.GetSetting($script:LowLatencyState, '')['Value'] | Should -Be 2
        $ctx.Nvidia.GetSetting($script:UltraLowLatency, '')['Value'] | Should -Be 1
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Value'] | Should -Be 1
        $ctx.Nvidia.GetSetting($script:Texture, '')['Value'] | Should -Be 20
        $ctx.Nvidia.GetSetting($script:Gdi, '')['Value'] | Should -Be 0

        (Run $ctx).Find($script:TweakId).Status | Should -Be 'UpToDate'

        $u = Undo $ctx
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        @($ctx.Nvidia.Dump()) -join "`n" | Should -Be $before
        # Kayıtlı olmayan güç yönetimi silindi, kullanıcı ayarı (3) yazıldı, ön ayar silinerek döndü.
        @($ctx.Nvidia.WriteLog | Select-Object -Last 4) | Should -Be @('Set 0x007BA09E = 3', 'Delete 0x10835000', 'Delete 0x0005F543', 'Delete 0x1057EB71')
    }

    It 'dizüstü: güç yönetimi dahil altı ayar yazılır' {
        $ctx = New-Ctx -Laptop
        $r = Run $ctx
        $r.Find($script:TweakId).Status | Should -Be 'Applied' -Because ($r.Render())
        $ctx.Nvidia.GetSetting($script:PState, '')['Value'] | Should -Be 1
        @($ctx.Nvidia.WriteLog) | Should -Contain 'Set 0x1057EB71 = 1'
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Value'] | Should -Be 1
        @($r.Find($script:TweakId).Lines) | Should -HaveCount 6
    }

    It 'geri okuma tutmazsa (sürücü yazmayı tutmadı) Partial + neden; kalan ayarlar yazılır' {
        $ctx = New-Ctx
        $ctx.Nvidia.Stuck = [long[]]@($script:PreRender)
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Partial'
        $item.Reason | Should -Match 'action 4 \(NvidiaDrs\) not in effect after apply'
        $ctx.Nvidia.GetSetting($script:Texture, '')['Value'] | Should -Be 20
    }

    It 'sürücü bir ayarı tanımıyor (-160): yalnız o atlanır + neden, kalan beşi yazılır, ERROR değil Partial' {
        $ctx = New-Ctx
        $ctx.Nvidia.Unknown = [long[]]@($script:LowLatencyState)
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Partial' -Because ($r.Render())
        $r.HasFailures() | Should -BeFalse
        $item.Reason | Should -Be ('5 applied, 1 skipped: action 2 (NvidiaDrs): this driver does not know setting ' +
            '0x0005F543 (Low Latency Mode (panel state)); update the NVIDIA driver')
        foreach ($id in @($script:PState, $script:UltraLowLatency, $script:PreRender, $script:Texture, $script:Gdi)) {
            $ctx.Nvidia.GetSetting($id, '')['Present'] | Should -BeTrue -Because ('0x{0:X8} yazılmalı' -f $id)
        }
        $ctx.Nvidia.GetSetting($script:LowLatencyState, '')['Present'] | Should -BeFalse
        # Ayar başına bir satır, eylem sırasıyla; atlanan satır nedeni söyler.
        $lines = @($item.Lines)
        $lines | Should -HaveCount 6
        $lines[0] | Should -Match '^NVIDIA global profile: Power management mode'
        $lines[1] | Should -Be ('skipped: NVIDIA global profile: Low Latency Mode (panel state) = Ultra (2) [setting 0x0005F543] ' +
            '(this driver does not know setting 0x0005F543 (Low Latency Mode (panel state)); update the NVIDIA driver)')
        $lines[2] | Should -Match '^NVIDIA global profile: Ultra Low Latency = On'
        # Günlük: atlanan ayar uyarı satırı, hata yok.
        $ctx.Logger.Count('ERROR') | Should -Be 0
        $ctx.Logger.Count('WARN') | Should -BeGreaterThan 0

        # İkinci çalıştırma: yazılanlar 'already set', atlanan yine atlanır (yeniden yazma yalnız o kimliğe denenir).
        $ctx.Nvidia.WriteLog.Clear()
        $r2 = Run $ctx
        $item2 = $r2.Find($script:TweakId)
        $item2.Status | Should -Be 'Partial'
        $item2.Reason | Should -Match '^0 applied, 1 skipped: action 2'
        @($item2.Lines)[0] | Should -Match '^already set: NVIDIA global profile: Power management mode'
        @($item2.Lines)[1] | Should -Match '^skipped: '
        @($item2.Lines | Where-Object { $_ -match '^already set: ' }) | Should -HaveCount 5
        @($ctx.Nvidia.WriteLog) | Should -Be @('Set 0x0005F543 = 2 (setting not found)')
    }

    It 'atlanan ayar -Undo''da sorun çıkarmaz: yazılanlar geri alınır, atlanana yazma yok, hata yok' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 3, $false)
        $ctx.Nvidia.Unknown = [long[]]@($script:UltraLowLatency)
        $before = @($ctx.Nvidia.Dump()) -join "`n"
        (Run $ctx).Find($script:TweakId).Status | Should -Be 'Partial'
        $ctx.Nvidia.WriteLog.Clear()
        $u = Undo $ctx
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        @($ctx.Nvidia.Dump()) -join "`n" | Should -Be $before
        @($ctx.Nvidia.WriteLog) | Should -Not -Contain 'Delete 0x10835000'
        @($ctx.Nvidia.WriteLog | Where-Object { $_ -match '0x10835000' }) | Should -BeNullOrEmpty
        @($ctx.Nvidia.WriteLog) | Should -Contain 'Set 0x007BA09E = 3'
    }

    It 'başka NvAPI hatası sessizce yutulmaz: tweak ERROR, ileti işlevi + kimliği + adı söyler' {
        $ctx = New-Ctx
        $ctx.Nvidia.Fail = @{ [long]$script:Texture = -3 }
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Failed'
        $item.Reason | Should -Be 'NvAPI_DRS_SetSetting 0x00CE2691 (Texture filtering - Quality) failed: NvAPI status -3'
        $r.HasFailures() | Should -BeTrue
        # Hatadan önceki ayarlar yazıldı ve yedekte: -Undo onları geri alır.
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Value'] | Should -Be 1
        $ctx.Nvidia.Fail = @{}
        (Undo $ctx).HasFailures() | Should -BeFalse
        $ctx.Nvidia.GetSetting($script:PreRender, '')['Present'] | Should -BeFalse
    }

    It 'eylem: -160 → Skipped dolu, yazma yok; yedek alınmadan önce okunur (snapshot "kayıtlı değil")' {
        $ctx = New-Ctx
        $ctx.Nvidia.Unknown = [long[]]@($script:LowLatencyState)
        $a = Act @{ Type = 'NvidiaDrs'; Setting = $script:LowLatencyState; Value = 2; Name = 'Low Latency Mode (panel state)'; ValueName = 'Ultra' }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $snap['Present'] | Should -BeFalse
        $a.Apply($ctx)
        $a.Skipped | Should -Be 'this driver does not know setting 0x0005F543 (Low Latency Mode (panel state)); update the NVIDIA driver'
        $a.Revert($ctx, $snap)
        @($ctx.Nvidia.WriteLog) | Should -Be @('Set 0x0005F543 = 2 (setting not found)')
    }

    It 'yeni SetSetting giriş noktası (0x8A2CF5F5) var: Low Latency = Ultra yazılır, günlük her yazmada giriş noktasını söyler' {
        $ctx = New-Ctx
        $r = Run $ctx
        $r.Find($script:TweakId).Status | Should -Be 'Applied' -Because ($r.Render())
        $ctx.Nvidia.GetSetting($script:LowLatencyState, '')['Value'] | Should -Be 2
        $log = @($ctx.Logger.Entries | Where-Object { $_.Message -match '^NVIDIA global profile: writing ' })
        $log | Should -HaveCount 6
        @($log | ForEach-Object { $_.Level } | Select-Object -Unique) | Should -Be @('INFO')
        $log[1].Message | Should -Be ('NVIDIA global profile: writing 0x0005F543 (Low Latency Mode (panel state)) = 2 via ' +
            'NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)')
    }

    It 'yeni giriş noktası var ama ayarı yine tanımıyor (-160): davranış aynen (atla + Partial), günlük yeni yolu söyler' {
        $ctx = New-Ctx
        $ctx.Nvidia.Unknown = [long[]]@($script:LowLatencyState)
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Partial'
        $r.HasFailures() | Should -BeFalse
        $item.Reason | Should -Be ('5 applied, 1 skipped: action 2 (NvidiaDrs): this driver does not know setting ' +
            '0x0005F543 (Low Latency Mode (panel state)); update the NVIDIA driver')
        $msgs = @($ctx.Logger.Entries | ForEach-Object { $_.Message })
        $msgs | Should -Contain ('NVIDIA global profile: writing 0x0005F543 (Low Latency Mode (panel state)) = 2 via ' +
            'NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)')
    }

    It 'yeni giriş noktası yok: belgeli 0x577DD202 ile yazılır, günlük eski yolu söyler; -160 yine yalnız o ayarı atlar' {
        $ctx = New-Ctx
        $ctx.Nvidia.WriteEntry = 'NvAPI_DRS_SetSetting entry 0x577DD202 (documented, 4 arguments)'
        $ctx.Nvidia.Unknown = [long[]]@($script:LowLatencyState)
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Partial'
        $item.Reason | Should -Match '^5 applied, 1 skipped: action 2 \(NvidiaDrs\)'
        $log = @($ctx.Logger.Entries | Where-Object { $_.Message -match '^NVIDIA global profile: writing ' } | ForEach-Object { $_.Message })
        $log | Should -HaveCount 6
        @($log | Where-Object { $_ -notmatch 'via NvAPI_DRS_SetSetting entry 0x577DD202 \(documented, 4 arguments\)$' }) | Should -BeNullOrEmpty
        $ctx.Nvidia.GetSetting($script:UltraLowLatency, '')['Value'] | Should -Be 1
    }

    It 'giriş noktası bilinmiyorsa (boş) günlük satırı yine yazılır, yazma etkilenmez' {
        $ctx = New-Ctx
        $ctx.Nvidia.WriteEntry = ''
        $a = Act (Def $script:Texture 20)
        $a.Apply($ctx)
        $a.Skipped | Should -BeNullOrEmpty
        @($ctx.Logger.Entries | ForEach-Object { $_.Message }) | Should -Contain 'NVIDIA global profile: writing 0x00CE2691 (Test setting) = 20 via unknown entry'
    }

    It '-DryRun: her ayar için eski → yeni, hiçbir yazma çağrısı yok' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 3, $false)
        $ctx.DryRun = $true
        $r = Run $ctx
        $item = $r.Find($script:TweakId)
        $item.Status | Should -Be 'Planned'
        @($item.Lines) | Should -HaveCount 6
        @($item.Lines)[0] | Should -Match 'Power management mode = Prefer maximum performance \(1\) \[setting 0x1057EB71\] \[not set \(driver default\) → 1\]'
        @($item.Lines)[1] | Should -Match 'Low Latency Mode \(panel state\) = Ultra \(2\) \[setting 0x0005F543\]'
        @($item.Lines)[2] | Should -Match 'Ultra Low Latency = On \(1\) \[setting 0x10835000\]'
        @($item.Lines)[3] | Should -Match '\[3 \(user setting\) → 1\]'
        @($item.Lines)[4] | Should -Match 'Texture filtering - Quality = High performance'
        @($item.Lines)[5] | Should -Match 'OpenGL GDI compatibility = Prefer performance'
        $ctx.Nvidia.WriteCount | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'nvapi64.dll yok / başlatılamıyor / sürücü eski → atlandı + neden; hata yok, yazma yok, durum gri' {
        foreach ($why in @('nvapi64.dll not found: no NVIDIA driver installed', 'NvAPI_Initialize failed: NVAPI_NVIDIA_DEVICE_NOT_FOUND (-6)',
                'NVIDIA driver too old: NvAPI_DRS_GetBaseProfile not available')) {
            $ctx = New-Ctx
            $ctx.Nvidia.Unavailable = $why
            $r = Run $ctx
            $item = $r.Find($script:TweakId)
            $item.Status | Should -Be 'Skipped' -Because $why
            $item.Reason | Should -Be ('Not available on this machine: ' + $why)
            $r.HasFailures() | Should -BeFalse
            $ctx.Nvidia.WriteCount | Should -Be 0

            $ctx.DryRun = $true
            (Run $ctx).Find($script:TweakId).Status | Should -Be 'Skipped'

            $engine = [Engine]::new($ctx, $script:Catalog)
            $row = @($engine.Status([Profile]::FromHashtable(@{ name = 'n'; tweaks = @() }, 'test')) | Where-Object { $_['Id'] -eq $script:TweakId })[0]
            $row['State'] | Should -Be 'NotApplicable'
            $row['Reason'] | Should -Match ([regex]::Escape($why))
        }
    }

    It 'NVIDIA yoksa koşul tutmaz: sağlayıcıya hiç gidilmez' {
        $ctx = New-Ctx
        $ctx.SystemInfo.Nvidia = $false
        $ctx.Nvidia.Unavailable = 'should not be asked'
        $r = Run $ctx
        $r.Find($script:TweakId).Status | Should -Be 'Skipped'
        $r.Find($script:TweakId).Reason | Should -Match 'Condition not met'
    }

    It 'uygulandıktan sonra NvAPI kaybolursa -Undo hata verir, oturum açık kalır (sessizce geçmez)' {
        $ctx = New-Ctx
        (Run $ctx).Find($script:TweakId).Status | Should -Be 'Applied'
        $ctx.Nvidia.Unavailable = 'nvapi64.dll not found: no NVIDIA driver installed'
        $ctx.Backup = [BackupStore]::new($ctx.Backup.Root)
        # Etkileşimsiz: "hatalıları atla?" sorusu sorulmaz, oturum açık kalır.
        $ctx.Unattended = $true
        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog $script:Catalog
        $u.HasFailures() | Should -BeTrue
        $ctx.Nvidia.Unavailable = ''
        $ctx.Nvidia.WriteCount = 0
        (Invoke-FaiEngine -Undo -Context $ctx -Catalog $script:Catalog).HasFailures() | Should -BeFalse
        $ctx.Nvidia.WriteCount | Should -Be 6
    }
}

Describe '-Status -Only: ayar başına tanı satırı (salt okunur)' {
    BeforeAll {
        # Ekrana basılan satırlar (Write-Host) ve çıkış kodu.
        function StatusScreen([ExecutionContext] $Ctx, [hashtable] $Bound) {
            $out = @(Invoke-FaiCli -Bound $Bound -Context $Ctx -Catalog $script:Catalog 6>&1)
            $script:LastCode = $out[-1]
            return @($out | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { [string]$_ })
        }
        function Detail([string[]] $Lines) { return @($Lines | Where-Object { $_ -match '^    0x' }) }
        # Show-FaiStatus tweak satırı: '  <* ya da boşluk> <durum>  <id> <başlık>'.
        $script:TweakLine = '^  [ *] (applied|partial|not applied|not applicable|unknown) +[a-z]+\.[a-z0-9-]+ '
    }

    It 'değer / not set / NVIDIA ön ayarı: kimlik, ad, şu anki durum, hedef; yalnız seçilen tweak; yazma yok' {
        $ctx = New-Ctx
        $ctx.Nvidia.Seed($script:PreRender, 3, $false)
        $ctx.Nvidia.Seed($script:Texture, 0, $true)
        $ctx.Nvidia.Seed($script:Gdi, 0, $false)
        $lines = StatusScreen $ctx @{ Status = $true; Only = @($script:TweakId) }
        $script:LastCode | Should -Be 0
        Detail $lines | Should -Be @(
            '    0x1057EB71 Power management mode: not set (driver default) (target 1)'
            '    0x0005F543 Low Latency Mode (panel state): not set (driver default) (target 2)'
            '    0x10835000 Ultra Low Latency: not set (driver default) (target 1)'
            '    0x007BA09E Maximum pre-rendered frames (Ultra): 3 (user setting) (target 1)'
            '    0x00CE2691 Texture filtering - Quality: 0 (NVIDIA preset) (target 20)'
            '    0x2072C5A3 OpenGL GDI compatibility: 0 (user setting) (target 0)')
        # Ayar satırları tweak satırının hemen altında; başka tweak satırı yok, sayılar yalnız seçileni sayar.
        $at = [array]::IndexOf($lines, @($lines | Where-Object { $_ -match 'graphics\.nvidia-performance' })[0])
        $lines[$at + 1] | Should -Match '^    0x1057EB71 '
        @($lines | Where-Object { $_ -match $script:TweakLine }) | Should -HaveCount 1
        $lines -join "`n" | Should -Match 'Summary: applied: 0, partial: 1, not applied: 0, not applicable: 0, unknown: 0'
        $ctx.Nvidia.WriteCount | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
        @($ctx.Backup.GetOpen()).Count | Should -Be 0
    }

    It 'NvAPI kullanılamıyor: her ayar satırında neden' {
        $ctx = New-Ctx
        $ctx.Nvidia.Unavailable = 'nvapi64.dll not found: no NVIDIA driver installed'
        $d = Detail (StatusScreen $ctx @{ Status = $true; Only = @($script:TweakId) })
        $d | Should -HaveCount 6
        $d[1] | Should -Be '    0x0005F543 Low Latency Mode (panel state): NvAPI unavailable: nvapi64.dll not found: no NVIDIA driver installed (target 2)'
        $ctx.Nvidia.WriteCount | Should -Be 0
    }

    It 'okuma hatası satırı düşürmez: o ayarda could not be read + ileti, kalanlar okunur' {
        $ctx = New-Ctx
        $ctx.Nvidia.FailRead = @{ [long]$script:LowLatencyState = -3 }
        $ctx.Nvidia.Seed($script:PreRender, 1, $false)
        $lines = StatusScreen $ctx @{ Status = $true; Only = @($script:TweakId) }
        $script:LastCode | Should -Be 0
        $d = Detail $lines
        $d | Should -HaveCount 6
        $d[1] | Should -Be ('    0x0005F543 Low Latency Mode (panel state): could not be read: NvAPI_DRS_GetSetting 0x0005F543 ' +
            '(Low Latency Mode (panel state)) failed: NvAPI status -3 (target 2)')
        $d[3] | Should -Be '    0x007BA09E Maximum pre-rendered frames (Ultra): 1 (user setting) (target 1)'
        $lines -join "`n" | Should -Match 'unknown\s+graphics\.nvidia-performance'
        $ctx.Nvidia.WriteCount | Should -Be 0
    }

    It '-Only''siz -Status değişmez: tweak başına tek satır, ayar satırı yok' {
        $ctx = New-Ctx
        $lines = StatusScreen $ctx @{ Status = $true }
        $script:LastCode | Should -Be 0
        @($lines | Where-Object { $_ -match $script:TweakLine }) | Should -HaveCount $script:Catalog.Count
        Detail $lines | Should -BeNullOrEmpty
        @($lines | Where-Object { $_ -match '^ {3,}' -and $_ -notmatch $script:TweakLine }) | Should -BeNullOrEmpty
        $ctx.Nvidia.WriteCount | Should -Be 0
    }

    It 'eylem: StatusLine yalnız okur; taban sınıf boş döner' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'NvidiaDrs'; Setting = $script:LowLatencyState; Value = 2; Name = 'Low Latency Mode (panel state)'; ValueName = 'Ultra' }
        $ctx.Nvidia.Seed($script:LowLatencyState, 2, $false)
        $a.StatusLine($ctx) | Should -Be '0x0005F543 Low Latency Mode (panel state): 2 (user setting) (target 2)'
        $ctx.Nvidia.WriteCount | Should -Be 0
        ([ActionBase]::new()).StatusLine($ctx) | Should -Be ''
    }
}

Describe 'NVIDIA sağlayıcıları ve native kaynak' {
    It 'arayüz taban yöntemleri NotImplementedException atar' {
        { ([INvidiaSettingsProvider]::new()).GetUnavailableReason() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([INvidiaSettingsProvider]::new()).DeleteSetting(1, '') } | Should -Throw -ExceptionType ([System.NotImplementedException])
    }

    It 'Windows ve Fake sağlayıcı arayüzden türer ve bütün yöntemlerini ezer' {
        foreach ($name in @('WindowsNvidiaSettingsProvider', 'FakeNvidiaSettingsProvider')) {
            $t = $name -as [type]
            $t.BaseType.Name | Should -Be 'INvidiaSettingsProvider'
            foreach ($m in $t.BaseType.GetMethods() | Where-Object { $_.DeclaringType -eq $t.BaseType }) {
                $own = $t.GetMethod($m.Name, [type[]]@($m.GetParameters() | ForEach-Object { $_.ParameterType }))
                $own.DeclaringType.Name | Should -Be $name -Because "$name.$($m.Name) ezilmeli"
            }
        }
    }

    It 'bağlamlar sağlayıcıyı kurar' {
        (New-FakeContext -BackupRoot (Join-Path $TestDrive 'ctx')).Nvidia.GetType().Name | Should -Be 'FakeNvidiaSettingsProvider'
        (Get-Command New-FaiWindowsContext).ScriptBlock.ToString() | Should -Match '\[WindowsNvidiaSettingsProvider\]::new\(\)'
    }

    It 'NvidiaDrs.cs gömülü; derlenir; DLL yoksa Open hata atmadan neden döner (kernel32''ye gitmeden)' {
        $src = Get-FaiNativeSource -Name 'NvidiaDrs'
        $src | Should -Match 'namespace FaiWinOP.Native'
        if ($null -eq ('FaiWinOP.Native.NvidiaDrs' -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }
        $t = 'FaiWinOP.Native.NvidiaDrs' -as [type]
        foreach ($m in @('Open', 'Get', 'Set', 'Delete')) { $t.GetMethod($m) | Should -Not -BeNullOrEmpty -Because $m }
        $t::Open((Join-Path $TestDrive 'yok\nvapi64.dll')) | Should -Be 'nvapi64.dll not found: no NVIDIA driver installed'
        $t::Open('') | Should -Match 'not found'
        { $t::Get(1, '') } | Should -Throw '*NvAPI is not open*'
        # Hata iletisi ayarı söyler: kimlik + ad; ad yoksa yalnız kimlik. Set'in imzası durum kodu döndürür.
        $t::Label(0x0005F543, 'Low Latency Mode (panel state)') | Should -Be '0x0005F543 (Low Latency Mode (panel state))'
        $t::Label(0x0005F543, '') | Should -Be '0x0005F543'
        $t::Failure('NvAPI_DRS_SetSetting', 0x0005F543, 'Low Latency Mode (panel state)', -160) |
            Should -Be 'NvAPI_DRS_SetSetting 0x0005F543 (Low Latency Mode (panel state)) failed: NvAPI status -160'
        $t::StatusSettingNotFound | Should -Be -160
        $t.GetMethod('Set').ReturnType | Should -Be ([int])
    }

    It 'SetSetting giriş noktası seçimi: önce yeni 0x8A2CF5F5, işaretçi yoksa belgeli 0x577DD202, ikisi de yoksa 0' {
        $src = Get-FaiNativeSource -Name 'NvidiaDrs'
        if ($null -eq ('FaiWinOP.Native.NvidiaDrs' -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }
        $t = 'FaiWinOP.Native.NvidiaDrs' -as [type]
        $p = [IntPtr]::new(1)
        $z = [IntPtr]::Zero
        # PowerShell'de 0x8A2CF5F5 int32'ye taşar (negatif): onaltılık metinle karşılaştırılır.
        $ex = [uint32]2318202357
        ('0x{0:X8}' -f $ex) | Should -Be '0x8A2CF5F5'
        ('0x{0:X8}' -f $t::PickSetSetting($p, $p)) | Should -Be '0x8A2CF5F5'
        ('0x{0:X8}' -f $t::PickSetSetting($p, $z)) | Should -Be '0x8A2CF5F5'
        ('0x{0:X8}' -f $t::PickSetSetting($z, $p)) | Should -Be '0x577DD202'
        $t::PickSetSetting($z, $z) | Should -Be 0
        $t::EntryText($ex) | Should -Be 'NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)'
        $t::EntryText([uint32]0x577DD202) | Should -Be 'NvAPI_DRS_SetSetting entry 0x577DD202 (documented, 4 arguments)'
        $t::EntryText([uint32]0) | Should -Be ''
        # Fake sağlayıcının varsayılanı native metniyle aynı (taklit kaymasın).
        ([FakeNvidiaSettingsProvider]::new()).WriteEntry | Should -Be ($t::EntryText($ex))
        # Açılmadan giriş noktası yok.
        $t::Open((Join-Path $TestDrive 'yok\nvapi64.dll')) | Out-Null
        $t::SetSettingEntry | Should -Be ''
        # Yeni imza: 5 bağımsız değişken (son ikisi uint), çağrıda 0, 0; Set onu tercih eder, yoksa 4 bağımsız değişkenli eski.
        $src | Should -Match ([regex]::Escape('IdSetSettingEx = 0x8A2CF5F5'))
        $src | Should -Match 'delegate int SetSettingExFn\(IntPtr session, IntPtr profile, IntPtr setting, uint x, uint y\)'
        $src | Should -Match ([regex]::Escape('setSettingEx(session, profile, buffer, 0, 0) : setSetting(session, profile, buffer)'))
        # GetSetting değişmedi (yeni 0xEA99498D doğrulanmadı).
        $src | Should -Not -Match '0xEA99498D'
    }

    It 'NvAPI fonksiyon kimlikleri ve NVDRS_SETTING_V1 düzeni (nvapi_interface.h / nvapi.h) tek yerde, değişirse bilerek' {
        $src = Get-FaiNativeSource -Name 'NvidiaDrs'
        foreach ($pair in @('IdInitialize = 0x0150E828', 'IdGetErrorMessage = 0x6C2D048C', 'IdCreateSession = 0x0694D52E',
                'IdDestroySession = 0xDAD9CFF8', 'IdLoadSettings = 0x375DBD6B', 'IdSaveSettings = 0xFCBC7E14',
                'IdGetBaseProfile = 0xDA8466A0', 'IdGetSetting = 0x73BF8338', 'IdSetSetting = 0x577DD202',
                'IdDeleteProfileSetting = 0xE4A26362', 'StatusSettingNotFound = -160', 'SettingSize = 12320',
                'OffCurrentValue = 8220')) {
            $src | Should -Match ([regex]::Escape($pair))
        }
        # C# 5 (Windows PowerShell 5.1 Add-Type): metin enterpolasyonu, '?.', 'out var', nameof yok.
        $src | Should -Not -Match '\$"'
        $src | Should -Not -Match '\?\.'
        $src | Should -Not -Match 'out var '
        $src | Should -Not -Match 'nameof\('
    }

    It 'Windows sağlayıcısı: DLL yoksa neden döner, hata atmaz; okuma / yazma nedenle hata atar' {
        $p = [WindowsNvidiaSettingsProvider]::new()
        if (Test-Path -LiteralPath ([WindowsNvidiaSettingsProvider]::DllPath()) -PathType Leaf) {
            Set-ItResult -Skipped -Because 'bu makinede NVIDIA sürücüsü var (gerçek kartta denenmez)'
            return
        }
        $why = $p.GetUnavailableReason()
        $why | Should -Match 'nvapi(64)?\.dll not found'
        { $p.SetSetting(1, 1, 'x') } | Should -Throw '*NVIDIA settings unavailable*'
        { $p.GetSetting(1, 'x') } | Should -Throw '*NVIDIA settings unavailable*'
        $p.GetWriteEntry() | Should -Be ''
    }
}

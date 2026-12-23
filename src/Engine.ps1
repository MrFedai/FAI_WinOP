# Motor. Akış (docs/ROADMAP.md 2.1): profil → tweak'leri çöz (plan) → bütün onay soruları art arda (CollectAnswers)
# → kesintisiz uygulama (koşul → zaten uygun mu → toplanan onay → snapshot → uygula → doğrula) → rapor.
# Soru yalnız plan aşamasında sorulur; uygulama sırasında soru gerektiren yeni durum çıkarsa tweak atlanır. Elle adımı
# olan tweak'ler (ManualActionTypes: DefaultBrowser) çalıştırmanın en sonuna alınır.
#
#   -DryRun  hiçbir sağlayıcı yazma modunda çağrılmaz, BackupStore oturumu açılmaz, soru sorulmaz; rapor "ÖNİZLEME" olur.
#   -Undo    geri alınmamış son oturumun (ya da verilen oturumun) kayıtlarını TERS sırada Revert eder.
#            -Only ile yalnız seçili tweak'lerin kayıtları (bütün açık oturumlarda); oturumun kalanı açık kalır.
#   -Status  katalogdaki her tweak'in makinedeki durumu (Engine.Status): yalnız koşul + eylem Test'i, yazma yok.
# Profilin 'apps' listesi tweak'lerden ÖNCE (bildirim istisnaları, görev çubuğu sabitlemesi kurulu uygulama ister),
# uygulama kataloğundan (apps/catalog.json) üretilen 'app.<id>' tweak'leri
# olarak aynı yoldan işlenir. Oturum dosyası eylem başına bir kez, snapshot ile uygulamadan ÖNCE yazılır; eylem Apply
# sırasında snapshot'ına günlük eklediyse (App) Apply'dan sonra (hata verse de) bir kez daha yazılır, eklemediyse yazılmaz.
# Devam (ResumeSessionId, yeniden başlatma sonrası RunOnce): yarıda kalan oturum BackupStore.Load denetiminden geçer
# ve geri alınmamışsa ona eklenir; değilse uyarıyla yeni oturum açılır. Açılan oturumun kimliği devam komutuna
# (-Session) yazılır: tek -Undo hepsini geri alır.
# -Undo kayıt başına ilerler: geri alınan kayıt hemen işaretlenir, başarısız kayıt oturumu açık bırakır (yeniden
# -Undo yalnız kalanları dener). SkipFailed ya da (etkileşimli kipte) onay: hatalılar atlanır, oturum kapanır.
# Görünüm tweak'leri (Refresh: Shell, Desktop, Settings, StartMenu) uygulanınca / geri alınınca kabuk yenilemesi
# çalıştırmanın SONUNDA, türü başına bir kez yapılır (Gezgin bir kez yeniden başlar). Profilin 'layout' bölümü
# tweak'lerden SONRA 'layout.profile' tweak'i olarak işlenir (ConvertTo-FaiLayoutTweak).
# 'First' işaretli profil tweak'leri (system.restore-point) uygulamalardan da ÖNCE işlenir. 'Tool' tweak'leri
# (refresh.reboot-to-bios) profille otomatik çalışmaz: AllowTools (menü / -Only, Faz 8) yoksa atlanır. 'AlwaysConfirm'
# tweak'lerinde profil autoConfirm'i işlemez, -Unattended'da atlanır. Eylemin 'When' koşulu sağlanmıyorsa o eylem bu
# makinede yok sayılır (hepsi yok sayılırsa tweak ZATEN UYGUN).
# Doğrulama: her eylemin Apply'ından sonra Test yeniden çalışır (VerifyAfterApply $false olan eylemler hariç). Tutmayan
# ya da denetlenemeyen eylem tweak'i 'Partial' yapar (neden raporda); hata sayılmaz, kalan eylemler uygulanır.
# Apply'ın bilerek atladığı eylem (ActionBase.Skipped dolu: NVIDIA sürücüsü ayarı tanımıyor) de 'Partial' yapar
# (neden: '<n> applied, <k> skipped: ...'); doğrulanmaz, kalan eylemler uygulanır.
# Tek tweak'in hatası diğerlerini durdurmaz; hata raporda 'Failed' olur. Yarım kalan tweak'in snapshot'ları oturumda
# durur, -Undo onları da geri alır.

class Engine {
    [ExecutionContext] $Ctx
    # Id → Tweak
    [hashtable] $Catalog
    # Uygulama kimliği → katalog kaydı (Import-FaiAppCatalog); profilde apps yoksa boş kalabilir.
    [hashtable] $AppCatalog = @{}
    [BackupSession] $Session
    # Bu çalıştırmada istenen kabuk yenilemeleri (Get-FaiRefreshKind adları).
    [System.Collections.Generic.List[string]] $PendingRefresh = (New-Object 'System.Collections.Generic.List[string]')
    # Yenilemeden sonra yeniden okunacak değerler (ActionBase.RecheckAfterRefresh): @{ Id; Action; Index; Kinds; Snapshot
    # (geri almada; uygulamada $null); Row; Sess; Problem }.
    [System.Collections.ArrayList] $Recheck = (New-Object System.Collections.ArrayList)
    # Araç tweak'lerine (Tool) izin: menü / -Only (Faz 8). Profil çalıştırmasında $false.
    [bool] $AllowTools = $false
    # Devam: yarıda kalan bu oturuma eklenir (CLI -Session ile -Profile / -Only). Boşsa yeni oturum.
    [string] $ResumeSessionId = ''
    # Çalıştırma başında toplanan onay yanıtları: tweak Id → RiskDecision (CollectAnswers).
    [hashtable] $Answers = @{}

    Engine([ExecutionContext] $Ctx, [hashtable] $Catalog) {
        $this.Ctx = $Ctx
        $this.Catalog = $Catalog
    }

    [Reporter] Run([Profile] $FaiProfile) {
        $report = [Reporter]::new()
        if ($this.Ctx.DryRun) { $report.Heading = "Profile '$($FaiProfile.Name)' — PREVIEW (dry run, nothing changed)" }
        else { $report.Heading = "Profile '$($FaiProfile.Name)' — apply" }
        $this.Ctx.Logger.Info($report.Heading)
        $this.Session = $null
        $this.PendingRefresh.Clear()
        $this.Recheck.Clear()
        $this.Ctx.ProtectedAppx = $this.ProtectedAppxFor($FaiProfile)

        # 1) plan: çalışacak tweak'ler sırasıyla çözülür (çözülemeyen kalem Error taşır, uygulamada 'Failed' olur)
        $items = New-Object System.Collections.ArrayList
        $firstIds = New-Object 'System.Collections.Generic.List[string]'
        foreach ($entry in $FaiProfile.Tweaks) {
            $id = [string]$entry['Id']
            if (-not $this.Catalog.ContainsKey($id) -or -not $this.Catalog[$id].First) { continue }
            $firstIds.Add($id)
            [void]$items.Add($this.PlanCatalogTweak($id, $entry['Params']))
        }
        foreach ($app in $FaiProfile.Apps) {
            $id = 'app.' + [string]$app['Id']
            $item = @{ Id = $id; Title = $id; Tweak = $null; Error = '' }
            try {
                if (-not $this.AppCatalog.ContainsKey([string]$app['Id'])) { $item['Error'] = 'Not in the app catalog' }
                else { $item['Tweak'] = ConvertTo-FaiAppTweak -App $this.AppCatalog[[string]$app['Id']] -KeepAutostart ([bool]$app['KeepAutostart']) }
            }
            catch { $item['Error'] = $_.Exception.Message }
            [void]$items.Add($item)
        }
        foreach ($entry in $FaiProfile.Tweaks) {
            $id = [string]$entry['Id']
            if ($firstIds.Contains($id)) { continue }
            [void]$items.Add($this.PlanCatalogTweak($id, $entry['Params']))
        }
        if (@($FaiProfile.Games).Count -gt 0) {
            $item = @{ Id = 'gaming.per-game'; Title = 'gaming.per-game'; Tweak = $null; Error = '' }
            try {
                $sys = $this.Ctx.SystemInfo
                $item['Tweak'] = ConvertTo-FaiGamesTweak -Games @($FaiProfile.Games) -Logical $sys.GetLogicalProcessorCount() -Cores $sys.GetCoreCount()
            }
            catch { $item['Error'] = $_.Exception.Message }
            [void]$items.Add($item)
        }
        if ($null -ne $FaiProfile.Layout -and $FaiProfile.Layout.Count -gt 0) {
            $item = @{ Id = 'layout.profile'; Title = 'layout.profile'; Tweak = $null; Error = '' }
            try { $item['Tweak'] = ConvertTo-FaiLayoutTweak -Layout $FaiProfile.Layout }
            catch { $item['Error'] = $_.Exception.Message }
            [void]$items.Add($item)
        }
        # 2) sorular → 3) kesintisiz uygulama
        $this.Execute($FaiProfile, $items, $report)
        return $report
    }

    # Kataloğdaki tweak'i profil parametreleriyle çözer: @{ Id; Title; Tweak; Error }.
    hidden [hashtable] PlanCatalogTweak([string] $Id, [hashtable] $Overrides) {
        $item = @{ Id = $Id; Title = $Id; Tweak = $null; Error = '' }
        if (-not $this.Catalog.ContainsKey($Id)) {
            $item['Error'] = 'No such tweak in the catalog'
            return $item
        }
        # parametre geçersiz kılmaları uygulanır, eylemler yeniden doğrulanır
        try { $item['Tweak'] = $this.Catalog[$Id].WithParams($Overrides) }
        catch { $item['Error'] = $_.Exception.Message }
        return $item
    }

    # Planlanmış kalemler: elle adımı olan tweak'ler (ManualActionTypes) sona alınır, bütün onay soruları art arda
    # sorulur (CollectAnswers), sonra hepsi soru sormadan uygulanır; en sonda kabuk yenilemesi.
    hidden [void] Execute([Profile] $FaiProfile, [System.Collections.ArrayList] $Items, [Reporter] $Report) {
        $ordered = New-Object System.Collections.ArrayList
        $manual = New-Object System.Collections.ArrayList
        foreach ($item in $Items) {
            if ($null -ne $item['Tweak'] -and [Engine]::HasManualStep($item['Tweak'])) { [void]$manual.Add($item) }
            else { [void]$ordered.Add($item) }
        }
        foreach ($item in $manual) { [void]$ordered.Add($item) }

        $this.CollectAnswers($FaiProfile, $ordered)

        foreach ($item in $ordered) {
            $id = [string]$item['Id']
            if ($null -eq $item['Tweak']) {
                [void]$Report.Add($id, [string]$item['Title'], 'Failed', [string]$item['Error'], [string[]]@())
                $this.Ctx.Logger.Error("${id}: $($item['Error'])")
                continue
            }
            try { $this.ProcessResolved($FaiProfile, $item['Tweak'], $Report) }
            catch {
                [void]$Report.Add($id, [string]$item['Title'], 'Failed', $_.Exception.Message, [string[]]@())
                $this.Ctx.Logger.Error("${id}: $($_.Exception.Message)")
            }
        }
        $this.RunRefresh($Report)
        foreach ($rec in $this.RecheckWritten($Report)) {
            $text = 'action {0} ({1}) not in effect after shell refresh: {2}' -f ($rec['Index'] + 1), $rec['Action'].Type, $rec['Problem']
            $row = $Report.Find([string]$rec['Id'])
            if ($null -eq $row) { continue }
            if ($row.Status -eq 'Applied') { $row.Status = 'Partial' }
            $row.Reason = (@($row.Reason, $text) | Where-Object { $_ }) -join '; '
        }
        $this.Ctx.Logger.Info($Report.Summary())
    }

    # Kullanıcının elle yapması gereken adım (Ayarlar'da tıklama) içeren tweak: çalıştırmanın en sonuna alınır.
    static [string[]] $ManualActionTypes = @('DefaultBrowser')

    static [bool] HasManualStep([Tweak] $Tweak) {
        foreach ($a in $Tweak.Actions) { if ([Engine]::ManualActionTypes -contains [string]$a.Type) { return $true } }
        return $false
    }

    # Plan aşaması: soru gerektiren her tweak için tek satır soru (RiskPolicy.Ask), uygulamadan ÖNCE ve art arda.
    # Sorulmaz: Safe, autoConfirm'li Caution, zaten uygun, koşulu tutmayan, araç (izinsiz), -DryRun, -Unattended.
    # Yanıtlar Answers'a (Id → RiskDecision) yazılır; ProcessResolved soru sormadan onları kullanır.
    hidden [void] CollectAnswers([Profile] $FaiProfile, [System.Collections.ArrayList] $Items) {
        $this.Answers = @{}
        $cx = $this.Ctx
        if ($cx.DryRun -or $cx.Unattended -or $null -eq $cx.Prompt) { return }
        $legend = $false
        foreach ($item in $Items) {
            $tweak = $item['Tweak']
            if ($null -eq $tweak) { continue }
            $Id = $tweak.Id
            if ($this.Answers.ContainsKey($Id)) { continue }
            if ($tweak.Tool -and -not $this.AllowTools) { continue }
            $autoConfirm = $FaiProfile.IsAutoConfirmed($Id) -and -not $tweak.AlwaysConfirm
            if (-not ([RiskPolicy]::Decide($cx, $tweak.Risk, $autoConfirm)).NeedsAnswer) { continue }
            # Koşul ya da denetim okunamıyorsa soru yine sorulur (karar uygulama aşamasındaki denetimde verilir).
            $pending = $null
            try {
                if ($tweak.FirstFailedCondition($cx.SystemInfo)) { continue }
                $pending = $this.CheckActions($tweak)['Pending']
                if ($pending.Count -eq 0) { continue }
            }
            catch { $cx.Logger.Info("${Id}: could not be checked before asking: $($_.Exception.Message)") }
            # 'l' tablosu: bloat'ta bekleyen eylemlerin önizlemesi (kaldırılacak paketler).
            $details = New-Object 'System.Collections.Generic.List[string]'
            if ($tweak.Category -eq 'bloat' -and $null -ne $pending) {
                foreach ($i in $pending) {
                    try { $details.Add($tweak.Actions[$i].Preview($cx)) }
                    catch { $details.Add(('action {0} ({1}): {2}' -f ($i + 1), $tweak.Actions[$i].Type, $_.Exception.Message)) }
                }
            }
            if (-not $legend) {
                $cx.Prompt.WriteLine('Questions first, then everything runs without stopping. Enter/Y = apply, N = skip, i = details, l = package list.', '')
                $legend = $true
            }
            $answer = [RiskPolicy]::Ask($cx, $tweak.Risk, $tweak.Title, $tweak.Description, $tweak.Confirm, $details.ToArray())
            $this.Answers[$Id] = $answer
            $cx.Logger.Info("${Id}: $($answer.Reason)")
        }
    }

    # Profil dışı, kod içinde üretilmiş tweak'leri (ör. -UpdatesOn / -UpdatesOff) aynı yoldan işler: koşul, onay,
    # yedek oturumu ('Name' adıyla), rapor, kabuk yenilemesi. -Undo bu oturumu da geri alır.
    [Reporter] RunTweaks([string] $Name, [Tweak[]] $Tweaks) {
        $report = [Reporter]::new()
        if ($this.Ctx.DryRun) { $report.Heading = "$Name — PREVIEW (dry run, nothing changed)" }
        else { $report.Heading = $Name }
        $this.Ctx.Logger.Info($report.Heading)
        $this.Session = $null
        $this.PendingRefresh.Clear()
        $this.Recheck.Clear()
        $p = [Profile]::new()
        $p.Name = $Name
        $items = New-Object System.Collections.ArrayList
        foreach ($t in $Tweaks) { [void]$items.Add(@{ Id = $t.Id; Title = $t.Title; Tweak = $t; Error = '' }) }
        $this.Execute($p, $items, $report)
        return $report
    }

    hidden [void] AddRefresh([string[]] $Kinds) {
        foreach ($k in @($Kinds)) { if ($k -and -not $this.PendingRefresh.Contains([string]$k)) { $this.PendingRefresh.Add([string]$k) } }
    }

    # İstenen yenilemeler sabit sırayla (Desktop, Settings, StartMenu, Shell); hata rapora 'refresh.<tür>' olarak girer.
    hidden [void] RunRefresh([Reporter] $Report) {
        if ($this.Ctx.DryRun -or $this.PendingRefresh.Count -eq 0) { return }
        foreach ($kind in (Get-FaiRefreshKind)) {
            if ($this.PendingRefresh.Contains($kind)) { $this.RefreshOne([string]$kind, $Report) }
        }
        $this.PendingRefresh.Clear()
    }

    hidden [void] RefreshOne([string] $Kind, [Reporter] $Report) {
        try {
            $this.Ctx.Desktop.Refresh($Kind)
            $this.Ctx.Logger.Info("shell refreshed: $Kind")
        }
        catch {
            [void]$Report.Add('refresh.' + $Kind.ToLowerInvariant(), "Shell refresh: $Kind", 'Failed', $_.Exception.Message, [string[]]@())
            $this.Ctx.Logger.Error("shell refresh failed (${Kind}): $($_.Exception.Message)")
        }
    }

    # Yenilemeden sonra denetlenecek değeri kaydeder. Aynı değeri daha önce yazan kayıt düşer (yalnız son yazan geçerli)
    # ve döndürülür; yoksa $null.
    hidden [hashtable] TrackRecheck([hashtable] $Record) {
        $key = [string]$Record['Action'].RecheckKey()
        $old = $null
        foreach ($r in $this.Recheck) { if ([string]$r['Action'].RecheckKey() -eq $key) { $old = $r; break } }
        if ($null -ne $old) { $this.Recheck.Remove($old) }
        [void]$this.Recheck.Add($Record)
        return $old
    }

    # Değer tutuyor mu (salt okunur). Tutmuyorsa / okunamıyorsa neden Record.Problem'e yazılır.
    hidden [bool] RecheckHolds([hashtable] $Record) {
        $Record['Problem'] = ''
        try {
            $ok = $false
            if ($null -eq $Record['Snapshot']) { $ok = $Record['Action'].Test($this.Ctx) }
            else { $ok = $Record['Action'].IsReverted($this.Ctx, [hashtable]$Record['Snapshot']) }
            if (-not $ok) { $Record['Problem'] = 'the shell changed the value back twice' }
        }
        catch { $Record['Problem'] = $_.Exception.Message }
        return (-not $Record['Problem'])
    }

    # Yenilemeden sonra yazılan / geri alınan değerler yeniden okunur; tutmayan BİR kez daha yazılır, kabuk bir kez daha
    # yenilenir. Döndürür: ikinci denemeden sonra da tutmayan kayıtlar (Problem dolu).
    hidden [hashtable[]] RecheckWritten([Reporter] $Report) {
        $bad = New-Object 'System.Collections.Generic.List[hashtable]'
        foreach ($rec in $this.Recheck) { if (-not $this.RecheckHolds($rec)) { $bad.Add($rec) } }
        if ($bad.Count -eq 0) { return [hashtable[]]@() }
        $shell = $false
        foreach ($rec in $bad) {
            try {
                if ($null -eq $rec['Snapshot']) { $rec['Action'].Apply($this.Ctx) }
                else { $rec['Action'].Revert($this.Ctx, [hashtable]$rec['Snapshot']) }
                $this.Ctx.Logger.Warn(('{0}: value did not survive the shell refresh, written once more: {1}' -f $rec['Id'], $rec['Action'].RecheckKey()))
            }
            catch { $this.Ctx.Logger.Warn(('{0}: value did not survive the shell refresh and could not be written again: {1}' -f $rec['Id'], $_.Exception.Message)) }
            if (@($rec['Kinds']) -contains 'Shell') { $shell = $true }
        }
        if ($shell) { $this.RefreshOne('Shell', $Report) }
        $left = New-Object 'System.Collections.Generic.List[hashtable]'
        foreach ($rec in $bad) {
            if ($this.RecheckHolds($rec)) { continue }
            $left.Add($rec)
            $this.Ctx.Logger.Error(('{0}: {1}: {2}' -f $rec['Id'], $rec['Action'].RecheckKey(), $rec['Problem']))
        }
        return $left.ToArray()
    }

    # Sabit korunan liste + profildeki uygulamaların katalogdaki Appx adları (bloat.remove onlara dokunmaz).
    [string[]] ProtectedAppxFor([Profile] $FaiProfile) {
        $list = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in @((Get-FaiBloatProtected).Keys)) { $list.Add([string]$k) }
        foreach ($app in $FaiProfile.Apps) {
            $entry = $this.AppCatalog[[string]$app['Id']]
            if ($null -eq $entry -or -not $entry.Contains('appxNames')) { continue }
            foreach ($n in @($entry['appxNames'])) { if ($list -notcontains [string]$n) { $list.Add([string]$n) } }
        }
        return $list.ToArray()
    }

    # Tek tweak: koşul → zaten uygun mu → onay (çalıştırma başında toplanan yanıt; burada soru sorulmaz) → uygula.
    hidden [void] ProcessResolved([Profile] $FaiProfile, [Tweak] $tweak, [Reporter] $Report) {
        # Yerel değişken adları sınıf özelliklerinden (Ctx, Session) farklı olmalı: aynı adı atamak ayrıştırma hatası.
        $cx = $this.Ctx
        $Id = $tweak.Id

        if ($tweak.Tool -and -not $this.AllowTools) {
            [void]$Report.Add($Id, $tweak.Title, 'Skipped', 'Tool: does not run automatically with a profile (use the menu / -Only)', [string[]]@())
            $cx.Logger.Info("${Id}: skipped (tool)")
            return
        }

        # 2) koşullar
        $failedCondition = $tweak.FirstFailedCondition($cx.SystemInfo)
        if ($failedCondition) {
            [void]$Report.Add($Id, $tweak.Title, 'Skipped', "Condition not met: $failedCondition", [string[]]@())
            $cx.Logger.Info("${Id}: skipped, condition not met ($failedCondition)")
            return
        }

        # 3) hedef durum zaten sağlanıyorsa soru sormadan geç; eylemleri yapacak araç bu makinede yoksa atla (hata değil)
        $check = $this.CheckActions($tweak)
        $pending = $check['Pending']
        if ($pending.Count -eq 0) {
            if ($check['Applicable'] -eq 0 -and $check['Unavailable'].Count -gt 0) {
                $why = 'Not available on this machine: ' + ($check['Unavailable'] -join '; ')
                [void]$Report.Add($Id, $tweak.Title, 'Skipped', $why, [string[]]@())
                $cx.Logger.Info("${Id}: skipped ($why)")
                return
            }
            [void]$Report.Add($Id, $tweak.Title, 'UpToDate', '', [string[]]@())
            return
        }

        # 4) risk politikası / onay
        # AlwaysConfirm: autoConfirm işlemez; etkileşimsiz kipte soru sorulamayacağı için atlanır.
        if ($tweak.AlwaysConfirm -and $tweak.Risk -ne 'Safe' -and $cx.Unattended) {
            [void]$Report.Add($Id, $tweak.Title, 'Skipped', 'Asks every run: not applied in -Unattended mode (autoConfirm does not apply)', [string[]]@())
            $cx.Logger.Info("${Id}: skipped (asks every run, Unattended)")
            return
        }
        $autoConfirm = $FaiProfile.IsAutoConfirmed($Id) -and -not $tweak.AlwaysConfirm
        $decision = [RiskPolicy]::Decide($cx, $tweak.Risk, $autoConfirm)
        if ($decision.NeedsAnswer) {
            # Soru çalıştırma başında soruldu; sorulmadıysa (planda uygundu / koşul tutmuyordu, önceki bir tweak
            # değiştirdi) çalıştırmanın ortasında sorulmaz: atlanır, yeniden çalıştırınca sorulur.
            if ($this.Answers.ContainsKey($Id)) { $decision = $this.Answers[$Id] }
            else { $decision.Reason = 'Not confirmed: needed confirmation only after the run started (run again to be asked)' }
        }
        if (-not $decision.Apply) {
            [void]$Report.Add($Id, $tweak.Title, 'Skipped', $decision.Reason, [string[]]@())
            $cx.Logger.Info("${Id}: skipped ($($decision.Reason))")
            return
        }

        # 5a) dry-run: yalnız okuyarak değişiklik listesi
        if ($cx.DryRun) {
            $preview = New-Object 'System.Collections.Generic.List[string]'
            foreach ($i in $pending) { $preview.Add($tweak.Actions[$i].Preview($cx)) }
            $reason = ''
            if ($decision.Prompted) { $reason = $decision.Reason }
            [void]$Report.Add($Id, $tweak.Title, 'Planned', $reason, $preview.ToArray())
            return
        }

        # 5b) gerçek uygulama: her eylem için snapshot → (diske yaz) → uygula
        if ($null -eq $this.Session) { $this.Session = $this.OpenSession($FaiProfile.Name, $Report) }
        $lines = New-Object 'System.Collections.Generic.List[string]'
        $unverified = New-Object 'System.Collections.Generic.List[string]'
        # Apply'ın bilerek atladığı eylemler (ActionBase.Skipped): hata değil, tweak 'Partial'.
        $skipped = New-Object 'System.Collections.Generic.List[string]'
        $applied = 0
        for ($i = 0; $i -lt $tweak.Actions.Count; $i++) {
            $action = $tweak.Actions[$i]
            if (-not $action.Applies($cx.SystemInfo)) { continue }
            # İlk bekleyen eylemden öncekiler denetimde uygundu (ya da aracı yok): yalnız 'zaten öyle' satırı.
            if ($i -lt $pending[0]) {
                if ($check['Current'].Contains($i) -and $action.UpToDateLine()) { $lines.Add($action.UpToDateLine()) }
                continue
            }
            # Denetimde uygun görünen eylemi önceki bir eylemin yan etkisi bozmuş olabilir (Edge kaldırıcısı
            # microsoft-edge sınıfını siler): uygulamadan hemen önce yeniden denetlenir.
            if (-not $pending.Contains($i) -and $action.Test($cx)) {
                if ($action.UpToDateLine()) { $lines.Add($action.UpToDateLine()) }
                continue
            }
            $snapshot = $action.Snapshot($cx)
            $this.Session.AddEntry($Id, $i, $action.Definition, $snapshot, $tweak.Refresh)
            # Yarıda kalsa da (hata) değişen görünüm yenilensin.
            $this.AddRefresh($tweak.Refresh)
            $before = ConvertTo-Json -InputObject $snapshot -Depth 20 -Compress
            $action.Skipped = ''
            try { $action.Apply($cx) }
            finally {
                # Apply snapshot'a günlük eklediyse (App) yeniden yazılır; çoğu eylemde ikinci tam yazım olmaz.
                if ((ConvertTo-Json -InputObject $snapshot -Depth 20 -Compress) -ne $before) { $this.Session.Save() }
            }
            if ($action.Skipped) {
                # Hiçbir şey yazılmadı: doğrulanmaz; snapshot kaydı kalır (geri alma o anki durumu korur, zararsız).
                $lines.Add(('skipped: {0} ({1})' -f $action.Describe(), $action.Skipped))
                $skipped.Add(('action {0} ({1}): {2}' -f ($i + 1), $action.Type, $action.Skipped))
                $cx.Logger.Warn(('{0}: action {1} ({2}) skipped: {3}' -f $Id, ($i + 1), $action.Type, $action.Skipped))
                continue
            }
            $applied++
            $lines.Add($action.Describe())
            $problem = $this.VerifyAction($action, $i)
            if ($problem) { $unverified.Add($problem) }
            elseif ($action.RecheckAfterRefresh()) {
                [void]$this.TrackRecheck(@{ Id = $Id; Action = $action; Index = $i; Kinds = $tweak.Refresh; Snapshot = $null; Problem = '' })
            }
        }
        $status = 'Applied'
        if ($unverified.Count -gt 0 -or $skipped.Count -gt 0) { $status = 'Partial' }
        $parts = New-Object 'System.Collections.Generic.List[string]'
        if ($skipped.Count -gt 0) { $parts.Add(('{0} applied, {1} skipped: {2}' -f $applied, $skipped.Count, ($skipped -join '; '))) }
        foreach ($u in $unverified) { $parts.Add($u) }
        $reason = $parts -join '; '
        [void]$Report.Add($Id, $tweak.Title, $status, $reason, $lines.ToArray())
        if ($reason) { $cx.Logger.Info("${Id}: partial ($reason)") }
        else { $cx.Logger.Info("${Id}: applied ($applied actions)") }
    }

    # Uygulanan eylem etkili mi (salt okunur). Etkiliyse (ya da eylem muafsa) boş metin, değilse raporda yazılacak neden.
    hidden [string] VerifyAction([ActionBase] $Action, [int] $Index) {
        if (-not $Action.VerifyAfterApply()) { return '' }
        try {
            if ($Action.Test($this.Ctx)) { return '' }
        }
        catch { return ('action {0} ({1}) could not be verified after apply: {2}' -f ($Index + 1), $Action.Type, $_.Exception.Message) }
        $msg = ('action {0} ({1}) not in effect after apply' -f ($Index + 1), $Action.Type)
        # Hangi denetimin tutmadığı (App: kurulu değil / otomatik başlatma açık ...); okunamazsa neden yazılmaz.
        $why = ''
        try { $why = [string]$Action.NotInEffectReason($this.Ctx) }
        catch { $why = '' }
        if ($why) { $msg += ': ' + $why }
        return $msg
    }

    # Eylemleri denetler (salt okunur: yalnız Test). @{ Applicable = <bu makinede geçerli eylem sayısı>;
    # Pending = <hedef durumu sağlanmayan eylemlerin sıra numaraları>; Unavailable = <aracı olmadığı için yok sayılan
    # eylemlerin nedenleri (tekrarsız)>; Current = <hedef durumu zaten sağlanan eylemlerin sıra numaraları> }.
    # Denetlenemeyen eylem hata fırlatır.
    hidden [hashtable] CheckActions([Tweak] $tweak) {
        $applicable = 0
        $pending = New-Object 'System.Collections.Generic.List[int]'
        $current = New-Object 'System.Collections.Generic.List[int]'
        $unavailable = New-Object 'System.Collections.Generic.List[string]'
        for ($i = 0; $i -lt $tweak.Actions.Count; $i++) {
            # Eylem düzeyi koşul (When) sağlanmıyorsa eylem bu makinede yok sayılır.
            if (-not $tweak.Actions[$i].Applies($this.Ctx.SystemInfo)) { continue }
            # Eylemi yapacak araç yoksa (ör. NVIDIA NvAPI) eylem de yok sayılır; neden rapora / duruma gider.
            $why = ''
            try { $why = [string]$tweak.Actions[$i].Unavailable($this.Ctx) }
            catch { $why = ('action {0} ({1}): {2}' -f ($i + 1), $tweak.Actions[$i].Type, $_.Exception.Message) }
            if ($why) {
                if (-not $unavailable.Contains($why)) { $unavailable.Add($why) }
                continue
            }
            $applicable++
            # Hata iletisinde hangi eylemin denetiminde patladığı görünsün (gerçek makinede teşhis için).
            try { $ok = $tweak.Actions[$i].Test($this.Ctx) }
            catch { throw ('action {0} ({1}) could not be checked: {2}' -f ($i + 1), $tweak.Actions[$i].Type, $_.Exception.Message) }
            if ($ok) { $current.Add($i) }
            else { $pending.Add($i) }
        }
        return @{ Applicable = $applicable; Pending = $pending; Unavailable = $unavailable; Current = $current }
    }

    # Katalogdaki her tweak'in durumu (Id sıralı): @{ Id; State; InProfile; Reason }. State: Applied | Partial |
    # NotApplied | NotApplicable (koşul dışı) | Unknown (okunamadı; Reason hata iletisi). Profildeki tweak profilin
    # parametreleriyle denetlenir. Salt okunur: soru, yedek oturumu, yazma yok.
    [hashtable[]] Status([Profile] $FaiProfile) { return $this.Status($FaiProfile, [string[]]@()) }

    # DetailIds'teki tweak'lerin satırına Detail (string[]) eklenir: eylem başına ActionBase.StatusLine (boşsa satır yok;
    # NvidiaDrs: ayar başına kimlik, ad, sürücüdeki değer, hedef). Tanı için -Status -Only; salt okunur.
    [hashtable[]] Status([Profile] $FaiProfile, [string[]] $DetailIds) {
        $inProfile = @{}
        foreach ($entry in $FaiProfile.Tweaks) { $inProfile[[string]$entry['Id']] = $entry['Params'] }
        $this.Ctx.ProtectedAppx = $this.ProtectedAppxFor($FaiProfile)

        $rows = New-Object 'System.Collections.Generic.List[hashtable]'
        foreach ($id in @($this.Catalog.Keys | Sort-Object)) {
            $row = @{ Id = [string]$id; State = 'Unknown'; InProfile = $inProfile.ContainsKey($id); Reason = '' }
            try {
                $tweak = $this.Catalog[$id]
                if ($row['InProfile']) { $tweak = $tweak.WithParams($inProfile[$id]) }
                $failedCondition = $tweak.FirstFailedCondition($this.Ctx.SystemInfo)
                if ($failedCondition) {
                    $row['State'] = 'NotApplicable'
                    $row['Reason'] = "Condition not met: $failedCondition"
                }
                else {
                    $check = $this.CheckActions($tweak)
                    if ($check['Applicable'] -eq 0) {
                        $row['State'] = 'NotApplicable'
                        $row['Reason'] = 'No action applies on this machine'
                        if ($check['Unavailable'].Count -gt 0) { $row['Reason'] = 'Not available on this machine: ' + ($check['Unavailable'] -join '; ') }
                    }
                    elseif ($check['Pending'].Count -eq 0) { $row['State'] = 'Applied' }
                    elseif ($check['Pending'].Count -lt $check['Applicable']) { $row['State'] = 'Partial' }
                    else { $row['State'] = 'NotApplied' }
                }
            }
            catch {
                $row['Reason'] = $_.Exception.Message
                $this.Ctx.Logger.Info("${id}: state unknown: $($_.Exception.Message)")
            }
            if (@($DetailIds) -contains $id) { $row['Detail'] = $this.StatusDetail($this.Catalog[$id], $inProfile, [string]$id) }
            $rows.Add($row)
        }
        return $rows.ToArray()
    }

    # Tweak'in eylem başına tanı satırları (StatusLine; koşulu bu makinede tutmayan eylem yok). Eylemin kendi okuma
    # hatası satırı düşürmez: 'action N (Tür) could not be read: <ileti>'. Salt okunur.
    hidden [string[]] StatusDetail([Tweak] $Tweak, [hashtable] $InProfile, [string] $Id) {
        $out = New-Object 'System.Collections.Generic.List[string]'
        $t = $Tweak
        if ($InProfile.ContainsKey($Id)) { $t = $Tweak.WithParams($InProfile[$Id]) }
        for ($i = 0; $i -lt $t.Actions.Count; $i++) {
            $action = $t.Actions[$i]
            $line = ''
            try {
                if (-not $action.Applies($this.Ctx.SystemInfo)) { continue }
                $line = $action.StatusLine($this.Ctx)
            }
            catch { $line = ('action {0} ({1}) could not be read: {2}' -f ($i + 1), $action.Type, $_.Exception.Message) }
            if ($line) { $out.Add($line) }
        }
        return $out.ToArray()
    }

    # Uygulama oturumu: devam kimliği güvenilir ve geri alınmamış oturumu gösteriyorsa o, yoksa yeni oturum.
    # Kimlik devam komutuna (ResumeCommand) yazılır: yeniden başlatma sonrası aynı oturuma eklenir.
    hidden [BackupSession] OpenSession([string] $Name, [Reporter] $Report) {
        $cx = $this.Ctx
        $opened = $null
        if ($this.ResumeSessionId) {
            $why = ''
            try {
                $found = $cx.Backup.Load($this.ResumeSessionId)
                if ($found.IsUndone()) { $why = 'already reverted' }
                else { $opened = $found }
            }
            catch { $why = $_.Exception.Message }
            if ($null -ne $opened) { $cx.Logger.Info("resume: adding entries to session $($opened.Id)") }
            else {
                $msg = "resume session $($this.ResumeSessionId) not used ($why); new session opened"
                $cx.Logger.Warn($msg)
                [void]$Report.Add('(backup)', 'Resume session not used', 'Skipped', $msg, [string[]]@())
            }
        }
        if ($null -eq $opened) { $opened = $cx.Backup.BeginSession($Name) }
        if ($cx.ResumeCommand) {
            $cx.ResumeCommand = ($cx.ResumeCommand -replace ' -Session "[^"]*"', '') + (' -Session "{0}"' -f $opened.Id)
        }
        return $opened
    }

    # SessionId boşsa geri alınmamış son oturum.
    [Reporter] Undo([string] $SessionId) { return $this.Undo($SessionId, $false, [string[]]@()) }

    [Reporter] Undo([string] $SessionId, [bool] $SkipFailed) { return $this.Undo($SessionId, $SkipFailed, [string[]]@()) }

    # SkipFailed: geri alınamayan kayıtlar atlanır, oturum kapanır. Verilmezse etkileşimli kipte sorulur;
    # -Unattended'da sorulmaz, oturum açık kalır (yeniden -Undo yalnız kalanları dener).
    # Only (-Undo -Only): yalnız bu tweak kimliklerinin kayıtları ters sırada geri alınır, oturumun kalanı açık kalır.
    # SessionId yoksa geri alınmamış BÜTÜN oturumlar yeniden eskiye taranır (profil birkaç kez uygulandıysa en eski
    # snapshot'a kadar döner); SessionId verilirse yalnız o oturum. Oturum bütün kayıtları bitince kapanır.
    [Reporter] Undo([string] $SessionId, [bool] $SkipFailed, [string[]] $Only) {
        $report = [Reporter]::new()
        $cx = $this.Ctx
        $this.PendingRefresh.Clear()
        $this.Recheck.Clear()
        $selected = [string[]]@($Only | Where-Object { $_ } | Select-Object -Unique)
        $selective = $selected.Count -gt 0
        $sessions = New-Object System.Collections.ArrayList
        if ($SessionId) { [void]$sessions.Add($cx.Backup.Load($SessionId)) }
        elseif ($selective) { foreach ($s in $cx.Backup.GetOpen()) { [void]$sessions.Add($s) } }
        else {
            $latest = $cx.Backup.GetLatest()
            if ($null -ne $latest) { [void]$sessions.Add($latest) }
        }
        foreach ($w in $cx.Backup.Warnings) {
            $cx.Logger.Warn($w)
            [void]$report.Add('(backup)', 'Backup session not used (untrusted or corrupt)', 'Skipped', $w, [string[]]@())
        }

        if ($sessions.Count -eq 0 -and -not $selective) {
            $report.Heading = 'Undo'
            [void]$report.Add('(session)', 'No session to undo', 'Skipped', '', [string[]]@())
            return $report
        }
        $what = ''
        if ($selective) {
            $what = 'Selected tweaks ({0})' -f ($selected -join ', ')
            if ($SessionId) { $what = 'Session {0}, selected tweaks ({1})' -f $SessionId, ($selected -join ', ') }
            elseif ($sessions.Count -ne 1) { $what += (', {0} open sessions' -f $sessions.Count) }
        }
        else { $what = 'Session {0}' -f $sessions[0].Id }
        if ($cx.DryRun) { $report.Heading = "$what — undo PREVIEW (dry run, nothing changed)" }
        else { $report.Heading = "$what — undo (in reverse order)" }
        $cx.Logger.Info($report.Heading)

        $doneBefore = 0
        # Kimlik → 'pending' (geri alınacak kaydı vardı) / 'done' (yalnız önceden geri alınmış kaydı vardı).
        $found = @{}
        # Oturum başına başarısız kayıtlar: @{ Session; Indexes }.
        $failures = New-Object System.Collections.ArrayList
        $failedRows = New-Object System.Collections.ArrayList
        $touched = New-Object System.Collections.ArrayList
        foreach ($sess in $sessions) {
            $failed = New-Object 'System.Collections.Generic.List[int]'
            $hit = $false
            for ($i = $sess.Entries.Count - 1; $i -ge 0; $i--) {
                $e = $sess.Entries[$i]
                $id = [string]$e['TweakId']
                if ($selective -and $selected -notcontains $id) { continue }
                # Önceki denemede geri alınan (ya da atlanan) kayıt yeniden denenmez.
                if ($sess.IsEntryDone($i)) {
                    $doneBefore++
                    if (-not $found.ContainsKey($id)) { $found[$id] = 'done' }
                    continue
                }
                $found[$id] = 'pending'
                $hit = $true
                $title = 'action {0}' -f ([int]$e['ActionIndex'] + 1)
                if ($selective -and $sessions.Count -gt 1) { $title += (' (session {0})' -f $sess.Id) }
                try {
                    $action = New-FaiAction -Definition ([hashtable]$e['Action'])
                    if ($cx.DryRun) {
                        [void]$report.Add($id, $title, 'Planned', 'will revert', [string[]]@($action.PreviewRevert($cx, [hashtable]$e['Snapshot'])))
                    }
                    else {
                        $this.AddRefresh([string[]]@($e['Refresh'] | Where-Object { $_ }))
                        $action.Revert($cx, [hashtable]$e['Snapshot'])
                        $row = $report.Add($id, $title, 'Reverted', '', [string[]]@('restored previous state: ' + $action.Describe()))
                        if ($action.RecheckAfterRefresh()) {
                            # Kayıt ancak yenilemeden sonraki denetimde 'geri alındı' olur; aynı değerin önceki kaydı şimdi.
                            $old = $this.TrackRecheck(@{ Id = $id; Action = $action; Index = $i; Kinds = @($e['Refresh']); Snapshot = [hashtable]$e['Snapshot']; Row = $row; Sess = $sess; Problem = '' })
                            if ($null -ne $old) { $old['Sess'].MarkEntryUndone([int]$old['Index']) }
                        }
                        else { $sess.MarkEntryUndone($i) }
                    }
                }
                catch {
                    $failed.Add($i)
                    [void]$failedRows.Add($report.Add($id, $title, 'Failed', $_.Exception.Message, [string[]]@()))
                    $cx.Logger.Error("${id}: could not revert: $($_.Exception.Message)")
                }
            }
            if ($hit -or -not $selective) { [void]$touched.Add($sess) }
            if ($failed.Count -gt 0) { [void]$failures.Add(@{ Session = $sess; Indexes = $failed.ToArray() }) }
        }
        if ($selective) {
            foreach ($id in $selected) {
                if ($found[$id] -eq 'pending') { continue }
                if ($found[$id] -eq 'done') {
                    [void]$report.Add($id, $id, 'Skipped', 'already reverted (or skipped) by an earlier undo', [string[]]@())
                }
                elseif (-not $this.IsKnownId($id)) {
                    [void]$report.Add($id, $id, 'Failed', 'Unknown ID (not in the catalog) and no backup entry to revert', [string[]]@())
                    $cx.Logger.Error("${id}: unknown ID, nothing to revert")
                }
                else {
                    [void]$report.Add($id, $id, 'Skipped', 'No backup entry in an open session (not applied, already up to date, or already reverted)', [string[]]@())
                }
            }
        }
        elseif ($doneBefore -gt 0) {
            [void]$report.Add('(session)', 'Entries reverted in an earlier attempt were skipped', 'Skipped', ('{0} entries' -f $doneBefore), [string[]]@())
        }

        $this.RunRefresh($report)
        $lost = @($this.RecheckWritten($report))
        foreach ($rec in $this.Recheck) {
            if (-not $rec['Problem']) { $rec['Sess'].MarkEntryUndone([int]$rec['Index']) }
        }
        foreach ($rec in $lost) {
            $rec['Row'].Status = 'Failed'
            $rec['Row'].Reason = 'could not be restored: ' + $rec['Problem']
            [void]$failedRows.Add($rec['Row'])
            $known = $null
            foreach ($f in $failures) { if ($f.Session -eq $rec['Sess']) { $known = $f } }
            if ($null -eq $known) { [void]$failures.Add(@{ Session = $rec['Sess']; Indexes = [int[]]@([int]$rec['Index']) }) }
            else { $known.Indexes = [int[]](@($known.Indexes) + [int]$rec['Index']) }
        }
        if (-not $cx.DryRun) {
            # Bekleyen kaydı kalmayan oturum kapanır; kalan (başarısız ya da seçilmemiş) varsa açık kalır.
            foreach ($sess in $touched) {
                $hasFailed = @($failures | Where-Object { $_.Session -eq $sess }).Count -gt 0
                if (-not $hasFailed -and -not $sess.IsUndone() -and $sess.AllEntriesDone()) { $sess.MarkUndone() }
            }
            if ($failures.Count -gt 0) {
                $total = 0
                foreach ($f in $failures) { $total += @($f.Indexes).Count }
                $skip = $SkipFailed
                if (-not $skip -and -not $cx.Unattended) {
                    $names = @($failedRows | ForEach-Object { $_.TweakId } | Select-Object -Unique) -join ', '
                    if ($selective) {
                        $question = 'Entries not reverted: {0} ({1}). Skip the failed ones (a later -Undo will not retry them)? (No: they stay pending, running -Undo again retries them)' -f $total, $names
                    }
                    else {
                        $question = 'Entries not reverted: {0} ({1}). Skip the failed ones and close the session? (No: the session stays open, running -Undo again retries only the rest)' -f $total, $names
                    }
                    $skip = $cx.Prompt.Confirm($question, 'Skip them? (Y/N)')
                }
                if ($skip) {
                    $allClosed = $true
                    foreach ($f in $failures) {
                        $closed = $f.Session.SkipEntries([int[]]$f.Indexes)
                        if (-not $closed) { $allClosed = $false }
                        if ($closed) { $cx.Logger.Warn(('session {0} closed: {1} entries skipped without reverting' -f $f.Session.Id, @($f.Indexes).Count)) }
                        else { $cx.Logger.Warn(('session {0}: {1} entries skipped without reverting; other entries keep it open' -f $f.Session.Id, @($f.Indexes).Count)) }
                    }
                    foreach ($row in $failedRows) {
                        $row.Status = 'Skipped'
                        $row.Reason = 'could not revert, skipped: ' + $row.Reason
                    }
                    if ($allClosed) {
                        [void]$report.Add('(session)', 'Failed entries skipped, session closed', 'Skipped', ('{0} entries skipped without reverting' -f $total), [string[]]@())
                    }
                    else {
                        [void]$report.Add('(session)', 'Failed entries skipped, session left open for the other entries', 'Skipped', ('{0} entries skipped without reverting' -f $total), [string[]]@())
                    }
                }
                else {
                    foreach ($f in $failures) {
                        $cx.Logger.Warn(('session {0} left open: {1} entries could not be reverted; running -Undo again retries only those, to skip them use -Undo -SkipFailed' -f $f.Session.Id, @($f.Indexes).Count))
                    }
                }
            }
        }
        $cx.Logger.Info($report.Summary())
        return $report
    }

    # -Undo -Only: kimlik kataloğda (tweak, 'app.<id>') ya da kodda üretilen tweak'lerden biri mi (yazım hatası iletisi).
    hidden [bool] IsKnownId([string] $Id) {
        if ($this.Catalog.ContainsKey($Id)) { return $true }
        if ($Id -like 'app.*' -and $null -ne $this.AppCatalog -and $this.AppCatalog.ContainsKey($Id.Substring(4))) { return $true }
        return (@('gaming.per-game', 'layout.profile', 'updates.on', 'updates.off') -contains $Id)
    }
}

function Invoke-FaiEngine {
    <#
    .SYNOPSIS
        Profili uygular (ya da -Undo ile son oturumu geri alır) ve Reporter döndürür.
    .PARAMETER FaiProfile
        Uygulanacak profil (Import-FaiProfileFile). -Undo'da gerekmez.
    .PARAMETER Context
        Sağlayıcıları ve DryRun / Unattended kipini taşıyan ExecutionContext.
    .PARAMETER Catalog
        Id → Tweak hashtable (Import-FaiTweakCatalog).
    .PARAMETER AppCatalog
        Uygulama kimliği → katalog kaydı (Import-FaiAppCatalog). Profilde apps varsa gerekir.
    .PARAMETER AllowTools
        Araç tweak'lerini (Tool, ör. refresh.reboot-to-bios) de çalıştırır (menü / -Only; profilde varsayılan atlanır).
    .PARAMETER Session
        -Undo ile birlikte: geri alınacak oturum kimliği (boşsa geri alınmamış son oturum). Profille: yarıda kalan bu
        oturuma devam edilir (güvenilir ve geri alınmamışsa; değilse uyarıyla yeni oturum).
    .PARAMETER SkipFailed
        -Undo ile birlikte: geri alınamayan kayıtlar atlanır, oturum kapatılır (atlananlar raporda).
    .PARAMETER Only
        -Undo ile birlikte: yalnız bu tweak kimliklerinin kayıtları geri alınır (Session yoksa geri alınmamış bütün
        oturumlarda, yeniden eskiye); oturumun kalanı açık kalır.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)] [Alias('Profile')] [Profile] $FaiProfile,
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [switch] $Undo,
        [string] $Session = '',
        [switch] $SkipFailed,
        [string[]] $Only = @(),
        [hashtable] $AppCatalog = @{},
        [switch] $AllowTools
    )

    $engine = [Engine]::new($Context, $Catalog)
    $engine.AppCatalog = $AppCatalog
    $engine.AllowTools = $AllowTools.IsPresent
    if ($Undo.IsPresent) { return $engine.Undo($Session, $SkipFailed.IsPresent, [string[]]@($Only)) }
    $engine.ResumeSessionId = $Session
    if ($null -eq $FaiProfile) { throw 'No profile given.' }
    return $engine.Run($FaiProfile)
}

function Get-FaiTweakStatus {
    <#
    .SYNOPSIS
        Katalogdaki her tweak'in makinedeki durumu (Engine.Status; salt okunur).
    .PARAMETER FaiProfile
        Profil işareti (InProfile) ve parametreleri için.
    .PARAMETER Detail
        Satırına eylem başına tanı satırı (Detail) eklenecek tweak kimlikleri (-Status -Only).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [Profile] $FaiProfile,
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [string[]] $Detail = @()
    )

    $engine = [Engine]::new($Context, $Catalog)
    $engine.AppCatalog = $AppCatalog
    return , $engine.Status($FaiProfile, [string[]]@($Detail))
}

function Invoke-FaiUpdatesSwitch {
    <#
    .SYNOPSIS
        -UpdatesOn / -UpdatesOff (CLI bağlaması Faz 8): Windows Update duraklatmasını kaldırır ya da Days gün duraklatır.
        Motor üzerinden çalışır (yedek oturumu + rapor); -Undo ile geri alınır.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true, ParameterSetName = 'On')] [switch] $On,
        [Parameter(Mandatory = $true, ParameterSetName = 'Off')] [switch] $Off,
        [Parameter(ParameterSetName = 'Off')] [ValidateRange(1, 3650)] [int] $Days = 365
    )

    if ($On.IsPresent -and -not $Off.IsPresent) {
        $tweak = ConvertTo-FaiUpdatesSwitchTweak -On
        $name = 'updates-on'
    }
    else {
        $tweak = ConvertTo-FaiUpdatesSwitchTweak -Off -Days $Days
        $name = 'updates-off'
    }
    $engine = [Engine]::new($Context, @{})
    return $engine.RunTweaks($name, [Tweak[]]@($tweak))
}

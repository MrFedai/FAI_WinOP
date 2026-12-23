# Eylem taban sınıfı (soyut). Somut eylemler src/Actions/ altında; hepsi Windows'a yalnız $Ctx sağlayıcılarıyla dokunur.
#
#   Test      → hedef durum zaten sağlanıyor mu (salt okunur)
#   Snapshot  → uygulamadan ÖNCE mevcut durumu yakalar (salt okunur); JSON'a yazılabilir hashtable döner
#   Apply     → hedef durumu uygular (YAZMA)
#   Revert    → Snapshot'taki duruma birebir geri döner (YAZMA); snapshot'ta olmayan değer silinir
#   Describe  → eylemin ne yaptığı (tek satır, Türkçe)
#   Preview   → Describe + şu anki durum (dry-run raporu için, salt okunur)
#   VerifyAfterApply → motor Apply'dan hemen sonra Test'i yeniden çalıştırsın mı (tutmazsa tweak 'Partial'). Test'i
#               yeniden başlatma olmadan doğru sonuç veremeyen eylemler $false döndürür.

class ActionBase {
    [string] $Type
    [hashtable] $Definition
    # Eylem düzeyi koşul (tanımda 'When'; New-FaiAction bağlar). Sağlanmazsa motor eylemi bu makinede atlar.
    [Condition] $When = $null
    # Apply hedefi yazmadan bilerek atladıysa nedeni (ör. NVIDIA sürücüsü ayar kimliğini tanımıyor). Motor Apply'dan önce
    # boşaltır, sonra okur: doluysa eylem 'skipped + neden' satırı olur, doğrulanmaz, tweak 'Partial' (hata sayılmaz).
    [string] $Skipped = ''

    ActionBase() { }

    ActionBase([hashtable] $Definition) {
        $this.Definition = $Definition
        $this.Type = [string]$Definition['Type']
    }

    [bool] Test([ExecutionContext] $Ctx) { throw [System.NotImplementedException]::new('ActionBase.Test') }
    [hashtable] Snapshot([ExecutionContext] $Ctx) { throw [System.NotImplementedException]::new('ActionBase.Snapshot') }
    [void] Apply([ExecutionContext] $Ctx) { throw [System.NotImplementedException]::new('ActionBase.Apply') }
    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) { throw [System.NotImplementedException]::new('ActionBase.Revert') }
    [string] Describe() { throw [System.NotImplementedException]::new('ActionBase.Describe') }

    [string] Preview([ExecutionContext] $Ctx) { return $this.Describe() }

    [bool] VerifyAfterApply() { return $true }

    # Uygulanan tweak'te hedef durumu zaten sağlanan eylemin rapor satırı. Boşsa satır yazılmaz (varsayılan); ayar başına
    # satır isteyen türler doldurur (NvidiaDrs: yazıldı / zaten öyle / atlandı).
    [string] UpToDateLine() { return '' }

    # -Status -Only tanı satırı (salt okunur, hiçbir şey yazılmaz): eylemin makinedeki şu anki durumu ve hedefi. Boşsa
    # satır yazılmaz (varsayılan); NvidiaDrs ayar başına doldurur. Okuma hatasını kendi satırına yazması beklenir.
    [string] StatusLine([ExecutionContext] $Ctx) { return '' }

    # Eylemi yapacak araç bu makinede yoksa nedeni (salt okunur, hata atmaz); varsa boş metin. Motor nedeni olan eylemi
    # When gibi yok sayar: tweak'in hiçbir eylemi kalmazsa 'Skipped' / 'NotApplicable' + neden, hata sayılmaz
    # (ör. NVIDIA nvapi64.dll yok, sürücü eski).
    [string] Unavailable([ExecutionContext] $Ctx) { return '' }

    # Apply sonrası Test tutmadıysa hangi denetimin tutmadığı (salt okunur; rapor ve günlük satırına eklenir). Boşsa
    # neden yazılmaz (varsayılan); birden çok denetimi olan türler doldurur (App: kurulu değil / otomatik başlatma açık ...).
    [string] NotInEffectReason([ExecutionContext] $Ctx) { return '' }

    # Ensure=Absent mı (Ensure alanı olan türler; alan yoksa Present).
    [bool] IsAbsent() { return ([string]$this.Definition['Ensure'] -eq 'Absent') }

    # Tanımdaki isteğe bağlı metin alanı; yoksa verilen varsayılan.
    [string] TextOr([string] $Key, [string] $Default) {
        if ($this.Definition.ContainsKey($Key)) { return [string]$this.Definition[$Key] }
        return $Default
    }

    # --- Validate yardımcıları (türlerin static Validate'i kullanır; ileti biçimi '<alan>: <neden>') -------------

    # Hata listesi; izin verilmeyen alanların iletileriyle başlar.
    static [System.Collections.Generic.List[string]] NewErrors([object] $Def, [string[]] $Allowed) {
        $e = New-Object 'System.Collections.Generic.List[string]'
        foreach ($m in (Get-FaiUnknownKeyError $Def $Allowed)) { $e.Add($m) }
        return $e
    }

    # Alan var mı; yoksa '<alan>: required field missing' eklenir. Kullanım: if (Required(...) -and <geçersiz>) { ... }
    static [bool] Required([object] $Def, [string] $Field, [System.Collections.Generic.List[string]] $Errors) {
        if ($Def.Contains($Field)) { return $true }
        $Errors.Add(('{0}: required field missing' -f $Field))
        return $false
    }

    # Ensure (Present | Absent) denetimi. Absent ise yalnız Present'te geçerli alanlar 'not allowed' olur ve $true döner
    # (çağıran kalan denetimleri atlar); yoksa / geçersizse Present sayılır.
    static [bool] ValidateEnsure([object] $Def, [System.Collections.Generic.List[string]] $Errors, [string[]] $PresentOnly) {
        if (-not $Def.Contains('Ensure')) { return $false }
        $v = $Def['Ensure']
        if ($v -isnot [string] -or @('Present', 'Absent') -cnotcontains $v) {
            $Errors.Add('Ensure: must be Present or Absent')
            return $false
        }
        if ($v -cne 'Absent') { return $false }
        foreach ($f in $PresentOnly) { if ($Def.Contains($f)) { $Errors.Add(('{0}: not allowed when Ensure=Absent' -f $f)) } }
        return $true
    }

    # Liste ve her öğesi boş olmayan metin mi (boş liste geçerli).
    static [bool] IsTextList([object] $Value) {
        if (-not (Test-FaiIsList $Value)) { return $false }
        return (@(@($Value) | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -eq 0)
    }

    # Açılış görevi + betik dosyası alanları (AppxCleanup, GameAffinity): TaskPath '\Klasör\Görev', ScriptPath mutlak .ps1.
    static [void] ValidateTaskScript([object] $Def, [System.Collections.Generic.List[string]] $Errors) {
        if ([ActionBase]::Required($Def, 'TaskPath', $Errors) -and ($Def['TaskPath'] -isnot [string] -or $Def['TaskPath'] -notmatch '^\\(.+\\)?[^\\]+$')) {
            $Errors.Add('TaskPath: must be in the form ''\Folder\Task''')
        }
        if ([ActionBase]::Required($Def, 'ScriptPath', $Errors) -and (-not (Test-FaiWindowsPath $Def['ScriptPath']) -or [string]$Def['ScriptPath'] -notmatch '\.ps1$')) {
            $Errors.Add('ScriptPath: must be an absolute .ps1 path (C:\..., %VARIABLE%\...)')
        }
    }

    # Bool alan ($true / $false ya da yer tutucu): MMAgent, Hibernate 'Enabled'.
    static [void] ValidateBool([object] $Def, [string] $Field, [System.Collections.Generic.List[string]] $Errors) {
        if ([ActionBase]::Required($Def, $Field, $Errors) -and $Def[$Field] -isnot [bool] -and -not (Test-FaiHasPlaceholder $Def[$Field])) {
            $Errors.Add(('{0}: must be $true / $false' -f $Field))
        }
    }

    # Kabuk yenilemesinden sonra yeniden okunsun mu: yeniden başlayan Gezgin değeri eski hâliyle geri yazabilir.
    # $true ise motor yenilemeden sonra Test (uygulama) / IsReverted (geri alma) bakar, tutmuyorsa bir kez daha yazar.
    [bool] RecheckAfterRefresh() { return $false }

    # Denetlenen değerin adı (günlükte de görünür); aynı değeri yazan eylemlerde aynı metin: yalnız son yazan denetlenir.
    [string] RecheckKey() { return $this.Describe() }

    # Geri alınan değer hâlâ snapshot'taki gibi mi (salt okunur).
    [bool] IsReverted([ExecutionContext] $Ctx, [hashtable] $Snapshot) { return $true }

    # Geri alma önizlemesi (salt okunur): snapshot'taki önceki duruma dönülünce ne olacağı. Varsayılan genel;
    # türler şu an → geri alınca biçiminde ezer.
    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        return ('will revert: {0} → previous state [{1}]' -f $this.Describe(), [ActionBase]::SnapshotSummary($Snapshot))
    }

    # Snapshot'ın kısa özeti: anahtar=değer, en çok 120 karakter; uzun dizi / bayt kısaltılır.
    static [string] SnapshotSummary([hashtable] $Snapshot) {
        if ($null -eq $Snapshot -or $Snapshot.Count -eq 0) { return 'empty' }
        $parts = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in @($Snapshot.Keys | Sort-Object)) {
            $v = $Snapshot[$k]
            $txt = ''
            if ($null -eq $v) { $txt = 'null' }
            elseif ($v -is [hashtable]) { $txt = '{…}' }
            elseif ($v -is [System.Array]) {
                $items = @($v)
                $shown = @($items | Select-Object -First 4 | ForEach-Object { [string]$_ })
                $txt = '[' + ($shown -join ',')
                if ($items.Count -gt $shown.Count) { $txt += (',… {0} items' -f $items.Count) }
                $txt += ']'
            }
            else { $txt = [string]$v }
            if ($txt.Length -gt 40) { $txt = $txt.Substring(0, 37) + '...' }
            $parts.Add(('{0}={1}' -f $k, $txt))
        }
        $all = $parts -join ', '
        if ($all.Length -gt 120) { $all = $all.Substring(0, 117) + '...' }
        return $all
    }

    # When yoksa ya da sağlanıyorsa $true (salt okunur).
    [bool] Applies([ISystemInfoProvider] $Sys) {
        if ($null -eq $this.When) { return $true }
        return $this.When.Test($Sys)
    }

    # Geri alma önizlemesi (AppxCleanup, GameAffinity): görev + betik dosyası, şu an → geri alınca.
    static [string] PreviewTaskScript([ExecutionContext] $Ctx, [string] $TaskPath, [string] $ScriptPath, [hashtable] $Snapshot) {
        $task = 'none'
        if ($null -ne $Ctx.Tasks.GetTaskAction($TaskPath)) { $task = 'registered' }
        $taskWill = 'removed'
        if ($Snapshot['TaskExisted']) { $taskWill = 'registered with its previous command' }
        $script = 'none'
        if ($Ctx.Files.FileExists($ScriptPath)) { $script = 'present' }
        $scriptWill = 'deleted'
        if ($null -ne $Snapshot['Script'] -and $Snapshot['Script']['Exists']) { $scriptWill = 'previous content' }
        return ('task {0}: currently {1} → {2}; script: currently {3} → {4}' -f $TaskPath, $task, $taskWill, $script, $scriptWill)
    }
}

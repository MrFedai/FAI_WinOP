# Etkileşimli menü (profil verilmeden çalıştırılınca). Girdi yalnız $Context.Prompt'tan gelir (testte FakePromptProvider).
#
# Tuşlu yol (7.8; Prompt.IsInteractive): iki düzey ListPicker. Ana ekran: en üstte üç durumlu '[x] ★ recommended (N)'
# (hepsi [x] / bazısı [~] / hiçbiri [ ]; Space ya da Enter bütün ★ satırlarını işaretler / kaldırır), sonra 5 sekme
# ('Programs' = uygulama kataloğu, ardından Get-FaiMenuGroup: 'Interface 7/9 ›' seçili / seçilebilir; Tool tweakler
# sekmede değil), 'Other actions ›' (★ ya da profil varsayılanı, oyun başına ayarlar 'Per-game settings' (8.6: exe adı,
# öncelik, SMT off / core 0 dışı → profilin 'games' listesi, Done'da gaming.per-game), geri al, Windows Update, araçlar:
# ör. BIOS'a yeniden başlatma), en altta 'Done'. Ana ekranda Esc bir şey yapmaz; çıkış yalnız Ctrl+C (girdi biterse de kapanır). Sekmede Enter girer, Space bütün sekmeyi
# işaretler / kaldırır; bölümde ★ satırlar üstte, Space işaretler, Enter onaylar, Esc değişikliği geri alıp döner.
# Koşulu tutmayan tweak gri, seçilemez (Note'ta koşul) ve ★ sayımına girmez. Varsayılan işaretler: kayıtlı son seçim
# (7.9), yoksa / bozuksa (uyarıyla) ★ recommended (profiles/recommended.json). Done: bloat.edge-remove işaretliyken
# işaretli ya da kurulu tarayıcı yoksa uyarı + onay (Test-FaiMenuEdgeGuard); seçim kaydedilir
# (%LOCALAPPDATA%\FAI_WinOP\menu-selection.json, IFileProvider; -DryRun'da yazılmaz), sonra Preview / Apply / Back;
# uygulanınca menü kapanır.
#
# Numaralı yol (etkileşimsiz: CI, yönlendirilmiş girdi): ReadLine. Seçim söz dizimi: '1 3 5', '1,3', '2-4'; 'a' hepsi
# (all), 'n' hiçbiri (none), Enter tamam. Çalıştırmadan önce P (preview: dry-run) / A (apply) / B (back) sorulur;
# önizleme sonrası aynı soru tekrar gelir. Boş yanıt ana menüde yeniden çizer; art arda çok boş yanıt (kapalı girdi)
# menüyü kapatır. Bu yol kayıtlı seçimi okumaz / yazmaz.

function Get-FaiMenuGroup {
    <#
    .SYNOPSIS
        Menü sekmeleri ('Programs'tan sonra, menüdeki sırayla): ad → @{ Label; Categories }. Tweak dosyalarındaki
        Category değişmez; birleştirme yalnız menü gruplamasında (tuşlu ve numaralı menü, -List, -Status).
    #>
    return [ordered]@{
        ui       = @{ Label = 'Interface'; Categories = @('ui') }
        cleanup  = @{ Label = 'Cleanup & privacy'; Categories = @('bloat', 'privacy') }
        system   = @{ Label = 'System'; Categories = @('setup', 'system', 'power', 'sound') }
        graphics = @{ Label = 'Graphics & gaming'; Categories = @('graphics', 'gaming') }
        tools    = @{ Label = 'Tools'; Categories = @('refresh') }
    }
}

function Get-FaiMenuCategory {
    <#
    .SYNOPSIS
        Katalogu menü sekmelerine böler: @{ Name; Label; Tweaks } listesi, Get-FaiMenuGroup sırasıyla (boş sekme yok).
        Sekme içinde kategori sırası, sonra Id; hiçbir sekmeye girmeyen kategori sonda kendi adıyla (alfabetik).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [hashtable] $Catalog)

    $byCat = @{}
    foreach ($t in @($Catalog.Values)) {
        $c = [string]$t.Category
        if (-not $byCat.ContainsKey($c)) { $byCat[$c] = New-Object 'System.Collections.Generic.List[object]' }
        $byCat[$c].Add($t)
    }
    $groups = Get-FaiMenuGroup
    $used = New-Object 'System.Collections.Generic.HashSet[string]'
    $out = New-Object 'System.Collections.Generic.List[object]'
    foreach ($g in $groups.Keys) {
        $list = New-Object 'System.Collections.Generic.List[object]'
        foreach ($c in $groups[$g].Categories) {
            [void]$used.Add($c)
            if ($byCat.ContainsKey($c)) { foreach ($t in @($byCat[$c] | Sort-Object Id)) { $list.Add($t) } }
        }
        if ($list.Count -gt 0) { $out.Add(@{ Name = $g; Label = $groups[$g].Label; Tweaks = $list.ToArray() }) }
    }
    foreach ($c in @($byCat.Keys | Sort-Object)) {
        if (-not $used.Contains($c)) { $out.Add(@{ Name = $c; Label = $c; Tweaks = @($byCat[$c] | Sort-Object Id) }) }
    }
    return , $out.ToArray()
}

function Get-FaiRiskColor {
    param([string] $Risk)
    switch ($Risk) {
        'Safe' { return 'Green' }
        'Caution' { return 'Yellow' }
        'Risk' { return 'Red' }
    }
    return 'Gray'
}

function ConvertFrom-FaiSelection {
    <#
    .SYNOPSIS
        '1 3 5' / '1,3' / '2-4' → 1 tabanlı sıra numaraları (tekrarsız, artan). Aralık dışı ya da bozuk parça hata.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [AllowEmptyString()] [string] $Text,
        [Parameter(Mandatory = $true)] [int] $Count
    )

    $set = New-Object 'System.Collections.Generic.SortedSet[int]'
    foreach ($part in ($Text -split '[\s,;]+')) {
        if (-not $part) { continue }
        if ($part -match '^(\d+)-(\d+)$') {
            $a = [int]$Matches[1]
            $b = [int]$Matches[2]
            if ($a -gt $b) { $tmp = $a; $a = $b; $b = $tmp }
            if ($a -lt 1 -or $b -gt $Count) { throw "Out of range: $part (1-$Count)" }
            for ($i = $a; $i -le $b; $i++) { [void]$set.Add($i) }
        }
        elseif ($part -match '^\d+$') {
            $n = [int]$part
            if ($n -lt 1 -or $n -gt $Count) { throw "Out of range: $part (1-$Count)" }
            [void]$set.Add($n)
        }
        else { throw "Not understood: $part" }
    }
    $out = New-Object 'System.Collections.Generic.List[int]'
    foreach ($n in $set) { $out.Add($n) }
    return , $out.ToArray()
}

function Show-FaiMenuTweakList {
    <# .SYNOPSIS  Onay kutulu liste: '[x]  3. Başlık  (id)  Risk' risk rengiyle. #>
    param([object[]] $Tweaks, $Selected)

    for ($i = 0; $i -lt $Tweaks.Count; $i++) {
        $t = $Tweaks[$i]
        $box = '[ ]'
        if ($Selected.Contains([string]$t.Id)) { $box = '[x]' }
        $tags = @($t.Risk)
        if ($t.Tool) { $tags += 'tool' }
        if ($t.AlwaysConfirm) { $tags += 'asks every time' }
        Write-Host ('  {0} {1,2}. {2}  ({3})  {4}' -f $box, ($i + 1), $t.Title, $t.Id, ($tags -join ', ')) -ForegroundColor (Get-FaiRiskColor $t.Risk)
    }
}

function Invoke-FaiMenuChecklist {
    <#
    .SYNOPSIS
        Bir kategorinin onay kutulu listesi: numaralar seçimi tersine çevirir; 'a' hepsi, 'n' hiçbiri, Enter / 'd' tamam.
        Selected (HashSet[string]) yerinde güncellenir.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [string] $Title,
        [Parameter(Mandatory = $true)] [object[]] $Tweaks,
        [Parameter(Mandatory = $true)] $Selected
    )

    while ($true) {
        Write-Host ''
        Write-Host $Title -ForegroundColor White
        Show-FaiMenuTweakList -Tweaks $Tweaks -Selected $Selected
        $answer = ([string]$Context.Prompt.ReadLine('Number(s) to select / clear, a: all, n: none, Enter: done')).Trim().ToLowerInvariant()
        if ($answer -eq '' -or $answer -eq 'd') { return }
        if ($answer -eq 'a') { foreach ($t in $Tweaks) { [void]$Selected.Add([string]$t.Id) }; continue }
        if ($answer -eq 'n') { foreach ($t in $Tweaks) { [void]$Selected.Remove([string]$t.Id) }; continue }
        try { $nums = ConvertFrom-FaiSelection -Text $answer -Count $Tweaks.Count }
        catch {
            Write-Host $_.Exception.Message -ForegroundColor Red
            continue
        }
        foreach ($n in $nums) {
            $id = [string]$Tweaks[$n - 1].Id
            if ($Selected.Contains($id)) { [void]$Selected.Remove($id) } else { [void]$Selected.Add($id) }
        }
    }
}

function Write-FaiMenuReport {
    <#
    .SYNOPSIS  Uygulanan işin raporunu yazar; hata varsa menü çıkış kodu için işaretler ($script:FaiMenuFailed).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] $Report, [Parameter(Mandatory = $true)] $Logger)
    Write-FaiReport -Report $Report -Logger $Logger
    if ($Report.HasFailures()) { $script:FaiMenuFailed = $true }
}

function Invoke-FaiMenuRun {
    <#
    .SYNOPSIS
        P: önizle (dry-run, sonra yine sorar) · A: uygula · B: geri. Uygulanırsa (ya da işlem yapılmazsa) döner.
        Tuşlu yolda aynı üç seçenek liste olarak (imleç Preview'da; Esc geri). Uygulandıysa $true döner.
        Action: bağlamı alıp Reporter döndüren betik bloğu. Kapanış (GetNewClosure) kullanılmaz: dinamik modül
        betik kapsamındaki fonksiyonları göremez; blok çağıranın değişkenlerini dinamik kapsamla bulur.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [string] $Title,
        [Parameter(Mandatory = $true)] [scriptblock] $Action
    )

    $picker = $null
    if ($Context.Prompt.IsInteractive()) {
        $picker = [ListPicker]::new($Title, $false)
        [void]$picker.Add('p', 'Preview (dry run, changes nothing)')
        [void]$picker.Add('a', 'Apply')
        [void]$picker.Add('b', 'Back')
        $picker.Help = '↑↓ move · Enter choose · Esc back'
    }
    while ($true) {
        if ($null -ne $picker) {
            $r = $picker.Show($Context.Prompt)
            $answer = 'b'
            if ($r.Status -eq 'Ok') { $answer = $r.Id }
        }
        else {
            $answer = ([string]$Context.Prompt.ReadLine(("{0} — P: preview, A: apply, B: back" -f $Title))).Trim().ToLowerInvariant()
        }
        if ($answer -eq 'p') {
            $was = $Context.DryRun
            $Context.DryRun = $true
            try { Write-FaiReport -Report (& $Action $Context) -Logger $Context.Logger }
            catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red }
            finally { $Context.DryRun = $was }
            continue
        }
        if ($answer -eq 'a') {
            try { Write-FaiMenuReport -Report (& $Action $Context) -Logger $Context.Logger }
            catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red; $script:FaiMenuFailed = $true }
            return $true
        }
        return $false
    }
}

function Invoke-FaiMenuUndo {
    <# .SYNOPSIS  Onay sorup geri alınmamış son oturumu geri alır (raporu yazar). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{}
    )
    if ($Context.Prompt.Confirm('The last session that has not been undone will be reverted.')) {
        try { Write-FaiMenuReport -Report (Invoke-FaiEngine -Undo -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog) -Logger $Context.Logger }
        catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red; $script:FaiMenuFailed = $true }
    }
}

function Read-FaiMenuSelection {
    <#
    .SYNOPSIS
        Kayıtlı son menü seçimini (profil biçimi) IFileProvider'dan okur → Profile. Yol boş ya da dosya yoksa $null;
        okunamaz / geçersizse uyarı ve $null (çağıran profil varsayılanına döner).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [string] $Path = ''
    )
    if (-not $Path) { return $null }
    try {
        if (-not $Context.Files.FileExists($Path)) { return $null }
        $text = [System.Text.Encoding]::UTF8.GetString($Context.Files.ReadBytes($Path)).TrimStart([char]0xFEFF)
        $data = ConvertFrom-JsonText -Json $text
        if ($data -isnot [hashtable]) { throw 'not a JSON object' }
        return [Profile]::FromHashtable($data, $Path)
    }
    catch {
        $Context.Logger.Warn(('Saved menu selection could not be read, using the profile defaults instead ({0}): {1}' -f $Path, $_.Exception.Message))
        return $null
    }
}

function Save-FaiMenuSelection {
    <#
    .SYNOPSIS
        Menü seçimini (Profile) profil biçiminde IFileProvider ile yazar: ad 'menu-selection', parametreler,
        keepAutostart ve oyun listesi ('games', boşsa yazılmaz) korunur. Biçim / doğrulama Export-FaiProfile ile ortak (ConvertTo-FaiProfileJson). Yol boşsa ya da
        -DryRun'da yazmaz; yazılamazsa uyarır (menü sürer).
        autoConfirm yalnız Base'de de olanlar yazılır: menüdeki onay o koşuya aittir, kayıt '-Profile ... -Unattended'
        ile kullanılırsa Caution tweak'ler onaylanmış sayılmaz.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [string] $Path = '',
        [Parameter(Mandatory = $true)] [Profile] $FaiProfile,
        [Profile] $Base
    )
    if (-not $Path -or $Context.DryRun) { return }
    $keptAuto = @()
    if ($null -ne $Base) { $keptAuto = @($FaiProfile.AutoConfirm | Where-Object { $Base.AutoConfirm -contains $_ }) }
    $tweaks = New-Object 'System.Collections.Generic.List[object]'
    foreach ($t in $FaiProfile.Tweaks) {
        $params = $t['Params']
        if ($null -ne $params -and $params.Count -gt 0) { $tweaks.Add([ordered]@{ id = [string]$t['Id']; params = $params }) }
        else { $tweaks.Add([string]$t['Id']) }
    }
    $apps = New-Object 'System.Collections.Generic.List[object]'
    foreach ($a in $FaiProfile.Apps) {
        if ([bool]$a['KeepAutostart']) { $apps.Add([ordered]@{ id = [string]$a['Id']; keepAutostart = $true }) }
        else { $apps.Add([string]$a['Id']) }
    }
    $data = [ordered]@{
        name        = 'menu-selection'
        description = 'Last selection made in the FAI_WinOP menu (saved automatically).'
        tweaks      = $tweaks.ToArray()
        autoConfirm = @($keptAuto)
        apps        = $apps.ToArray()
    }
    $games = Copy-FaiMenuGame -Games $FaiProfile.Games
    if ($games.Count -gt 0) { $data['games'] = $games.ToArray() }
    try {
        $json = ConvertTo-FaiProfileJson -Data $data -Label 'Menu selection'
        $Context.Files.WriteBytes($Path, (New-Object System.Text.UTF8Encoding($false)).GetBytes($json))
    }
    catch { $Context.Logger.Warn(('Menu selection could not be saved ({0}): {1}' -f $Path, $_.Exception.Message)) }
}

function Get-FaiMenuProfileId {
    <# .SYNOPSIS  Profilin menü satır kimlikleri (tweak Id, uygulama 'app.<id>') → HashSet; profil $null ise boş küme. #>
    [CmdletBinding()]
    param([Profile] $FaiProfile)

    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    if ($null -ne $FaiProfile) {
        foreach ($t in $FaiProfile.Tweaks) { [void]$ids.Add([string]$t['Id']) }
        foreach ($a in $FaiProfile.Apps) { [void]$ids.Add('app.' + [string]$a['Id']) }
    }
    return , $ids
}

function New-FaiMenuSection {
    <#
    .SYNOPSIS
        Tuşlu menünün bölümleri: @{ Key; Label; Picker } listesi. 'programs' (uygulama kataloğu boş değilse; satır kimliği
        'app.<id>'), sonra Get-FaiMenuCategory sırasıyla sekmeler. Koşulu tutmayan tweak Disabled, Note'ta koşul.
        Star (★ recommended satır kimlikleri) içindeki satırlar bölümün üstünde, başlıkları '★ ' ile.
        Tool tweakler bölümlere girmez ('Other actions' listesinde ayrı satır); yalnız araçlardan oluşan sekme çıkmaz.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        $Star = $null
    )

    if ($null -eq $Star) { $Star = New-Object 'System.Collections.Generic.HashSet[string]' }
    $out = New-Object 'System.Collections.Generic.List[object]'
    if ($AppCatalog.Count -gt 0) {
        $p = [ListPicker]::new('Which programs?', $true)
        # Sayaç ana ekranda; bölümden çıkınca sonuç satırı birikmesin.
        $p.KeepResultLine = $false
        $keys = @($AppCatalog.Keys | Sort-Object)
        $keys = @(@($keys | Where-Object { $Star.Contains('app.' + $_) }) + @($keys | Where-Object { -not $Star.Contains('app.' + $_) }))
        foreach ($k in $keys) {
            $app = $AppCatalog[$k]
            $name = [string]$app['name']
            if (-not $name) { $name = [string]$k }
            if ($Star.Contains('app.' + $k)) { $name = '★ ' + $name }
            $it = $p.Add('app.' + $k, $name)
            $it.Note = [string]$app['source']
            $it.Detail = ('{0} package: {1}' -f $app['source'], $app['packageId'])
        }
        $out.Add(@{ Key = 'programs'; Label = 'Programs'; Picker = $p })
    }
    $starOrder = New-Object 'System.Collections.Generic.List[string]'
    foreach ($x in $Star) { $starOrder.Add([string]$x) }
    foreach ($c in (Get-FaiMenuCategory -Catalog $Catalog)) {
        $rows = @($c.Tweaks | Where-Object { -not $_.Tool })
        if ($rows.Count -eq 0) { continue }
        $p = [ListPicker]::new($c.Label, $true)
        $p.KeepResultLine = $false
        # ★ satırlar profil sırasıyla (HashSet eklenme sırasını korur; silme yok); kalanlar katalog sırasıyla.
        $starRows = @($rows | Where-Object { $Star.Contains([string]$_.Id) } | Sort-Object { $starOrder.IndexOf([string]$_.Id) })
        $tweaks = @($starRows + @($rows | Where-Object { -not $Star.Contains([string]$_.Id) }))
        foreach ($t in $tweaks) {
            $title = [string]$t.Title
            if ($Star.Contains([string]$t.Id)) { $title = '★ ' + $title }
            $it = $p.Add([string]$t.Id, $title)
            $it.Detail = ('{0} ({1})' -f $t.Description, $t.Id)
            $it.Color = Get-FaiRiskColor $t.Risk
            $tags = @()
            if ($t.Risk -ne 'Safe') { $tags += $t.Risk }
            if ($t.AlwaysConfirm) { $tags += 'asks every time' }
            $it.Note = $tags -join ', '
            $why = ''
            # Koşul okunamazsa satır açık kalır; motor çalışırken yine denetler.
            try { $why = $t.FirstFailedConditionNote($Context.SystemInfo) } catch { $why = '' }
            if ($why) {
                $it.Disabled = $true
                $it.Note = $why
            }
        }
        $out.Add(@{ Key = 'cat.' + $c.Name; Label = $c.Label; Picker = $p })
    }
    return , $out.ToArray()
}

function Set-FaiMenuMark {
    <# .SYNOPSIS  Bölüm satırlarını profile göre işaretler (tweak Id, uygulama 'app.<id>'); profil $null ise hepsi boş. #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [object[]] $Sections, [Profile] $FaiProfile)

    $ids = Get-FaiMenuProfileId -FaiProfile $FaiProfile
    foreach ($s in $Sections) {
        foreach ($it in $s.Picker.Items) { $it.Checked = $ids.Contains($it.Id) }
    }
}

function Get-FaiMenuSectionLabel {
    <# .SYNOPSIS  Ana ekran satırı: 'Interface 7/9 ›' (seçili / seçilebilir). #>
    param([Parameter(Mandatory = $true)] [hashtable] $Section)
    $n = 0
    foreach ($it in $Section.Picker.Items) { if (-not $it.Disabled) { $n++ } }
    return ('{0} {1}/{2} ›' -f $Section.Label, $Section.Picker.SelectedCount(), $n)
}

function Get-FaiMenuStarState {
    <#
    .SYNOPSIS
        ★ satırların durumu: @{ Count (seçilebilir ★ satır); Checked; State = 'All' | 'Some' | 'None' }.
        Koşulu tutmayan (Disabled) ★ satır sayılmaz; seçilebilir ★ yoksa 'None'.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [object[]] $Sections, [Parameter(Mandatory = $true)] $Star)

    $n = 0
    $on = 0
    foreach ($s in $Sections) {
        foreach ($it in $s.Picker.Items) {
            if ($it.Disabled -or -not $Star.Contains($it.Id)) { continue }
            $n++
            if ($it.Checked) { $on++ }
        }
    }
    $state = 'Some'
    if ($on -eq 0) { $state = 'None' }
    elseif ($on -eq $n) { $state = 'All' }
    return @{ Count = $n; Checked = $on; State = $state }
}

function Get-FaiMenuStarLabel {
    <# .SYNOPSIS  Ana ekranın ★ satırı: '[x] ★ recommended (N)'; kutu hepsi [x] / bazısı [~] / hiçbiri [ ]. #>
    param([Parameter(Mandatory = $true)] [hashtable] $State)
    $box = '[ ]'
    if ($State.State -eq 'All') { $box = '[x]' }
    elseif ($State.State -eq 'Some') { $box = '[~]' }
    return ('{0} ★ recommended ({1})' -f $box, $State.Count)
}

function Switch-FaiMenuStar {
    <#
    .SYNOPSIS
        Üç durumlu ★ kutusu: hepsi işaretliyse bütün seçilebilir ★ satırları kaldırır, değilse (bazısı / hiçbiri) hepsini
        işaretler. ★ dışı satırlara dokunmaz.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [object[]] $Sections, [Parameter(Mandatory = $true)] $Star)

    $on = ((Get-FaiMenuStarState -Sections $Sections -Star $Star).State -ne 'All')
    foreach ($s in $Sections) {
        foreach ($it in $s.Picker.Items) {
            if (-not $it.Disabled -and $Star.Contains($it.Id)) { $it.Checked = $on }
        }
    }
}

function Switch-FaiMenuSection {
    <# .SYNOPSIS  Ana ekranda sekme satırında Space: bütün seçilebilir satırlar işaretliyse kaldırır, değilse işaretler. #>
    param([Parameter(Mandatory = $true)] [hashtable] $Section)
    $items = @($Section.Picker.Items | Where-Object { -not $_.Disabled })
    $on = (@($items | Where-Object { -not $_.Checked }).Count -gt 0)
    foreach ($it in $items) { $it.Checked = $on }
}

function Test-FaiMenuEdgeGuard {
    <#
    .SYNOPSIS
        Edge koruması: profilde bloat.edge-remove varken katalogdaki tarayıcılardan ("browser": true) hiçbiri profilde
        değilse ve hiçbiri kurulu değilse (IPackageProvider) sarı uyarı + onay (varsayılan hayır). Devam edilecekse $true.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [Profile] $FaiProfile,
        [hashtable] $AppCatalog = @{}
    )

    $tweakIds = @($FaiProfile.Tweaks | ForEach-Object { [string]$_['Id'] })
    if ($tweakIds -notcontains 'bloat.edge-remove') { return $true }
    $appIds = @($FaiProfile.Apps | ForEach-Object { [string]$_['Id'] })
    $browsers = @($AppCatalog.Keys | Sort-Object | Where-Object { $AppCatalog[$_].Contains('browser') -and [bool]$AppCatalog[$_]['browser'] })
    foreach ($b in $browsers) { if ($appIds -contains $b) { return $true } }
    foreach ($b in $browsers) {
        $app = $AppCatalog[$b]
        # Denetlenemezse kurulu sayılmaz: uyarı yine çıkar, karar kullanıcıda.
        try { if ($Context.Packages.IsInstalled([string]$app['packageId'], [string]$app['source'])) { return $true } }
        catch { $Context.Logger.Info(('{0}: could not check whether it is installed: {1}' -f $b, $_.Exception.Message)) }
    }
    $names = @($browsers | ForEach-Object { [string]$AppCatalog[$_]['name'] })
    $hint = ''
    if ($names.Count -gt 0) { $hint = ' (mark {0} in Programs)' -f ($names -join ' or ') }
    $msg = 'Edge will be removed, but no other browser is marked or installed{0}. Remove Edge anyway?' -f $hint
    return [bool]$Context.Prompt.Confirm($msg)
}

function New-FaiMenuRunProfile {
    <#
    .SYNOPSIS
        Tuşlu menünün seçiminden çalıştırılacak profil ('selection'): işaretli, seçilebilir satırlar bölüm sırasıyla.
        Base (varsayılanların geldiği profil) içindeki parametreler ve keepAutostart korunur.
        Menüde işaretlemek onaydır: seçilen her tweak AutoConfirm'e girer (Caution sorulmaz; Risk ve AlwaysConfirm yine sorulur).
        Games: menüde düzenlenen oyun listesi (profil biçimi); boş değilse motor gaming.per-game tweak'ini üretir.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [object[]] $Sections, [Profile] $Base, [AllowEmptyCollection()] [object[]] $Games = @())

    $baseTweaks = @{}
    $baseApps = @{}
    if ($null -ne $Base) {
        foreach ($t in $Base.Tweaks) { $baseTweaks[[string]$t['Id']] = $t }
        foreach ($a in $Base.Apps) { $baseApps[[string]$a['Id']] = $a }
    }
    $tweaks = New-Object 'System.Collections.Generic.List[hashtable]'
    $apps = New-Object 'System.Collections.Generic.List[hashtable]'
    $auto = New-Object 'System.Collections.Generic.List[string]'
    foreach ($s in $Sections) {
        foreach ($it in $s.Picker.Items) {
            if (-not $it.Checked -or $it.Disabled) { continue }
            if ($it.Id -like 'app.*') {
                $appId = $it.Id.Substring(4)
                $keep = $false
                if ($baseApps.ContainsKey($appId)) { $keep = [bool]$baseApps[$appId]['KeepAutostart'] }
                $apps.Add(@{ Id = $appId; KeepAutostart = $keep })
            }
            else {
                $params = @{}
                if ($baseTweaks.ContainsKey($it.Id) -and $null -ne $baseTweaks[$it.Id]['Params']) { $params = $baseTweaks[$it.Id]['Params'] }
                $tweaks.Add(@{ Id = $it.Id; Params = $params })
                $auto.Add($it.Id)
            }
        }
    }
    $p = [Profile]::new()
    $p.Name = 'selection'
    $p.Tweaks = $tweaks.ToArray()
    $p.Apps = $apps.ToArray()
    $p.AutoConfirm = $auto.ToArray()
    $p.Games = (Copy-FaiMenuGame -Games $Games).ToArray()
    return $p
}

function Copy-FaiMenuGame {
    <#
    .SYNOPSIS
        Oyun listesinin kopyası (profil biçimi, alan sırası exe · priority · smtOff · excludeCore0; yalnız verilen
        alanlar, false yazılmaz) → List[object]. $null / boş liste boş döner.
    #>
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyCollection()] [object[]] $Games)

    $out = New-Object 'System.Collections.Generic.List[object]'
    foreach ($g in @($Games)) {
        if ($null -eq $g) { continue }
        $c = [ordered]@{ exe = [string]$g['exe'] }
        if ($g.Contains('priority')) { $c['priority'] = [string]$g['priority'] }
        if ([bool]$g['smtOff']) { $c['smtOff'] = $true }
        if ([bool]$g['excludeCore0']) { $c['excludeCore0'] = $true }
        $out.Add($c)
    }
    return , $out
}

function Get-FaiMenuGameNote {
    <# .SYNOPSIS  Oyun satırının özeti: 'High priority, SMT off, not on core 0'. #>
    param([Parameter(Mandatory = $true)] $Game)
    $parts = @()
    if ($Game.Contains('priority')) { $parts += ('{0} priority' -f $Game['priority']) }
    if ([bool]$Game['smtOff']) { $parts += 'SMT off' }
    if ([bool]$Game['excludeCore0']) { $parts += 'not on core 0' }
    return ($parts -join ', ')
}

function Edit-FaiMenuGameSetting {
    <#
    .SYNOPSIS
        Bir oyunun ayarlarını sorar: öncelik listesi (Get-FaiGamePriorityMap, 'Do not change' dahil), sonra çok seçimli
        çekirdek listesi (SMT off, core 0 dışı). Current verilirse değerleri başlangıç. Yeni oyun (profil biçimi) döner;
        Esc ya da hiçbir ayar seçilmezse $null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [string] $Exe,
        $Current = $null
    )

    $pp = [ListPicker]::new(('Priority for {0}' -f $Exe), $false)
    $pp.KeepResultLine = $false
    $order = @('High', 'AboveNormal', 'Normal', 'BelowNormal', 'Idle')
    $labels = @{ High = 'High'; AboveNormal = 'Above normal'; Normal = 'Normal'; BelowNormal = 'Below normal'; Idle = 'Idle' }
    $known = @((Get-FaiGamePriorityMap).Keys)
    foreach ($k in $order) { if ($known -ccontains $k) { [void]$pp.Add($k, $labels[$k]) } }
    $none = $pp.Add('none', 'Do not change')
    $none.Detail = 'Windows decides the priority, as usual.'
    $pp.Help = '↑↓ move · Enter choose · Esc cancel'
    if ($null -ne $Current) {
        $want = 'none'
        if ($Current.Contains('priority')) { $want = [string]$Current['priority'] }
        for ($i = 0; $i -lt $pp.Items.Count; $i++) { if ($pp.Items[$i].Id -ceq $want) { $pp.Cursor = $i } }
    }
    $r = $pp.Show($Context.Prompt)
    if ($r.Status -ne 'Ok') { return $null }
    $prio = $r.Id

    $cp = [ListPicker]::new(('Processor cores for {0}' -f $Exe), $true)
    $cp.KeepResultLine = $false
    $smt = $cp.Add('smtOff', 'SMT / Hyper-Threading off (one thread per core)')
    $smt.Detail = 'The game runs only on the first thread of each core.'
    $c0 = $cp.Add('excludeCore0', 'Keep off core 0')
    $c0.Detail = 'Core 0 handles most system work; the game uses the other cores.'
    if ($null -ne $Current) {
        $smt.Checked = [bool]$Current['smtOff']
        $c0.Checked = [bool]$Current['excludeCore0']
    }
    $cp.Help = '↑↓ move · Space mark · Enter confirm · Esc cancel'
    $r = $cp.Show($Context.Prompt)
    if ($r.Status -ne 'Ok') { return $null }

    $g = [ordered]@{ exe = $Exe }
    if ($prio -cne 'none') { $g['priority'] = $prio }
    if ($smt.Checked) { $g['smtOff'] = $true }
    if ($c0.Checked) { $g['excludeCore0'] = $true }
    if ($g.Count -eq 1) {
        Write-Host ('Nothing set for {0}; the list is unchanged.' -f $Exe) -ForegroundColor Yellow
        return $null
    }
    return $g
}

function Invoke-FaiMenuGameList {
    <#
    .SYNOPSIS
        'Other actions' → 'Per-game settings': oyun listesi (exe adı + ayar özeti) ve 'Add a game'. Oyunda Enter:
        Change settings / Remove. Ekleme: exe adı ReadLine ile ('.exe' yoksa eklenir; yol değil, yalnız dosya adı;
        aynı ad iki kez olmaz), sonra Edit-FaiMenuGameSetting. Games (List[object]) yerinde güncellenir; Esc döner.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [AllowEmptyCollection()] [System.Collections.Generic.List[object]] $Games
    )

    while ($true) {
        $gp = [ListPicker]::new('Per-game settings', $false)
        $gp.KeepResultLine = $false
        $gp.Help = '↑↓ move · Enter choose · i details · Esc back'
        for ($i = 0; $i -lt $Games.Count; $i++) {
            $it = $gp.Add(('game:{0}' -f $i), [string]$Games[$i]['exe'])
            $it.Note = Get-FaiMenuGameNote -Game $Games[$i]
        }
        $add = $gp.Add('add', 'Add a game')
        $add.Detail = 'Type the game''s file name (for example game.exe), then choose its priority and cores. Saved with your selection; Done applies it.'
        $r = $gp.Show($Context.Prompt)
        if ($r.Status -ne 'Ok') { return }

        if ($r.Id -eq 'add') {
            $name = ([string]$Context.Prompt.ReadLine('Game file name, for example game.exe (Enter: cancel)')).Trim()
            if (-not $name) { continue }
            if ($name -notmatch '\.[Ee][Xx][Ee]$') { $name = $name + '.exe' }
            if ($name -notmatch (Get-FaiGameExePattern)) {
                Write-Host ('Not a file name: {0} (only the name, for example game.exe; not a path).' -f $name) -ForegroundColor Red
                continue
            }
            $dup = @($Games | Where-Object { ([string]$_['exe']) -ieq $name })
            if ($dup.Count -gt 0) {
                Write-Host ('{0} is already in the list; choose it to change its settings.' -f $name) -ForegroundColor Yellow
                continue
            }
            $g = Edit-FaiMenuGameSetting -Context $Context -Exe $name
            if ($null -ne $g) { $Games.Add($g) }
            continue
        }

        $idx = [int]$r.Id.Substring(5)
        $exe = [string]$Games[$idx]['exe']
        $op = [ListPicker]::new($exe, $false)
        $op.KeepResultLine = $false
        [void]$op.Add('change', 'Change settings')
        [void]$op.Add('remove', 'Remove from the list')
        $or = $op.Show($Context.Prompt)
        if ($or.Status -ne 'Ok') { continue }
        if ($or.Id -eq 'remove') { $Games.RemoveAt($idx); continue }
        $g = Edit-FaiMenuGameSetting -Context $Context -Exe $exe -Current $Games[$idx]
        if ($null -ne $g) { $Games[$idx] = $g }
    }
}

function Get-FaiMenuGameCount {
    <# .SYNOPSIS  '1 game' / '3 games'. #>
    param([int] $Count)
    if ($Count -eq 1) { return '1 game' }
    return ('{0} games' -f $Count)
}

function Invoke-FaiMenuInteractive {
    <#
    .SYNOPSIS
        Tuşlu iki düzeyli menü (7.8 / 7.9). Ana ekranda Esc hiçbir şey yapmaz (çıkış yalnız Ctrl+C; girdi biterse menü
        kapanır); alt listede Esc geri döner. Done → Apply uygulayıp kapatır.
        Çıkış kodu: uygulanan işlerden biri hatalıysa 1, yoksa 0.
    .PARAMETER Recommended
        ★ recommended kümesi ve kayıtlı seçim yoksa varsayılan işaretler; $null ise gömülü 'recommended' profili
        (o da yoksa ★ satırı çıkmaz, hiçbir şey işaretlenmez).
    .PARAMETER StatePath
        Son seçimin dosyası; boşsa okunmaz / yazılmaz.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [Profile] $Recommended,
        [string] $StatePath = ''
    )

    $ui = $Context.Prompt
    $profileNames = @()
    # Ad dizisi tek nesne döner (return ,): @() ile sarılırsa ilk öğe dizinin kendisi olur, profil yüklenmez.
    try { $profileNames = Get-FaiEmbeddedProfileName } catch { $profileNames = @() }
    if ($null -eq $Recommended -and $profileNames -contains 'recommended') {
        try { $Recommended = Import-FaiEmbeddedProfile -Name 'recommended' }
        catch { $Context.Logger.Warn(('Profile recommended could not be loaded, nothing is marked: {0}' -f $_.Exception.Message)) }
    }
    # 'Other actions' profilleri: ★ kendi satırında.
    $otherProfiles = @($profileNames | Where-Object { $_ -ne 'recommended' })
    $star = Get-FaiMenuProfileId -FaiProfile $Recommended
    $base = $Recommended
    $source = 'nothing marked'
    if ($null -ne $base) { $source = '★ recommended' }
    $saved = Read-FaiMenuSelection -Context $Context -Path $StatePath
    if ($null -ne $saved) {
        $base = $saved
        $source = 'your last selection'
    }

    $sections = New-FaiMenuSection -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -Star $star
    Set-FaiMenuMark -Sections $sections -FaiProfile $base
    # Oyun başına ayarlar (profilin 'games' listesi): varsayılan kaynaktan; 'Other actions' → 'Per-game settings'.
    $games = New-Object 'System.Collections.Generic.List[object]'
    if ($null -ne $base) { $games = Copy-FaiMenuGame -Games $base.Games }

    $main =[ListPicker]::new('', $false)
    $main.KeepResultLine = $false
    $main.ReturnKeys = @('Space')
    # Çıkış yalnız Ctrl+C (konsolun varsayılanı; ListPicker.Show finally'si imleci geri getirir). Esc ana ekranda sessiz.
    $main.IgnoreEscape = $true
    $main.Help = '↑↓ move · Space mark ★ / whole tab · Enter open · i details · Ctrl+C exit'
    $rec = $null
    if ($null -ne $Recommended) {
        $rec = $main.Add('recommended', '')
        $rec.Detail = 'Space or Enter marks / clears every ★ row (rows whose condition is not met are skipped). Each row can still be changed in its tab.'
    }
    foreach ($s in $sections) {
        $it = $main.Add($s.Key, '')
        $it.Tag = $s
        $it.Detail = 'Enter opens the list; Space marks / clears the whole tab. In the list: Space marks, Enter confirms, Esc goes back without changes.'
    }
    $more = $main.Add('more', 'Other actions ›')
    $more.Detail = 'Per-game settings, reset the marks to ★ recommended or a profile, undo the last session, pause / resume Windows Update, run a tool.'
    # Tool tweakler (ör. BIOS'a yeniden başlatma) sekme satırı olmaz; burada başlığıyla çalıştırılır.
    $toolTweaks = @($Catalog.Values | Where-Object { $_.Tool } | Sort-Object Id)
    $done = $main.Add('done', 'Done')
    $done.Detail = 'Saves this selection for next time, then asks: preview or apply.'

    while ($true) {
        $total = 0
        foreach ($it in $main.Items) {
            if ($null -ne $it.Tag) {
                $it.Label = Get-FaiMenuSectionLabel -Section $it.Tag
                $total += $it.Tag.Picker.SelectedCount()
            }
        }
        if ($null -ne $rec) { $rec.Label = Get-FaiMenuStarLabel -State (Get-FaiMenuStarState -Sections $sections -Star $star) }
        $main.Title = 'FAI_WinOP — choose what to apply (defaults: {0})' -f $source
        $done.Note = '{0} selected' -f $total
        if ($games.Count -gt 0) { $done.Note = '{0} selected · {1}' -f $total, (Get-FaiMenuGameCount $games.Count) }
        $r = $main.Show($ui)
        if ($r.Status -ne 'Ok') {
            # Esc ana ekranda yok sayılır; yalnız girdi bitişi (ya da etkileşimsiz) menüyü kapatır.
            if ($r.InputEnded -or $r.Status -ne 'Cancelled') { return [int]$script:FaiMenuFailed }
            continue
        }

        if ($r.Id -eq 'recommended') {
            Switch-FaiMenuStar -Sections $sections -Star $star
            continue
        }
        $row = $main.Items[$r.Index]
        if ($r.Key -eq 'Space') {
            # Space yalnız ★ ve sekme satırlarında iş görür.
            if ($null -ne $row.Tag) { Switch-FaiMenuSection -Section $row.Tag }
            continue
        }
        if ($r.Id -eq 'done') {
            if ($total -eq 0 -and $games.Count -eq 0) { Write-Host 'Nothing selected.' -ForegroundColor Yellow; continue }
            $fp = New-FaiMenuRunProfile -Sections $sections -Base $base -Games $games.ToArray()
            if (-not (Test-FaiMenuEdgeGuard -Context $Context -FaiProfile $fp -AppCatalog $AppCatalog)) { continue }
            Save-FaiMenuSelection -Context $Context -Path $StatePath -FaiProfile $fp -Base $base
            $applied = Invoke-FaiMenuRun -Context $Context -Title ('{0} selected' -f $total) -Action {
                param($cx) Invoke-FaiEngine -FaiProfile $fp -Context $cx -Catalog $Catalog -AppCatalog $AppCatalog -AllowTools
            }
            if ($applied) { return [int]$script:FaiMenuFailed }
            continue
        }
        if ($r.Id -eq 'more') {
            $mp = [ListPicker]::new('Other actions', $false)
            if ($null -ne $Recommended) { [void]$mp.Add('recommended', 'Reset the marks to ★ recommended') }
            foreach ($n in $otherProfiles) { [void]$mp.Add('profile:' + $n, ("Reset the marks to profile '{0}'" -f $n)) }
            $gi = $mp.Add('games', 'Per-game settings ›')
            $gi.Note = Get-FaiMenuGameCount $games.Count
            $gi.Detail = 'Priority and processor cores for each game (by its .exe name). Saved with your selection; Done applies it (gaming.per-game).'
            [void]$mp.Add('undo', 'Undo the last session')
            [void]$mp.Add('pause', 'Pause Windows Update for 365 days')
            [void]$mp.Add('resume', 'Resume Windows Update')
            foreach ($tt in $toolTweaks) {
                $ti = $mp.Add('tool:' + [string]$tt.Id, [string]$tt.Title)
                $ti.Detail = ('{0} ({1})' -f $tt.Description, $tt.Id)
                $ti.Color = Get-FaiRiskColor $tt.Risk
                $why = ''
                try { $why = $tt.FirstFailedConditionNote($Context.SystemInfo) } catch { $why = '' }
                if ($why) { $ti.Disabled = $true; $ti.Note = $why }
            }
            $mr = $mp.Show($ui)
            if ($mr.Status -ne 'Ok') { continue }
            if ($mr.Id -eq 'recommended') {
                $base = $Recommended
                $source = '★ recommended'
                Set-FaiMenuMark -Sections $sections -FaiProfile $base
                $games = Copy-FaiMenuGame -Games $base.Games
            }
            elseif ($mr.Id -eq 'games') { Invoke-FaiMenuGameList -Context $Context -Games $games }
            elseif ($mr.Id -like 'profile:*') {
                try {
                    $base = Import-FaiEmbeddedProfile -Name $mr.Id.Substring(8)
                    $source = "profile '{0}'" -f $base.Name
                    Set-FaiMenuMark -Sections $sections -FaiProfile $base
                    $games = Copy-FaiMenuGame -Games $base.Games
                }
                catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red }
            }
            elseif ($mr.Id -like 'tool:*') {
                $toolId = $mr.Id.Substring(5)
                $tp = New-FaiSelectionProfile -Ids @($toolId) -Catalog $Catalog -Name 'tool'
                $null = Invoke-FaiMenuRun -Context $Context -Title ([string]$Catalog[$toolId].Title) -Action {
                    param($cx) Invoke-FaiEngine -FaiProfile $tp -Context $cx -Catalog $Catalog -AllowTools
                }
            }
            elseif ($mr.Id -eq 'undo') { Invoke-FaiMenuUndo -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog }
            elseif ($mr.Id -eq 'pause') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Pause updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -Off } }
            elseif ($mr.Id -eq 'resume') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Resume updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -On } }
            continue
        }
        $null = $row.Tag.Picker.Show($ui)
    }
}

function Invoke-FaiMenu {
    <#
    .SYNOPSIS
        Tuşlu konsolda iki düzeyli liste (Invoke-FaiMenuInteractive). Etkileşimsizse numaralı ana menü: 1 profil ·
        2 tweak seç (sekmeler Get-FaiMenuGroup) ve çalıştır · 3 son oturumu geri al · 4 Windows Update · 5 araçlar ·
        0 çıkış. Çalıştırmadan önce Edge koruması (Test-FaiMenuEdgeGuard) iki yolda da.
        Çıkış kodu: uygulanan işlerden biri hatalıysa 1, yoksa 0.
    .PARAMETER Recommended
        Tuşlu yol: ★ recommended kümesi ve varsayılan işaretler (kayıtlı seçim yoksa); boşsa gömülü 'recommended'.
    .PARAMETER StatePath
        Tuşlu yol: son seçimin dosyası (boşsa okunmaz / yazılmaz). Cli: Get-FaiMenuStatePath.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [Profile] $Recommended,
        [string] $StatePath = ''
    )

    $script:FaiMenuFailed = $false
    if ($Context.Prompt.IsInteractive()) {
        return (Invoke-FaiMenuInteractive -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -Recommended $Recommended -StatePath $StatePath)
    }
    $selected = New-Object 'System.Collections.Generic.HashSet[string]'
    $categories = Get-FaiMenuCategory -Catalog $Catalog
    $empty = 0
    while ($true) {
        Write-Host ''
        Write-Host 'FAI_WinOP — main menu' -ForegroundColor White
        Write-Host '  1  Apply a profile'
        Write-Host ('  2  Select and run tweaks (selected: {0})' -f $selected.Count)
        Write-Host '  3  Undo the last session'
        Write-Host '  4  Windows Update: pause / resume'
        Write-Host '  5  Tools'
        Write-Host '  0  Exit'
        $answer = ([string]$Context.Prompt.ReadLine('Choice')).Trim().ToLowerInvariant()
        if ($answer -eq '') {
            $empty++
            if ($empty -ge 5) { Write-Host 'No input; exiting.'; return [int]$script:FaiMenuFailed }
            continue
        }
        $empty = 0
        switch ($answer) {
            '0' { return [int]$script:FaiMenuFailed }
            'q' { return [int]$script:FaiMenuFailed }
            '1' {
                $names = Get-FaiEmbeddedProfileName
                Write-Host ''
                for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ('  {0}  {1}' -f ($i + 1), $names[$i]) }
                Write-Host '  f  Enter a file path or https URL'
                $pick = ([string]$Context.Prompt.ReadLine('Profile (Enter: back)')).Trim()
                if (-not $pick) { break }
                $spec = ''
                if ($pick.ToLowerInvariant() -eq 'f') { $spec = ([string]$Context.Prompt.ReadLine('Path / URL')).Trim() }
                elseif ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $names.Count) { $spec = $names[[int]$pick - 1] }
                else { $spec = $pick }
                if (-not $spec) { break }
                try { $fp = Resolve-FaiProfile -Spec $spec }
                catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red; break }
                if (-not (Test-FaiMenuEdgeGuard -Context $Context -FaiProfile $fp -AppCatalog $AppCatalog)) { break }
                $null = Invoke-FaiMenuRun -Context $Context -Title ("Profile '{0}'" -f $fp.Name) -Action {
                    param($cx) Invoke-FaiEngine -FaiProfile $fp -Context $cx -Catalog $Catalog -AppCatalog $AppCatalog
                }
            }
            '2' {
                while ($true) {
                    Write-Host ''
                    Write-Host 'Categories' -ForegroundColor White
                    for ($i = 0; $i -lt $categories.Count; $i++) {
                        $c = $categories[$i]
                        $n = @($c.Tweaks | Where-Object { $selected.Contains([string]$_.Id) }).Count
                        Write-Host ('  {0,2}  {1}  ({2}/{3})' -f ($i + 1), $c.Label, $n, $c.Tweaks.Count)
                    }
                    $pick = ([string]$Context.Prompt.ReadLine(('Category number, r: run selected ({0}), Enter: back' -f $selected.Count))).Trim().ToLowerInvariant()
                    if ($pick -eq '') { break }
                    if ($pick -eq 'r') {
                        if ($selected.Count -eq 0) { Write-Host 'No tweaks selected.' -ForegroundColor Yellow; continue }
                        $ids = @($selected | Sort-Object)
                        $fp = New-FaiSelectionProfile -Ids $ids -Catalog $Catalog -AppCatalog $AppCatalog
                        if (-not (Test-FaiMenuEdgeGuard -Context $Context -FaiProfile $fp -AppCatalog $AppCatalog)) { continue }
                        $null = Invoke-FaiMenuRun -Context $Context -Title ('{0} tweaks' -f $ids.Count) -Action {
                            param($cx) Invoke-FaiEngine -FaiProfile $fp -Context $cx -Catalog $Catalog -AppCatalog $AppCatalog -AllowTools
                        }
                        continue
                    }
                    if ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $categories.Count) {
                        $c = $categories[[int]$pick - 1]
                        Invoke-FaiMenuChecklist -Context $Context -Title $c.Label -Tweaks $c.Tweaks -Selected $selected
                        continue
                    }
                    Write-Host "Not understood: $pick" -ForegroundColor Red
                }
            }
            '3' { Invoke-FaiMenuUndo -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog }
            '4' {
                $pick = ([string]$Context.Prompt.ReadLine('p: pause for 365 days, r: resume, Enter: back')).Trim().ToLowerInvariant()
                if ($pick -eq 'p') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Pause updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -Off } }
                elseif ($pick -eq 'r') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Resume updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -On } }
            }
            '5' {
                $tools = @($Catalog.Values | Where-Object { $_.Tool } | Sort-Object Id)
                if ($tools.Count -eq 0) { Write-Host 'No tools.'; break }
                Write-Host ''
                for ($i = 0; $i -lt $tools.Count; $i++) {
                    Write-Host ('  {0}  {1}  ({2})' -f ($i + 1), $tools[$i].Title, $tools[$i].Id) -ForegroundColor (Get-FaiRiskColor $tools[$i].Risk)
                }
                $pick = ([string]$Context.Prompt.ReadLine('Tool number (Enter: back)')).Trim()
                if (-not ($pick -match '^\d+$' -and [int]$pick -ge 1 -and [int]$pick -le $tools.Count)) { break }
                $fp = New-FaiSelectionProfile -Ids @([string]$tools[[int]$pick - 1].Id) -Catalog $Catalog -Name 'tool'
                $null = Invoke-FaiMenuRun -Context $Context -Title $tools[[int]$pick - 1].Title -Action {
                    param($cx) Invoke-FaiEngine -FaiProfile $fp -Context $cx -Catalog $Catalog -AllowTools
                }
            }
            default { Write-Host "Not understood: $answer" -ForegroundColor Red }
        }
    }
}

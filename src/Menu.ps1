# Etkileşimli menü (profil verilmeden çalıştırılınca). Girdi yalnız $Context.Prompt'tan gelir (testte FakePromptProvider).
#
# Tuşlu yol (7.8; Prompt.IsInteractive): iki düzey ListPicker. Ana ekran: 'Programs' (katalog uygulamaları), tweak
# kategorileri ('Interface 7/9 ›': seçili / seçilebilir), 'Other actions ›' (profil varsayılanı, geri al, Windows Update),
# en altta 'Done'. Enter bölüme girer; bölümde Space işaretler, Enter onaylar, Esc değişikliği geri alıp döner.
# Koşulu tutmayan tweak gri, seçilemez (Note'ta koşul). Varsayılan işaretler: kayıtlı son seçim (7.9), yoksa / bozuksa
# (uyarıyla) seçilen profil. Done: seçim kaydedilir (%LOCALAPPDATA%\FAI_WinOP\menu-selection.json, IFileProvider;
# -DryRun'da yazılmaz), sonra Preview / Apply / Back; uygulanınca menü kapanır.
#
# Numaralı yol (etkileşimsiz: CI, yönlendirilmiş girdi): ReadLine. Seçim söz dizimi: '1 3 5', '1,3', '2-4'; 'a' hepsi
# (all), 'n' hiçbiri (none), Enter tamam. Çalıştırmadan önce P (preview: dry-run) / A (apply) / B (back) sorulur;
# önizleme sonrası aynı soru tekrar gelir. Boş yanıt ana menüde yeniden çizer; art arda çok boş yanıt (kapalı girdi)
# menüyü kapatır. Bu yol kayıtlı seçimi okumaz / yazmaz.

function Get-FaiCategoryLabel {
    <# .SYNOPSIS  Kategori adı → başlık (bilinmeyen ad kendisi). Sıra: menüdeki sıra. #>
    return [ordered]@{
        setup    = 'Setup'
        ui       = 'Interface'
        bloat    = 'Bloatware'
        privacy  = 'Privacy'
        sound    = 'Sound'
        power    = 'Power'
        graphics = 'Graphics'
        gaming   = 'Gaming'
        system   = 'System'
        refresh  = 'Tools'
    }
}

function Get-FaiMenuCategory {
    <#
    .SYNOPSIS
        Katalogu kategorilere böler: @{ Name; Label; Tweaks (Id sıralı) } listesi, Get-FaiCategoryLabel sırasıyla;
        bilinmeyen kategoriler sonda alfabetik.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [hashtable] $Catalog)

    $labels = Get-FaiCategoryLabel
    $groups = @{}
    foreach ($t in @($Catalog.Values)) {
        $c = [string]$t.Category
        if (-not $groups.ContainsKey($c)) { $groups[$c] = New-Object 'System.Collections.Generic.List[object]' }
        $groups[$c].Add($t)
    }
    $order = New-Object 'System.Collections.Generic.List[string]'
    foreach ($k in $labels.Keys) { if ($groups.ContainsKey($k)) { $order.Add($k) } }
    foreach ($k in @($groups.Keys | Sort-Object)) { if (-not $order.Contains($k)) { $order.Add($k) } }
    $out = New-Object 'System.Collections.Generic.List[object]'
    foreach ($k in $order) {
        $label = $k
        if ($labels.Contains($k)) { $label = $labels[$k] }
        $out.Add(@{ Name = $k; Label = $label; Tweaks = @($groups[$k] | Sort-Object Id) })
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
        Menü seçimini (Profile) profil biçiminde IFileProvider ile yazar: ad 'menu-selection', parametreler ve
        keepAutostart korunur. Biçim / doğrulama Export-FaiProfile ile ortak (ConvertTo-FaiProfileJson). Yol boşsa ya da
        -DryRun'da yazmaz; yazılamazsa uyarır (menü sürer).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [string] $Path = '',
        [Parameter(Mandatory = $true)] [Profile] $FaiProfile
    )
    if (-not $Path -or $Context.DryRun) { return }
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
        autoConfirm = @($FaiProfile.AutoConfirm)
        apps        = $apps.ToArray()
    }
    try {
        $json = ConvertTo-FaiProfileJson -Data $data -Label 'Menu selection'
        $Context.Files.WriteBytes($Path, (New-Object System.Text.UTF8Encoding($false)).GetBytes($json))
    }
    catch { $Context.Logger.Warn(('Menu selection could not be saved ({0}): {1}' -f $Path, $_.Exception.Message)) }
}

function New-FaiMenuSection {
    <#
    .SYNOPSIS
        Tuşlu menünün bölümleri: @{ Key; Label; Picker } listesi. 'programs' (uygulama kataloğu boş değilse; satır kimliği
        'app.<id>'), sonra Get-FaiMenuCategory sırasıyla kategoriler. Koşulu tutmayan tweak Disabled, Note'ta koşul.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{}
    )

    $out = New-Object 'System.Collections.Generic.List[object]'
    if ($AppCatalog.Count -gt 0) {
        $p = [ListPicker]::new('Which programs?', $true)
        # Sayaç ana ekranda; bölümden çıkınca sonuç satırı birikmesin.
        $p.KeepResultLine = $false
        foreach ($k in @($AppCatalog.Keys | Sort-Object)) {
            $app = $AppCatalog[$k]
            $name = [string]$app['name']
            if (-not $name) { $name = [string]$k }
            $it = $p.Add('app.' + $k, $name)
            $it.Note = [string]$app['source']
            $it.Detail = ('{0} package: {1}' -f $app['source'], $app['packageId'])
        }
        $out.Add(@{ Key = 'programs'; Label = 'Programs'; Picker = $p })
    }
    foreach ($c in (Get-FaiMenuCategory -Catalog $Catalog)) {
        $p = [ListPicker]::new($c.Label, $true)
        $p.KeepResultLine = $false
        foreach ($t in $c.Tweaks) {
            $it = $p.Add([string]$t.Id, [string]$t.Title)
            $it.Detail = ('{0} ({1})' -f $t.Description, $t.Id)
            $it.Color = Get-FaiRiskColor $t.Risk
            $tags = @()
            if ($t.Risk -ne 'Safe') { $tags += $t.Risk }
            if ($t.Tool) { $tags += 'tool' }
            if ($t.AlwaysConfirm) { $tags += 'asks every time' }
            $it.Note = $tags -join ', '
            $why = ''
            # Koşul okunamazsa satır açık kalır; motor çalışırken yine denetler.
            try { $why = $t.FirstFailedCondition($Context.SystemInfo) } catch { $why = '' }
            if ($why) {
                $it.Disabled = $true
                $it.Note = 'condition not met: ' + $why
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

    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    if ($null -ne $FaiProfile) {
        foreach ($t in $FaiProfile.Tweaks) { [void]$ids.Add([string]$t['Id']) }
        foreach ($a in $FaiProfile.Apps) { [void]$ids.Add('app.' + [string]$a['Id']) }
    }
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

function New-FaiMenuRunProfile {
    <#
    .SYNOPSIS
        Tuşlu menünün seçiminden çalıştırılacak profil ('selection'): işaretli, seçilebilir satırlar bölüm sırasıyla.
        Base (varsayılanların geldiği profil) içindeki parametreler, keepAutostart ve autoConfirm korunur.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [object[]] $Sections, [Profile] $Base)

    $baseTweaks = @{}
    $baseApps = @{}
    $baseAuto = @()
    if ($null -ne $Base) {
        foreach ($t in $Base.Tweaks) { $baseTweaks[[string]$t['Id']] = $t }
        foreach ($a in $Base.Apps) { $baseApps[[string]$a['Id']] = $a }
        $baseAuto = @($Base.AutoConfirm)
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
                if ($baseAuto -contains $it.Id) { $auto.Add($it.Id) }
            }
        }
    }
    $p = [Profile]::new()
    $p.Name = 'selection'
    $p.Tweaks = $tweaks.ToArray()
    $p.Apps = $apps.ToArray()
    $p.AutoConfirm = $auto.ToArray()
    return $p
}

function Invoke-FaiMenuInteractive {
    <#
    .SYNOPSIS
        Tuşlu iki düzeyli menü (7.8 / 7.9). Esc ana ekranda menüyü kapatır; Done → Apply uygulayıp kapatır.
        Çıkış kodu: uygulanan işlerden biri hatalıysa 1, yoksa 0.
    .PARAMETER DefaultProfile
        Varsayılan işaretler (kayıtlı seçim yoksa); $null ise ilk gömülü profil (o da yoksa hiçbiri).
    .PARAMETER StatePath
        Son seçimin dosyası; boşsa okunmaz / yazılmaz.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [Profile] $DefaultProfile,
        [string] $StatePath = ''
    )

    $ui = $Context.Prompt
    $profileNames = @()
    # Ad dizisi tek nesne döner (return ,): @() ile sarılırsa ilk öğe dizinin kendisi olur, profil yüklenmez.
    try { $profileNames = Get-FaiEmbeddedProfileName } catch { $profileNames = @() }
    if ($null -eq $DefaultProfile -and $profileNames.Count -gt 0) {
        try { $DefaultProfile = Import-FaiEmbeddedProfile -Name $profileNames[0] }
        catch { $Context.Logger.Warn(('Profile {0} could not be loaded, nothing is marked: {1}' -f $profileNames[0], $_.Exception.Message)) }
    }
    $base = $DefaultProfile
    $source = 'nothing marked'
    if ($null -ne $base) { $source = "profile '{0}'" -f $base.Name }
    $saved = Read-FaiMenuSelection -Context $Context -Path $StatePath
    if ($null -ne $saved) {
        $base = $saved
        $source = 'your last selection'
    }

    $sections = New-FaiMenuSection -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog
    Set-FaiMenuMark -Sections $sections -FaiProfile $base

    $main = [ListPicker]::new('', $false)
    $main.KeepResultLine = $false
    $main.Help = '↑↓ move · Enter open · i details · Esc exit'
    foreach ($s in $sections) {
        $it = $main.Add($s.Key, '')
        $it.Tag = $s
        $it.Detail = 'Enter opens the list; Space marks, Enter confirms, Esc goes back without changes.'
    }
    $more = $main.Add('more', 'Other actions ›')
    $more.Detail = 'Reset the marks to a profile, undo the last session, pause / resume Windows Update.'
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
        $main.Title = 'FAI_WinOP — choose what to apply (defaults: {0})' -f $source
        $done.Note = '{0} selected' -f $total
        $r = $main.Show($ui)
        if ($r.Status -ne 'Ok') { return [int]$script:FaiMenuFailed }

        if ($r.Id -eq 'done') {
            if ($total -eq 0) { Write-Host 'Nothing selected.' -ForegroundColor Yellow; continue }
            $fp = New-FaiMenuRunProfile -Sections $sections -Base $base
            Save-FaiMenuSelection -Context $Context -Path $StatePath -FaiProfile $fp
            $applied = Invoke-FaiMenuRun -Context $Context -Title ('{0} selected' -f $total) -Action {
                param($cx) Invoke-FaiEngine -FaiProfile $fp -Context $cx -Catalog $Catalog -AppCatalog $AppCatalog -AllowTools
            }
            if ($applied) { return [int]$script:FaiMenuFailed }
            continue
        }
        if ($r.Id -eq 'more') {
            $mp = [ListPicker]::new('Other actions', $false)
            foreach ($n in $profileNames) { [void]$mp.Add('profile:' + $n, ("Reset the marks to profile '{0}'" -f $n)) }
            [void]$mp.Add('undo', 'Undo the last session')
            [void]$mp.Add('pause', 'Pause Windows Update for 365 days')
            [void]$mp.Add('resume', 'Resume Windows Update')
            $mr = $mp.Show($ui)
            if ($mr.Status -ne 'Ok') { continue }
            if ($mr.Id -like 'profile:*') {
                try {
                    $base = Import-FaiEmbeddedProfile -Name $mr.Id.Substring(8)
                    $source = "profile '{0}'" -f $base.Name
                    Set-FaiMenuMark -Sections $sections -FaiProfile $base
                }
                catch { Write-Host ('ERROR: {0}' -f $_.Exception.Message) -ForegroundColor Red }
            }
            elseif ($mr.Id -eq 'undo') { Invoke-FaiMenuUndo -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog }
            elseif ($mr.Id -eq 'pause') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Pause updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -Off } }
            elseif ($mr.Id -eq 'resume') { $null = Invoke-FaiMenuRun -Context $Context -Title 'Resume updates' -Action { param($cx) Invoke-FaiUpdatesSwitch -Context $cx -On } }
            continue
        }
        $section = $main.Items[$r.Index].Tag
        $null = $section.Picker.Show($ui)
    }
}

function Invoke-FaiMenu {
    <#
    .SYNOPSIS
        Tuşlu konsolda iki düzeyli liste (Invoke-FaiMenuInteractive). Etkileşimsizse numaralı ana menü: 1 profil ·
        2 tweak seç ve çalıştır · 3 son oturumu geri al · 4 Windows Update · 5 araçlar · 0 çıkış.
        Çıkış kodu: uygulanan işlerden biri hatalıysa 1, yoksa 0.
    .PARAMETER DefaultProfile
        Tuşlu yol: varsayılan işaretler (kayıtlı seçim yoksa); boşsa ilk gömülü profil.
    .PARAMETER StatePath
        Tuşlu yol: son seçimin dosyası (boşsa okunmaz / yazılmaz). Cli: Get-FaiMenuStatePath.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [Profile] $DefaultProfile,
        [string] $StatePath = ''
    )

    $script:FaiMenuFailed = $false
    if ($Context.Prompt.IsInteractive()) {
        return (Invoke-FaiMenuInteractive -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -DefaultProfile $DefaultProfile -StatePath $StatePath)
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

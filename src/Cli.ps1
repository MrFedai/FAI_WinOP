# Komut satırı (docs/ROADMAP.md 2.4). Giriş: src/Entry.ps1 → Invoke-FaiCli -Bound $PSBoundParameters.
#
# Çıkış kodları: 0 tamam · 1 raporda HATA ya da çalıştırma hatası · 2 kullanım hatası · 3 yükseltme reddedildi / yok.
# Yönetici gerektirmeyenler: -List, -Status (okunamayan 'unknown'), -ExportProfile, -ExportLayout, -Version (indirilen sürüm kendi yükseltir).
# Diğer her şey yönetici ister: dosyadan çalıştıysa UAC ile kendini aynı parametrelerle yeniden başlatır; irm | iex
# ile (dosyasız) çalıştıysa yükseltemez, get.ps1 tek satırını önerir.
# Yükseltme farklı bir yönetici hesabıyla yapılırsa HKCU o hesabınkidir: yönetici işi durur (3), -AllowOtherUser ile
# bilerek sürer; masaüstü sahibi bulunamazsa uyarıp sürer (Test-FaiSessionUser). Önizleme (-DryRun) de denetlenir.
# Yeniden başlatmalarda (UAC, -Version, devam komutu) göreli yol argümanları mutlak yapılır (ConvertTo-FaiAbsoluteBound).

function Get-FaiRepoUrl { return 'https://github.com/MrFedai/FAI_WinOP' }

function Get-FaiDataDir {
    <# .SYNOPSIS  %ProgramData%\FAI_WinOP (yedek, günlük, betikler, shared\: devam kopyası). Yalnız yönetici: Protect-FaiDataDirectory. #>
    return (Join-Path $env:ProgramData 'FAI_WinOP')
}

function Get-FaiUserDataDir {
    <# .SYNOPSIS  %LOCALAPPDATA%\FAI_WinOP (yönetici gerektirmeyen işlerin günlüğü; ProgramData'ya dokunulmaz). #>
    return (Join-Path $env:LOCALAPPDATA 'FAI_WinOP')
}

function Get-FaiMenuStatePath {
    <# .SYNOPSIS  Menüde son yapılan seçimin dosyası (profil biçimi): %LOCALAPPDATA%\FAI_WinOP\menu-selection.json; tanımsızsa boş. #>
    if (-not $env:LOCALAPPDATA) { return '' }
    return (Join-Path (Get-FaiUserDataDir) 'menu-selection.json')
}

function Test-FaiNeedsAdmin {
    <# .SYNOPSIS  Çalıştırma yönetici ister mi. -Status / -ExportProfile / -ExportLayout istemez; bu işler ProgramData'ya da dokunmaz. #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([System.Collections.IDictionary] $Options = @{})
    $exportProfile = $Options.Contains('ExportProfile') -and [bool][string]$Options['ExportProfile']
    $exportLayout = $Options.Contains('ExportLayout') -and [bool]$Options['ExportLayout']
    $status = $Options.Contains('Status') -and [bool]$Options['Status']
    return (-not ($exportProfile -or $exportLayout -or $status))
}

function Initialize-FaiRunStorage {
    <#
    .SYNOPSIS
        Günlük ve yedek klasörünü seçer. Yönetici işi: veri klasörü önce korunur (Protect-FaiDataDirectory), ikisi de
        orada. Yönetici gerektirmeyen iş: ProgramData'ya hiç dokunulmaz (sağlayıcı çağrılmaz), ikisi kullanıcının klasöründe.
    .OUTPUTS
        @{ LogDir; BackupRoot; Quarantined = <kenara alınanlar>; AclFixed = <izni düzeltilen klasörler> }
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)] [bool] $NeedsAdmin,
        [Parameter(Mandatory = $true)] [IFileSecurityProvider] $Security,
        [string] $DataDir = '',
        [string] $UserDataDir = ''
    )
    if (-not $NeedsAdmin) {
        if (-not $UserDataDir) { $UserDataDir = Get-FaiUserDataDir }
        return @{
            LogDir = ($UserDataDir.TrimEnd('\') + '\logs'); BackupRoot = ($UserDataDir.TrimEnd('\') + '\backup')
            Quarantined = [string[]]@(); AclFixed = [string[]]@()
        }
    }
    if (-not $DataDir) { $DataDir = Get-FaiDataDir }
    $guard = Protect-FaiDataDirectory -Security $Security -Path $DataDir
    return @{
        LogDir = ($DataDir.TrimEnd('\') + '\logs'); BackupRoot = ($DataDir.TrimEnd('\') + '\backup')
        Quarantined = [string[]]@($guard['Quarantined']); AclFixed = [string[]]@($guard['AclFixed'])
    }
}

function Get-FaiDocumentsDir {
    <# .SYNOPSIS  Belgeler\FAI_WinOP (dışa aktarılan profiller). #>
    return (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'FAI_WinOP')
}

function Test-FaiIsAdmin {
    <# .SYNOPSIS  Süreç yükseltilmiş yönetici olarak mı çalışıyor. #>
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-FaiSessionUser {
    <#
    .SYNOPSIS
        Süreci çalıştıran hesap = masaüstü oturumunun sahibi mi. SID'ler varsa SID, yoksa ad (büyük / küçük harf
        duyarsız) karşılaştırılır.
    .OUTPUTS
        @{ Status = 'Same' | 'Other' | 'Unknown' (sahip bulunamadı); Process = <süreç hesabı>; Owner = <sahip> }
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory = $true)] [ISessionUserProvider] $Provider)

    $proc = $Provider.GetProcessUser()
    $owner = $Provider.GetSessionOwner()
    $procName = ''
    $procSid = ''
    if ($null -ne $proc) { $procName = [string]$proc['Name']; $procSid = [string]$proc['Sid'] }
    $ownerName = ''
    $ownerSid = ''
    if ($null -ne $owner) { $ownerName = [string]$owner['Name']; $ownerSid = [string]$owner['Sid'] }
    $result = @{ Status = 'Unknown'; Process = $procName; Owner = $ownerName }
    if ($procSid -and $ownerSid) { $same = ($procSid -eq $ownerSid) }
    elseif ($procName -and $ownerName) { $same = ($procName -eq $ownerName) }
    else { return $result }
    if ($same) { $result['Status'] = 'Same' } else { $result['Status'] = 'Other' }
    return $result
}

function Get-FaiWorkingDir {
    <# .SYNOPSIS  Geçerli çalışma klasörü (göreli yolların tabanı). #>
    return (Get-Location).ProviderPath
}

function Resolve-FaiLocalPath {
    <#
    .SYNOPSIS
        Yazılacak dosyanın mutlak yolu: göreli yol PowerShell konumuna göredir. [IO.Path]::GetFullPath süreç klasörünü
        kullanır; Set-Location onu değiştirmez.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory = $true)] [string] $Path)

    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function ConvertTo-FaiAbsolutePath {
    <#
    .SYNOPSIS
        Windows yolunu BaseDir'e göre mutlak yapar ve '.' / '..' parçalarını çözer (platformdan bağımsız: birim testleri
        Linux'ta da aynı sonucu verir). Mutlak yol (C:\..., \\sunucu\pay\...) yalnız düzgünleştirilir; '\x' BaseDir'in
        sürücüsüne göredir. Çözülemeyen biçim olduğu gibi döner.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [string] $BaseDir
    )

    $p = $Path.Trim()
    $base = $BaseDir.Trim()
    if ($p -match '^[A-Za-z]:[\\/]' -or $p -match '^[\\/]{2}') { $full = $p }
    elseif ($p -match '^[A-Za-z]:') { return $p }
    elseif ($p -match '^[\\/]') {
        if ($base -notmatch '^[A-Za-z]:') { return $p }
        $full = $base.Substring(0, 2) + $p
    }
    else { $full = $base.TrimEnd('\', '/') + '\' + $p }

    if ($full -match '^[\\/]{2}([^\\/]+)[\\/]([^\\/]+)(.*)$') {
        $prefix = '\\' + $Matches[1] + '\' + $Matches[2]
        $rest = $Matches[3]
    }
    elseif ($full -match '^([A-Za-z]:)(.*)$') {
        $prefix = $Matches[1]
        $rest = $Matches[2]
    }
    else { return $p }

    $parts = New-Object 'System.Collections.Generic.List[string]'
    foreach ($seg in ($rest -split '[\\/]')) {
        if ($seg -eq '' -or $seg -eq '.') { continue }
        if ($seg -eq '..') {
            if ($parts.Count -gt 0) { $parts.RemoveAt($parts.Count - 1) }
            continue
        }
        $parts.Add($seg)
    }
    return ($prefix + '\' + ($parts -join '\'))
}

function ConvertTo-FaiAbsoluteBound {
    <#
    .SYNOPSIS
        Yeniden başlatma (UAC, -Version, devam komutu) için parametre kopyası: yol alan değerler mutlak. Yeni süreç
        farklı çalışma klasöründe başlayabilir (UAC: System32). Yol sayılan: -Profile (URL değil; .json, '\' / '/'
        içeren ya da var olan dosya) ve -ExportProfile (.json ya da '\' / '/' içeren). Ad (gömülü profil, dışa aktarma
        adı) ve URL olduğu gibi kalır.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)] [System.Collections.IDictionary] $Bound,
        [string] $BaseDir = ''
    )

    if (-not $BaseDir) { $BaseDir = Get-FaiWorkingDir }
    $out = @{}
    foreach ($k in @($Bound.Keys)) { $out[[string]$k] = $Bound[$k] }
    foreach ($key in @('Profile', 'FaiProfile', 'ExportProfile')) {
        if (-not $out.ContainsKey($key)) { continue }
        $v = [string]$out[$key]
        if (-not $v -or $v -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { continue }
        $isPath = $v -like '*.json' -or $v.Contains('\') -or $v.Contains('/')
        if (-not $isPath -and $key -ne 'ExportProfile') { $isPath = Test-Path -LiteralPath $v -PathType Leaf }
        if ($isPath) { $out[$key] = ConvertTo-FaiAbsolutePath -Path $v -BaseDir $BaseDir }
    }
    return $out
}

function Split-FaiList {
    <# .SYNOPSIS  '-Only a,b' (powershell -File virgüllü listeyi tek metin verir) → @('a','b'); boşlar atılır. #>
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyCollection()] [string[]] $Items)

    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in @($Items)) {
        foreach ($p in ([string]$item -split ',')) {
            $t = $p.Trim()
            if ($t -and -not $out.Contains($t)) { $out.Add($t) }
        }
    }
    return , $out.ToArray()
}

function ConvertTo-FaiArgumentString {
    <#
    .SYNOPSIS
        $PSBoundParameters → komut satırı metni (yeniden başlatma için). Anahtarlar sabit sırada, Exclude'dakiler hariç.
        Anahtar (switch) yalnız açıksa yazılır; dizi virgülle birleşir; değer çift tırnak içinde.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [System.Collections.IDictionary] $Bound,
        [string[]] $Exclude = @()
    )

    $parts = New-Object 'System.Collections.Generic.List[string]'
    foreach ($key in @($Bound.Keys | ForEach-Object { [string]$_ } | Sort-Object)) {
        if ($Exclude -contains $key) { continue }
        $v = $Bound[$key]
        if ($v -is [System.Management.Automation.SwitchParameter]) {
            if ($v.IsPresent) { $parts.Add('-' + $key) }
            continue
        }
        if ($v -is [bool]) {
            if ($v) { $parts.Add('-' + $key) }
            continue
        }
        if ($v -is [array]) { $v = (@($v) | ForEach-Object { [string]$_ }) -join ',' }
        $text = [string]$v
        if ($text -eq '') { continue }
        $parts.Add(('-{0} "{1}"' -f $key, $text.Replace('"', '\"')))
    }
    return ($parts -join ' ')
}

function Get-FaiWebText {
    <# .SYNOPSIS  URL'nin içeriğini UTF-8 metin olarak indirir (TLS 1.2 açık). #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [string] $Url)

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $wc = New-Object System.Net.WebClient
    try {
        $wc.Encoding = [System.Text.Encoding]::UTF8
        return $wc.DownloadString($Url)
    }
    finally { $wc.Dispose() }
}

function Test-FaiSha256 {
    <#
    .SYNOPSIS
        Dosyanın SHA-256'sı .sha256 metnindeki ('<hex>  <ad>' ya da yalnız '<hex>') değerle aynı mı. Biçim bozuksa hata.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [Parameter(Mandatory = $true)] [AllowEmptyString()] [string] $HashText
    )

    $expected = ([string]$HashText).Trim().Split([char[]]@(' ', "`t", "`r", "`n"), [StringSplitOptions]::RemoveEmptyEntries)
    if ($expected.Count -lt 1 -or $expected[0] -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid SHA-256 file.' }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    return ($actual.ToLowerInvariant() -eq $expected[0].ToLowerInvariant())
}

function Get-FaiVerifiedScript {
    <#
    .SYNOPSIS
        BaseUrl/install.ps1 ve BaseUrl/install.ps1.sha256'yı indirir, doğrular; doğru ise yerel yolu döndürür.
        Eşleşmezse dosyayı siler ve hata fırlatır (çalıştırma durur).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string] $BaseUrl,
        [Parameter(Mandatory = $true)] [string] $Destination
    )

    $base = $BaseUrl.TrimEnd('/')
    $dir = Split-Path -Parent $Destination
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    Write-Host ("Downloading: {0}/install.ps1" -f $base)
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $wc = New-Object System.Net.WebClient
    try { $wc.DownloadFile($base + '/install.ps1', $Destination) }
    finally { $wc.Dispose() }
    $hashText = Get-FaiWebText -Url ($base + '/install.ps1.sha256')
    if (-not (Test-FaiSha256 -Path $Destination -HashText $hashText)) {
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw 'SHA-256 check FAILED: the downloaded install.ps1 does not match the published hash; not run.'
    }
    Write-Host 'SHA-256 verified.' -ForegroundColor Green
    return $Destination
}

function Resolve-FaiProfile {
    <#
    .SYNOPSIS
        -Profile değeri → Profile: https URL (indirilir), var olan / .json ile biten yol, yoksa gömülü profil adı.
        Düz http reddedilir.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [string] $Spec)

    if ($Spec -match '^https://') {
        $text = Get-FaiWebText -Url $Spec
        return [Profile]::FromHashtable((ConvertFrom-JsonText -Json $text.TrimStart([char]0xFEFF)), $Spec)
    }
    if ($Spec -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { throw "Profile URL must be https: $Spec" }
    if ((Test-Path -LiteralPath $Spec -PathType Leaf) -or $Spec -like '*.json') { return Import-FaiProfileFile -Path $Spec }
    return Import-FaiEmbeddedProfile -Name $Spec
}

function Select-FaiProfileItem {
    <#
    .SYNOPSIS
        Profili -Only / -Skip ile süzer (yeni Profile döndürür). Kimlikler: tweak Id, uygulama 'app.<id>',
        oyunlar 'gaming.per-game', düzen 'layout.profile'. Only boşsa hepsi; Skip her zaman çıkarır.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [Profile] $FaiProfile,
        [string[]] $Only = @(),
        [string[]] $Skip = @()
    )

    $p = [Profile]::new()
    $p.Name = $FaiProfile.Name
    $p.Description = $FaiProfile.Description
    $p.AutoConfirm = $FaiProfile.AutoConfirm
    $tweaks = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($t in $FaiProfile.Tweaks) { if (Test-FaiKeepId -Id ([string]$t['Id']) -Only $Only -Skip $Skip) { $tweaks.Add($t) } }
    $p.Tweaks = $tweaks.ToArray()
    $apps = New-Object 'System.Collections.Generic.List[hashtable]'
    foreach ($a in $FaiProfile.Apps) { if (Test-FaiKeepId -Id ('app.' + [string]$a['Id']) -Only $Only -Skip $Skip) { $apps.Add($a) } }
    $p.Apps = $apps.ToArray()
    if (Test-FaiKeepId -Id 'gaming.per-game' -Only $Only -Skip $Skip) { $p.Games = $FaiProfile.Games }
    if (Test-FaiKeepId -Id 'layout.profile' -Only $Only -Skip $Skip) { $p.Layout = $FaiProfile.Layout }
    return $p
}

function Test-FaiKeepId {
    <# .SYNOPSIS  Kimlik -Only / -Skip süzgecinden geçer mi (Skip her zaman çıkarır; Only boşsa hepsi). #>
    param([string] $Id, [string[]] $Only = @(), [string[]] $Skip = @())
    if (@($Skip) -contains $Id) { return $false }
    return (@($Only).Count -eq 0 -or @($Only) -contains $Id)
}

function New-FaiSelectionProfile {
    <#
    .SYNOPSIS
        Kimlik listesinden geçici profil ('selection'): 'app.<id>' uygulama, diğerleri tweak. Bilinmeyen kimlik hata.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string[]] $Ids,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [string] $Name = 'selection'
    )

    $tweaks = New-Object 'System.Collections.Generic.List[hashtable]'
    $apps = New-Object 'System.Collections.Generic.List[hashtable]'
    $unknown = New-Object 'System.Collections.Generic.List[string]'
    foreach ($id in $Ids) {
        if ($id -like 'app.*') {
            $appId = $id.Substring(4)
            if ($AppCatalog.ContainsKey($appId)) { $apps.Add(@{ Id = $appId; KeepAutostart = $false }) }
            else { $unknown.Add($id) }
        }
        elseif ($Catalog.ContainsKey($id)) { $tweaks.Add(@{ Id = $id; Params = @{} }) }
        else { $unknown.Add($id) }
    }
    if ($unknown.Count -gt 0) { throw ('Unknown ID: {0} (see -List)' -f ($unknown -join ', ')) }
    $p = [Profile]::new()
    $p.Name = $Name
    $p.Tweaks = $tweaks.ToArray()
    $p.Apps = $apps.ToArray()
    return $p
}

function Get-FaiStatusColor {
    param([string] $Status)
    switch ($Status) {
        'Applied' { return 'Green' }
        'Partial' { return 'Yellow' }
        'Planned' { return 'Cyan' }
        'UpToDate' { return 'DarkGray' }
        'Skipped' { return 'Yellow' }
        'Failed' { return 'Red' }
        'Reverted' { return 'Magenta' }
    }
    return 'Gray'
}

function Write-FaiReport {
    <#
    .SYNOPSIS
        Raporun kısa halini (Reporter.ItemLines) durum renkleriyle basar; Logger verilirse tam metni günlüğe yazar,
        sonda günlük dosyasının yolunu gösterir. Logger.Verbose ise ekranda da işlem ayrıntısı.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [Reporter] $Report,
        [Logger] $Logger
    )

    if ($null -ne $Logger) { $Logger.Block($Report.Render()) }

    Write-Host ''
    Write-Host $Report.Heading -ForegroundColor White
    $detailed = ($null -ne $Logger) -and $Logger.Verbose
    foreach ($line in $Report.ItemLines($detailed)) {
        Write-Host $line['Text'] -ForegroundColor (Get-FaiStatusColor $line['Status'])
    }
    $color = 'Green'
    if ($Report.HasFailures()) { $color = 'Red' }
    Write-Host $Report.Summary() -ForegroundColor $color
    if ($null -ne $Logger -and $Logger.Path) { Write-Host ('Log: {0}' -f $Logger.Path) -ForegroundColor DarkGray }
}

function Show-FaiList {
    <# .SYNOPSIS  -List: kategori sırasıyla tweak'ler (risk renkli), uygulamalar, gömülü profiller. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{}
    )

    foreach ($cat in (Get-FaiMenuCategory -Catalog $Catalog)) {
        Write-Host ''
        Write-Host ('{0} ({1})' -f $cat.Label, $cat.Name) -ForegroundColor White
        foreach ($t in $cat.Tweaks) {
            $tags = @($t.Risk)
            if ($t.Tool) { $tags += 'tool' }
            if ($t.AlwaysConfirm) { $tags += 'asks every time' }
            Write-Host ('  {0,-28} {1}  [{2}]' -f $t.Id, $t.Title, ($tags -join ', ')) -ForegroundColor (Get-FaiRiskColor $t.Risk)
        }
    }
    if ($AppCatalog.Count -gt 0) {
        Write-Host ''
        Write-Host 'Apps (app.<id>)' -ForegroundColor White
        foreach ($k in @($AppCatalog.Keys | Sort-Object)) {
            Write-Host ('  app.{0,-24} {1}  [{2}]' -f $k, $AppCatalog[$k]['name'], $AppCatalog[$k]['source'])
        }
    }
    Write-Host ''
    Write-Host ('Embedded profiles: {0}' -f ((Get-FaiEmbeddedProfileName) -join ', ')) -ForegroundColor White
}

function Show-FaiStatus {
    <#
    .SYNOPSIS
        -Status çıktısı: kategori sırasıyla tweak başına bir satır ('*' = profilde), durum sayıları, profilde olmayıp
        uygulanmış tweak'ler ve onları geri alan -Undo -Only satırı.
    .PARAMETER Only
        Boş değilse (-Status -Only) yalnız bu tweak'ler gösterilir ve sayılır; satırdaki Detail (eylem başına tanı:
        NvidiaDrs ayar başına kimlik, ad, şu anki değer, hedef) tweak satırının altına girintili basılır.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [hashtable[]] $Rows,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [Parameter(Mandatory = $true)] [string] $ProfileName,
        [string[]] $Only = @()
    )

    $states = [ordered]@{
        Applied       = @{ Label = 'applied'; Color = 'Green' }
        Partial       = @{ Label = 'partial'; Color = 'Yellow' }
        NotApplied    = @{ Label = 'not applied'; Color = 'Gray' }
        NotApplicable = @{ Label = 'not applicable'; Color = 'DarkGray' }
        Unknown       = @{ Label = 'unknown'; Color = 'Magenta' }
    }
    $byId = @{}
    $count = @{}
    foreach ($r in $Rows) {
        $byId[$r['Id']] = $r
        if ($Only.Count -gt 0 -and $Only -notcontains $r['Id']) { continue }
        $count[$r['State']] = 1 + [int]$count[$r['State']]
    }

    Write-Host ''
    Write-Host ("Status of this machine (* = in profile '{0}'; nothing changed)" -f $ProfileName) -ForegroundColor White
    $extra = New-Object 'System.Collections.Generic.List[string]'
    foreach ($cat in (Get-FaiMenuCategory -Catalog $Catalog)) {
        $shown = @($cat.Tweaks | Where-Object { $Only.Count -eq 0 -or $Only -contains $_.Id })
        if ($shown.Count -eq 0) { continue }
        Write-Host ''
        Write-Host $cat.Label -ForegroundColor White
        foreach ($t in $shown) {
            $r = $byId[$t.Id]
            $state = $states[$r['State']]
            $mark = ' '
            if ($r['InProfile']) { $mark = '*' }
            $color = $state['Color']
            $note = ''
            if ($r['State'] -eq 'Applied' -and -not $r['InProfile']) {
                $extra.Add($t.Id)
                $color = 'Cyan'
                $note = '  <- not in profile'
            }
            Write-Host ('  {0} {1,-14}  {2,-28} {3}{4}' -f $mark, $state['Label'], $t.Id, $t.Title, $note) -ForegroundColor $color
            foreach ($d in @($r['Detail'])) { if ($d) { Write-Host ('    ' + $d) } }
        }
    }
    $summary = @($states.Keys | ForEach-Object { '{0}: {1}' -f $states[$_]['Label'], [int]$count[$_] }) -join ', '
    Write-Host ''
    Write-Host ('Summary: {0}' -f $summary) -ForegroundColor White
    if ([int]$count['Unknown'] -gt 0) {
        Write-Host 'Unknown = could not be read (some checks need an administrator PowerShell; -Verbose shows why).'
    }
    if ($extra.Count -gt 0) {
        Write-Host ("Applied but not in profile '{0}': {1}" -f $ProfileName, $extra.Count) -ForegroundColor Cyan
        Write-Host ('To revert what FAI_WinOP changed: -Undo -Only {0}' -f ($extra -join ',')) -ForegroundColor Cyan
    }
}

function Export-FaiProfile {
    <#
    .SYNOPSIS
        Bu makinenin durumunu profil olarak dışa aktarır: hedef durumu ZATEN sağlanan tweak'ler (araçlar hariç,
        varsayılan parametrelerle), kurulu katalog uygulamaları ve düzen (Export-FaiLayout). Hiçbir şey değişmez
        (motor dry-run + Unattended koşar). Profil doğrulanıp yazılır; hashtable döndürür.
    .PARAMETER Name
        Profil adı (küçük harf, rakam, tire).
    .PARAMETER Path
        Yazılacak .json yolu (boşsa yazılmaz).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [ExecutionContext] $Context,
        [Parameter(Mandatory = $true)] [hashtable] $Catalog,
        [hashtable] $AppCatalog = @{},
        [Parameter(Mandatory = $true)] [string] $Name,
        [string] $Path = ''
    )

    $probe = [Profile]::new()
    $probe.Name = $Name
    $ids = @($Catalog.Keys | Where-Object { -not $Catalog[$_].Tool } | Sort-Object)
    $probe.Tweaks = @($ids | ForEach-Object { @{ Id = [string]$_; Params = @{} } })
    $probe.Apps = @($AppCatalog.Keys | Sort-Object | ForEach-Object { @{ Id = [string]$_; KeepAutostart = $false } })

    $wasDry = $Context.DryRun
    $wasUnattended = $Context.Unattended
    $Context.DryRun = $true
    $Context.Unattended = $true
    try { $report = Invoke-FaiEngine -FaiProfile $probe -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog }
    finally {
        $Context.DryRun = $wasDry
        $Context.Unattended = $wasUnattended
    }

    $tweaks = New-Object 'System.Collections.Generic.List[string]'
    $apps = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in $report.Items) {
        if ($item.Status -eq 'Failed' -and ($item.TweakId -like 'app.*' -or $Catalog.ContainsKey($item.TweakId))) {
            $msg = '{0} could not be checked, not added to the profile: {1}' -f $item.TweakId, $item.Reason
            $Context.Logger.Warn($msg)
            continue
        }
        if ($item.Status -ne 'UpToDate') { continue }
        if ($item.TweakId -like 'app.*') { $apps.Add($item.TweakId.Substring(4)) }
        elseif ($Catalog.ContainsKey($item.TweakId)) { $tweaks.Add($item.TweakId) }
    }

    $layout = @{}
    try { $layout = (Export-FaiLayout -Context $Context).Layout }
    catch { Write-Host ('WARNING: layout could not be read, not added to the profile: {0}' -f $_.Exception.Message) -ForegroundColor Yellow }

    $data = [ordered]@{
        name        = $Name
        description = ('Exported with FAI_WinOP -ExportProfile on {0}.' -f (Get-Date -Format 'yyyy-MM-dd'))
        tweaks      = $tweaks.ToArray()
        autoConfirm = @()
        apps        = $apps.ToArray()
        games       = @()
        layout      = $layout
    }
    $json = ConvertTo-FaiProfileJson -Data $data -Label 'Exported profile'

    if ($Path) {
        $full = [System.IO.Path]::GetFullPath($Path)
        $dir = [System.IO.Path]::GetDirectoryName($full)
        if ($dir -and -not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
        [System.IO.File]::WriteAllText($full, $json, (New-Object System.Text.UTF8Encoding($false)))
    }
    $check = @{}
    foreach ($k in $data.Keys) { $check[$k] = $data[$k] }
    return $check
}

function ConvertTo-FaiProfileJson {
    <#
    .SYNOPSIS
        Profil verisini (sıralı hashtable) şemaya göre doğrular ve dosyaya yazılacak JSON metnini döndürür (LF, sonda
        satır sonu). Geçersizse hata: '<Label> is invalid: ...'. Export-FaiProfile ve menü seçimi kaydı (7.9) kullanır.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [System.Collections.IDictionary] $Data,
        [string] $Label = 'Profile'
    )

    $check = @{}
    foreach ($k in $Data.Keys) { $check[$k] = $Data[$k] }
    $errors = @(Get-FaiProfileError -Data $check)
    if ($errors.Count -gt 0) { throw ("{0} is invalid:`n  {1}" -f $Label, ($errors -join "`n  ")) }
    return ((($Data | ConvertTo-Json -Depth 20) -replace "`r`n", "`n") + "`n")
}

function Resolve-FaiExportTarget {
    <#
    .SYNOPSIS  -ExportProfile değeri → @{ Name; Path }: .json yolu ya da ad (Belgeler\FAI_WinOP\<ad>.json).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string] $Spec,
        [string] $DefaultDir = ''
    )

    if ($Spec -like '*.json' -or $Spec.Contains('\') -or $Spec.Contains('/')) {
        $path = Resolve-FaiLocalPath -Path $Spec
        $base = [System.IO.Path]::GetFileNameWithoutExtension($path)
    }
    else {
        if (-not $DefaultDir) { $DefaultDir = Get-FaiDocumentsDir }
        $base = $Spec
        $path = Join-Path $DefaultDir ($Spec + '.json')
    }
    $name = ($base.ToLowerInvariant() -replace '[^a-z0-9-]', '-').Trim('-')
    if (-not $name -or $name -notmatch '^[a-z0-9][a-z0-9-]*$') { throw "Invalid profile name: $Spec" }
    return @{ Name = $name; Path = $path }
}

function Get-FaiResumeCommand {
    <#
    .SYNOPSIS
        Yeniden başlatma sonrası devam komutu (HKLM RunOnce): betiği %ProgramData%\FAI_WinOP\shared\install.ps1'e kopyalar,
        aynı parametrelerle (yol argümanları mutlak: ConvertTo-FaiAbsoluteBound) çalıştıran powershell.exe satırını döndürür. shared\ yalnız
        yöneticinin yazdığı, Users'ın okuyabildiği yer (RunOnce yükseltilmemiş başlarsa betik okunup yükseltme istenir).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string] $ScriptPath,
        [Parameter(Mandatory = $true)] [System.Collections.IDictionary] $Bound,
        [string] $DataDir = ''
    )

    if (-not $DataDir) { $DataDir = Get-FaiDataDir }
    $sharedDir = Join-Path $DataDir (Get-FaiSharedDataName)
    $target = Join-Path $sharedDir 'install.ps1'
    if (-not (Test-Path -LiteralPath $sharedDir)) { [void](New-Item -ItemType Directory -Path $sharedDir -Force) }
    if ([System.IO.Path]::GetFullPath($ScriptPath) -ne [System.IO.Path]::GetFullPath($target)) {
        Copy-Item -LiteralPath $ScriptPath -Destination $target -Force -ErrorAction Stop
    }
    $args2 = ConvertTo-FaiArgumentString -Bound (ConvertTo-FaiAbsoluteBound -Bound $Bound) -Exclude @('Version')
    return ('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $target, $args2).TrimEnd()
}

function Invoke-FaiElevated {
    <#
    .SYNOPSIS
        Betiği yönetici olarak (UAC) aynı parametrelerle yeni pencerede başlatır (yol argümanları mutlak: yükseltilmiş
        süreç System32'de başlar). Pencere açık kalır (-NoExit: rapor okunur); bu süreç beklemez. UAC reddedilirse 3.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [string] $ScriptPath,
        [Parameter(Mandatory = $true)] [System.Collections.IDictionary] $Bound
    )

    $argLine = '-NoProfile -ExecutionPolicy Bypass -NoExit -File "{0}" {1}' -f $ScriptPath, (ConvertTo-FaiArgumentString -Bound (ConvertTo-FaiAbsoluteBound -Bound $Bound))
    Write-Host 'Requesting administrator rights (UAC)...' -ForegroundColor Yellow
    try { Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -Verb RunAs | Out-Null }
    catch {
        Write-Host ('Elevation declined or failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        return 3
    }
    Write-Host 'Continuing in the administrator window.'
    return 0
}

function Invoke-FaiCli {
    <#
    .SYNOPSIS
        install.ps1 parametrelerini işler; çıkış kodu döndürür.
    .PARAMETER Bound
        Giriş betiğinin $PSBoundParameters'ı (Profile, DryRun, Unattended, Undo, Session, SkipFailed, Only, Skip, UpdatesOn,
        UpdatesOff, ExportProfile, ExportLayout, Version, List, Status, AllowOtherUser, Verbose).
    .PARAMETER ScriptPath
        Betik dosyası (irm | iex ile çalıştıysa boş): yükseltme ve yeniden başlatma sonrası devam için.
    .PARAMETER Context
        Testler: hazır bağlam (verilirse yükseltme denetimi yapılmaz, Windows bağlamı kurulmaz).
    .PARAMETER Catalog
        Testler: tweak kataloğu (boşsa gömülü veri).
    .PARAMETER AppCatalog
        Testler: uygulama kataloğu (Catalog verildiyse bu da kullanılır; boş olabilir).
    .PARAMETER SessionUser
        Testler: oturum kullanıcısı sağlayıcısı (Context verilip bu verilmezse oturum sahibi denetimi yapılmaz).
    #>
    [CmdletBinding()]
    param(
        [System.Collections.IDictionary] $Bound = @{},
        [string] $ScriptPath = '',
        [ExecutionContext] $Context,
        [hashtable] $Catalog,
        [hashtable] $AppCatalog,
        [ISessionUserProvider] $SessionUser
    )

    # Giriş betiği -Profile'ı FaiProfile adıyla bağlar; içeride (ve yeniden başlatma satırında) 'Profile' kullanılır.
    $o = @{}
    foreach ($k in @($Bound.Keys)) {
        $name = [string]$k
        if ($name -eq 'FaiProfile') { $name = 'Profile' }
        $o[$name] = $Bound[$k]
    }
    $flag = { param([string] $Name) return ($o.ContainsKey($Name) -and [bool]$o[$Name]) }
    $text = { param([string] $Name) if ($o.ContainsKey($Name)) { return [string]$o[$Name] } return '' }
    $only = Split-FaiList -Items @($o['Only'])
    $skip = Split-FaiList -Items @($o['Skip'])
    $profileSpec = & $text 'Profile'

    Write-Host ('FAI_WinOP {0}' -f $script:FaiWinOPVersion) -ForegroundColor White

    # Kullanım denetimi: tek bir ana iş.
    $modes = @()
    if (& $flag 'List') { $modes += '-List' }
    if (& $flag 'Status') { $modes += '-Status' }
    if (& $flag 'Undo') { $modes += '-Undo' }
    if ((& $flag 'UpdatesOn') -or (& $flag 'UpdatesOff')) { $modes += '-UpdatesOn/-UpdatesOff' }
    if (& $text 'ExportProfile') { $modes += '-ExportProfile' }
    if (& $flag 'ExportLayout') { $modes += '-ExportLayout' }
    $problem = ''
    if ($modes.Count -gt 1) { $problem = 'Cannot be used together: ' + ($modes -join ', ') }
    elseif ((& $flag 'UpdatesOn') -and (& $flag 'UpdatesOff')) { $problem = '-UpdatesOn and -UpdatesOff cannot be used together' }
    elseif ((& $flag 'ExportLayout') -and ($only.Count -gt 0 -or $skip.Count -gt 0)) {
        $problem = '-ExportLayout cannot be used with -Only / -Skip'
    }
    elseif ((& $text 'Version') -and (& $text 'Version') -notmatch '^[vV]?\d+\.\d+\.\d+$') {
        $problem = "Invalid version: $(& $text 'Version') (vX.Y.Z)"
    }
    elseif ($modes.Count -eq 1 -and $modes[0] -eq '-Undo' -and ($profileSpec -or $skip.Count -gt 0)) {
        $problem = '-Undo cannot be used with -Profile / -Skip (to undo only some tweaks: -Undo -Only <id,...>)'
    }
    elseif ((& $flag 'Status') -and ($skip.Count -gt 0 -or (& $text 'Session'))) {
        $problem = '-Status cannot be used with -Skip / -Session'
    }
    elseif ($modes.Count -eq 1 -and @('-ExportLayout', '-Undo', '-Status') -notcontains $modes[0] -and ($profileSpec -or $only.Count -gt 0 -or $skip.Count -gt 0)) {
        $problem = "$($modes[0]) cannot be used with -Profile / -Only / -Skip"
    }
    elseif ((& $text 'Session') -and -not (& $flag 'Undo') -and -not $profileSpec -and $only.Count -eq 0) {
        $problem = '-Session only works with -Undo or -Profile / -Only (resume)'
    }
    elseif ((& $flag 'SkipFailed') -and -not (& $flag 'Undo')) { $problem = '-SkipFailed only works with -Undo' }
    elseif ($skip.Count -gt 0 -and -not $profileSpec) { $problem = '-Skip only works with -Profile' }
    elseif ($modes.Count -eq 0 -and -not $profileSpec -and $only.Count -eq 0 -and (& $flag 'Unattended')) {
        $problem = 'The menu cannot open with -Unattended: give -Profile or -Only'
    }
    if ($problem) {
        Write-Host $problem -ForegroundColor Red
        Write-Host 'Help: Get-Help .\install.ps1 -Detailed'
        return 2
    }

    try {
        # Başka sürüm: indir, doğrula, onunla çalıştır (kendi yükseltmesini kendisi yapar).
        $wanted = & $text 'Version'
        if ($wanted -and $wanted.TrimStart('v', 'V') -ne ([string]$script:FaiWinOPVersion).TrimStart('v', 'V')) {
            $tag = 'v' + $wanted.TrimStart('v', 'V')
            $dest = Join-Path $env:TEMP ('FAI_WinOP\install-{0}.ps1' -f $tag)
            $path = Get-FaiVerifiedScript -BaseUrl ('{0}/releases/download/{1}' -f (Get-FaiRepoUrl), $tag) -Destination $dest
            $argLine = ConvertTo-FaiArgumentString -Bound (ConvertTo-FaiAbsoluteBound -Bound $o) -Exclude @('Version')
            $p = Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $path, $argLine) -NoNewWindow -PassThru -Wait
            return [int]$p.ExitCode
        }

        $injected = $null -ne $Context
        if ($null -eq $Catalog) {
            $Catalog = Import-FaiEmbeddedTweakCatalog
            if ($null -eq $AppCatalog) { $AppCatalog = Import-FaiEmbeddedAppCatalog }
        }
        if ($null -eq $AppCatalog) { $AppCatalog = @{} }

        if (& $flag 'List') {
            Show-FaiList -Catalog $Catalog -AppCatalog $AppCatalog
            return 0
        }
        # -Status -Only: yalnız katalogdaki tweak kimlikleri (uygulamaların ayar satırı yok).
        $unknownOnly = @($only | Where-Object { (& $flag 'Status') -and -not $Catalog.ContainsKey($_) })
        if ($unknownOnly.Count -gt 0) {
            Write-Host ('Unknown tweak ID for -Status -Only: {0} (see -List)' -f ($unknownOnly -join ', ')) -ForegroundColor Red
            return 2
        }

        $needsAdmin = Test-FaiNeedsAdmin -Options $o
        if ($needsAdmin -and -not $injected -and -not (Test-FaiIsAdmin)) {
            if ($ScriptPath) { return (Invoke-FaiElevated -ScriptPath $ScriptPath -Bound $o) }
            Write-Host 'Administrator rights required. Open an administrator PowerShell or use the verified one-liner:' -ForegroundColor Red
            Write-Host ('  & ([scriptblock]::Create((irm {0}/releases/latest/download/get.ps1)))' -f (Get-FaiRepoUrl))
            return 3
        }

        # Yükseltilmiş hesap masaüstü oturumunun sahibi değilse HKCU, masaüstü ve sabitlemeler yanlış profile gider.
        $sessionWarning = ''
        if ($needsAdmin) {
            if ($null -eq $SessionUser -and -not $injected) { $SessionUser = [WindowsSessionUserProvider]::new() }
            if ($null -ne $SessionUser) {
                $who = Test-FaiSessionUser -Provider $SessionUser
                if ($who['Status'] -eq 'Other') {
                    if (-not (& $flag 'AllowOtherUser')) {
                        Write-Host ("STOPPED: the tool is running elevated as '{0}', but the desktop session belongs to '{1}'." -f $who['Process'], $who['Owner']) -ForegroundColor Red
                        Write-Host ("HKCU settings, the desktop and taskbar / Start pins would be written to the '{0}' profile (the preview also reads its HKCU); they would not apply to '{1}'." -f $who['Process'], $who['Owner']) -ForegroundColor Red
                        Write-Host ("Fix: make '{0}' an administrator and run as that account. To apply to the '{1}' profile on purpose: -AllowOtherUser" -f $who['Owner'], $who['Process'])
                        return 3
                    }
                    $sessionWarning = "-AllowOtherUser: running as '{1}' in the '{0}' session; HKCU, desktop and pins go to the '{1}' profile" -f $who['Owner'], $who['Process']
                }
                elseif ($who['Status'] -eq 'Unknown') {
                    $sessionWarning = "desktop session owner not found; running as '{0}' (if the session owner is a different account, HKCU, desktop and pins go to the wrong profile)" -f $who['Process']
                }
                if ($sessionWarning) { Write-Host ('WARNING: ' + $sessionWarning) -ForegroundColor Yellow }
            }
        }

        if (-not $injected) {
            # Yönetici işi: veri klasörü önce korunur (izin + güvenilmeyen öğeler kenara), günlük ve yedek oraya.
            # -Status / -ExportProfile / -ExportLayout (yönetici olarak çalışsa da) ProgramData'ya dokunmaz: kullanıcının klasörü.
            $storage = Initialize-FaiRunStorage -NeedsAdmin $needsAdmin -Security ([WindowsFileSecurityProvider]::new())
            $logDir = $storage['LogDir']
            if (-not (Test-Path -LiteralPath $logDir)) { [void](New-Item -ItemType Directory -Path $logDir -Force) }
            $logPath = Join-Path $logDir ((Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
            $Context = New-FaiWindowsContext -LogPath $logPath -BackupRoot $storage['BackupRoot']
            foreach ($dir in $storage['AclFixed']) {
                Write-Host ('Data folder permissions fixed (SYSTEM + Administrators only): {0}' -f $dir) -ForegroundColor Yellow
                $Context.Logger.Warn("data folder: permissions fixed: $dir")
            }
            foreach ($q in $storage['Quarantined']) {
                Write-Host ('WARNING: item not owned by SYSTEM / Administrators, or a link, was moved aside and will not be used: {0}' -f $q) -ForegroundColor Yellow
                $Context.Logger.Warn("data folder: untrusted item moved aside: $q")
            }
        }
        $Context.Logger.Verbose = (& $flag 'Verbose')
        $Context.DryRun = (& $flag 'DryRun')
        $Context.Unattended = (& $flag 'Unattended')
        if ($sessionWarning) { $Context.Logger.Warn('session: ' + $sessionWarning) }
        # Buraya kadarki uyarılar Write-Host ile basıldı; bundan sonra WARN / ERROR ekrana Logger'dan gider.
        if (-not $injected) { $Context.Logger.Quiet = $false }

        if (& $flag 'Status') {
            $Context.DryRun = $true
            $spec = $profileSpec
            if (-not $spec) { $spec = 'fedai' }
            $fp = Resolve-FaiProfile -Spec $spec
            $rows = Get-FaiTweakStatus -FaiProfile $fp -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -Detail $only
            Show-FaiStatus -Rows $rows -Catalog $Catalog -ProfileName $fp.Name -Only $only
            return 0
        }

        $exportName = & $text 'ExportProfile'
        if ($exportName) {
            $target = Resolve-FaiExportTarget -Spec $exportName
            $data = Export-FaiProfile -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -Name $target.Name -Path $target.Path
            Write-Host ('Profile written: {0}' -f $target.Path) -ForegroundColor Green
            Write-Host ('  {0} tweaks, {1} apps, layout: {2}' -f @($data['tweaks']).Count, @($data['apps']).Count, ($data['layout'].Count -gt 0))
            return 0
        }

        if (& $flag 'ExportLayout') {
            $layoutPath = Join-Path (Get-FaiDocumentsDir) 'layout.json'
            if ($profileSpec) {
                if ($profileSpec -notlike '*.json') { Write-Host 'With -ExportLayout, -Profile must be a .json path' -ForegroundColor Red; return 2 }
                $layoutPath = Resolve-FaiLocalPath -Path $profileSpec
            }
            [void](Invoke-FaiExportLayout -ProfilePath $layoutPath -Context $Context)
            return 0
        }

        $report = $null
        if (& $flag 'Undo') {
            $report = Invoke-FaiEngine -Undo -Session (& $text 'Session') -SkipFailed:(& $flag 'SkipFailed') -Only $only -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog
        }
        elseif ((& $flag 'UpdatesOn') -or (& $flag 'UpdatesOff')) {
            if (& $flag 'UpdatesOn') { $report = Invoke-FaiUpdatesSwitch -Context $Context -On }
            else { $report = Invoke-FaiUpdatesSwitch -Context $Context -Off }
        }
        elseif ($profileSpec -or $only.Count -gt 0) {
            if ($profileSpec) {
                $fp = Select-FaiProfileItem -FaiProfile (Resolve-FaiProfile -Spec $profileSpec) -Only $only -Skip $skip
            }
            else { $fp = New-FaiSelectionProfile -Ids $only -Catalog $Catalog -AppCatalog $AppCatalog }
            if ($ScriptPath -and -not $Context.DryRun -and -not $injected) {
                $resume = @{}
                # -Session'ı motor ekler (açtığı ya da devam ettiği oturumun kimliği).
                # Yol argümanlarını Get-FaiResumeCommand mutlak yapar.
                foreach ($k in $o.Keys) { if ($k -ne 'Session') { $resume[$k] = $o[$k] } }
                try { $Context.ResumeCommand = Get-FaiResumeCommand -ScriptPath $ScriptPath -Bound $resume }
                catch {
                    $Context.ResumeCommand = ''
                    $Context.Logger.Warn(('Resume command could not be written, run it again manually after a restart: {0}' -f $_.Exception.Message))
                }
            }
            $report = Invoke-FaiEngine -FaiProfile $fp -Session (& $text 'Session') -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -AllowTools:($only.Count -gt 0)
        }
        else {
            return (Invoke-FaiMenu -Context $Context -Catalog $Catalog -AppCatalog $AppCatalog -StatePath (Get-FaiMenuStatePath))
        }

        Write-FaiReport -Report $report -Logger $Context.Logger
        if ($report.HasFailures()) { return 1 }
        return 0
    }
    catch {
        $message = 'ERROR: {0}' -f $_.Exception.Message
        Write-Host $message -ForegroundColor Red
        if ($null -ne $Context -and $Context.Logger.Path) {
            $Context.Logger.Block($message)
            Write-Host ('Log: {0}' -f $Context.Logger.Path) -ForegroundColor DarkGray
        }
        return 1
    }
}

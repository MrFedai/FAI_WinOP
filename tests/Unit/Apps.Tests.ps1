#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# Faz 4: uygulama kataloğu (apps/catalog.json), profil 'apps', App eylemi (kurulum + otomatik başlatma / masaüstü /
# Başlat düzeni + günlüklü geri alma) ve DefaultBrowser eylemi. Hepsi Fake sağlayıcılara karşı.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')
    $script:Seq = 0
    $script:UserDesktop = 'C:\Users\fai\Desktop'
    $script:PublicDesktop = 'C:\Users\Public\Desktop'
    $script:UserPrograms = 'C:\Users\fai\AppData\Roaming\Microsoft\Windows\Start Menu\Programs'
    $script:CommonPrograms = 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
    $script:UserStartup = "$script:UserPrograms\Startup"
    $script:Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $script:ApprovedLM = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $script:RunCU = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $script:RunLM32 = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    $script:Choice = 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https'

    $script:TestCatalogJson = @'
{ "apps": [
  { "id": "spotify", "name": "Spotify", "source": "winget", "packageId": "Spotify.Spotify",
    "postInstall": { "removeAutostart": true, "startupRegistryNames": ["Spotify"],
                     "removeDesktopShortcut": true, "desktopShortcutNames": ["Spotify.lnk"],
                     "flattenStartMenu": true, "startMenuFolders": ["Spotify"] } },
  { "id": "steam", "name": "Steam", "source": "winget", "packageId": "Valve.Steam",
    "postInstall": { "removeAutostart": true, "startupRegistryNames": ["Steam*"], "startupFolderNames": ["Steam.lnk"],
                     "startupTaskNames": ["\\Valve\\SteamLogon"],
                     "removeDesktopShortcut": true, "desktopShortcutNames": ["Steam.lnk"] } },
  { "id": "whatsapp", "name": "WhatsApp", "source": "msstore", "packageId": "9NKSQGP7F2NH",
    "postInstall": { "removeDesktopShortcut": true } }
] }
'@
    $script:AppCatalog = @{}
    foreach ($a in (ConvertFrom-JsonText $script:TestCatalogJson)['apps']) { $script:AppCatalog[[string]$a['id']] = $a }

    $script:CatalogPath = Join-Path $script:FaiRepoRoot 'apps/catalog.json'
    $script:RealCatalog = Import-FaiAppCatalog -Path $script:CatalogPath

    function New-AppContext([switch] $DryRun, [switch] $Unattended) {
        $script:Seq++
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive ('a{0}' -f $script:Seq)) -DryRun:$DryRun -Unattended:$Unattended
        # Kullanıcının kendi kısayolu: hiçbir koşulda silinmemeli.
        $ctx.Files.SeedText("$script:UserDesktop\Benim.lnk", 'kullanici')
        return $ctx
    }

    # Spotify kurucusunu taklit eder: ortak + kullanıcı masaüstüne kısayol, Run değeri, Başlat klasörü.
    function Register-SpotifyInstaller([ExecutionContext] $Ctx) {
        $files = $Ctx.Files
        $reg = $Ctx.Registry
        $runCU = $script:RunCU
        $up = $script:UserPrograms
        $ud = $script:UserDesktop
        $Ctx.Packages.OnInstall['winget:spotify.spotify'] = {
            $files.SeedText("$ud\Spotify.lnk", 'spotify-lnk')
            $files.SeedText("$ud\Spotify Premium.lnk", 'reklam-lnk')
            $files.SeedText("$up\Spotify\Spotify.lnk", 'spotify-start')
            $files.SeedText("$up\Spotify\Uninstall Spotify.lnk", 'uninstall')
            $files.SeedText("$up\Spotify\Destek.url", 'url')
            $reg.Seed($runCU, 'Spotify', 'C:\Spotify\Spotify.exe /minimized', 'String')
        }.GetNewClosure()
        $Ctx.Packages.OnUninstall['winget:spotify.spotify'] = {
            foreach ($f in @("$ud\Spotify.lnk", "$ud\Spotify Premium.lnk", "$up\Spotify\Spotify.lnk", "$up\Spotify\Uninstall Spotify.lnk", "$up\Spotify\Destek.url")) {
                $files.DeleteFile($f)
            }
            $reg.DeleteValue($runCU, 'Spotify')
        }.GetNewClosure()
    }

    function Get-AppState([ExecutionContext] $Ctx) {
        $pk = @($Ctx.Packages.Packages.Keys | Sort-Object)
        $tasks = @($Ctx.Tasks.Tasks.Keys | Sort-Object | ForEach-Object { "$_=$($Ctx.Tasks.Tasks[$_])" })
        return ((@($Ctx.Registry.Dump()) + @($Ctx.Files.Dump()) + $pk + $tasks) -join "`n")
    }

    function New-AppProfile([object[]] $Apps, [object[]] $Tweaks = @()) {
        return [Profile]::FromHashtable(@{ name = 'uygulama'; tweaks = @($Tweaks); apps = @($Apps) }, 'test')
    }

    function Test-HasError([string[]] $Errors, [string] $Prefix) {
        return [bool](@($Errors | Where-Object { $_.StartsWith($Prefix) }).Count -gt 0)
    }
}

Describe 'apps/catalog.json' {

    It 'şemadan geçer ve katalogdaki 14 uygulamayı doğrulanmış kimlikleriyle içerir' {
        $expected = @{
            claude = 'Anthropic.Claude'; telegram = 'Telegram.TelegramDesktop'; whatsapp = '9NKSQGP7F2NH'
            discord = 'Discord.Discord'; steam = 'Valve.Steam'; tradingview = 'TradingView.TradingViewDesktop'
            ollama = 'Ollama.Ollama'; vscode = 'Microsoft.VisualStudioCode'; protonvpn = 'Proton.ProtonVPN'
            chrome = 'Google.Chrome'; spotify = '9NCBCSZSJRSB'; obs = 'OBSProject.OBSStudio'
            pixelperch = '9P2959VB9726'; altsnap = 'AltSnap.AltSnap'
        }
        foreach ($id in $expected.Keys) {
            $script:RealCatalog.ContainsKey($id) | Should -BeTrue -Because $id
            $script:RealCatalog[$id]['packageId'] | Should -BeExactly $expected[$id]
        }
        $script:RealCatalog['whatsapp']['source'] | Should -Be 'msstore'
        $script:RealCatalog['spotify']['source'] | Should -Be 'msstore' -Because 'winget kurucusu yönetici oturumunda çalışmıyor'
        $script:RealCatalog['pixelperch']['source'] | Should -Be 'msstore' -Because 'Setup.exe imzasız'
        @($script:RealCatalog['pixelperch']['appxNames']) | Should -Be @('Rover1218.PixelPerch')
        @($script:RealCatalog.Keys).Count | Should -Be 14
    }

    It 'her uygulama tweak''e dönüşür (app.<id>, Safe, tek App eylemi)' {
        foreach ($id in $script:RealCatalog.Keys) {
            $t = ConvertTo-FaiAppTweak -App $script:RealCatalog[$id]
            $t.Id | Should -Be "app.$id"
            $t.Risk | Should -Be 'Safe'
            $t.Actions.Count | Should -Be 1
            $t.Actions[0].Type | Should -Be 'App'
        }
    }

    It 'açık repo: kişisel yol / e-posta yok' {
        $text = Get-Content -LiteralPath $script:CatalogPath -Raw
        $text | Should -Not -Match '(?i)C:\\\\Users\\\\'
        $text | Should -Not -Match '[\w.+-]+@[\w-]+\.[\w.]+'
    }

    It 'apps/_schema.json alan adları doğrulayıcıyla birebir aynı' {
        $schema = Read-JsonFile (Join-Path $script:FaiRepoRoot 'apps/_schema.json')
        $item = $schema['properties']['apps']['items']
        (@($item['properties'].Keys | Sort-Object) -join ',') | Should -Be (@(Get-FaiAppKey | Sort-Object) -join ',')
        (@($item['properties']['postInstall']['properties'].Keys | Sort-Object) -join ',') | Should -Be (@(Get-FaiAppPostInstallKey | Sort-Object) -join ',')
    }
}

Describe 'Get-FaiAppCatalogError' {
    It 'hataları alan yoluyla listeler' {
        $bad = ConvertFrom-JsonText @'
{ "apps": [
  { "id": "Büyük", "name": "x", "source": "apt", "packageId": "A.B", "extra": 1 },
  { "id": "ok", "name": "", "source": "winget", "packageId": "a.b",
    "postInstall": { "removeAutostart": "evet", "desktopShortcutNames": ["Kisayol"], "startupFolderNames": ["x.exe"],
                     "startupRegistryNames": ["a.lnk"], "bilinmeyen": true } },
  { "id": "ok", "name": "y", "source": "winget", "packageId": "C D" }
] }
'@
        $e = @(Get-FaiAppCatalogError $bad)
        Test-HasError $e 'apps[0].extra: unknown field' | Should -BeTrue -Because ($e -join '; ')
        Test-HasError $e 'apps[0].id:' | Should -BeTrue
        Test-HasError $e 'apps[0].source: must be winget or msstore' | Should -BeTrue
        Test-HasError $e 'apps[1].name: must be a non-empty string' | Should -BeTrue
        Test-HasError $e 'apps[1].packageId: ''a.b'' is also used by another app' | Should -BeTrue
        Test-HasError $e 'apps[1].postInstall.removeAutostart: must be true or false' | Should -BeTrue
        Test-HasError $e 'apps[1].postInstall.bilinmeyen: unknown field' | Should -BeTrue
        Test-HasError $e 'apps[1].postInstall.startupFolderNames[0]: must be a .lnk' | Should -BeTrue
        Test-HasError $e 'apps[1].postInstall.startupRegistryNames[0]: must be a Run value' | Should -BeTrue
        Test-HasError $e 'apps[2].id: ''ok'' is defined more than once' | Should -BeTrue
        Test-HasError $e 'apps[2].packageId: must be a package ID' | Should -BeTrue
    }

    It 'eylem düzeyi kuralları (kısayol adı, görev yolu, klasör adı) da denetlenir' {
        $bad = ConvertFrom-JsonText @'
{ "apps": [ { "id": "a", "name": "A", "source": "winget", "packageId": "A.A",
  "postInstall": { "removeAutostart": true, "startupTaskNames": ["Gorev"],
                   "removeDesktopShortcut": true, "desktopShortcutNames": ["*.lnk"],
                   "flattenStartMenu": true, "startMenuFolders": ["..\\Sistem"] } } ] }
'@
        $e = @(Get-FaiAppCatalogError $bad)
        ($e -join "`n") | Should -Match 'DisableTasks\[0\]: task path'
        ($e -join "`n") | Should -Match 'RemoveShortcuts\[0\]: must be a .lnk file name without wildcards'
        ($e -join "`n") | Should -Match 'FlattenFolders\[0\]: must be a folder name without wildcards'
    }

    It 'kök ve apps biçimi' {
        @(Get-FaiAppCatalogError (ConvertFrom-JsonText '[1]'))[0] | Should -Match '^\(root\)'
        Test-HasError @(Get-FaiAppCatalogError @{ }) 'apps: required' | Should -BeTrue
        Test-HasError @(Get-FaiAppCatalogError @{ apps = 'x' }) 'apps: must be an array' | Should -BeTrue
    }
}

Describe 'Profil apps' {
    It 'metin ve { id, keepAutostart } kabul edilir, sıra korunur' {
        $p = [Profile]::FromHashtable((ConvertFrom-JsonText '{"name":"p","tweaks":[],"apps":["chrome",{"id":"telegram","keepAutostart":true}]}'), 'test')
        $p.Apps.Count | Should -Be 2
        $p.Apps[0]['Id'] | Should -Be 'chrome'
        $p.Apps[0]['KeepAutostart'] | Should -BeFalse
        $p.Apps[1]['Id'] | Should -Be 'telegram'
        $p.Apps[1]['KeepAutostart'] | Should -BeTrue
    }

    It 'geçersiz girdiler alan yoluyla raporlanır' {
        $e = @(Get-FaiProfileError (ConvertFrom-JsonText '{"name":"p","tweaks":[],"apps":["Chrome","a","a",{"id":"b","keepAutostart":"evet","x":1},{"keep":true},3]}'))
        Test-HasError $e 'apps[0]: ''Chrome'' is not a valid app ID' | Should -BeTrue -Because ($e -join '; ')
        Test-HasError $e 'apps[2]: ''a'' is listed more than once' | Should -BeTrue
        Test-HasError $e 'apps[3].keepAutostart: must be true or false' | Should -BeTrue
        Test-HasError $e 'apps[3].x: unknown field' | Should -BeTrue
        Test-HasError $e 'apps[4].id: required field missing' | Should -BeTrue
        Test-HasError $e 'apps[5]: must be an app ID' | Should -BeTrue
    }
}

Describe 'App eylemi: temiz kurulum' {
    It 'kurar; yeni masaüstü kısayollarını siler, otomatik başlatmayı kapatır, Başlat klasörünü düzleştirir; -Undo başlangıca döner' {
        $ctx = New-AppContext
        Register-SpotifyInstaller $ctx
        $before = Get-AppState $ctx

        $r = Invoke-FaiEngine -Profile (New-AppProfile @('spotify')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $r.HasFailures() | Should -BeFalse -Because ($r.Render())
        $r.Count('Applied') | Should -Be 1

        $ctx.Packages.IsInstalled('Spotify.Spotify', 'winget') | Should -BeTrue
        # masaüstü: kurucunun bıraktığı iki kısayol (biri adı katalogda olmayan) gitti, kullanıcınınki kaldı
        @($ctx.Files.ListFiles($script:UserDesktop)) | Should -Be @("$script:UserDesktop\Benim.lnk")
        # Run değeri silinmez; StartupApproved'da kapalı
        $ctx.Registry.ValueExists($script:RunCU, 'Spotify') | Should -BeTrue
        $mark = [byte[]]$ctx.Registry.GetValue("$script:Approved\Run", 'Spotify')
        $mark[0] | Should -Be 3
        # Başlat: kısayol köke, kaldırma kısayolu ve .url silindi
        [System.Text.Encoding]::UTF8.GetString($ctx.Files.ReadBytes("$script:UserPrograms\Spotify.lnk")) | Should -Be 'spotify-start'
        @($ctx.Files.ListFiles("$script:UserPrograms\Spotify")).Count | Should -Be 0
        $ctx.Files.WriteLog | Should -Contain "DeleteEmptyDirectory $script:UserPrograms\Spotify"

        $again = Invoke-FaiEngine -Profile (New-AppProfile @('spotify')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $again.Count('UpToDate') | Should -Be 1 -Because ($again.Render())

        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog @{}
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        $ctx.Packages.IsInstalled('Spotify.Spotify', 'winget') | Should -BeFalse
        # taşınan kısayol ve StartupApproved değeri geri alındı; kurucunun dosyalarını kaldırıcı sildi
        $ctx.Files.FileExists("$script:UserPrograms\Spotify.lnk") | Should -BeFalse
        $ctx.Registry.ValueExists("$script:Approved\Run", 'Spotify') | Should -BeFalse
        Get-AppState $ctx | Should -Be $before
    }

    It 'günlük oturum dosyasına yazılır (Apply sonrası yeniden kayıt)' {
        $ctx = New-AppContext
        Register-SpotifyInstaller $ctx
        [void](Invoke-FaiEngine -Profile (New-AppProfile @('spotify')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog)
        $sess = $ctx.Backup.GetLatest()
        $snap = [hashtable]$sess.Entries[0]['Snapshot']
        $snap['Installed'] | Should -BeFalse
        @($snap['Journal']).Count | Should -BeGreaterThan 4
        @($snap['Journal'] | Where-Object { $_['Kind'] -eq 'Value' }).Count | Should -Be 1
    }
}

Describe 'App eylemi: kurulu uygulama' {
    It 'kalıntıları temizler (HKLM Run32, Başlangıç klasörü, görev, ortak masaüstü); -Undo birebir geri getirir, kaldırmaz' {
        $ctx = New-AppContext
        $ctx.Packages.Seed('Valve.Steam', 'winget')
        $ctx.Files.SeedText("$script:PublicDesktop\Steam.lnk", 'steam-ortak')
        $ctx.Files.SeedText("$script:UserStartup\Steam.lnk", 'steam-baslangic')
        $ctx.Registry.Seed($script:RunLM32, 'SteamService', 'C:\Steam\steam.exe -silent', 'String')
        $ctx.Registry.Seed("$script:ApprovedLM\Run32", 'SteamService', [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), 'Binary')
        $ctx.Tasks.Seed('\Valve\SteamLogon', 'Enabled')
        $before = Get-AppState $ctx

        $r = Invoke-FaiEngine -Profile (New-AppProfile @('steam')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $r.HasFailures() | Should -BeFalse -Because ($r.Render())
        $ctx.Packages.WriteLog.Count | Should -Be 0 -Because 'zaten kurulu'
        $ctx.Files.FileExists("$script:PublicDesktop\Steam.lnk") | Should -BeFalse
        ([byte[]]$ctx.Registry.GetValue("$script:ApprovedLM\Run32", 'SteamService'))[0] | Should -Be 3
        ([byte[]]$ctx.Registry.GetValue("$script:Approved\StartupFolder", 'Steam.lnk'))[0] | Should -Be 3
        $ctx.Tasks.GetTaskState('\Valve\SteamLogon') | Should -Be 'Disabled'
        $ctx.Files.FileExists("$script:UserStartup\Steam.lnk") | Should -BeTrue -Because 'başlangıç kısayolu silinmez, kapatılır'

        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog @{}
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        Get-AppState $ctx | Should -Be $before
    }

    It 'keepAutostart: otomatik başlatma kurallarına dokunmaz' {
        $ctx = New-AppContext
        $ctx.Packages.Seed('Valve.Steam', 'winget')
        $ctx.Tasks.Seed('\Valve\SteamLogon', 'Enabled')
        $r = Invoke-FaiEngine -Profile (New-AppProfile @(@{ id = 'steam'; keepAutostart = $true })) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $r.Count('UpToDate') | Should -Be 1 -Because ($r.Render())
        $ctx.Tasks.GetTaskState('\Valve\SteamLogon') | Should -Be 'Enabled'
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'jokersiz ad Run değeri yokken de önceden kapatılır; joker yalnız var olanı eşler' {
        $ctx = New-AppContext
        $ctx.Packages.Seed('Valve.Steam', 'winget')
        $act = New-FaiAction @{ Type = 'App'; Id = 'Valve.Steam'; DisableStartup = @('Steam*', 'Tam Ad') }
        $targets = @($act.StartupTargets($ctx))
        $targets.Count | Should -Be 1
        $targets[0]['Name'] | Should -Be 'Tam Ad'
        $targets[0]['Path'] | Should -Be "$script:Approved\Run"
    }
}

Describe 'App eylemi: winget''in tanımadığı kurulum (arpNames)' {
    BeforeAll {
        $script:ArpCatalog = @{ chrome = $script:RealCatalog['chrome'] }
        $script:Uninst = 'Microsoft\Windows\CurrentVersion\Uninstall'
        function Invoke-Chrome([ExecutionContext] $Ctx) {
            return Invoke-FaiEngine -Profile (New-AppProfile @('chrome')) -Context $Ctx -Catalog @{} -AppCatalog $script:ArpCatalog
        }
    }

    It 'Kaldır listesinde birebir ad (<Root>): kurulu sayılır, kurulmaz; -Undo kaldırmaz' -TestCases @(
        @{ Root = 'HKLM:\SOFTWARE' }, @{ Root = 'HKLM:\SOFTWARE\WOW6432Node' }, @{ Root = 'HKCU:\Software' }
    ) {
        $ctx = New-AppContext
        $ctx.Registry.Seed("$Root\$script:Uninst\{ABC}", 'DisplayName', 'Google Chrome', 'String')
        $ctx.Files.SeedText("$script:UserDesktop\Google Chrome.lnk", 'chrome')
        $before = Get-AppState $ctx
        $r = Invoke-Chrome $ctx
        $r.Items[0].Status | Should -Be 'Applied' -Because ($r.Render())
        $ctx.Files.FileExists("$script:UserDesktop\Google Chrome.lnk") | Should -BeFalse
        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog @{}
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        $ctx.Packages.WriteLog.Count | Should -Be 0 -Because 'ne kurulum ne kaldırma'
        Get-AppState $ctx | Should -Be $before
    }

    It '"Google Chrome Beta" eşleşmez: kurulu değil, kurulur' {
        $ctx = New-AppContext
        $ctx.Registry.Seed("HKLM:\SOFTWARE\$script:Uninst\Google Chrome Beta", 'DisplayName', 'Google Chrome Beta', 'String')
        $ctx.Registry.Seed("HKLM:\SOFTWARE\$script:Uninst\Adsiz", 'Publisher', 'x', 'String')
        [void](Invoke-Chrome $ctx)
        $ctx.Packages.WriteLog.Count | Should -Be 1
        $ctx.Packages.IsInstalled('Google.Chrome', 'winget') | Should -BeTrue
    }

    It 'şema: joker, boş liste ve metin hata; katalogda yalnız chrome' {
        foreach ($bad in @('["Google*"]', '["Google Chrome?"]', '[]', '"Google Chrome"', '[""]')) {
            $data = ConvertFrom-JsonText ('{ "apps": [ { "id": "a", "name": "A", "source": "winget", "packageId": "A.A", "arpNames": ' + $bad + ' } ] }')
            Test-HasError @(Get-FaiAppCatalogError $data) 'apps[0].arpNames:' | Should -BeTrue -Because $bad
        }
        (@(Get-FaiActionError -Definition @{ Type = 'App'; Id = 'A.A'; ArpNames = @('A*') }) -join ' ') | Should -Match 'ArpNames\[0\]: must be an exact display name'
        @($script:RealCatalog.Keys | Where-Object { $script:RealCatalog[$_].Contains('arpNames') }) | Should -Be @('chrome')
        @($script:RealCatalog['chrome']['arpNames']) | Should -Be @('Google Chrome')
    }

    It 'Discord Başlat klasörü düzleştirilmez (güncelleyici geri getiriyor)' {
        $def = ConvertTo-FaiAppActionDefinition -App $script:RealCatalog['discord']
        $def.ContainsKey('FlattenFolders') | Should -BeFalse
    }
}

Describe 'App eylemi: Store açılış görevi (StartupPackages)' {
    BeforeAll {
        $script:PkgData = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
        $script:SpotifyTask = "$script:PkgData\SpotifyAB.SpotifyMusic_zpdnekdrzrea0\Spotify"
        function New-StoreCtx([string] $AppId) {
            $ctx = New-AppContext
            $ctx.Packages.Seed([string]$script:RealCatalog[$AppId]['packageId'], [string]$script:RealCatalog[$AppId]['source'])
            return $ctx
        }
        function Invoke-StoreApp([ExecutionContext] $Ctx, [object] $App) {
            return Invoke-FaiEngine -Profile (New-AppProfile @($App)) -Context $Ctx -Catalog @{} -AppCatalog $script:RealCatalog
        }
    }

    It 'State 2 → 1; başka paketin görevine dokunulmaz; -Undo 2 yazar' {
        $ctx = New-StoreCtx 'spotify'
        $ctx.Registry.Seed($script:SpotifyTask, 'State', 2, 'DWord')
        $ctx.Registry.Seed("$script:PkgData\SpotifyAB.SpotifyMusic_zpdnekdrzrea0\Schemas", 'PackageFullName', 'x', 'String')
        $ctx.Registry.Seed("$script:PkgData\SpotifyAB.SpotifyMusicBeta_zpdnekdrzrea0\Beta", 'State', 2, 'DWord')
        $before = Get-AppState $ctx
        $r = Invoke-StoreApp $ctx 'spotify'
        $r.Items[0].Status | Should -Be 'Applied' -Because ($r.Render())
        $ctx.Registry.GetValue($script:SpotifyTask, 'State') | Should -Be 1
        $ctx.Registry.GetValue("$script:PkgData\SpotifyAB.SpotifyMusicBeta_zpdnekdrzrea0\Beta", 'State') | Should -Be 2
        (Invoke-StoreApp $ctx 'spotify').Items[0].Status | Should -Be 'UpToDate'
        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog @{}
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        Get-AppState $ctx | Should -Be $before
    }

    It 'State <State>: dokunulmaz (0 / 1 zaten kapalı, 3 / 4 ilke)' -TestCases @(@{ State = 0 }, @{ State = 1 }, @{ State = 3 }, @{ State = 4 }) {
        $ctx = New-StoreCtx 'spotify'
        $ctx.Registry.Seed($script:SpotifyTask, 'State', $State, 'DWord')
        (Invoke-StoreApp $ctx 'spotify').Items[0].Status | Should -Be 'UpToDate'
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'anahtar yoksa (uygulama hiç açılmamış) iş yok, Partial değil' {
        $ctx = New-StoreCtx 'whatsapp'
        (Invoke-StoreApp $ctx 'whatsapp').Items[0].Status | Should -Be 'UpToDate'
        $fresh = New-AppContext
        (Invoke-StoreApp $fresh 'whatsapp').Items[0].Status | Should -Be 'Applied'
    }

    It 'keepAutostart: açık görev açık kalır, yazma yok' {
        $ctx = New-StoreCtx 'whatsapp'
        $path = "$script:PkgData\5319275A.WhatsAppDesktop_cv1g1gvanyjgm\WhatsAppStartup"
        $ctx.Registry.Seed($path, 'State', 2, 'DWord')
        (Invoke-StoreApp $ctx @{ id = 'whatsapp'; keepAutostart = $true }).Items[0].Status | Should -Be 'UpToDate'
        $ctx.Registry.GetValue($path, 'State') | Should -Be 2
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'dry-run satırı görevi adıyla söyler, yazmaz' {
        $ctx = New-StoreCtx 'spotify'
        $ctx.DryRun = $true
        $ctx.Registry.Seed($script:SpotifyTask, 'State', 2, 'DWord')
        ((Invoke-StoreApp $ctx 'spotify').Items[0].Lines -join ' ') | Should -Match 'disabled at startup: Store task Spotify'
        $ctx.Registry.WriteCount | Should -Be 0
    }

    It 'katalog: Spotify, TradingView, WhatsApp kapatılır; PixelPerch''e dokunulmaz' {
        foreach ($id in @('spotify', 'tradingview', 'whatsapp')) {
            @((ConvertTo-FaiAppActionDefinition -App $script:RealCatalog[$id])['StartupPackages']) | Should -Be @($script:RealCatalog[$id]['appxNames']) -Because $id
        }
        @($script:RealCatalog['tradingview']['appxNames']) | Should -Be @('TradingView.Desktop')
        (ConvertTo-FaiAppActionDefinition -App $script:RealCatalog['pixelperch']).ContainsKey('StartupPackages') | Should -BeFalse
        (ConvertTo-FaiAppActionDefinition -App $script:RealCatalog['whatsapp'] -KeepAutostart $true).ContainsKey('StartupPackages') | Should -BeFalse
    }
}

Describe 'App eylemi: sessiz kaldırıcı (quietUninstall)' {
    It 'geri alma winget yerine kataloğun kaldırıcısını çalıştırır' {
        $ctx = New-AppContext
        $cat = @{ steam = (ConvertFrom-JsonText '{ "id": "steam", "name": "Steam", "source": "winget", "packageId": "Valve.Steam", "quietUninstall": { "path": "%ProgramFiles(x86)%\\Steam\\uninstall.exe", "args": "/S" } }') }
        $r = Invoke-FaiEngine -Profile (New-AppProfile @('steam')) -Context $ctx -Catalog @{} -AppCatalog $cat
        $r.HasFailures() | Should -BeFalse -Because ($r.Render())
        $u = Invoke-FaiEngine -Undo -Context $ctx -Catalog @{}
        $u.HasFailures() | Should -BeFalse -Because ($u.Render())
        $ctx.Packages.IsInstalled('Valve.Steam', 'winget') | Should -BeFalse
        @($ctx.Packages.WriteLog | Where-Object { $_ -like 'RunUninstaller winget Valve.Steam *Steam\uninstall.exe /S' }).Count | Should -Be 1
    }

    It 'şema: yol mutlak olmalı, args yol olmadan verilmez; katalogda { path, args }' {
        $e = @(Get-FaiActionError @{ Type = 'App'; Id = 'A.B'; UninstallPath = 'uninstall.exe'; UninstallArgs = 3 })
        ($e -join "`n") | Should -Match 'UninstallPath: must be an absolute path'
        ($e -join "`n") | Should -Match 'UninstallArgs: must be text'
        @(Get-FaiActionError @{ Type = 'App'; Id = 'A.B'; UninstallArgs = '/S' }) -join "`n" | Should -Match 'without UninstallPath'
        $bad = ConvertFrom-JsonText '{ "apps": [ { "id": "a", "name": "A", "source": "winget", "packageId": "A.A", "quietUninstall": { "args": "/S", "x": 1 } } ] }'
        $ce = @(Get-FaiAppCatalogError $bad)
        Test-HasError $ce 'apps[0].quietUninstall.path: required' | Should -BeTrue -Because ($ce -join '; ')
        Test-HasError $ce 'apps[0].quietUninstall.x: unknown field' | Should -BeTrue
    }

    It 'gerçek katalogda Steam quietUninstall kullanır' {
        $steam = (Import-FaiAppCatalog -Path (Join-Path $script:FaiRepoRoot 'apps/catalog.json'))['steam']
        $def = (ConvertTo-FaiAppTweak -App $steam).Actions[0].Definition
        $def['UninstallPath'] | Should -Be '%ProgramFiles(x86)%\Steam\uninstall.exe'
        $def['UninstallArgs'] | Should -Be '/S'
    }
}

Describe 'App eylemi: dry-run, msstore, rapor' {
    It 'dry-run hiçbir sağlayıcıya yazmaz, ÖNİZLEME satırı kurulumu söyler' {
        $ctx = New-AppContext -DryRun
        $r = Invoke-FaiEngine -Profile (New-AppProfile @('spotify', 'whatsapp')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        Get-FakeWriteCount $ctx | Should -Be 0
        $r.Count('Planned') | Should -Be 2
        ($r.Items[0].Lines -join ' ') | Should -Match 'not installed → will be installed'
        ($r.Items[1].Lines -join ' ') | Should -Match '\(msstore\): 9NKSQGP7F2NH'
    }

    It 'kurulu uygulamanın dry-run satırı somut işleri listeler' {
        $ctx = New-AppContext -DryRun
        $ctx.Packages.Seed('Spotify.Spotify', 'winget')
        $ctx.Files.SeedText("$script:UserDesktop\Spotify.lnk", 'x')
        $ctx.Files.SeedText("$script:CommonPrograms\Spotify\Spotify.lnk", 'x')
        $r = Invoke-FaiEngine -Profile (New-AppProfile @('spotify')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $line = $r.Items[0].Lines -join ' '
        $line | Should -Match "disabled at startup: Run 'Spotify'"
        $line | Should -Match ([regex]::Escape("is deleted: $script:UserDesktop\Spotify.lnk"))
        $line | Should -Match 'flattened: .*Spotify \(1 files\)'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'uygulamalar tweak''lerden önce işlenir; katalogda olmayan uygulama Failed' {
        $ctx = New-AppContext
        $tweakCatalog = Import-FaiTweakCatalog -Path (Join-Path $script:FaiFixtures 'Tweaks/valid')
        $first = @($tweakCatalog.Keys)[0]
        $r = Invoke-FaiEngine -Profile (New-AppProfile @('whatsapp', 'yok') @($first)) -Context $ctx -Catalog $tweakCatalog -AppCatalog $script:AppCatalog
        $r.Items[0].TweakId | Should -Be 'app.whatsapp'
        $r.Items[0].Status | Should -Be 'Applied'
        $r.Items[1].TweakId | Should -Be 'app.yok'
        $r.Items[1].Status | Should -Be 'Failed'
        $r.Items[1].Reason | Should -Match 'Not in the app catalog'
        $r.Items[2].TweakId | Should -Be $first
        $ctx.Packages.IsInstalled('9NKSQGP7F2NH', 'msstore') | Should -BeTrue
    }
}

Describe 'App eylemi: Apply sonrası tutmayan denetimin nedeni (Partial)' {
    # 16.12.2026 gerçek makine: app.claude / app.discord Partial çıktı, neden yazmadığı için ayırt edilemedi.
    # OnIsInstalled: uygulama arka planda kendi izini yeniden yazar; doğrulama tutmaz, rapor hangi denetim olduğunu söyler.
    It '<Want> raporda ve günlükte adıyla görünür' -TestCases @(
        @{ App = 'steam'; Want = 'not installed'; Setup = {
                param($ctx)
                $pk = $ctx.Packages
                $pk.OnInstall['winget:valve.steam'] = { $pk.Packages.Remove('winget:valve.steam') }.GetNewClosure()
            } }
        @{ App = 'steam'; Want = 'autostart still on (Steam)'; Setup = {
                param($ctx)
                $ctx.Packages.Seed('Valve.Steam', 'winget')
                $reg = $ctx.Registry; $run = $script:RunCU; $ap = "$script:Approved\Run"
                $ctx.Packages.OnIsInstalled = {
                    $reg.Seed($run, 'Steam', 'C:\Steam\steam.exe', 'String')
                    $reg.Seed($ap, 'Steam', [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0), 'Binary')
                }.GetNewClosure()
            } }
        @{ App = 'steam'; Want = 'task still enabled (\Valve\SteamLogon)'; Setup = {
                param($ctx)
                $ctx.Packages.Seed('Valve.Steam', 'winget')
                $tasks = $ctx.Tasks
                $ctx.Packages.OnIsInstalled = { $tasks.Seed('\Valve\SteamLogon', 'Enabled') }.GetNewClosure()
            } }
        @{ App = 'steam'; Want = 'desktop shortcut still present (Steam.lnk)'; Setup = {
                param($ctx)
                $ctx.Packages.Seed('Valve.Steam', 'winget')
                $files = $ctx.Files; $lnk = "$script:UserDesktop\Steam.lnk"
                $ctx.Packages.OnIsInstalled = { $files.SeedText($lnk, 'steam') }.GetNewClosure()
            } }
        @{ App = 'spotify'; Want = 'Start menu folder still present (Spotify)'; Setup = {
                param($ctx)
                $ctx.Packages.Seed('Spotify.Spotify', 'winget')
                $files = $ctx.Files; $lnk = "$script:UserPrograms\Spotify\Spotify.lnk"
                $ctx.Packages.OnIsInstalled = { $files.SeedText($lnk, 'spotify') }.GetNewClosure()
            } }
    ) {
        $ctx = New-AppContext
        & $Setup $ctx
        $r = Invoke-FaiEngine -Profile (New-AppProfile @($App)) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
        $r.Items[0].Status | Should -Be 'Partial' -Because ($r.Render())
        $r.Items[0].Reason | Should -Be ('action 1 (App) not in effect after apply: ' + $Want)
        @($ctx.Logger.Entries | Where-Object { $_.Message -like ("*partial*" + $Want + "*") }).Count | Should -Be 1
    }

    It 'nedeni olmayan eylem türünde metin değişmez' {
        $a = New-FaiAction @{ Type = 'Registry'; Path = 'HKCU:\Soft\X'; Name = 'V'; Value = 1; Kind = 'DWord' }
        $a.NotInEffectReason((New-AppContext)) | Should -Be ''
    }
}

Describe 'winget install: E_ABORT bir kez yeniden denenir (WindowsPackageProvider mantığı, FakeWingetProvider)' {
    # 16.12.2026 gerçek makine: Google.Chrome (koşunun ilk uygulaması) MSI indirilirken 0x80004004 "Cancelled".
    BeforeAll {
        function Invoke-WingetCase([int[]] $Codes) {
            $ctx = New-AppContext
            $w = [FakeWingetProvider]::new()
            foreach ($c in $Codes) { [void]$w.InstallCodes.Add($c) }
            $ctx.Packages = $w
            $r = Invoke-FaiEngine -Profile (New-AppProfile @('whatsapp')) -Context $ctx -Catalog @{} -AppCatalog $script:AppCatalog
            return @{ Report = $r; Winget = $w }
        }
    }

    It 'sabit: E_ABORT = 0x80004004, bekleme 5 sn' {
        [WindowsPackageProvider]::Cancelled | Should -Be ([int]-2147467260)
        ('0x{0:X8}' -f [WindowsPackageProvider]::Cancelled) | Should -Be '0x80004004'
        [WindowsPackageProvider]::CancelRetryWaitSeconds | Should -Be 5
    }

    It 'E_ABORT sonra başarı: Applied, tam 2 kurulum çağrısı, ilerleme satırı + bekleme' {
        $x = Invoke-WingetCase @([WindowsPackageProvider]::Cancelled, 0)
        $x.Report.Items[0].Status | Should -Be 'Applied' -Because ($x.Report.Render())
        $x.Winget.InstallCallCount() | Should -Be 2
        @($x.Winget.Notices) | Should -Be @('winget install 9NKSQGP7F2NH was cancelled (0x80004004); retrying once in 5 s')
        @($x.Winget.Pauses) | Should -Be @(5)
    }

    It 'iki kez E_ABORT: Failed, tam 2 çağrı, bugünkü hata iletisi' {
        $x = Invoke-WingetCase @([WindowsPackageProvider]::Cancelled, [WindowsPackageProvider]::Cancelled)
        $x.Report.Items[0].Status | Should -Be 'Failed' -Because ($x.Report.Render())
        $x.Winget.InstallCallCount() | Should -Be 2
        $x.Report.Items[0].Reason | Should -Match ([regex]::Escape('winget install 9NKSQGP7F2NH failed (-2147467260): Downloading | Cancelled'))
    }

    It 'başka hata kodu: tek çağrı, yeniden deneme yok' {
        $x = Invoke-WingetCase @(-1978335212)
        $x.Report.Items[0].Status | Should -Be 'Failed'
        $x.Winget.InstallCallCount() | Should -Be 1
        @($x.Winget.Notices).Count | Should -Be 0
        @($x.Winget.Pauses).Count | Should -Be 0
    }
}

Describe 'DefaultBrowser eylemi' {
    BeforeAll {
        $script:Def = @{ Type = 'DefaultBrowser'; ProgId = 'ChromeHTML'; AppName = 'Google Chrome' }
    }

    It 'UserChoiceLatest öncelikli, yoksa UserChoice okunur' {
        $ctx = New-AppContext
        $act = New-FaiAction $script:Def
        [DefaultBrowserAction]::Current($ctx) | Should -Be ''
        $ctx.Registry.Seed("$script:Choice\UserChoice", 'ProgId', 'ChromeHTML', 'String')
        $act.Test($ctx) | Should -BeTrue
        $ctx.Registry.Seed("$script:Choice\UserChoiceLatest\ProgId", 'ProgId', 'MSEdgeHTM', 'String')
        $act.Test($ctx) | Should -BeFalse
    }

    It 'Ayarlar adresi uygulama adını kaçışlar, kapsamı kullanır' {
        (New-FaiAction $script:Def).SettingsUri() | Should -Be 'ms-settings:defaultapps?registeredAppMachine=Google%20Chrome'
        $userDef = $script:Def.Clone()
        $userDef['Scope'] = 'User'
        (New-FaiAction $userDef).SettingsUri() | Should -Match 'registeredAppUser='
    }

    It 'etkileşimli: sayfayı açar, kullanıcı seçince başarılı; seçmezse hata' {
        $ctx = New-AppContext
        $ctx.Registry.Seed("$script:Choice\UserChoiceLatest\ProgId", 'ProgId', 'MSEdgeHTM', 'String')
        $act = New-FaiAction $script:Def
        $ctx.Prompt.Enqueue([string[]]@('Y'))
        { $act.Apply($ctx) } | Should -Throw '*did not change*'
        $ctx.Shell.Opened | Should -Contain 'ms-settings:defaultapps?registeredAppMachine=Google%20Chrome'

        $reg = $ctx.Registry
        $choice = $script:Choice
        $ctx.Shell.OnOpen = { $reg.Seed("$choice\UserChoiceLatest\ProgId", 'ProgId', 'ChromeHTML', 'String') }.GetNewClosure()
        $ctx.Prompt.Enqueue([string[]]@('Y'))
        { $act.Apply($ctx) } | Should -Not -Throw
        $act.Test($ctx) | Should -BeTrue
    }

    It 'etkileşimsiz kipte soru sormaz, sayfayı açıp hata verir' {
        $ctx = New-AppContext -Unattended
        $act = New-FaiAction $script:Def
        { $act.Apply($ctx) } | Should -Throw '*unattended mode*'
        $ctx.Prompt.Asked.Count | Should -Be 0
        $ctx.Shell.Opened.Count | Should -Be 1
    }

    It 'geri alma programla yapılmaz: önceki farklıysa sayfa açılır, uyarı yazılır, hata yok' {
        $ctx = New-AppContext
        $ctx.Registry.Seed("$script:Choice\UserChoiceLatest\ProgId", 'ProgId', 'ChromeHTML', 'String')
        $act = New-FaiAction $script:Def
        { $act.Revert($ctx, @{ ProgId = 'MSEdgeHTM' }) } | Should -Not -Throw
        $ctx.Shell.Opened | Should -Contain 'ms-settings:defaultapps'
        $act.Revert($ctx, @{ ProgId = 'ChromeHTML' })
        $ctx.Shell.Opened.Count | Should -Be 1
    }

    It 'şema: ProgId / AppName zorunlu, Scope Machine | User' {
        $e = @(Get-FaiActionError @{ Type = 'DefaultBrowser'; ProgId = 'a b'; Scope = 'Herkes' })
        ($e -join "`n") | Should -Match 'ProgId: must be a ProgID'
        ($e -join "`n") | Should -Match 'AppName: required'
        ($e -join "`n") | Should -Match 'Scope: must be Machine or User'
    }
}

Describe 'ExternalProcess: zaman aşımı sabitleri, argüman kurma, ileti' {
    It 'süre sabitleri: winget list 2 dk, install/uninstall 30 dk, Edge setup 10 dk, kaldırıcı 15 dk' {
        [ExternalProcess]::WingetListTimeoutSeconds | Should -Be 120
        [ExternalProcess]::WingetChangeTimeoutSeconds | Should -Be 1800
        [ExternalProcess]::EdgeSetupTimeoutSeconds | Should -Be 600
        [ExternalProcess]::UninstallerTimeoutSeconds | Should -Be 900
    }

    It 'BuildArguments: boşluk / tırnak içeren argüman tırnaklanır, boş argüman ""' {
        [ExternalProcess]::BuildArguments([string[]]@('install', '--id', 'Spotify.Spotify', '--silent')) | Should -Be 'install --id Spotify.Spotify --silent'
        [ExternalProcess]::BuildArguments([string[]]@('list', '--id', 'a b')) | Should -Be 'list --id "a b"'
        [ExternalProcess]::BuildArguments([string[]]@('x', '')) | Should -Be 'x ""'
        [ExternalProcess]::BuildArguments([string[]]@('say "hi"')) | Should -Be '"say \"hi\""'
    }

    It 'TimeoutMessage: "<ne> <n> dk içinde bitmedi, süreç ağacı sonlandırıldı"' {
        [ExternalProcess]::TimeoutMessage('winget install', 1800) | Should -Be 'winget install did not finish within 30 min, process tree terminated'
        [ExternalProcess]::TimeoutMessage('winget list', 120) | Should -Be 'winget list did not finish within 2 min, process tree terminated'
        [ExternalProcess]::TimeoutMessage('x', 90) | Should -Be 'x did not finish within 1.5 min, process tree terminated'
    }
}

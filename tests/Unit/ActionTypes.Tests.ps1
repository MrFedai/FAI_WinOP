#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# Faz 2 eylem türleri (ScheduledTask, Appx, Winget, Power, File, Shortcut, Script, Volume, TimerResolution):
# şema · Test · Snapshot · Apply · Revert, yalnız Fake sağlayıcılar üzerinden. Ayrıca bütün türler bir arada motor
# döngüsü (dry-run sıfır yazma → uygula → undo = başlangıç durumu), Windows sağlayıcılarının yapısı ve gömülü native kaynak.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')
    $script:Seq = 0
    function New-Ctx {
        $script:Seq++
        return (New-FakeContext -BackupRoot (Join-Path $TestDrive ('b{0}' -f $script:Seq)))
    }
    function Act([hashtable] $Def) { return (New-FaiAction -Definition $Def) }
    function Errs([hashtable] $Def) { return @(Get-FaiActionError -Definition $Def) }

    # Snapshot JSON'a yazılıp okunur (BackupStore gibi): geri alma diskten gelen veriyle çalışmalı.
    function RoundTrip([hashtable] $Snapshot) { return [hashtable](ConvertFrom-JsonText -Json ($Snapshot | ConvertTo-Json -Depth 10)) }

    # Apply → Test → Revert (JSON'dan) döngüsü; Revert sonrası durum Before ile aynı olmalı.
    function Invoke-Cycle([ExecutionContext] $Ctx, [ActionBase] $Action, [scriptblock] $State) {
        $before = & $State
        $snap = RoundTrip ($Action.Snapshot($Ctx))
        $Action.Apply($Ctx)
        $Action.Test($Ctx) | Should -BeTrue -Because 'Apply sonrası hedef durum sağlanmalı'
        $after = & $State
        $Action.Revert($Ctx, $snap)
        (& $State) | Should -Be $before -Because 'Revert başlangıç durumunu birebir geri getirmeli'
        return $after
    }
}

Describe 'RegistryAction: geri almada oluşturulan anahtarlar' {
    It 'değer için oluşturulan anahtar zinciri geri almada silinir; önceden var olan üst anahtar kalır' {
        $ctx = New-Ctx
        $ctx.Registry.Seed('HKCU:\Software\Var', 'X', 1, 'DWord')
        $a = Act @{ Type = 'Registry'; Path = 'HKCU:\Software\Var\Yeni\Alt'; Name = 'V'; Value = 1; Kind = 'DWord' }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $snap['MissingFrom'] | Should -Be 'HKCU:\Software\Var\Yeni'
        $a.Apply($ctx)
        $ctx.Registry.KeyExists('HKCU:\Software\Var\Yeni\Alt') | Should -BeTrue
        $a.Revert($ctx, $snap)
        $ctx.Registry.KeyExists('HKCU:\Software\Var\Yeni') | Should -BeFalse
        $ctx.Registry.ValueExists('HKCU:\Software\Var', 'X') | Should -BeTrue
    }

    It 'oluşturulan anahtara sonradan başka değer yazıldıysa o anahtar silinmez' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'Registry'; Path = 'HKCU:\Software\Yeni\Alt'; Name = 'V'; Value = 1; Kind = 'DWord' }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $a.Apply($ctx)
        $ctx.Registry.Seed('HKCU:\Software\Yeni', 'Baska', 1, 'DWord')
        $a.Revert($ctx, $snap)
        $ctx.Registry.KeyExists('HKCU:\Software\Yeni\Alt') | Should -BeFalse
        $ctx.Registry.ValueExists('HKCU:\Software\Yeni', 'Baska') | Should -BeTrue
    }

    It 'Ensure=Absent ve var olan anahtar için MissingFrom tutulmaz' {
        $ctx = New-Ctx
        $ctx.Registry.Seed('HKCU:\Software\Var', 'X', 1, 'DWord')
        (Act @{ Type = 'Registry'; Path = 'HKCU:\Software\Yok'; Name = 'V'; Ensure = 'Absent' }).Snapshot($ctx).ContainsKey('MissingFrom') | Should -BeFalse
        (Act @{ Type = 'Registry'; Path = 'HKCU:\Software\Var'; Name = 'V'; Value = 1; Kind = 'DWord' }).Snapshot($ctx).ContainsKey('MissingFrom') | Should -BeFalse
    }
}

Describe 'RegistryAction: ExpandValue' {
    BeforeAll {
        $env:FAI_TEST_DIR = 'C:\Veri'
        $script:Def = @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Test'; Name = 'Img'; Value = '%FAI_TEST_DIR%\a.png'; Kind = 'String'; ExpandValue = $true }
    }
    AfterAll { Remove-Item Env:FAI_TEST_DIR -ErrorAction SilentlyContinue }

    It 'şema: yalnız Kind String ve bool; Ensure=Absent ile verilmez' {
        Errs $script:Def | Should -BeNullOrEmpty
        (Errs @{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'V'; Value = '%X%'; Kind = 'ExpandString'; ExpandValue = $true }) -join ' ' | Should -Match 'only allowed with Kind String'
        (Errs @{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'V'; Value = 'a'; Kind = 'String'; ExpandValue = 'evet' }) -join ' ' | Should -Match 'ExpandValue: must be'
        (Errs @{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'V'; Ensure = 'Absent'; ExpandValue = $true }) -join ' ' | Should -Match 'ExpandValue: not allowed'
    }

    It 'Apply açılmış değeri yazar, Test onu bekler, Describe gösterir; geri alma birebir' {
        $ctx = New-Ctx
        $ctx.Registry.Seed('HKLM:\SOFTWARE\Test', 'Img', '%FAI_TEST_DIR%\a.png', 'String')
        $a = Act $script:Def
        $a.Test($ctx) | Should -BeFalse -Because 'açılmamış değer hedef değil'
        $after = Invoke-Cycle $ctx $a { $ctx.Registry.GetValue('HKLM:\SOFTWARE\Test', 'Img') }
        $after | Should -BeExactly 'C:\Veri\a.png'
        $a.Describe() | Should -Match ([regex]::Escape('= C:\Veri\a.png (String)'))
    }

    It 'ExpandValue yoksa değer olduğu gibi yazılır' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Test'; Name = 'Img'; Value = '%FAI_TEST_DIR%\a.png'; Kind = 'String' }
        $a.Apply($ctx)
        $ctx.Registry.GetValue('HKLM:\SOFTWARE\Test', 'Img') | Should -BeExactly '%FAI_TEST_DIR%\a.png'
    }
}

Describe 'ScheduledTaskAction' {
    It 'şema: yol \ ile başlamalı, State Enabled / Disabled' {
        Errs @{ Type = 'ScheduledTask'; Path = '\A\B'; State = 'Disabled' } | Should -BeNullOrEmpty
        Errs @{ Type = 'ScheduledTask'; Path = 'A\B'; State = 'Off' } | Should -HaveCount 2
        Errs @{ Type = 'ScheduledTask'; Path = '\A\'; State = 'Enabled'; X = 1 } | Should -HaveCount 2
    }

    It 'devre dışı bırakır, geri alınca etkin olur' {
        $ctx = New-Ctx
        $ctx.Tasks.Seed('\Microsoft\Windows\Test\T1', 'Enabled')
        $a = Act @{ Type = 'ScheduledTask'; Path = '\Microsoft\Windows\Test\T1'; State = 'Disabled' }
        $a.Test($ctx) | Should -BeFalse
        $after = Invoke-Cycle $ctx $a { $ctx.Tasks.GetTaskState('\Microsoft\Windows\Test\T1') }
        $after | Should -Be 'Disabled'
    }

    It 'olmayan görev: Test $true, Apply yazmadan uyarır' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'ScheduledTask'; Path = '\Yok'; State = 'Disabled' }
        $a.Test($ctx) | Should -BeTrue
        $a.Apply($ctx)
        $ctx.Tasks.WriteCount | Should -Be 0
        $ctx.Logger.Count('WARN') | Should -Be 1
        $a.Preview($ctx) | Should -Match 'task not found'
    }
}

Describe 'AppxAction' {
    It 'şema: joker ve bilinmeyen Scope reddedilir' {
        Errs @{ Type = 'Appx'; Name = 'Microsoft.BingNews' } | Should -BeNullOrEmpty
        Errs @{ Type = 'Appx'; Name = 'Microsoft.*' } | Should -HaveCount 1
        Errs @{ Type = 'Appx'; Name = 'A'; Scope = 'Machine' } | Should -HaveCount 1
    }

    It 'Scope=User: kullanıcı paketini kaldırır; provisioned kopyadan geri kaydeder' {
        $ctx = New-Ctx
        $ctx.Appx.Seed(@('X.App', 'Y.App'), @('X.App'))
        $a = Act @{ Type = 'Appx'; Name = 'X.App'; Scope = 'User' }
        Invoke-Cycle $ctx $a { (@($ctx.Appx.GetInstalled() | Sort-Object) -join ',') + '|' + ($ctx.Appx.GetProvisioned() -join ',') } | Should -Be 'Y.App|X.App'
        $ctx.Logger.Count('WARN') | Should -Be 0
    }

    It 'Scope=All: önce kullanıcı sonra provisioned kaldırılır; geri dönüşü olmayan adım uyarı olur, hata değil' {
        $ctx = New-Ctx
        $ctx.Appx.Seed(@('X.App'), @('X.App'))
        $a = Act @{ Type = 'Appx'; Name = 'X.App' }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $a.Apply($ctx)
        $ctx.Appx.WriteLog | Should -Be @('RemoveInstalled X.App', 'RemoveProvisioned X.App')
        $a.Test($ctx) | Should -BeTrue
        { $a.Revert($ctx, $snap) } | Should -Not -Throw
        $ctx.Logger.Count('WARN') | Should -Be 2
        $a.Describe() | Should -Match 'user \+ provisioned'
    }

    It 'kurulu değilse Test $true, Apply yazmaz' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'Appx'; Name = 'X.App' }
        $a.Test($ctx) | Should -BeTrue
        $a.Apply($ctx)
        $ctx.Appx.WriteCount | Should -Be 0
    }
}

Describe 'PowerAction' {
    It 'şema: ActiveScheme kipi tek başına; ayar kipinde Subgroup + Setting + AC/DC' {
        Errs @{ Type = 'Power'; ActiveScheme = 'SCHEME_MIN' } | Should -BeNullOrEmpty
        Errs @{ Type = 'Power'; ActiveScheme = 'SCHEME_MIN'; AC = 1 } | Should -HaveCount 1
        Errs @{ Type = 'Power'; Subgroup = 'SUB_SLEEP'; Setting = 'STANDBYIDLE'; DC = 900 } | Should -BeNullOrEmpty
        Errs @{ Type = 'Power'; Subgroup = 'SUB_SLEEP'; Setting = 'STANDBYIDLE' } | Should -HaveCount 1
        Errs @{ Type = 'Power'; Subgroup = 'SUB SLEEP'; Setting = 'X'; AC = -1; DC = 'çok' } | Should -HaveCount 3
    }

    It 'AC ve DC ayrı yazılır; geri alma ikisini de döndürür' {
        $ctx = New-Ctx
        $ctx.Power.Seed('SCHEME_CURRENT', 'SUB_SLEEP', 'STANDBYIDLE', 1800, 600)
        $a = Act @{ Type = 'Power'; Subgroup = 'SUB_SLEEP'; Setting = 'STANDBYIDLE'; AC = 0; DC = 900 }
        $a.Test($ctx) | Should -BeFalse
        $a.Preview($ctx) | Should -Match 'current: on AC = 1800, on battery = 600'
        $after = Invoke-Cycle $ctx $a { $ctx.Power.Dump() -join ';' }
        $after | Should -Match 'sub_sleep\|standbyidle\|0\|900'
    }

    It 'yalnız verilen taraf yazılır' {
        $ctx = New-Ctx
        $ctx.Power.Seed('SCHEME_CURRENT', 'SUB_SLEEP', 'HIBERNATEIDLE', 0, 3600)
        $a = Act @{ Type = 'Power'; Subgroup = 'SUB_SLEEP'; Setting = 'HIBERNATEIDLE'; AC = 7200 }
        $a.Apply($ctx)
        $ctx.Power.GetValue('SCHEME_CURRENT', 'SUB_SLEEP', 'HIBERNATEIDLE', $false) | Should -Be 3600
        $ctx.Power.WriteCount | Should -Be 1
    }

    It 'snapshot planın GUID''ini tutar: etkin plan sonradan değişse de doğru plana döner' {
        $ctx = New-Ctx
        $ctx.Power.Seed('SCHEME_BALANCED', 'SUB_DISK', 'DISKIDLE', 600, 300)
        $ctx.Power.Seed('SCHEME_MIN', 'SUB_DISK', 'DISKIDLE', 1200, 1200)
        $a = Act @{ Type = 'Power'; Subgroup = 'SUB_DISK'; Setting = 'DISKIDLE'; AC = 0; DC = 0 }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $a.Apply($ctx)
        $ctx.Power.SetActiveScheme('SCHEME_MIN')
        $a.Revert($ctx, $snap)
        $ctx.Power.GetValue('SCHEME_BALANCED', 'SUB_DISK', 'DISKIDLE', $true) | Should -Be 600
        $ctx.Power.GetValue('SCHEME_MIN', 'SUB_DISK', 'DISKIDLE', $true) | Should -Be 1200
    }

    It 'etkin planı değiştirir; geri alınca önceki plan etkin olur; olmayan plan hata verir' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'Power'; ActiveScheme = 'SCHEME_MIN' }
        Invoke-Cycle $ctx $a { $ctx.Power.GetActiveScheme() } | Should -Be '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        $missing = Act @{ Type = 'Power'; ActiveScheme = 'e9a42b02-d5df-448d-aa00-03f14749eb61' }
        $missing.Test($ctx) | Should -BeFalse
        { $missing.Apply($ctx) } | Should -Throw '*Power plan not found*'
    }
}

Describe 'FileAction' {
    It 'şema: mutlak / %DEĞİŞKEN% yolu; Absent iken Content verilmez' {
        Errs @{ Type = 'File'; Path = '%LOCALAPPDATA%\X\a.json'; Content = '{}' } | Should -BeNullOrEmpty
        Errs @{ Type = 'File'; Path = 'C:\x.txt'; Content = 'a'; Encoding = 'UTF8BOM' } | Should -BeNullOrEmpty
        Errs @{ Type = 'File'; Path = 'goreli\x.txt'; Content = 1; Encoding = 'Latin1' } | Should -HaveCount 3
        Errs @{ Type = 'File'; Path = 'C:\x.txt'; Ensure = 'Absent'; Content = 'a' } | Should -HaveCount 1
    }

    It 'yeni dosya yazar; geri alınca siler' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'File'; Path = 'C:\FAI_WinOP_Test\yeni.txt'; Content = 'Merhaba ğüşİ' }
        $a.Test($ctx) | Should -BeFalse
        Invoke-Cycle $ctx $a { $ctx.Files.Dump() -join ';' } | Should -Not -BeNullOrEmpty
        $ctx.Files.FileExists('C:\FAI_WinOP_Test\yeni.txt') | Should -BeFalse
    }

    It 'var olan dosyanın üzerine yazar; geri alınca baytlar birebir döner' {
        $ctx = New-Ctx
        $orig = [byte[]](0xFF, 0xFE, 0x41, 0x00, 0x00, 0x01)
        $ctx.Files.Seed('C:\FAI_WinOP_Test\ayar.ini', $orig)
        $a = Act @{ Type = 'File'; Path = 'C:\FAI_WinOP_Test\ayar.ini'; Content = "a=1`r`n"; Encoding = 'Unicode' }
        Invoke-Cycle $ctx $a { $ctx.Files.Dump() -join ';' } | Out-Null
        ([byte[]]$ctx.Files.ReadBytes('C:\FAI_WinOP_Test\ayar.ini')) -join ',' | Should -Be ($orig -join ',')
    }

    It 'kodlama: UTF8BOM ön eki yazılır, UTF8 (varsayılan) BOM''suz' {
        ([FileAction]::Encode('a', 'UTF8BOM')) -join ',' | Should -Be '239,187,191,97'
        ([FileAction]::Encode('a', '')) -join ',' | Should -Be '97'
        ([FileAction]::Encode('a', 'Unicode')) -join ',' | Should -Be '255,254,97,0'
    }

    It 'Ensure=Absent siler; geri alınca geri yazar' {
        $ctx = New-Ctx
        $ctx.Files.SeedText('C:\Users\Public\Desktop\Edge.lnk', 'lnk')
        $a = Act @{ Type = 'File'; Path = 'C:\Users\Public\Desktop\Edge.lnk'; Ensure = 'Absent' }
        Invoke-Cycle $ctx $a { $ctx.Files.Dump() -join ';' } | Should -BeNullOrEmpty
    }

    It 'yedek sınırından büyük dosyada Snapshot hata verir (dokunulmaz)' {
        $ctx = New-Ctx
        $ctx.Files.Seed('C:\buyuk.bin', (New-Object byte[] ([FileAction]::MaxBackupBytes + 1)))
        $a = Act @{ Type = 'File'; Path = 'C:\buyuk.bin'; Ensure = 'Absent' }
        { $a.Snapshot($ctx) } | Should -Throw '*exceeds the backup limit*'
    }

    It '%DEĞİŞKEN% yolu çalışma anında açılır' {
        $ctx = New-Ctx
        $env:FAI_TEST_DIR = 'C:\Acilmis'
        try {
            $a = Act @{ Type = 'File'; Path = '%FAI_TEST_DIR%\x.txt'; Content = 'x' }
            $a.Apply($ctx)
            $ctx.Files.FileExists('C:\Acilmis\x.txt') | Should -BeTrue
            $a.Describe() | Should -Match '%FAI_TEST_DIR%'
        }
        finally { Remove-Item Env:\FAI_TEST_DIR }
    }
}

Describe 'FileAction: Store paketinin dosyası (Package, ExpandVariables)' {
    BeforeAll {
        $script:Pkg = 'Ornek.Uygulama_307vtpx71x2z8'
        $script:PkgPath = 'C:\Paketler\Packages\Ornek.Uygulama_307vtpx71x2z8\LocalState\config.toml'
        function PkgAct([string] $Content) {
            return (Act @{ Type = 'File'; Package = $script:Pkg; Path = $script:PkgPath; Content = $Content; ExpandVariables = 'Backslash' })
        }
    }

    It 'şema: paket adı biçimi, yol paket klasöründe, ExpandVariables kipi ve Base64 ile birlikte olmaz' {
        Errs @{ Type = 'File'; Package = $script:Pkg; Path = $script:PkgPath; Content = 'a'; ExpandVariables = 'Raw' } | Should -BeNullOrEmpty
        Errs @{ Type = 'File'; Package = 'gecersiz'; Path = $script:PkgPath; Content = 'a' } | Should -HaveCount 1
        Errs @{ Type = 'File'; Package = $script:Pkg; Path = 'C:\baska\config.toml'; Content = 'a' } | Should -HaveCount 1
        Errs @{ Type = 'File'; Path = 'C:\x.txt'; Content = 'a'; ExpandVariables = 'Json' } | Should -HaveCount 1
        Errs @{ Type = 'File'; Path = 'C:\x.bin'; Base64 = 'AA=='; ExpandVariables = 'Raw' } | Should -HaveCount 1
        Errs @{ Type = 'File'; Path = 'C:\x.txt'; Ensure = 'Absent'; ExpandVariables = 'Raw' } | Should -HaveCount 1
    }

    It 'paket kurulu değilse (LocalState yok) yapılacak iş sayılmaz: Unavailable nedeni, Test $true, hiçbir şey yazılmaz' {
        $ctx = New-Ctx
        $a = PkgAct 'a = 1'
        $a.Unavailable($ctx) | Should -Match 'Ornek\.Uygulama is not installed'
        $a.Test($ctx) | Should -BeTrue
        $a.Revert($ctx, @{ Exists = $false })
        $ctx.Files.WriteCount | Should -Be 0
        $ctx.AppSettings.WriteLog.Count | Should -Be 0
    }

    It '%APPDATA% yazma anında $Ctx.Files ile açılır; Backslash kipinde \ iki katına çıkar, tanımsız değişken kalır' {
        $ctx = New-Ctx
        $ctx.AppSettings.SeedLocalState($script:Pkg)
        $a = PkgAct "pinned = [`"%APPDATA%\\Microsoft\\a.lnk`"]`nx = `"%FAI_YOK%`""
        $a.Apply($ctx)
        $text = [System.Text.Encoding]::UTF8.GetString($ctx.Files.ReadBytes($script:PkgPath))
        $text | Should -BeExactly "pinned = [`"C:\\Users\\fai\\AppData\\Roaming\\Microsoft\\a.lnk`"]`nx = `"%FAI_YOK%`""
        [FileAction]::ExpandText($ctx, '%appdata%\x', 'Raw') | Should -BeExactly 'C:\Users\fai\AppData\Roaming\x'
        $a.Describe() | Should -Not -Match 'Users'
    }

    It 'dosya zaten aynıysa (açılmış içerikle) Test $true: yazılacak bir şey yok' {
        $ctx = New-Ctx
        $ctx.AppSettings.SeedLocalState($script:Pkg)
        $ctx.Files.SeedText($script:PkgPath, 'dir = "C:\\Users\\fai\\AppData\\Roaming"')
        (PkgAct 'dir = "%APPDATA%"').Test($ctx) | Should -BeTrue
        (PkgAct 'dir = "%APPDATA%\\X"').Test($ctx) | Should -BeFalse
    }

    It 'var olan dosya yedeklenir, Undo birebir geri koyar; uygulama açıktıysa kapatılıp yeniden açılır' {
        $ctx = New-Ctx
        $ctx.AppSettings.SeedLocalState($script:Pkg)
        $ctx.AppSettings.Running[$script:Pkg.ToLowerInvariant()] = $true
        $orig = [byte[]](0x61, 0x3D, 0x30, 0x0D, 0x0A)
        $ctx.Files.Seed($script:PkgPath, $orig)
        $a = PkgAct 'a = 1'
        Invoke-Cycle $ctx $a { $ctx.Files.Dump() -join ';' } | Should -Not -BeNullOrEmpty
        ([byte[]]$ctx.Files.ReadBytes($script:PkgPath)) -join ',' | Should -Be ($orig -join ',')
        @($ctx.AppSettings.WriteLog) | Should -Be @("StopApp $script:Pkg", "StartApp $script:Pkg", "StopApp $script:Pkg", "StartApp $script:Pkg")
    }

    It 'önceden dosya yoksa Undo siler; uygulama kapalıysa başlatılmaz' {
        $ctx = New-Ctx
        $ctx.AppSettings.SeedLocalState($script:Pkg)
        $a = PkgAct 'a = 1'
        Invoke-Cycle $ctx $a { $ctx.Files.Dump() -join ';' } | Should -Not -BeNullOrEmpty
        $ctx.Files.FileExists($script:PkgPath) | Should -BeFalse
        @($ctx.AppSettings.WriteLog) | Should -Be @("StopApp $script:Pkg", "StopApp $script:Pkg")
        $ctx.AppSettings.Running.Count | Should -Be 0
    }
}

Describe 'Fake = gerçek sağlayıcı davranışı (4.1)' {
    It 'DeleteEmptyKey: kovanın hemen altındaki anahtarı silmez, derindekini siler' {
        $ctx = New-Ctx
        $ctx.Registry.SetValue('HKCU:\FakeTop', 'V', 1, 'DWord')
        $ctx.Registry.DeleteValue('HKCU:\FakeTop', 'V')
        $ctx.Registry.DeleteEmptyKey('HKCU:\FakeTop')
        $ctx.Registry.KeyExists('HKCU:\FakeTop') | Should -BeTrue
        $ctx.Registry.SetValue('HKCU:\Soft\Deep', 'V', 1, 'DWord')
        $ctx.Registry.DeleteValue('HKCU:\Soft\Deep', 'V')
        $ctx.Registry.DeleteEmptyKey('HKCU:\Soft\Deep')
        $ctx.Registry.KeyExists('HKCU:\Soft\Deep') | Should -BeFalse
    }

    It 'DeleteEmptyKey: değeri ya da alt anahtarı olan anahtarı silmez' {
        $ctx = New-Ctx
        $ctx.Registry.SetValue('HKCU:\Soft\A', 'V', 1, 'DWord')
        $ctx.Registry.SetValue('HKCU:\Soft\A\B', 'V', 1, 'DWord')
        $ctx.Registry.DeleteEmptyKey('HKCU:\Soft\A')
        $ctx.Registry.KeyExists('HKCU:\Soft\A') | Should -BeTrue
        $ctx.Registry.DeleteEmptyKey('HKCU:\Soft\A\B')
        $ctx.Registry.ValueExists('HKCU:\Soft\A\B', 'V') | Should -BeTrue
    }

    It 'winget paket kimliği harfe duyarsız eşlenir' {
        $p = [FakePackageProvider]::new()
        $p.Seed('Google.Chrome', 'winget')
        $p.IsInstalled('google.CHROME', 'winget') | Should -BeTrue
        $p.Uninstall('GOOGLE.chrome', 'winget')
        $p.IsInstalled('Google.Chrome', 'winget') | Should -BeFalse
    }

    It 'kısayol IconLocation "yol,indeks" döner' {
        $ctx = New-Ctx
        $ctx.Shortcuts.Seed('C:\S\a.lnk', @{ TargetPath = 'C:\a.exe'; IconLocation = 'C:\x.ico' })
        $ctx.Shortcuts.ReadShortcut('C:\S\a.lnk')['IconLocation'] | Should -Be 'C:\x.ico,0'
        $ctx.Shortcuts.Seed('C:\S\b.lnk', @{ TargetPath = 'C:\a.exe'; IconLocation = 'C:\x.ico,3' })
        $ctx.Shortcuts.ReadShortcut('C:\S\b.lnk')['IconLocation'] | Should -Be 'C:\x.ico,3'
    }

    It 'betik çalıştırıcı: çoklu çıktı dizi döner, parametre geçer' {
        [WindowsScriptHost]::Invoke('1; 2', $null) | Should -Be @(1, 2)
        [WindowsScriptHost]::Invoke('param($s) $s', 'a') | Should -Be 'a'
    }
}

Describe 'WindowsSystemInfoProvider.DecideLaptop' {
    It 'dizüstü kasa → $true (pil olsun olmasın)' {
        [WindowsSystemInfoProvider]::DecideLaptop([int[]]@(10), $false) | Should -BeTrue
        [WindowsSystemInfoProvider]::DecideLaptop([int[]]@(3, 9), $true) | Should -BeTrue
    }
    It 'masaüstü kasa + pil (UPS) → $false' {
        foreach ($c in 3, 4, 5, 6, 7, 13, 15, 16, 35, 36) {
            [WindowsSystemInfoProvider]::DecideLaptop([int[]]@($c), $true) | Should -BeFalse -Because "kasa $c"
        }
    }
    It 'kasa bilinmiyor / yok → pil karar verir' {
        [WindowsSystemInfoProvider]::DecideLaptop([int[]]@(), $true) | Should -BeTrue
        [WindowsSystemInfoProvider]::DecideLaptop([int[]]@(2), $true) | Should -BeTrue
        [WindowsSystemInfoProvider]::DecideLaptop([int[]]@(), $false) | Should -BeFalse
    }
}

Describe 'VolumeAction' {
    It 'şema: Level 0-100, Mute bool, en az biri' {
        Errs @{ Type = 'Volume'; Level = 15 } | Should -BeNullOrEmpty
        Errs @{ Type = 'Volume'; Level = '{{level}}' } | Should -BeNullOrEmpty
        Errs @{ Type = 'Volume' } | Should -HaveCount 1
        Errs @{ Type = 'Volume'; Level = 101; Mute = 'evet' } | Should -HaveCount 2
    }

    It 'seviye ve sessizi ayarlar; geri alır' {
        $ctx = New-Ctx
        $ctx.Audio.Volume = 64
        $ctx.Audio.Muted = $true
        $a = Act @{ Type = 'Volume'; Level = 15; Mute = $false }
        Invoke-Cycle $ctx $a { '{0}|{1}' -f $ctx.Audio.Volume, $ctx.Audio.Muted } | Should -Be '15|False'
    }

    It 'çıkış aygıtı yoksa atlanır (yazma yok, uyarı)' {
        $ctx = New-Ctx
        $ctx.Audio.Device = $false
        $a = Act @{ Type = 'Volume'; Level = 15 }
        $a.Test($ctx) | Should -BeTrue
        $a.Apply($ctx)
        $ctx.Audio.WriteCount | Should -Be 0
        $ctx.Logger.Count('WARN') | Should -Be 1
    }
}

Describe 'TimerResolutionAction' {
    It 'şema: 5000-156250 arası; Absent iken Resolution verilmez' {
        Errs @{ Type = 'TimerResolution'; Resolution = 5000 } | Should -BeNullOrEmpty
        Errs @{ Type = 'TimerResolution'; Resolution = 100 } | Should -HaveCount 1
        Errs @{ Type = 'TimerResolution'; Ensure = 'Absent'; Resolution = 5000 } | Should -HaveCount 1
    }

    It 'kurar; geri alınca kaldırır' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'TimerResolution'; Resolution = 5000 }
        Invoke-Cycle $ctx $a { '{0}|{1}' -f $ctx.TimerResolution.IsInstalled(), $ctx.TimerResolution.GetResolution() } | Should -Be 'True|5000'
    }

    It 'farklı çözünürlükle kuruluysa yeniden kurar; geri alınca eski çözünürlük döner' {
        $ctx = New-Ctx
        $ctx.TimerResolution.Install(10000)
        $ctx.TimerResolution.WriteCount = 0
        $a = Act @{ Type = 'TimerResolution'; Resolution = 5000 }
        Invoke-Cycle $ctx $a { '{0}|{1}' -f $ctx.TimerResolution.IsInstalled(), $ctx.TimerResolution.GetResolution() } | Should -Be 'True|5000'
        $a.Describe() | Should -Be 'Timer resolution service: 0.5 ms'
    }

    It 'Ensure=Absent kaldırır; geri alınca yeniden kurar' {
        $ctx = New-Ctx
        $ctx.TimerResolution.Install(5000)
        $a = Act @{ Type = 'TimerResolution'; Ensure = 'Absent' }
        Invoke-Cycle $ctx $a { $ctx.TimerResolution.IsInstalled() } | Should -BeFalse
    }
}

Describe 'Bütün eylem türleri motorda' {
    BeforeAll {
        function Get-AllState([ExecutionContext] $Ctx) {
            $lines = New-Object 'System.Collections.Generic.List[string]'
            foreach ($l in @($Ctx.Registry.Dump()) + @($Ctx.Services.Dump()) + @($Ctx.Files.Dump()) + @($Ctx.Power.Dump())) { $lines.Add([string]$l) }
            $lines.Add('task=' + $Ctx.Tasks.GetTaskState('\FAI\T'))
            $lines.Add('appx=' + (@($Ctx.Appx.GetInstalled() | Sort-Object) -join ',') + '|' + (@($Ctx.Appx.GetProvisioned() | Sort-Object) -join ','))
            $lines.Add('pkg=' + (@($Ctx.Packages.Packages.Keys | Sort-Object) -join ','))
            $lines.Add(('audio={0}|{1}' -f $Ctx.Audio.Volume, $Ctx.Audio.Muted))
            $lines.Add(('timer={0}|{1}' -f $Ctx.TimerResolution.Installed, $Ctx.TimerResolution.Resolution))
            return ($lines -join "`n")
        }
    }

    It 'dry-run sıfır yazma; uygula hepsini değiştirir; undo (diskten) başlangıç durumunu birebir getirir' {
        $ctx = New-Ctx
        $ctx.Tasks.Seed('\FAI\T', 'Enabled')
        $ctx.Appx.Seed(@('X.App'), @('X.App'))
        $ctx.Power.Seed('SCHEME_BALANCED', 'SUB_SLEEP', 'STANDBYIDLE', 1800, 600)
        $ctx.Files.SeedText('C:\FAI\eski.txt', 'eski')

        $tweak = [Tweak]::FromHashtable(@{
                Id = 'test.all-types'; Title = 'Bütün türler'; Description = 'test'; Category = 'test'; Risk = 'Safe'
                Params = @{ level = 15 }
                Actions = @(
                    @{ Type = 'ScheduledTask'; Path = '\FAI\T'; State = 'Disabled' }
                    @{ Type = 'Appx'; Name = 'X.App'; Scope = 'User' }
                    # Plan açıkça verilir: aynı tweak etkin planı değiştirdiği için SCHEME_CURRENT sonradan başka planı gösterir.
                    @{ Type = 'Power'; Scheme = 'SCHEME_BALANCED'; Subgroup = 'SUB_SLEEP'; Setting = 'STANDBYIDLE'; AC = 0; DC = 900 }
                    @{ Type = 'Power'; ActiveScheme = 'SCHEME_MIN' }
                    @{ Type = 'File'; Path = 'C:\FAI\eski.txt'; Content = 'yeni' }
                    @{ Type = 'File'; Path = 'C:\FAI\yeni.txt'; Content = 'yeni' }
                    @{ Type = 'Volume'; Level = '{{level}}' }
                    @{ Type = 'TimerResolution'; Resolution = 5000 }
                )
            }, 'test')
        $catalog = @{ 'test.all-types' = $tweak }
        $faiProfile = [Profile]::FromHashtable(@{ name = 'unit'; tweaks = @('test.all-types') }, 'test')
        $initial = Get-AllState $ctx

        $ctx.DryRun = $true
        $dry = Invoke-FaiEngine -Profile $faiProfile -Context $ctx -Catalog $catalog
        $dry.Find('test.all-types').Status | Should -Be 'Planned'
        $dry.Find('test.all-types').Lines | Should -HaveCount 8
        Get-FakeWriteCount $ctx | Should -Be 0
        Get-AllState $ctx | Should -Be $initial

        $ctx.DryRun = $false
        $run = Invoke-FaiEngine -Profile $faiProfile -Context $ctx -Catalog $catalog
        $run.Find('test.all-types').Status | Should -Be 'Applied' -Because ($run.Find('test.all-types').Reason)
        $applied = Get-AllState $ctx
        $applied | Should -Not -Be $initial
        foreach ($a in $tweak.Actions) { $a.Test($ctx) | Should -BeTrue -Because $a.Describe() }

        # Undo: yeni BackupStore → oturum diskten (JSON) okunur.
        $ctx.Backup = [BackupStore]::new($ctx.Backup.Root)
        $undo = Invoke-FaiEngine -Undo -Context $ctx -Catalog $catalog
        $undo.HasFailures() | Should -BeFalse
        Get-AllState $ctx | Should -Be $initial
    }
}

Describe 'Fabrika, arayüzler ve Windows sağlayıcıları' {
    It 'her eylem türü <Tür>Action sınıfına eşlenir' {
        foreach ($t in Get-FaiActionType) {
            ('{0}Action' -f $t) -as [type] | Should -Not -BeNullOrEmpty -Because "$t için sınıf olmalı"
        }
    }

    It 'yeni arayüzlerin taban yöntemleri NotImplementedException atar' {
        { ([IFileProvider]::new()).FileExists('a') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IShortcutProvider]::new()).ReadShortcut('a') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IPowerProvider]::new()).GetActiveScheme() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IScriptHost]::new()).Query('1', $null) } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IAudioProvider]::new()).HasDevice() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([ITimerResolutionProvider]::new()).IsInstalled() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IAppxProvider]::new()).RestoreInstalled('a') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IRegistryProvider]::new()).DeleteEmptyKey('a') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IEdgeProvider]::new()).UninstallEdge() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([ITaskProvider]::new()).RegisterStartupTask('a', 'b', 'c', 'd') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([ISystemControlProvider]::new()).CreateRestorePoint('a') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([ISystemInfoProvider]::new()).GetCoreCount() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IMemoryAgentProvider]::new()).GetState() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { ([IPowerProvider]::new()).CreateScheme('a', 'b', 'c') } | Should -Throw -ExceptionType ([System.NotImplementedException])
    }

    It 'her Windows sağlayıcısı kendi arayüzünden türer' {
        $pairs = @{
            WindowsRegistryProvider = 'IRegistryProvider'; WindowsServiceManager = 'IServiceManager'; WindowsTaskProvider = 'ITaskProvider'
            WindowsAppxProvider = 'IAppxProvider'; WindowsPackageProvider = 'IPackageProvider'; WindowsSystemInfoProvider = 'ISystemInfoProvider'
            WindowsPromptProvider = 'IPromptProvider'; WindowsFileProvider = 'IFileProvider'; WindowsShortcutProvider = 'IShortcutProvider'
            WindowsPowerProvider = 'IPowerProvider'; WindowsScriptHost = 'IScriptHost'; WindowsAudioProvider = 'IAudioProvider'
            WindowsTimerResolutionProvider = 'ITimerResolutionProvider'; WindowsEdgeProvider = 'IEdgeProvider'
            WindowsSystemControlProvider = 'ISystemControlProvider'; WindowsMemoryAgentProvider = 'IMemoryAgentProvider'
        }
        foreach ($k in $pairs.Keys) { ($k -as [type]).BaseType.Name | Should -Be $pairs[$k] -Because $k }
    }

    It 'Windows sağlayıcıları arayüzün bütün yöntemlerini ezer' {
        foreach ($name in @('WindowsRegistryProvider', 'WindowsServiceManager', 'WindowsTaskProvider', 'WindowsAppxProvider', 'WindowsPackageProvider',
                'WindowsSystemInfoProvider', 'WindowsPromptProvider', 'WindowsFileProvider', 'WindowsShortcutProvider', 'WindowsPowerProvider',
                'WindowsScriptHost', 'WindowsAudioProvider', 'WindowsTimerResolutionProvider', 'WindowsEdgeProvider', 'WindowsSystemControlProvider',
                'WindowsMemoryAgentProvider')) {
            $t = $name -as [type]
            foreach ($m in $t.BaseType.GetMethods() | Where-Object { $_.DeclaringType -eq $t.BaseType }) {
                $own = $t.GetMethod($m.Name, [type[]]@($m.GetParameters() | ForEach-Object { $_.ParameterType }))
                $own.DeclaringType.Name | Should -Be $name -Because "$name.$($m.Name) ezilmeli"
            }
        }
    }

    It 'kaldırıcı çıkış kodu: 0 ve 3010 (yeniden başlatma gerekli) başarı, diğerleri hata' {
        [WindowsPackageProvider]::IsUninstallerSuccess(0) | Should -BeTrue
        [WindowsPackageProvider]::IsUninstallerSuccess(3010) | Should -BeTrue
        [WindowsPackageProvider]::IsUninstallerSuccess(1) | Should -BeFalse
        [WindowsPackageProvider]::IsUninstallerSuccess(1603) | Should -BeFalse
    }

    It 'saf yardımcılar: kayıt defteri ve görev yolu ayrıştırma' {
        $p = [WindowsRegistryProvider]::SplitPath('hkcu:\Software\FAI_WinOP_Test\')
        $p['Hive'].ToString() | Should -Be 'CurrentUser'
        $p['SubKey'] | Should -Be 'Software\FAI_WinOP_Test'
        { [WindowsRegistryProvider]::SplitPath('HKXX:\a') } | Should -Throw
        [WindowsTaskProvider]::SplitPath('\Microsoft\Windows\A B\Görev') | Should -Be @('\Microsoft\Windows\A B\', 'Görev')
        [WindowsTaskProvider]::SplitPath('\Kok') | Should -Be @('\', 'Kok')
        [WindowsAppSettingsProvider]::SplitName('PersistentSettings\PersonalizationEnabled') | Should -Be @('PersistentSettings', 'PersonalizationEnabled')
        [WindowsAppSettingsProvider]::SplitName('VideoAutoplay') | Should -Be @('', 'VideoAutoplay')
        [WindowsAppSettingsProvider]::KeyPath('A\B') | Should -Be 'LocalState\A\B'
        [WindowsAppSettingsProvider]::KeyPath('') | Should -Be 'LocalState'
    }

    It 'eylemler doğrudan Windows API''sine dokunmaz (kaynak taraması, Faz 2 komutları)' {
        $forbidden = 'Get-ScheduledTask', 'Enable-ScheduledTask', 'Disable-ScheduledTask', 'Get-AppxPackage', 'Remove-AppxPackage',
        'Add-AppxPackage', 'Get-AppxProvisionedPackage', 'Remove-AppxProvisionedPackage', 'winget.exe', 'powercfg.exe', 'Add-Type',
        'WScript.Shell', 'System.IO.File', 'Get-CimInstance', 'Microsoft.Win32', 'Get-MMAgent', 'Enable-MMAgent', 'Disable-MMAgent'
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $script:FaiRepoRoot 'src/Actions') -Filter '*.ps1') {
            $text = Get-Content -LiteralPath $f.FullName -Raw
            foreach ($cmd in $forbidden) {
                $text | Should -Not -Match ('(?i)\b' + [regex]::Escape($cmd) + '\b') -Because "$($f.Name) sağlayıcıyı atlayıp $cmd kullanmamalı"
            }
        }
    }

    It 'native kaynaklar bundle''a gömülü; AudioEndpoint derlenir' {
        Get-FaiNativeSource -Name 'TimerResolution' | Should -Match 'class TimerResolutionService : ServiceBase'
        $src = Get-FaiNativeSource -Name 'AudioEndpoint'
        $src | Should -Match 'namespace FaiWinOP.Native'
        { Get-FaiNativeSource -Name 'Yok' } | Should -Throw '*Embedded native source not found*'
        if ($null -eq ('FaiWinOP.Native.AudioEndpoint' -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }
        ('FaiWinOP.Native.AudioEndpoint' -as [type]).GetMethod('SetVolume') | Should -Not -BeNullOrEmpty
    }
}

Describe 'RegistryEachAction' {
    BeforeAll {
        $script:Root = 'HKCU:\Software\FAI_WinOP_Test\Each'
        function EachDef([object] $Exclude) {
            $d = @{ Type = 'RegistryEach'; Path = $script:Root; Name = 'Enabled'; Value = 0; Kind = 'DWord' }
            if ($null -ne $Exclude) { $d['Exclude'] = $Exclude }
            return $d
        }
        function Seeded {
            $ctx = New-Ctx
            $ctx.Registry.Seed("$script:Root\App.One", 'Rank', 1, 'DWord')
            $ctx.Registry.Seed("$script:Root\App.Two", 'Enabled', 1, 'DWord')
            $ctx.Registry.Seed("$script:Root\Keep.Me", 'Enabled', 1, 'DWord')
            $ctx.Registry.Seed("$script:Root\App.Zero\Alt", 'X', 1, 'DWord')
            return $ctx
        }
    }

    It 'şema: geçerli tanım hatasız; Registry kuralları ve Exclude denetlenir' {
        Errs (EachDef @('Keep*')) | Should -BeNullOrEmpty
        Errs (EachDef $null) | Should -BeNullOrEmpty
        (Errs (EachDef 'Keep*')) -join "`n" | Should -Match 'Exclude: '
        (Errs (EachDef @('Keep*', ''))) -join "`n" | Should -Match 'Exclude: '
        $bad = EachDef $null
        $bad['Kind'] = 'Dword2'
        $bad['Ensure'] = 'Absent'
        $msgs = (Errs $bad) -join "`n"
        $msgs | Should -Match 'Kind: '
        $msgs | Should -Match 'Ensure: unknown field'
    }

    It 'alt anahtar adları büyük/küçük harfi korunarak listelenir; olmayan anahtar boş' {
        $ctx = Seeded
        @($ctx.Registry.GetSubKeyNames($script:Root)) | Should -Be @('App.One', 'App.Two', 'App.Zero', 'Keep.Me')
        @($ctx.Registry.GetSubKeyNames('HKCU:\Software\Yok')).Count | Should -Be 0
    }

    It 'istisna dışındaki her alt anahtara yazar; geri alma birebir döner (JSON üzerinden)' {
        $ctx = Seeded
        $a = Act (EachDef @('keep*'))
        $a.Test($ctx) | Should -BeFalse
        @($a.Pending($ctx)) | Should -Be @('App.One', 'App.Two', 'App.Zero')
        $null = Invoke-Cycle $ctx $a { $ctx.Registry.Dump() -join "`n" }
        # Revert sonrası Keep.Me hiç değişmedi, App.One'da değer yok (önceden yoktu)
        $ctx.Registry.ValueExists("$script:Root\App.One", 'Enabled') | Should -BeFalse
        $ctx.Registry.GetValue("$script:Root\App.Two", 'Enabled') | Should -Be 1
    }

    It 'Apply istisnaya dokunmaz' {
        $ctx = Seeded
        (Act (EachDef @('Keep.Me'))).Apply($ctx)
        $ctx.Registry.GetValue("$script:Root\Keep.Me", 'Enabled') | Should -Be 1
        $ctx.Registry.GetValue("$script:Root\App.Zero", 'Enabled') | Should -Be 0
    }

    It 'parametreden gelen dizi Exclude içinde düzleştirilir' {
        $t = [Tweak]::FromHashtable(@{
                Id = 'test.each'; Title = 'T'; Description = 'D'; Category = 'test'; Risk = 'Safe'
                Params = @{ ex = @('App.One', 'App.Two') }
                Actions = @(EachDef @('Keep*', '{{ex}}'))
            }, 'test')
        @($t.Actions[0].Patterns()) | Should -Be @('Keep*', 'App.One', 'App.Two')
        $ctx = Seeded
        @($t.Actions[0].Pending($ctx)) | Should -Be @('App.Zero')
        $t2 = $t.WithParams(@{ ex = @() })
        @($t2.Actions[0].Pending($ctx)) | Should -Be @('App.One', 'App.Two', 'App.Zero')
    }

    It 'alt anahtar yoksa ya da hepsi uygunsa Test doğru; Preview değişecekleri sayar' {
        $ctx = New-Ctx
        (Act (EachDef $null)).Test($ctx) | Should -BeTrue
        $ctx = Seeded
        $a = Act (EachDef @('Keep*'))
        $a.Preview($ctx) | Should -Match 'will change 3 subkeys: App.One, App.Two, App.Zero'
        $a.Describe() | Should -Match 'excluding: Keep\*'
    }

    It 'geri alma: arada silinmiş alt anahtarı yeniden oluşturmaz' {
        $ctx = Seeded
        $a = Act (EachDef $null)
        $snap = RoundTrip ($a.Snapshot($ctx))
        $a.Apply($ctx)
        $ctx.Registry.DeleteValue("$script:Root\App.One", 'Rank')
        $ctx.Registry.DeleteValue("$script:Root\App.One", 'Enabled')
        $ctx.Registry.DeleteEmptyKey("$script:Root\App.One")
        $a.Revert($ctx, $snap)
        $ctx.Registry.KeyExists("$script:Root\App.One") | Should -BeFalse
    }
}

Describe 'RegistryEachAction: Include / Match / SubKey süzgeçleri (Faz 7)' {
    BeforeAll {
        $script:Gpu = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        function GpuCtx {
            $ctx = New-Ctx
            $ctx.Registry.Seed("$script:Gpu\0000", 'ProviderName', 'NVIDIA', 'String')
            $ctx.Registry.Seed("$script:Gpu\0000\UMD", 'X', 1, 'DWord')
            $ctx.Registry.Seed("$script:Gpu\0001", 'ProviderName', 'Intel Corporation', 'String')
            $ctx.Registry.Seed("$script:Gpu\0001\UMD", 'X', 1, 'DWord')
            $ctx.Registry.Seed("$script:Gpu\0002", 'ProviderName', 'Advanced Micro Devices, Inc.', 'String')
            $ctx.Registry.Seed("$script:Gpu\Configuration", 'ProviderName', 'NVIDIA', 'String')
            return $ctx
        }
        function GpuDef([hashtable] $Extra) {
            $d = @{ Type = 'RegistryEach'; Path = $script:Gpu; Name = 'DisableDynamicPstate'; Value = 1; Kind = 'DWord' }
            foreach ($k in $Extra.Keys) { $d[$k] = $Extra[$k] }
            return $d
        }
    }

    It 'şema: Include / Match / SubKey denetlenir' {
        Errs (GpuDef @{ Include = @('[0-9][0-9][0-9][0-9]'); Match = @{ Name = 'ProviderName'; Like = @('NVIDIA*') }; SubKey = 'UMD' }) | Should -BeNullOrEmpty
        Errs (GpuDef @{ Match = @{ Name = 'ProviderName'; Like = 'NVIDIA*' } }) | Should -BeNullOrEmpty
        $m = (Errs (GpuDef @{ Include = 'x'; Match = @{ Name = ''; Like = @(); Fazla = 1 }; SubKey = '\UMD' })) -join "`n"
        $m | Should -Match 'Include: '
        $m | Should -Match 'Match\.Name: '
        $m | Should -Match 'Match\.Like: '
        $m | Should -Match 'Match\.Fazla: unknown field'
        $m | Should -Match 'SubKey: '
    }

    It 'Include + Match yalnız NVIDIA bağdaştırıcısını hedefler; geri alma birebir' {
        $ctx = GpuCtx
        $a = Act (GpuDef @{ Include = @('[0-9][0-9][0-9][0-9]'); Match = @{ Name = 'ProviderName'; Like = @('NVIDIA*') } })
        @($a.Targets($ctx)) | Should -Be @('0000')
        $a.Describe() | Should -Match 'only: \[0-9\]'
        $a.Describe() | Should -Match 'ProviderName: NVIDIA\*'
        $null = Invoke-Cycle $ctx $a { $ctx.Registry.Dump() -join "`n" }
        $a.Apply($ctx)
        $ctx.Registry.GetValue("$script:Gpu\0000", 'DisableDynamicPstate') | Should -Be 1
        $ctx.Registry.ValueExists("$script:Gpu\0001", 'DisableDynamicPstate') | Should -BeFalse
        $ctx.Registry.ValueExists("$script:Gpu\Configuration", 'DisableDynamicPstate') | Should -BeFalse
    }

    It 'SubKey: değer alt anahtarın altındaki (var olan) anahtara yazılır' {
        $ctx = GpuCtx
        $a = Act (GpuDef @{ Include = @('0*'); SubKey = 'UMD' })
        @($a.Targets($ctx)) | Should -Be @('0000', '0001')
        $null = Invoke-Cycle $ctx $a { $ctx.Registry.Dump() -join "`n" }
        $a.Apply($ctx)
        $ctx.Registry.GetValue("$script:Gpu\0001\UMD", 'DisableDynamicPstate') | Should -Be 1
        $ctx.Registry.KeyExists("$script:Gpu\0002\UMD") | Should -BeFalse
        $a.Describe() | Should -Match '\\\*\\UMD\\DisableDynamicPstate'
    }
}

Describe 'Tek seferlik sistem eylemleri: RestorePoint, Reboot, OpenSettings (Faz 7)' {
    It 'şema' {
        Errs @{ Type = 'RestorePoint'; Description = 'FAI_WinOP' } | Should -BeNullOrEmpty
        ((Errs @{ Type = 'RestorePoint' }) -join "`n") | Should -Match 'Description: required'
        ((Errs @{ Type = 'RestorePoint'; Description = ('x' * 65) }) -join "`n") | Should -Match 'Description: '
        Errs @{ Type = 'Reboot'; Firmware = $true; Delay = 0 } | Should -BeNullOrEmpty
        ((Errs @{ Type = 'Reboot'; Firmware = $false; Delay = 900 }) -join "`n") | Should -Match 'Firmware: .*Delay: |Delay: '
        ((Errs @{ Type = 'Reboot'; Firmware = $false }) -join "`n") | Should -Match 'Firmware: '
        Errs @{ Type = 'OpenSettings'; Uri = 'ms-settings:activation'; Message = 'm' } | Should -BeNullOrEmpty
        ((Errs @{ Type = 'OpenSettings'; Uri = 'https://example.com'; Message = '' }) -join "`n") | Should -Match 'Uri: .*Message: |Message: '
    }

    It 'RestorePoint: her zaman bekler, koruma kapalıysa açar, geri alma noktayı silmez' {
        $ctx = New-Ctx
        $ctx.SystemControl.RestoreEnabled = $false
        $a = Act @{ Type = 'RestorePoint'; Description = 'FAI_WinOP' }
        $a.Preview($ctx) | Should -Match 'off, will be turned on'
        $a.Test($ctx) | Should -BeFalse
        $a.Apply($ctx)
        $ctx.SystemControl.RestoreEnabled | Should -BeTrue
        @($ctx.SystemControl.RestorePoints) | Should -Be @('FAI_WinOP')
        $a.Test($ctx) | Should -BeFalse
        $a.Revert($ctx, @{})
        $ctx.SystemControl.RestorePoints.Count | Should -Be 1
    }

    It 'Reboot: gecikmeyle ürün yazılımına yeniden başlatır (varsayılan 10 sn)' {
        $ctx = New-Ctx
        (Act @{ Type = 'Reboot'; Firmware = $true }).Apply($ctx)
        (Act @{ Type = 'Reboot'; Firmware = $true; Delay = 0 }).Apply($ctx)
        @($ctx.SystemControl.Restarts) | Should -Be @(10, 0)
    }

    It 'OpenSettings: sayfayı açar; etkileşimsiz kipte hata' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'OpenSettings'; Uri = 'ms-settings:activation'; Message = 'Anahtarı girin.' }
        $a.Test($ctx) | Should -BeFalse
        $a.Apply($ctx)
        @($ctx.Shell.Opened) | Should -Be @('ms-settings:activation')
        $ctx.Unattended = $true
        { $a.Apply($ctx) } | Should -Throw '*Needs interaction*'
        $ctx.Shell.Opened.Count | Should -Be 1
    }

    It 'sistem bilgisi: mantıksal işlemci ve çekirdek sayısı (Fake varsayılanı 16 / 8)' {
        $ctx = New-Ctx
        $ctx.SystemInfo.GetLogicalProcessorCount() | Should -Be 16
        $ctx.SystemInfo.GetCoreCount() | Should -Be 8
        $ctx.ResumeCommand | Should -Be ''
    }
}

Describe 'Güç planı ve bellek yöneticisi eylemleri: PowerScheme, Hibernate, MMAgent (Faz 7)' {
    BeforeAll {
        $script:Plan = '46414900-5769-4e4f-9000-000000000001'
        $script:Balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
    }

    It 'şema' {
        Errs @{ Type = 'PowerScheme'; Guid = $script:Plan; Name = 'FAI_WinOP'; Base = 'SCHEME_BALANCED' } | Should -BeNullOrEmpty
        (Errs @{ Type = 'PowerScheme'; Guid = 'SCHEME_MAX'; Name = ''; Base = 'a b' }) | Should -HaveCount 3
        Errs @{ Type = 'Hibernate'; Enabled = $true } | Should -BeNullOrEmpty
        Errs @{ Type = 'Hibernate'; Enabled = 1 } | Should -HaveCount 1
        Errs @{ Type = 'MMAgent'; Feature = 'MemoryCompression'; Enabled = $false } | Should -BeNullOrEmpty
        (Errs @{ Type = 'MMAgent'; Feature = 'Yok'; Enabled = 'h' }) | Should -HaveCount 2
    }

    It 'PowerScheme: Balanced kopyası kurulur, etkin olur; geri alma eski planı etkin yapar ve planı siler' {
        $ctx = New-Ctx
        $ctx.Power.Seed($script:Balanced, 'SUB_SLEEP', 'STANDBYIDLE', 1800, 900)
        $ctx.Power.Active = '99999999-9999-9999-9999-999999999999'
        $ctx.Power.Schemes['99999999-9999-9999-9999-999999999999'] = @{}
        $a = Act @{ Type = 'PowerScheme'; Guid = $script:Plan; Name = 'FAI_WinOP'; Base = $script:Balanced }
        $a.Test($ctx) | Should -BeFalse
        $a.Preview($ctx) | Should -Match 'no plan'
        $after = Invoke-Cycle $ctx $a { $ctx.Power.Dump() -join ';' }
        $after | Should -Match ('etkin=' + $script:Plan)
        $after | Should -Match ([regex]::Escape($script:Plan) + '\|sub_sleep\|standbyidle\|1800\|900')
        $ctx.Power.ResolveScheme($script:Plan) | Should -BeNullOrEmpty
        $ctx.Power.Active | Should -Be '99999999-9999-9999-9999-999999999999'
    }

    It 'PowerScheme: Balanced kopyalanamazsa etkin plan temel alınır (uyarı)' {
        $ctx = New-Ctx
        $ctx.Power.Schemes.Remove($script:Balanced)
        $ctx.Power.NoCopy = @($script:Balanced)
        $ctx.Power.Active = 'a1841308-3541-4fab-bc81-f71556f20b4a'
        $ctx.Power.Seed('SCHEME_MAX', 'SUB_SLEEP', 'STANDBYIDLE', 0, 0)
        $a = Act @{ Type = 'PowerScheme'; Guid = $script:Plan; Name = 'FAI_WinOP'; Base = $script:Balanced }
        $a.Apply($ctx)
        $ctx.Power.Active | Should -Be $script:Plan
        $ctx.Power.GetValue($script:Plan, 'SUB_SLEEP', 'STANDBYIDLE', $true) | Should -Be 0
        @($ctx.Logger.Entries | Where-Object { $_.Message -match 'could not be copied' }).Count | Should -BeGreaterThan 0
    }

    It 'PowerScheme: plan zaten varsa (önceki çalıştırma) geri alma onu silmez, yalnız eski planı etkin yapar' {
        $ctx = New-Ctx
        $ctx.Power.Schemes[$script:Plan] = @{}
        $a = Act @{ Type = 'PowerScheme'; Guid = $script:Plan; Name = 'FAI_WinOP'; Base = $script:Balanced }
        $snap = RoundTrip ($a.Snapshot($ctx))
        $a.Apply($ctx)
        $a.Revert($ctx, $snap)
        $ctx.Power.Active | Should -Be $script:Balanced
        $ctx.Power.ResolveScheme($script:Plan) | Should -Be $script:Plan
    }

    It 'Power: verilen plan henüz yoksa Test hata değil $false, önizleme "oluşturulacak" der' {
        $ctx = New-Ctx
        $a = Act @{ Type = 'Power'; Scheme = $script:Plan; Subgroup = 'SUB_SLEEP'; Setting = 'STANDBYIDLE'; AC = 0 }
        $a.Test($ctx) | Should -BeFalse
        $a.Preview($ctx) | Should -Match 'plan missing, will be created'
    }

    It 'Hibernate ve MMAgent: uygula → geri al' {
        $ctx = New-Ctx
        $h = Act @{ Type = 'Hibernate'; Enabled = $true }
        $h.Test($ctx) | Should -BeFalse
        $h.Preview($ctx) | Should -Match 'current: off'
        [void](Invoke-Cycle $ctx $h { [string]$ctx.Power.GetHibernate() })
        $m = Act @{ Type = 'MMAgent'; Feature = 'MemoryCompression'; Enabled = $false }
        $m.Preview($ctx) | Should -Match 'MemoryCompression → off \[current: on\]'
        $after = Invoke-Cycle $ctx $m { $ctx.MemoryAgent.Dump() -join ';' }
        $after | Should -Match 'MemoryCompression=False'
        $after | Should -Match 'PageCombining=True'
    }

    It 'MMAgent: komut hata verip ayarı kaydettiyse başarı + uyarı; kaydetmediyse hata (Faz 9)' {
        $ctx = New-Ctx
        $m = Act @{ Type = 'MMAgent'; Feature = 'MemoryCompression'; Enabled = $false }
        $ctx.MemoryAgent.Throw['MemoryCompression'] = 'persist'
        { $m.Apply($ctx) } | Should -Not -Throw
        $m.Test($ctx) | Should -BeTrue
        $ctx.Logger.Count('WARN') | Should -Be 1
        $p = Act @{ Type = 'MMAgent'; Feature = 'PageCombining'; Enabled = $false }
        $ctx.MemoryAgent.Throw['PageCombining'] = 'fail'
        { $p.Apply($ctx) } | Should -Throw '*not supported*'
    }

    It 'AppSetting Key: LocalState altındaki anahtara yazar' {
        $ctx = New-Ctx
        $ctx.AppSettings.SeedPackage('Microsoft.WindowsStore_8wekyb3d8bbwe')
        Errs @{ Type = 'AppSetting'; Package = 'Microsoft.WindowsStore_8wekyb3d8bbwe'; Key = '\Kok'; Name = 'A\B'; Kind = 'Bool'; Value = $false } | Should -HaveCount 2
        $a = Act @{ Type = 'AppSetting'; Package = 'Microsoft.WindowsStore_8wekyb3d8bbwe'; Key = 'PersistentSettings'; Name = 'PersonalizationEnabled'; Kind = 'Bool'; Value = $false }
        $a.Describe() | Should -Match 'PersistentSettings\\PersonalizationEnabled'
        [void](Invoke-Cycle $ctx $a { @($ctx.AppSettings.Packages['microsoft.windowsstore_8wekyb3d8bbwe'].Keys | Sort-Object) -join ';' })
        $a.Apply($ctx)
        $ctx.AppSettings.GetValue('Microsoft.WindowsStore_8wekyb3d8bbwe', 'PersistentSettings\PersonalizationEnabled')['Data'][0] | Should -Be 0
    }
}

Describe 'Geri alma önizlemesi: şu an → geri alınca (v0.5.0 madde 4)' {
    BeforeAll {
        # Önizleme hiçbir sağlayıcıya yazmaz; satırda base64 / ham dizi yok.
        function Get-WriteTotal([ExecutionContext] $Ctx) {
            $n = 0
            foreach ($p in $Ctx.PSObject.Properties) { if ($null -ne $p.Value -and $p.Value.PSObject.Properties['WriteCount']) { $n += [int]$p.Value.WriteCount } }
            return $n
        }
        function Get-Undo([ExecutionContext] $Ctx, [ActionBase] $Action, [hashtable] $Snapshot) {
            $before = Get-WriteTotal $Ctx
            $line = $Action.PreviewRevert($Ctx, $Snapshot)
            Get-WriteTotal $Ctx | Should -Be $before -Because 'önizleme salt okunur'
            $line | Should -Not -Match '[A-Za-z0-9+/]{40,}' -Because 'base64 yok'
            $line | Should -Not -Match 'b64:|System\.|\d+,\d+,\d+,\d+' -Because 'ham dizi yok'
            $line | Should -Match '→'
            return $line
        }
        # Snapshot → Apply → JSON'dan geri: Apply'ın eklediği günlük de (App) snapshot'ta.
        function Invoke-Apply([ExecutionContext] $Ctx, [ActionBase] $Action) {
            $snap = $Action.Snapshot($Ctx)
            $Action.Apply($Ctx)
            return (RoundTrip $snap)
        }
        $script:TaskDef = @{ TaskPath = '\FAI_WinOP\T'; ScriptPath = 'C:\FAI\t.ps1' }
    }

    It 'App: kaldırılacak mı, kaç açılış kaydı ve kısayol geri gelecek' {
        $ctx = New-Ctx
        $ctx.Files.SeedText('C:\Users\fai\Desktop\A.lnk', 'a')
        $a = Act @{ Type = 'App'; Id = 'A.A'; DisableStartup = @('A'); RemoveShortcuts = @('A.lnk') }
        $snap = Invoke-Apply $ctx $a
        Get-Undo $ctx $a $snap | Should -Be 'App (winget): A.A — currently installed → will be uninstalled; startup entries restored: 1, shortcuts restored: 0'
        $snap['Installed'] = $true
        Get-Undo $ctx $a $snap | Should -Be 'App (winget): A.A — currently installed → will stay installed; startup entries restored: 1, shortcuts restored: 1'
        $ctx.Packages.Packages.Clear()
        Get-Undo $ctx $a $snap | Should -Match 'currently not installed → will not be installed again'
    }

    It 'AppSetting: Bool / Int32 okunur değerle, yoksa silinir' {
        $ctx = New-Ctx
        $pkg = 'Microsoft.WindowsNotepad_8wekyb3d8bbwe'
        $stamp = [byte[]](1, 2, 3, 4, 5, 6, 7, 8)
        $ctx.AppSettings.Seed($pkg, 'GhostFile', 100000011, [byte[]](@(1) + $stamp))
        $ctx.AppSettings.Seed($pkg, 'OpenFile', 100000004, [byte[]](@(7, 0, 0, 0) + $stamp))
        $b = Act @{ Type = 'AppSetting'; Package = $pkg; Name = 'GhostFile'; Kind = 'Bool'; Value = $false }
        Get-Undo $ctx $b (Invoke-Apply $ctx $b) | Should -Be 'App setting: Microsoft.WindowsNotepad GhostFile — currently False → will revert to True'
        $i = Act @{ Type = 'AppSetting'; Package = $pkg; Name = 'OpenFile'; Kind = 'Int32'; Value = 1 }
        Get-Undo $ctx $i (Invoke-Apply $ctx $i) | Should -Match 'currently 1 → will revert to 7$'
        $n = Act @{ Type = 'AppSetting'; Package = $pkg; Name = 'Yok'; Kind = 'Bool'; Value = $true }
        Get-Undo $ctx $n (Invoke-Apply $ctx $n) | Should -Match 'currently True → will revert to none'
    }

    It 'TaskbarPins: iki durumun adları, sırayla' {
        $old = [Environment]::GetEnvironmentVariable('APPDATA')
        [Environment]::SetEnvironmentVariable('APPDATA', 'C:\Users\fai\AppData\Roaming')
        try {
            $ctx = New-Ctx
            Initialize-FakeShellState -Ctx $ctx
            $a = Act @{ Type = 'TaskbarPins'; Pins = @() }
            $snap = RoundTrip ($a.Snapshot($ctx))
            [TaskbarPinsAction]::ClearPins($ctx)
            Get-Undo $ctx $a $snap | Should -Be 'Taskbar pins: currently none → will revert to File Explorer.lnk, Microsoft Edge.lnk, Microsoft.WindowsStore_8wekyb3d8bbwe!App'
        }
        finally { [Environment]::SetEnvironmentVariable('APPDATA', $old) }
    }

    It 'WindowsUpdate: kurulan güncelleme geri alınmaz; UpdatePause: eski bitiş zamanı' {
        $ctx = New-Ctx
        $ctx.Updates.Pending.Add('KB1')
        $w = Act @{ Type = 'WindowsUpdate' }
        Get-Undo $ctx $w (Invoke-Apply $ctx $w) | Should -Be 'Windows Update: currently 0 pending → installed updates stay (not reverted; 1 were pending before)'
        $p = Act @{ Type = 'UpdatePause'; Days = 7 }
        $first = Invoke-Apply $ctx $p
        Get-Undo $ctx $p $first | Should -Match 'currently paused until \d{4}-\S+Z → will revert to not paused$'
        $abs = Act @{ Type = 'UpdatePause'; Ensure = 'Absent' }
        Get-Undo $ctx $abs (Invoke-Apply $ctx $abs) | Should -Match 'currently not paused → will revert to paused until \d{4}-\S+Z$'
    }

    It 'EdgeRemove: sürümle; önceden yoksa dokunulmaz' {
        $ctx = New-Ctx
        $ctx.Edge.EdgeVersion = '158.0.1'
        $a = Act @{ Type = 'EdgeRemove' }
        Get-Undo $ctx $a (Invoke-Apply $ctx $a) | Should -Match 'currently not installed → will be installed again \(was 158\.0\.1'
        Get-Undo $ctx $a @{ EdgeVersion = ''; WebView2Version = '' } | Should -Match 'was not installed before'
    }

    It 'Ses: şu an %15, snapshot %40 → ikisi de satırda; yalnız yönetilen alanlar' {
        $ctx = New-Ctx
        $ctx.Audio.Volume = 40
        $a = Act @{ Type = 'Volume'; Level = 15 }
        Get-Undo $ctx $a (Invoke-Apply $ctx $a) | Should -Be 'Audio: default output — currently 15% → will revert to 40%'
        $m = Act @{ Type = 'Volume'; Level = 15; Mute = $true }
        Get-Undo $ctx $m (Invoke-Apply $ctx $m) | Should -Match 'currently 15%, muted → will revert to 15%, unmuted$'
        $ctx.Audio.Device = $false
        $m.PreviewRevert($ctx, @{ Device = $true; Level = 40; Mute = $false }) | Should -Match 'revert will be skipped'
    }

    It 'TimerResolution ve MMAgent: eski durum' {
        $ctx = New-Ctx
        $t = Act @{ Type = 'TimerResolution'; Resolution = 5000 }
        Get-Undo $ctx $t (Invoke-Apply $ctx $t) | Should -Be 'Timer resolution service: currently installed, 0.5 ms → will revert to not installed'
        $g = Act @{ Type = 'MMAgent'; Feature = 'MemoryCompression'; Enabled = $false }
        Get-Undo $ctx $g (Invoke-Apply $ctx $g) | Should -Be 'Memory manager: MemoryCompression — currently off → will revert to on'
    }

    It 'SolidImage: geri gelen ve silinecek dosyalar adıyla' {
        $ctx = New-Ctx
        $ctx.Files.WriteBytes('C:\Pics\user.png', $ctx.Images.NewSolid(8, 8, '0078D4', 'png'))
        $a = Act @{ Type = 'SolidImage'; Directory = 'C:\Pics'; Filter = @('*.png'); Color = '000000' }
        Get-Undo $ctx $a (Invoke-Apply $ctx $a) | Should -Be 'Image: currently 1 of 1 files solid #000000 → previous image restored: user.png'
        $n = Act @{ Type = 'SolidImage'; Path = 'C:\Pics\yeni.png'; Color = '000000'; Width = 4; Height = 4 }
        Get-Undo $ctx $n (Invoke-Apply $ctx $n) | Should -Match 'deleted \(did not exist before\): yeni\.png$'
    }

    It 'AppxCleanup ve GameAffinity: görev + betik; kaldırılan hazır kopya geri gelmez' {
        $ctx = New-Ctx
        $g = Act (@{ Type = 'GameAffinity'; Games = @(@{ Exe = 'a.exe'; Mask = 3 }) } + $script:TaskDef)
        $line = Get-Undo $ctx $g (Invoke-Apply $ctx $g)
        $line | Should -Be 'Game affinity: task \FAI_WinOP\T: currently registered → removed; script: currently present → deleted'
        $again = RoundTrip ($g.Snapshot($ctx))
        Get-Undo $ctx $g $again | Should -Match 'registered with its previous command; script: currently present → previous content$'
        $c = Act (@{ Type = 'AppxCleanup'; Names = @('Microsoft.BingNews') } + $script:TaskDef)
        $snap = RoundTrip ($c.Snapshot($ctx))
        $snap['Provisioned'] = @('Microsoft.BingNews')
        Get-Undo $ctx $c $snap | Should -Match '1 removed provisioned copies are not restored: Microsoft\.BingNews$'
    }
}

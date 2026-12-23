# Kalan sahte sağlayıcılar: görev, Appx, paket, sistem bilgisi, soru. Yazma çağrıları sayılır.

class FakeTaskProvider : ITaskProvider {
    # küçük harf görev yolu → durum (Enabled | Disabled)
    [hashtable] $Tasks = @{}
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakeTaskProvider() { }

    [void] Seed([string] $TaskPath, [string] $State) { $this.Tasks[$TaskPath.ToLowerInvariant()] = $State }

    # Görev yoksa boş metin.
    [string] GetTaskState([string] $TaskPath) {
        $k = $TaskPath.ToLowerInvariant()
        if (-not $this.Tasks.ContainsKey($k)) { return '' }
        return [string]$this.Tasks[$k]
    }

    [void] SetTaskEnabled([string] $TaskPath, [bool] $Enabled) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("SetTaskEnabled $TaskPath $Enabled")
        $state = 'Disabled'
        if ($Enabled) { $state = 'Enabled' }
        $this.Tasks[$TaskPath.ToLowerInvariant()] = $state
    }

    # küçük harf görev yolu → @{ Execute; Arguments; Description } (yalnız kayıtlı ya da komutu tohumlanmış görevler)
    [hashtable] $Commands = @{}

    [hashtable] GetTaskAction([string] $TaskPath) {
        $k = $TaskPath.ToLowerInvariant()
        if (-not $this.Tasks.ContainsKey($k)) { return $null }
        if (-not $this.Commands.ContainsKey($k)) { return @{ Execute = ''; Arguments = '' } }
        return @{ Execute = [string]$this.Commands[$k]['Execute']; Arguments = [string]$this.Commands[$k]['Arguments'] }
    }

    [void] RegisterStartupTask([string] $TaskPath, [string] $Execute, [string] $Arguments, [string] $Description) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("RegisterStartupTask $TaskPath")
        $k = $TaskPath.ToLowerInvariant()
        $this.Tasks[$k] = 'Enabled'
        $this.Commands[$k] = @{ Execute = $Execute; Arguments = $Arguments; Description = $Description }
    }

    # Süresiz görev: sahte sağlayıcıda RegisterStartupTask ile aynı kayıt + NoTimeLimit işareti.
    [void] RegisterWatcherTask([string] $TaskPath, [string] $Execute, [string] $Arguments, [string] $Description) {
        $this.RegisterStartupTask($TaskPath, $Execute, $Arguments, $Description)
        $this.Commands[$TaskPath.ToLowerInvariant()]['NoTimeLimit'] = $true
    }

    [void] UnregisterTask([string] $TaskPath) {
        $k = $TaskPath.ToLowerInvariant()
        if (-not $this.Tasks.ContainsKey($k)) { return }
        $this.WriteCount++
        [void]$this.WriteLog.Add("UnregisterTask $TaskPath")
        $this.Tasks.Remove($k)
        $this.Commands.Remove($k)
    }
}

class FakeAppxProvider : IAppxProvider {
    [System.Collections.ArrayList] $Installed = (New-Object System.Collections.ArrayList)
    [System.Collections.ArrayList] $Provisioned = (New-Object System.Collections.ArrayList)
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakeAppxProvider() { }

    [void] Seed([string[]] $InstalledNames, [string[]] $ProvisionedNames) {
        foreach ($n in $InstalledNames) { [void]$this.Installed.Add($n) }
        foreach ($n in $ProvisionedNames) { [void]$this.Provisioned.Add($n) }
    }

    [string[]] GetInstalled() { return [string[]]$this.Installed.ToArray() }

    [string[]] GetProvisioned() { return [string[]]$this.Provisioned.ToArray() }

    [void] RemoveInstalled([string] $Name) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("RemoveInstalled $Name")
        $this.Installed.Remove($Name)
    }

    [void] RemoveProvisioned([string] $Name) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("RemoveProvisioned $Name")
        $this.Provisioned.Remove($Name)
    }

    # Gerçek sağlayıcı gibi: yalnız provisioned kopyası duran paket geri kaydedilebilir.
    [void] RestoreInstalled([string] $Name) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("RestoreInstalled $Name")
        if (-not $this.Provisioned.Contains($Name)) { throw "Package has no copy on the machine: $Name" }
        if (-not $this.Installed.Contains($Name)) { [void]$this.Installed.Add($Name) }
    }
}

class FakePackageProvider : IPackageProvider {
    # 'kaynak:kimlik' (küçük harf) kümesi
    [hashtable] $Packages = @{}
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakePackageProvider() { }

    static [string] Key([string] $PackageId, [string] $Source) { return ('{0}:{1}' -f $Source, $PackageId).ToLowerInvariant() }

    [void] Seed([string] $PackageId, [string] $Source) { $this.Packages[[FakePackageProvider]::Key($PackageId, $Source)] = $true }

    # Doluysa her IsInstalled çağrısında çalışır: arka planda kendi kısayolunu / otomatik başlatmasını yeniden yazan
    # uygulamayı taklit eder (Apply sonrası doğrulama tutmaz, rapor nedeni yazar).
    [scriptblock] $OnIsInstalled = $null

    [bool] IsInstalled([string] $PackageId, [string] $Source) {
        if ($null -ne $this.OnIsInstalled) { [void](& $this.OnIsInstalled) }
        return $this.Packages.ContainsKey([FakePackageProvider]::Key($PackageId, $Source))
    }

    # 'kaynak:kimlik' → kurulumda / kaldırmada çağrılan betik bloğu (kurucunun kısayol / Run değeri bırakmasını,
    # kaldırıcının onları silmesini taklit eder).
    [hashtable] $OnInstall = @{}
    [hashtable] $OnUninstall = @{}

    [void] Install([string] $PackageId, [string] $Source) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("Install $Source $PackageId")
        $key = [FakePackageProvider]::Key($PackageId, $Source)
        $this.Packages[$key] = $true
        if ($this.OnInstall.ContainsKey($key)) { [void](& $this.OnInstall[$key]) }
    }

    [void] Uninstall([string] $PackageId, [string] $Source) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("Uninstall $Source $PackageId")
        $key = [FakePackageProvider]::Key($PackageId, $Source)
        $this.Packages.Remove($key)
        if ($this.OnUninstall.ContainsKey($key)) { [void](& $this.OnUninstall[$key]) }
    }

    [void] RunUninstaller([string] $PackageId, [string] $Source, [string] $FilePath, [string] $Arguments) {
        [void]$this.WriteLog.Add("RunUninstaller $Source $PackageId $FilePath $Arguments")
        $this.Uninstall($PackageId, $Source)
    }
}

# Gerçek WindowsPackageProvider mantığı (çıkış kodları, yeniden deneme) winget.exe yerine sıradaki çıkış kodlarıyla.
# InstallCodes sırayla tüketilir (bitince 0); 0 dönen kurulum paketi kurulu yapar. Bekleme yapılmaz, kaydedilir.
class FakeWingetProvider : WindowsPackageProvider {
    [System.Collections.ArrayList] $InstallCodes = (New-Object System.Collections.ArrayList)
    [System.Collections.ArrayList] $Calls = (New-Object System.Collections.ArrayList)
    [System.Collections.ArrayList] $Notices = (New-Object System.Collections.ArrayList)
    [System.Collections.ArrayList] $Pauses = (New-Object System.Collections.ArrayList)
    [hashtable] $Installed = @{}

    FakeWingetProvider() { }

    [int] InstallCallCount() { return @($this.Calls | Where-Object { $_ -like 'install *' }).Count }

    hidden [int] Invoke([string[]] $Arguments, [int] $TimeoutSeconds) {
        [void]$this.Calls.Add(($Arguments -join ' '))
        $verb = [string]$Arguments[0]
        $id = ([string]$Arguments[2]).ToLowerInvariant()
        $this.LastOutput = ''
        if ($verb -eq 'list') {
            if ($this.Installed.ContainsKey($id)) { return 0 }
            return [WindowsPackageProvider]::NoPackageFound
        }
        if ($verb -eq 'install') {
            $code = 0
            if ($this.InstallCodes.Count -gt 0) { $code = [int]$this.InstallCodes[0]; $this.InstallCodes.RemoveAt(0) }
            if ($code -eq 0) { $this.Installed[$id] = $true }
            if ($code -eq [WindowsPackageProvider]::Cancelled) { $this.LastOutput = 'Downloading' + [Environment]::NewLine + 'Cancelled' }
            return $code
        }
        $this.Installed.Remove($id)
        return 0
    }

    hidden [void] Notice([string] $Text) { [void]$this.Notices.Add($Text) }

    hidden [void] Pause([int] $Seconds) { [void]$this.Pauses.Add($Seconds) }
}

# Salt okunur; alanlar testte doğrudan ayarlanır.
class FakeSystemInfoProvider : ISystemInfoProvider {
    [bool] $Laptop = $false
    [bool] $Nvidia = $false
    [bool] $Amd = $false
    [bool] $Intel = $false
    [string] $Edition = 'Pro'
    [int] $Build = 26100
    [double] $RamGB = 32
    [int] $LogicalProcessors = 16
    [int] $Cores = 8

    FakeSystemInfoProvider() { }

    [bool] IsLaptop() { return $this.Laptop }
    [bool] HasNvidia() { return $this.Nvidia }
    [bool] HasAmdGpu() { return $this.Amd }
    [bool] HasIntelGpu() { return $this.Intel }
    [string] GetEdition() { return $this.Edition }
    [int] GetBuild() { return $this.Build }
    [double] GetRamGB() { return $this.RamGB }
    [int] GetLogicalProcessorCount() { return $this.LogicalProcessors }
    [int] GetCoreCount() { return $this.Cores }
}

# Sistem Geri Yükleme ve yeniden başlatma: yalnız durum + çağrı günlüğü.
class FakeSystemControlProvider : ISystemControlProvider {
    [bool] $RestoreEnabled = $true
    # Oluşturulan geri yükleme noktalarının açıklamaları.
    [System.Collections.ArrayList] $RestorePoints = (New-Object System.Collections.ArrayList)
    # RestartToFirmware çağrılarındaki gecikmeler.
    [System.Collections.ArrayList] $Restarts = (New-Object System.Collections.ArrayList)
    [int] $WriteCount = 0

    FakeSystemControlProvider() { }

    [bool] IsRestoreEnabled() { return $this.RestoreEnabled }

    [void] EnableRestore() {
        $this.WriteCount++
        $this.RestoreEnabled = $true
    }

    [void] CreateRestorePoint([string] $Description) {
        $this.WriteCount++
        if (-not $this.RestoreEnabled) { throw 'System Protection is off' }
        [void]$this.RestorePoints.Add($Description)
    }

    [void] RestartToFirmware([int] $DelaySeconds) {
        $this.WriteCount++
        [void]$this.Restarts.Add($DelaySeconds)
    }
}

# Bellek yöneticisi özellikleri; Windows 11 varsayılanı: hepsi açık.
class FakeMemoryAgentProvider : IMemoryAgentProvider {
    [hashtable] $Features = @{ MemoryCompression = $true; PageCombining = $true; ApplicationLaunchPrefetching = $true; ApplicationPreLaunch = $true; OperationAPI = $true }
    [int] $WriteCount = 0
    # Test: özellik → 'persist' (değeri yazıp hata atar, Windows'taki "not supported") | 'fail' (yazmadan hata atar).
    [hashtable] $Throw = @{}

    FakeMemoryAgentProvider() { }

    [hashtable] GetState() {
        $h = @{}
        foreach ($k in $this.Features.Keys) { $h[$k] = [bool]$this.Features[$k] }
        return $h
    }

    [void] SetFeature([string] $Feature, [bool] $Enabled) {
        $this.WriteCount++
        if (-not $this.Features.ContainsKey($Feature)) { throw "Unknown MMAgent feature: $Feature" }
        $mode = [string]$this.Throw[$Feature]
        if ($mode -eq 'fail') { throw 'The request is not supported.' }
        $this.Features[$Feature] = $Enabled
        if ($mode -eq 'persist') { throw 'The request is not supported.' }
    }

    # Sıralı döküm: 'özellik=bool'.
    [string[]] Dump() {
        return [string[]]@($this.Features.Keys | Sort-Object | ForEach-Object { '{0}={1}' -f $_, $this.Features[$_] })
    }
}

# Windows Update taklidi: Pending başlıkları; InstallPending hepsini Installed'a taşır, RebootAfterInstall ise yeniden
# başlatma bekler duruma geçer. FailTitles'taki başlıklar kurulamaz (bekleyen kalır).
class FakeUpdateProvider : IUpdateProvider {
    [System.Collections.Generic.List[string]] $Pending = (New-Object 'System.Collections.Generic.List[string]')
    [System.Collections.Generic.List[string]] $Installed = (New-Object 'System.Collections.Generic.List[string]')
    [string[]] $FailTitles = @()
    [bool] $RebootAfterInstall = $false
    [bool] $RebootPending = $false
    [int] $WriteCount = 0

    FakeUpdateProvider() { }

    [void] Seed([string[]] $Titles) { foreach ($t in $Titles) { $this.Pending.Add($t) } }

    [string[]] GetPending() { return $this.Pending.ToArray() }

    [hashtable] InstallPending() {
        $this.WriteCount++
        $ok = 0
        $failed = 0
        foreach ($t in $this.Pending.ToArray()) {
            if ($this.FailTitles -contains $t) { $failed++; continue }
            [void]$this.Pending.Remove($t)
            $this.Installed.Add($t)
            $ok++
        }
        if ($ok -gt 0 -and $this.RebootAfterInstall) { $this.RebootPending = $true }
        return @{ Installed = $ok; Failed = $failed; RebootRequired = $this.RebootPending }
    }

    [bool] IsRebootPending() { return $this.RebootPending }
}

# Önceden verilmiş yanıt listesiyle çalışır. Liste biterse güvenli varsayılan: reddet.
# Confirm: 'Y' / 'Yes' → evet. ConfirmExact: yanıt Expected ile birebir (büyük/küçük harf duyarlı) eşit olmalı.
class FakePromptProvider : IPromptProvider {
    [System.Collections.Queue] $Answers = (New-Object System.Collections.Queue)
    # Sorulan her soru: @{ Kind; Message; Answer }
    [System.Collections.ArrayList] $Asked = (New-Object System.Collections.ArrayList)

    FakePromptProvider() { }

    [void] Enqueue([string[]] $Replies) {
        foreach ($r in $Replies) { $this.Answers.Enqueue($r) }
    }

    hidden [string] Next() {
        if ($this.Answers.Count -eq 0) { return '' }
        return [string]$this.Answers.Dequeue()
    }

    [bool] Confirm([string] $Message, [string] $Question) {
        $answer = $this.Next()
        [void]$this.Asked.Add(@{ Kind = 'Confirm'; Message = $Message; Question = $Question; Answer = $answer })
        return (@('y', 'yes') -contains $answer.Trim().ToLowerInvariant())
    }

    [bool] ConfirmExact([string] $Message, [string] $Expected) {
        $answer = $this.Next()
        [void]$this.Asked.Add(@{ Kind = 'ConfirmExact'; Message = $Message; Answer = $answer })
        return ($answer.Trim() -ceq $Expected)
    }

    [string] ReadLine([string] $Message) {
        $answer = $this.Next()
        [void]$this.Asked.Add(@{ Kind = 'ReadLine'; Message = $Message; Answer = $answer })
        return $answer
    }

    # --- Tuş ekranı. Varsayılan etkileşimsiz (CI gibi); EnqueueKeys etkileşimli yapar.
    [bool] $Interactive = $false
    [System.Collections.Queue] $Keys = (New-Object System.Collections.Queue)
    # Okunan her tuş (kuyruk bitince '').
    [System.Collections.ArrayList] $KeysRead = (New-Object System.Collections.ArrayList)
    # Şu an ekranda duran satırlar (WriteLine ekler, ClearLines sondan siler): @{ Text; Color }
    [System.Collections.ArrayList] $Screen = (New-Object System.Collections.ArrayList)
    # Her ekran işlemi: @{ Op = 'Write'; Text; Color } | @{ Op = 'Clear'; Count } | @{ Op = 'Cursor'; Visible }
    [System.Collections.ArrayList] $ScreenLog = (New-Object System.Collections.ArrayList)
    # Her kare: tuş okunmadan hemen önce ekranda duranların metni.
    [System.Collections.ArrayList] $Frames = (New-Object System.Collections.ArrayList)
    [bool] $CursorVisible = $true
    [int] $WindowHeight = 25
    [int] $WindowWidth = 80

    [void] EnqueueKeys([string[]] $Names) {
        $this.Interactive = $true
        foreach ($n in $Names) { $this.Keys.Enqueue($n) }
    }

    [bool] IsInteractive() { return $this.Interactive }

    [string] ReadKey() {
        $texts = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in $this.Screen) { $texts.Add([string]$l['Text']) }
        [void]$this.Frames.Add($texts.ToArray())
        $k = ''
        if ($this.Keys.Count -gt 0) { $k = [string]$this.Keys.Dequeue() }
        [void]$this.KeysRead.Add($k)
        return $k
    }

    [void] WriteLine([string] $Text, [string] $Color) {
        [void]$this.Screen.Add(@{ Text = $Text; Color = $Color })
        [void]$this.ScreenLog.Add(@{ Op = 'Write'; Text = $Text; Color = $Color })
    }

    [void] ClearLines([int] $Count) {
        [void]$this.ScreenLog.Add(@{ Op = 'Clear'; Count = $Count })
        $n = [Math]::Min([Math]::Max(0, $Count), $this.Screen.Count)
        if ($n -gt 0) { $this.Screen.RemoveRange($this.Screen.Count - $n, $n) }
    }

    [void] SetCursorVisible([bool] $Visible) {
        $this.CursorVisible = $Visible
        [void]$this.ScreenLog.Add(@{ Op = 'Cursor'; Visible = $Visible })
    }

    [int] GetWindowHeight() { return $this.WindowHeight }
    [int] GetWindowWidth() { return $this.WindowWidth }

    # Ekrandaki satırların metni (test kolaylığı).
    [string[]] ScreenText() {
        $texts = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in $this.Screen) { $texts.Add([string]$l['Text']) }
        return $texts.ToArray()
    }
}

# Açılan URI'leri kaydeder.
class FakeShellProvider : IShellProvider {
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $Opened = (New-Object System.Collections.ArrayList)
    # Doluysa OpenUri çağrıldığında çalışır (kullanıcının Ayarlar'da yaptığını taklit eder).
    [scriptblock] $OnOpen = $null

    FakeShellProvider() { }

    [void] OpenUri([string] $Uri) {
        $this.WriteCount++
        [void]$this.Opened.Add($Uri)
        if ($null -ne $this.OnOpen) { [void](& $this.OnOpen $Uri) }
    }
}

# Edge / WebView2: sürüm metinleri; kaldırma ve kurma yalnız sürümü değiştirir.
class FakeEdgeProvider : IEdgeProvider {
    [string] $EdgeVersion = ''
    [string] $WebView2Version = ''
    # $true: UninstallEdge hiçbir şey yapmaz (kaldırıcının başarısız olmasını taklit eder).
    [bool] $UninstallFails = $false
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakeEdgeProvider() { }

    [string] GetEdgeVersion() { return $this.EdgeVersion }
    [string] GetWebView2Version() { return $this.WebView2Version }

    [void] UninstallEdge() {
        $this.WriteCount++
        [void]$this.WriteLog.Add('UninstallEdge')
        if (-not $this.UninstallFails) { $this.EdgeVersion = '' }
    }

    [void] InstallEdge() {
        $this.WriteCount++
        [void]$this.WriteLog.Add('InstallEdge')
        $this.EdgeVersion = '999.0.0.0'
    }
}

# Kabuk yenilemelerini kaydeder. OnRefresh doluysa Refresh çağrısında çalışır (ör. Gezgin'in yeniden başlarken
# sabitleme düzenini uygulamasını taklit eder): & $OnRefresh <Kind>.
class FakeDesktopProvider : IDesktopProvider {
    [bool] $ShellRunning = $true
    [int] $WriteCount = 0
    [int] $WaitCount = 0
    [System.Collections.ArrayList] $Refreshed = (New-Object System.Collections.ArrayList)
    [scriptblock] $OnRefresh = $null

    FakeDesktopProvider() { }

    [bool] IsShellRunning() { return $this.ShellRunning }

    [void] Refresh([string] $Kind) {
        $this.WriteCount++
        [void]$this.Refreshed.Add($Kind)
        if ($null -ne $this.OnRefresh) { [void](& $this.OnRefresh $Kind) }
    }

    [void] Wait([int] $Milliseconds) { $this.WaitCount++ }
}

# Paket ayarları: paket → (küçük harf ad → @{ Name; Type; Data }).
class FakeAppSettingsProvider : IAppSettingsProvider {
    [hashtable] $Packages = @{}
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakeAppSettingsProvider() { }

    [void] SeedPackage([string] $Package) {
        if (-not $this.Packages.ContainsKey($Package.ToLowerInvariant())) { $this.Packages[$Package.ToLowerInvariant()] = @{} }
    }

    [void] Seed([string] $Package, [string] $Name, [int] $Type, [byte[]] $Data) {
        $this.SeedPackage($Package)
        $this.Packages[$Package.ToLowerInvariant()][$Name.ToLowerInvariant()] = @{ Name = $Name; Type = $Type; Data = $Data }
    }

    [bool] HasSettings([string] $Package) { return $this.Packages.ContainsKey($Package.ToLowerInvariant()) }

    [hashtable] GetValue([string] $Package, [string] $Name) {
        if (-not $this.HasSettings($Package)) { return $null }
        $v = $this.Packages[$Package.ToLowerInvariant()][$Name.ToLowerInvariant()]
        if ($null -eq $v) { return $null }
        return @{ Type = [int]$v['Type']; Data = [byte[]]$v['Data'] }
    }

    [void] SetValue([string] $Package, [string] $Name, [int] $Type, [byte[]] $Data) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("SetValue $Package $Name")
        if (-not $this.HasSettings($Package)) { throw "Package settings file not found: $Package" }
        $this.Packages[$Package.ToLowerInvariant()][$Name.ToLowerInvariant()] = @{ Name = $Name; Type = $Type; Data = $Data }
    }

    [void] DeleteValue([string] $Package, [string] $Name) {
        $this.WriteCount++
        [void]$this.WriteLog.Add("DeleteValue $Package $Name")
        if ($this.HasSettings($Package)) { $this.Packages[$Package.ToLowerInvariant()].Remove($Name.ToLowerInvariant()) }
    }

    # LocalState klasörü olan (kurulu) paketler ve açık uygulamalar (küçük harf paket adı → $true).
    [hashtable] $LocalStates = @{}
    [hashtable] $Running = @{}

    [void] SeedLocalState([string] $Package) { $this.LocalStates[$Package.ToLowerInvariant()] = $true }

    [bool] HasLocalState([string] $Package) { return $this.LocalStates.ContainsKey($Package.ToLowerInvariant()) }

    [bool] StopApp([string] $Package) {
        [void]$this.WriteLog.Add("StopApp $Package")
        $was = $this.Running.ContainsKey($Package.ToLowerInvariant())
        $this.Running.Remove($Package.ToLowerInvariant())
        return $was
    }

    [void] StartApp([string] $Package) {
        [void]$this.WriteLog.Add("StartApp $Package")
        $this.Running[$Package.ToLowerInvariant()] = $true
    }
}

# NVIDIA DRS genel profili: Settings[kimlik] = @{ Value; Predefined }. Preset[kimlik] = NVIDIA'nın önceden tanımlı değeri
# (DeleteSetting ona döner; yoksa ayar profilden silinir). Unavailable doluysa (DLL yok / eski sürücü taklidi) okuma ve
# yazma hata atar. Stuck: yazılan değeri tutmayan kimlikler (sürücü sessizce reddetti: geri okuma tutmaz testi).
# Unknown: bu "sürücünün" tanımadığı kimlikler (SetSetting -160 = NVAPI_SETTING_NOT_FOUND döner, okuma "kayıtlı değil").
# Fail[kimlik] = NvAPI durum kodu: SetSetting gerçek sağlayıcının iletisiyle hata atar (başka NvAPI hatası taklidi).
# FailRead[kimlik] = NvAPI durum kodu: GetSetting aynı biçimde hata atar (okuma hatası taklidi).
class FakeNvidiaSettingsProvider : INvidiaSettingsProvider {
    [string] $Unavailable = ''
    [hashtable] $Settings = @{}
    [hashtable] $Preset = @{}
    [long[]] $Stuck = @()
    [long[]] $Unknown = @()
    [hashtable] $Fail = @{}
    [hashtable] $FailRead = @{}
    # GetWriteEntry: NvidiaDrs.cs EntryText metni (varsayılan yeni giriş noktası; belgeli yol için 0x577DD202 metni).
    [string] $WriteEntry = 'NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)'
    [int] $WriteCount = 0
    [System.Collections.ArrayList] $WriteLog = (New-Object System.Collections.ArrayList)

    FakeNvidiaSettingsProvider() { }

    # Başlangıç durumu (yazma sayılmaz). Predefined: NVIDIA'nın ön ayarı (silinince bu değere dönülür).
    [void] Seed([long] $Id, [long] $Value, [bool] $Predefined) {
        $this.Settings[$Id] = @{ Value = $Value; Predefined = $Predefined }
        if ($Predefined) { $this.Preset[$Id] = $Value }
    }

    hidden [void] Require() {
        if ($this.Unavailable) { throw ('NVIDIA settings unavailable: ' + $this.Unavailable) }
    }

    [string] GetUnavailableReason() { return $this.Unavailable }

    [hashtable] GetSetting([long] $Id, [string] $Name) {
        $this.Require()
        if ($this.FailRead.ContainsKey($Id)) {
            $label = '0x{0:X8}' -f $Id
            if ($Name) { $label += (' ({0})' -f $Name) }
            throw ('NvAPI_DRS_GetSetting {0} failed: NvAPI status {1}' -f $label, $this.FailRead[$Id])
        }
        if (-not $this.Settings.ContainsKey($Id)) { return @{ Present = $false; UserSet = $false; Value = $null } }
        $s = $this.Settings[$Id]
        return @{ Present = $true; UserSet = (-not [bool]$s['Predefined']); Value = [long]$s['Value'] }
    }

    [int] SetSetting([long] $Id, [long] $Value, [string] $Name) {
        $this.WriteCount++
        $entry = 'Set 0x{0:X8} = {1}' -f $Id, $Value
        if ($this.Unknown -contains $Id) { $entry += ' (setting not found)' }
        [void]$this.WriteLog.Add($entry)
        $this.Require()
        if ($this.Unknown -contains $Id) { return -160 }
        if ($this.Fail.ContainsKey($Id)) {
            # NvidiaDrs.cs Failure() ile aynı biçim (NvAPI açık değilken Describe: 'NvAPI status <kod>').
            $label = '0x{0:X8}' -f $Id
            if ($Name) { $label += (' ({0})' -f $Name) }
            throw ('NvAPI_DRS_SetSetting {0} failed: NvAPI status {1}' -f $label, $this.Fail[$Id])
        }
        if ($this.Stuck -contains $Id) { return 0 }
        $this.Settings[$Id] = @{ Value = $Value; Predefined = $false }
        return 0
    }

    # Gerçek sağlayıcı gibi: kullanılamıyorsa boş, değilse WriteEntry (belgeli yol taklidi için testte değiştirilir).
    [string] GetWriteEntry() {
        if ($this.Unavailable) { return '' }
        return $this.WriteEntry
    }

    [void] DeleteSetting([long] $Id, [string] $Name) {
        $this.WriteCount++
        [void]$this.WriteLog.Add(('Delete 0x{0:X8}' -f $Id))
        $this.Require()
        if ($this.Preset.ContainsKey($Id)) { $this.Settings[$Id] = @{ Value = [long]$this.Preset[$Id]; Predefined = $true } }
        else { $this.Settings.Remove($Id) }
    }

    # Sıralı döküm: 'nvidia 0x<kimlik>=<değer> (preset|user)'.
    [string[]] Dump() {
        $out = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in @($this.Settings.Keys | Sort-Object)) {
            $s = $this.Settings[$k]
            $kind = 'user'
            if ([bool]$s['Predefined']) { $kind = 'preset' }
            $out.Add(('nvidia 0x{0:X8}={1} ({2})' -f $k, $s['Value'], $kind))
        }
        return $out.ToArray()
    }
}

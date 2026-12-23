# Gerçek sistem bilgisi (CIM + kayıt defteri; salt okunur, sonuçlar önbellekte) ve konsol sorusu (Read-Host).

class WindowsSystemInfoProvider : ISystemInfoProvider {
    hidden [object[]] $Gpus = $null
    hidden [string] $EditionCache = ''

    WindowsSystemInfoProvider() { }

    # Dizüstü / taşınabilir kasa türleri (SMBIOS): Portable, Laptop, Notebook, Hand Held, Docking Station, Sub Notebook,
    # Expansion Chassis değil; Convertible, Detachable, Tablet dahil.
    static [int[]] LaptopChassis() { return [int[]]@(8, 9, 10, 11, 12, 14, 30, 31, 32) }

    # Masaüstü kasa türleri (SMBIOS): Desktop, Low Profile, Pizza Box, Mini Tower, Tower, Main Server, All in One, Space-saving, Mini PC, Stick PC.
    static [int[]] DesktopChassis() { return [int[]]@(3, 4, 5, 6, 7, 13, 15, 16, 35, 36) }

    # Saf karar: kasa türü öncelikli (dizüstü türü → $true; masaüstü türü → $false, UPS pili sayılmaz);
    # kasa bilinmiyorsa pil var mı diye bakılır.
    static [bool] DecideLaptop([int[]] $Chassis, [bool] $HasBattery) {
        $chassisList = @($Chassis)
        foreach ($c in $chassisList) { if ([WindowsSystemInfoProvider]::LaptopChassis() -contains [int]$c) { return $true } }
        foreach ($c in $chassisList) { if ([WindowsSystemInfoProvider]::DesktopChassis() -contains [int]$c) { return $false } }
        return $HasBattery
    }

    [bool] IsLaptop() {
        $chassis = New-Object 'System.Collections.Generic.List[int]'
        foreach ($enc in @(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue)) {
            foreach ($c in @($enc.ChassisTypes)) { $chassis.Add([int]$c) }
        }
        $hasBattery = (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0)
        return [WindowsSystemInfoProvider]::DecideLaptop($chassis.ToArray(), $hasBattery)
    }

    hidden [bool] HasGpu([string] $Pattern) {
        if ($null -eq $this.Gpus) { $this.Gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue) }
        foreach ($g in $this.Gpus) {
            if (('{0} {1}' -f $g.Name, $g.AdapterCompatibility) -match $Pattern) { return $true }
        }
        return $false
    }

    [bool] HasNvidia() { return $this.HasGpu('NVIDIA') }
    [bool] HasAmdGpu() { return $this.HasGpu('AMD|Advanced Micro Devices|Radeon') }
    [bool] HasIntelGpu() { return $this.HasGpu('Intel') }

    hidden [object] CurrentVersion([string] $Name) {
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $k = $base.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion')
            try { return $k.GetValue($Name) }
            finally { $k.Dispose() }
        }
        finally { $base.Dispose() }
    }

    # EditionID → sade ad: Core | Pro | Enterprise | Education | Server; tanınmayan olduğu gibi.
    [string] GetEdition() {
        if ($this.EditionCache) { return $this.EditionCache }
        $raw = [string]$this.CurrentVersion('EditionID')
        $name = $raw
        if ($raw -match '^Core') { $name = 'Core' }
        elseif ($raw -match '^Professional') { $name = 'Pro' }
        elseif ($raw -match '^Enterprise') { $name = 'Enterprise' }
        elseif ($raw -match '^Education') { $name = 'Education' }
        elseif ($raw -match '^Server') { $name = 'Server' }
        $this.EditionCache = $name
        return $name
    }

    [int] GetBuild() { return [int]$this.CurrentVersion('CurrentBuildNumber') }

    [double] GetRamGB() {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        return [math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 1)
    }

    [int] GetLogicalProcessorCount() {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        return [int]$cs.NumberOfLogicalProcessors
    }

    [int] GetCoreCount() {
        $total = 0
        foreach ($cpu in @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)) { $total += [int]$cpu.NumberOfCores }
        return $total
    }
}

# Sistem Geri Yükleme (Enable-ComputerRestore / Checkpoint-Computer, yalnız Windows PowerShell 5.1'de var) ve
# shutdown.exe. Windows varsayılanı 24 saatte bir nokta (SystemRestorePointCreationFrequency, dakika): oluştururken
# geçici olarak 0 yapılır, sonra eski hâline döner.
class WindowsSystemControlProvider : ISystemControlProvider {
    static [string] $RestoreKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'

    WindowsSystemControlProvider() { }

    static [string] SystemDrive() { return ($env:SystemDrive.TrimEnd('\') + '\') }

    [bool] IsRestoreEnabled() {
        # Sistem sürücüsünün birim kimliği SPP\Clients altındaki değerde geçiyorsa koruma açıktır.
        $clients = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SPP\Clients'
        $item = Get-ItemProperty -LiteralPath $clients -ErrorAction SilentlyContinue
        if ($null -eq $item) { return $false }
        $volume = Get-CimInstance -ClassName Win32_Volume -Filter ("DriveLetter='{0}'" -f $env:SystemDrive) -ErrorAction SilentlyContinue
        if ($null -eq $volume) { return $false }
        $id = [string]$volume.DeviceID
        foreach ($p in @($item.PSObject.Properties)) {
            if ($p.Name -like 'PS*') { continue }
            foreach ($v in @($p.Value)) { if ([string]$v -like ('*' + $id + '*')) { return $true } }
        }
        return $false
    }

    [void] EnableRestore() { Enable-ComputerRestore -Drive ([WindowsSystemControlProvider]::SystemDrive()) -ErrorAction Stop }

    [void] CreateRestorePoint([string] $Description) {
        $key = [WindowsSystemControlProvider]::RestoreKey
        $old = $null
        $item = Get-ItemProperty -LiteralPath $key -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue
        if ($null -ne $item) { $old = $item.SystemRestorePointCreationFrequency }
        Set-ItemProperty -LiteralPath $key -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -Force
        try { Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop }
        finally {
            if ($null -eq $old) { Remove-ItemProperty -LiteralPath $key -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue }
            else { Set-ItemProperty -LiteralPath $key -Name 'SystemRestorePointCreationFrequency' -Value $old -Type DWord -Force }
        }
    }

    [void] RestartToFirmware([int] $DelaySeconds) {
        $exe = Join-Path $env:SystemRoot 'System32\shutdown.exe'
        $out = & $exe '/r' '/fw' '/t' ([string]$DelaySeconds) 2>&1
        if ($global:LASTEXITCODE -ne 0) { throw ('shutdown /r /fw failed ({0}): {1}' -f $global:LASTEXITCODE, ((@($out) -join ' ').Trim())) }
    }
}

# Bellek yöneticisi (MMAgent modülü; SysMain servisi çalışıyor olmalı).
class WindowsMemoryAgentProvider : IMemoryAgentProvider {
    WindowsMemoryAgentProvider() { }

    [hashtable] GetState() {
        $agent = Get-MMAgent -ErrorAction Stop
        $h = @{}
        foreach ($p in $agent.PSObject.Properties) { if ($p.Value -is [bool]) { $h[$p.Name] = [bool]$p.Value } }
        return $h
    }

    [void] SetFeature([string] $Feature, [bool] $Enabled) {
        $splat = @{ ErrorAction = 'Stop' }
        $splat[$Feature] = $true
        if ($Enabled) { Enable-MMAgent @splat }
        else { Disable-MMAgent @splat }
    }
}

# Oturum kullanıcısı: süreç hesabı WindowsIdentity'den; masaüstü sahibi bu sürecin oturumundaki explorer.exe'nin
# sahibi (CIM Win32_Process GetOwner / GetOwnerSid). UAC yükseltmesi aynı oturumda kalır; RDP oturumu da kendi
# kabuğuyla eşleşir. Kabuk yoksa (ör. oturum açılırken RunOnce) sahip bulunamaz: $null.
class WindowsSessionUserProvider : ISessionUserProvider {
    WindowsSessionUserProvider() { }

    [hashtable] GetProcessUser() {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $sidText = ''
            if ($null -ne $id.User) { $sidText = [string]$id.User.Value }
            return @{ Name = [string]$id.Name; Sid = $sidText }
        }
        finally { $id.Dispose() }
    }

    [hashtable] GetSessionOwner() {
        $sessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $filter = "Name='explorer.exe' AND SessionId={0}" -f $sessionId
        foreach ($p in @(Get-CimInstance -ClassName Win32_Process -Filter $filter -ErrorAction SilentlyContinue)) {
            $owner = Invoke-CimMethod -InputObject $p -MethodName GetOwner -ErrorAction SilentlyContinue
            if ($null -eq $owner -or [int]$owner.ReturnValue -ne 0 -or -not [string]$owner.User) { continue }
            $name = [string]$owner.User
            if ([string]$owner.Domain) { $name = '{0}\{1}' -f $owner.Domain, $owner.User }
            $sidText = ''
            $sidResult = Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid -ErrorAction SilentlyContinue
            if ($null -ne $sidResult -and [int]$sidResult.ReturnValue -eq 0) { $sidText = [string]$sidResult.Sid }
            return @{ Name = $name; Sid = $sidText }
        }
        return $null
    }
}

class WindowsPromptProvider : IPromptProvider {
    WindowsPromptProvider() { }

    [bool] Confirm([string] $Message, [string] $Question) {
        Write-Host ''
        Write-Host ('⚠ ' + $Message) -ForegroundColor Yellow
        $answer = [string](Read-Host $Question)
        return (@('y', 'yes') -contains $answer.Trim().ToLowerInvariant())
    }

    [bool] ConfirmExact([string] $Message, [string] $Expected) {
        Write-Host ''
        Write-Host ('‼ ' + $Message) -ForegroundColor Red
        $answer = [string](Read-Host ("Type '{0}' to confirm (any other answer = no)" -f $Expected))
        return ($answer.Trim() -ceq $Expected)
    }

    [string] ReadLine([string] $Message) {
        return [string](Read-Host $Message)
    }

    # Gerçek konsol ve yönlendirilmemiş girdi gerekir (ISE / boru / CI / RunOnce devamında ReadKey çalışmaz).
    [bool] IsInteractive() {
        try {
            if (-not [Environment]::UserInteractive) { return $false }
            if ([Console]::IsInputRedirected) { return $false }
            if ([string](Get-Host).Name -like '*ISE*') { return $false }
            return $true
        }
        catch { return $false }
    }

    [string] ReadKey() {
        try { $k = [Console]::ReadKey($true) }
        catch { return '' }
        $map = @{
            UpArrow = 'Up'; DownArrow = 'Down'; PageUp = 'PageUp'; PageDown = 'PageDown'; Home = 'Home'; End = 'End'
            Enter = 'Enter'; Escape = 'Escape'; Spacebar = 'Space'; Tab = 'Tab'; Backspace = 'Backspace'
        }
        $name = [string]$k.Key
        if ($map.ContainsKey($name)) { return [string]$map[$name] }
        if ([int]$k.KeyChar -ge 32) { return ([string]$k.KeyChar).ToLowerInvariant() }
        return 'Unknown'
    }

    [void] WriteLine([string] $Text, [string] $Color) {
        if ($Color) { Write-Host $Text -ForegroundColor $Color }
        else { Write-Host $Text }
    }

    [void] ClearLines([int] $Count) {
        if ($Count -le 0) { return }
        try {
            $top = [Console]::CursorTop - $Count
            if ($top -lt 0) { $top = 0 }
            $blank = ' ' * [Math]::Max(1, [Console]::BufferWidth - 1)
            [Console]::SetCursorPosition(0, $top)
            for ($i = 0; $i -lt $Count; $i++) { [Console]::WriteLine($blank) }
            [Console]::SetCursorPosition(0, $top)
        }
        catch { Write-Verbose ('ClearLines: ' + $_.Exception.Message) }
    }

    [void] SetCursorVisible([bool] $Visible) {
        try { [Console]::CursorVisible = $Visible }
        catch { Write-Verbose ('SetCursorVisible: ' + $_.Exception.Message) }
    }

    [int] GetWindowHeight() {
        try { $h = [Console]::WindowHeight; if ($h -gt 0) { return $h } }
        catch { Write-Verbose ('GetWindowHeight: ' + $_.Exception.Message) }
        return 25
    }

    [int] GetWindowWidth() {
        try { $w = [Console]::WindowWidth; if ($w -gt 0) { return $w } }
        catch { Write-Verbose ('GetWindowWidth: ' + $_.Exception.Message) }
        return 80
    }
}

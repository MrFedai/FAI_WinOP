# Betik çalıştırıcı ve native sağlayıcılar (ses: AudioEndpoint.cs bellekte; NVIDIA: NvidiaDrs.cs bellekte;
# zamanlayıcı: TimerResolution.cs → servis .exe).
# Native tipler bundle ayrıştırılırken yoktur: sınıf gövdesinde [FaiWinOP.Native.X] yazılamaz, ('...' -as [type]) kullanılır.

# 5.1 tuzağı: sınıf yönteminde 'return (& $betik)' betik çıktı vermezse 'Index was out of range' fırlatır;
# çıktı önce @() ile toplanır.
class WindowsScriptHost : IScriptHost {
    WindowsScriptHost() { }

    static [object] Invoke([string] $Code, [object] $Argument) {
        $out = @(& ([scriptblock]::Create($Code)) $Argument)
        if ($out.Count -eq 0) { return $null }
        if ($out.Count -eq 1) { return $out[0] }
        return $out
    }

    [object] Query([string] $Code, [object] $Argument) { return [WindowsScriptHost]::Invoke($Code, $Argument) }

    [object] Run([string] $Code, [object] $Argument) { return [WindowsScriptHost]::Invoke($Code, $Argument) }
}

class WindowsAudioProvider : IAudioProvider {
    WindowsAudioProvider() { }

    static [type] Native() {
        $t = 'FaiWinOP.Native.AudioEndpoint' -as [type]
        if ($null -eq $t) {
            Add-Type -TypeDefinition (Get-FaiNativeSource -Name 'AudioEndpoint') -Language CSharp -ErrorAction Stop
            $t = 'FaiWinOP.Native.AudioEndpoint' -as [type]
        }
        return $t
    }

    [bool] HasDevice() {
        $t = [WindowsAudioProvider]::Native()
        return [bool]$t::HasDevice()
    }

    [int] GetVolume() {
        $t = [WindowsAudioProvider]::Native()
        return [int]$t::GetVolume()
    }

    [void] SetVolume([int] $Level) {
        $t = [WindowsAudioProvider]::Native()
        $t::SetVolume($Level)
    }

    [bool] GetMute() {
        $t = [WindowsAudioProvider]::Native()
        return [bool]$t::GetMute()
    }

    [void] SetMute([bool] $Mute) {
        $t = [WindowsAudioProvider]::Native()
        $t::SetMute($Mute)
    }
}

# NVIDIA DRS genel profili (src/Native/NvidiaDrs.cs bellekte). DLL yalnız System32'deki tam yolundan ve Authenticode
# imzası geçerliyse yüklenir (arama sırası ele geçirilemez; 32 bit süreçte nvapi.dll). Denetim sonucu nesnede saklanır.
class WindowsNvidiaSettingsProvider : INvidiaSettingsProvider {
    hidden [bool] $Probed = $false
    hidden [string] $Reason = ''

    WindowsNvidiaSettingsProvider() { }

    static [string] DllPath() {
        $name = 'nvapi64.dll'
        if ([IntPtr]::Size -ne 8) { $name = 'nvapi.dll' }
        return [System.IO.Path]::Combine([Environment]::SystemDirectory, $name)
    }

    static [type] Native() {
        $t = 'FaiWinOP.Native.NvidiaDrs' -as [type]
        if ($null -eq $t) {
            Add-Type -TypeDefinition (Get-FaiNativeSource -Name 'NvidiaDrs') -Language CSharp -ErrorAction Stop
            $t = 'FaiWinOP.Native.NvidiaDrs' -as [type]
        }
        return $t
    }

    [string] GetUnavailableReason() {
        if ($this.Probed) { return $this.Reason }
        $why = ''
        try {
            $path = [WindowsNvidiaSettingsProvider]::DllPath()
            $leaf = Split-Path -Leaf $path
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $why = ('{0} not found: no NVIDIA driver installed' -f $leaf) }
            else {
                $sig = Get-AuthenticodeSignature -LiteralPath $path
                if ([string]$sig.Status -ne 'Valid') { $why = ('{0} signature is not valid ({1}); not loaded' -f $leaf, $sig.Status) }
                else {
                    $t = [WindowsNvidiaSettingsProvider]::Native()
                    $why = [string]$t::Open($path)
                }
            }
        }
        catch { $why = 'NvAPI could not be started: ' + $_.Exception.Message }
        $this.Probed = $true
        $this.Reason = $why
        return $why
    }

    hidden [type] Ready() {
        $why = $this.GetUnavailableReason()
        if ($why) { throw ('NVIDIA settings unavailable: ' + $why) }
        return [WindowsNvidiaSettingsProvider]::Native()
    }

    # .NET çağrı hatası 'Exception calling "Set" with "3" argument(s): ...' sarmalıyla gelir: iç istisna (iletisinde NvAPI
    # işlevi, ayar kimliği + adı, durum) olduğu gibi fırlatılır.
    hidden static [void] Rethrow([System.Management.Automation.ErrorRecord] $Err) {
        $e = $Err.Exception
        if ($e -is [System.Management.Automation.MethodInvocationException] -and $null -ne $e.InnerException) { throw $e.InnerException }
        throw $e
    }

    [hashtable] GetSetting([long] $Id, [string] $Name) {
        $t = $this.Ready()
        $v = $null
        try { $v = $t::Get([uint32]$Id, $Name) }
        catch { [WindowsNvidiaSettingsProvider]::Rethrow($_) }
        $value = $null
        if ($v.Present) { $value = [long]$v.Value }
        return @{ Present = [bool]$v.Present; UserSet = ([bool]$v.Present -and -not [bool]$v.Predefined); Value = $value }
    }

    [int] SetSetting([long] $Id, [long] $Value, [string] $Name) {
        $t = $this.Ready()
        $st = 0
        try { $st = [int]$t::Set([uint32]$Id, [uint32]$Value, $Name) }
        catch { [WindowsNvidiaSettingsProvider]::Rethrow($_) }
        return $st
    }

    # NvidiaDrs.Open'ın seçtiği giriş noktası: önce belgesiz 0x8A2CF5F5 (5 bağımsız değişken), yoksa belgeli 0x577DD202.
    [string] GetWriteEntry() {
        if ($this.GetUnavailableReason()) { return '' }
        $entry = ''
        try {
            $t = [WindowsNvidiaSettingsProvider]::Native()
            $entry = [string]$t::SetSettingEntry
        }
        catch { $entry = '' }
        return $entry
    }

    [void] DeleteSetting([long] $Id, [string] $Name) {
        $t = $this.Ready()
        try { $t::Delete([uint32]$Id, $Name) }
        catch { [WindowsNvidiaSettingsProvider]::Rethrow($_) }
    }
}

# Servis: FAI_TimerResolution · ikili: %ProgramFiles%\FAI_WinOP\FAI_TimerResolution.exe · ImagePath: "<exe>" <çözünürlük>.
# Derleme ayrı bir powershell.exe (5.1) sürecinde: aynı oturumda aynı tipi ikinci kez derlemek çakışır.
class WindowsTimerResolutionProvider : ITimerResolutionProvider {
    [string] $ServiceName = 'FAI_TimerResolution'
    [string] $InstallDir

    WindowsTimerResolutionProvider() { $this.InstallDir = Join-Path $env:ProgramFiles 'FAI_WinOP' }

    [string] ExePath() { return (Join-Path $this.InstallDir 'FAI_TimerResolution.exe') }

    [bool] IsInstalled() { return ($null -ne (Get-Service -Name $this.ServiceName -ErrorAction SilentlyContinue)) }

    [int] GetResolution() {
        if (-not $this.IsInstalled()) { return 0 }
        $image = ''
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $k = $base.OpenSubKey('SYSTEM\CurrentControlSet\Services\' + $this.ServiceName)
            if ($null -eq $k) { return 0 }
            try { $image = [string]$k.GetValue('ImagePath', '') }
            finally { $k.Dispose() }
        }
        finally { $base.Dispose() }
        $m = [regex]::Match($image, '\s(\d+)\s*$')
        if ($m.Success) { return [int]$m.Groups[1].Value }
        return 5000
    }

    [void] Install([int] $Resolution) {
        if ($this.IsInstalled()) { $this.Uninstall() }
        if (-not (Test-Path -LiteralPath $this.InstallDir)) { New-Item -ItemType Directory -Path $this.InstallDir -Force | Out-Null }
        $exe = $this.ExePath()
        $cs = Join-Path $this.InstallDir 'TimerResolution.cs'
        [System.IO.File]::WriteAllText($cs, (Get-FaiNativeSource -Name 'TimerResolution'), (New-Object System.Text.UTF8Encoding($true)))
        try {
            $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $cmd = "Add-Type -Path '{0}' -OutputAssembly '{1}' -OutputType ConsoleApplication -ReferencedAssemblies System.ServiceProcess -ErrorAction Stop" -f $cs.Replace("'", "''"), $exe.Replace("'", "''")
            $out = & $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $cmd 2>&1
            if ($global:LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) {
                throw ('TimerResolution could not be compiled: {0}' -f ((@($out) | ForEach-Object { [string]$_ }) -join ' ').Trim())
            }
        }
        finally { Remove-Item -LiteralPath $cs -Force -ErrorAction SilentlyContinue }
        New-Service -Name $this.ServiceName -BinaryPathName ('"{0}" {1}' -f $exe, $Resolution) -DisplayName 'FAI_WinOP Timer Resolution' `
            -Description 'FAI_WinOP: timer resolution request (src/Native/TimerResolution.cs).' -StartupType Automatic -ErrorAction Stop | Out-Null
        Start-Service -Name $this.ServiceName -ErrorAction Stop
    }

    [void] Uninstall() {
        if ($this.IsInstalled()) {
            Stop-Service -Name $this.ServiceName -ErrorAction SilentlyContinue
            $out = & sc.exe delete $this.ServiceName 2>&1
            if ($global:LASTEXITCODE -ne 0) { throw ('Could not delete service: {0}' -f ((@($out) | ForEach-Object { [string]$_ }) -join ' ').Trim()) }
            for ($i = 0; $i -lt 20 -and $this.IsInstalled(); $i++) { Start-Sleep -Milliseconds 250 }
        }
        $exe = $this.ExePath()
        for ($i = 0; $i -lt 20 -and (Test-Path -LiteralPath $exe); $i++) {
            try { Remove-Item -LiteralPath $exe -Force -ErrorAction Stop }
            catch { Start-Sleep -Milliseconds 250 }
        }
        if ((Test-Path -LiteralPath $this.InstallDir) -and @(Get-ChildItem -LiteralPath $this.InstallDir -Force).Count -eq 0) {
            Remove-Item -LiteralPath $this.InstallDir -Force -ErrorAction SilentlyContinue
        }
    }
}

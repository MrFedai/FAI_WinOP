# Native eylemler (src/Native/*.cs; sağlayıcı derler).
#
# VolumeAction: varsayılan ses çıkışının seviyesi ve/veya sessizi. Yalnız $Ctx.Audio üzerinden.
#   @{ Type='Volume'; Level=15 }            # 0-100
#   @{ Type='Volume'; Level='{{level}}'; Mute=$false }
# Çıkış aygıtı yoksa eylem atlanır (servis gibi).
#
# TimerResolutionAction: zamanlayıcı çözünürlüğü servisi. Yalnız $Ctx.TimerResolution üzerinden.
#   @{ Type='TimerResolution'; Resolution=5000 }       # 100 ns birimi: 5000 = 0,5 ms
#   @{ Type='TimerResolution'; Ensure='Absent' }       # servisi kaldır
# Not: Windows 11'de istek yalnız çağıran süreci etkiler; sistem geneli için ayrıca
# HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\GlobalTimerResolutionRequests=1 gerekir (Faz 7 tweak'i).

class VolumeAction : ActionBase {
    VolumeAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Level', 'Mute'))
        if (-not $Def.Contains('Level') -and -not $Def.Contains('Mute')) { $e.Add('Level / Mute: at least one is required') }
        if ($Def.Contains('Level') -and -not (Test-FaiHasPlaceholder $Def['Level'])) {
            $v = $Def['Level']
            if (-not (Test-FaiIsInteger $v) -or $v -lt 0 -or $v -gt 100) { $e.Add('Level: must be an integer from 0 to 100') }
        }
        if ($Def.Contains('Mute') -and -not (Test-FaiHasPlaceholder $Def['Mute']) -and $Def['Mute'] -isnot [bool]) { $e.Add('Mute: must be $true or $false') }
        return $e.ToArray()
    }

    [bool] Test([ExecutionContext] $Ctx) {
        if (-not $Ctx.Audio.HasDevice()) { return $true }
        if ($this.Definition.ContainsKey('Level') -and $Ctx.Audio.GetVolume() -ne [int]$this.Definition['Level']) { return $false }
        if ($this.Definition.ContainsKey('Mute') -and $Ctx.Audio.GetMute() -ne [bool]$this.Definition['Mute']) { return $false }
        return $true
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        if (-not $Ctx.Audio.HasDevice()) { return @{ Device = $false } }
        return @{ Device = $true; Level = $Ctx.Audio.GetVolume(); Mute = $Ctx.Audio.GetMute() }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        if (-not $Ctx.Audio.HasDevice()) {
            $Ctx.Logger.Warn('No audio output device, skipped')
            return
        }
        if ($this.Definition.ContainsKey('Level') -and $Ctx.Audio.GetVolume() -ne [int]$this.Definition['Level']) { $Ctx.Audio.SetVolume([int]$this.Definition['Level']) }
        if ($this.Definition.ContainsKey('Mute') -and $Ctx.Audio.GetMute() -ne [bool]$this.Definition['Mute']) { $Ctx.Audio.SetMute([bool]$this.Definition['Mute']) }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        if (-not $Snapshot['Device'] -or -not $Ctx.Audio.HasDevice()) { return }
        if ($this.Definition.ContainsKey('Level') -and $Ctx.Audio.GetVolume() -ne [int]$Snapshot['Level']) { $Ctx.Audio.SetVolume([int]$Snapshot['Level']) }
        if ($this.Definition.ContainsKey('Mute') -and $Ctx.Audio.GetMute() -ne [bool]$Snapshot['Mute']) { $Ctx.Audio.SetMute([bool]$Snapshot['Mute']) }
    }

    [string] Describe() {
        $parts = New-Object 'System.Collections.Generic.List[string]'
        if ($this.Definition.ContainsKey('Level')) { $parts.Add('level = ' + $this.Definition['Level'] + '%') }
        if ($this.Definition.ContainsKey('Mute')) {
            if ([bool]$this.Definition['Mute']) { $parts.Add('muted') } else { $parts.Add('unmuted') }
        }
        return ('Audio: default output → {0}' -f ($parts -join ', '))
    }

    [string] Preview([ExecutionContext] $Ctx) {
        if (-not $Ctx.Audio.HasDevice()) { return ('{0} [no output device, will be skipped]' -f $this.Describe()) }
        return ('{0} [current: {1}%, mute = {2}]' -f $this.Describe(), $Ctx.Audio.GetVolume(), $Ctx.Audio.GetMute())
    }

    # Yalnız tanımın yönettiği alanlar (Level, Mute).
    hidden [string] StateText([int] $Level, [bool] $Mute) {
        $parts = New-Object 'System.Collections.Generic.List[string]'
        if ($this.Definition.ContainsKey('Level')) { $parts.Add(('{0}%' -f $Level)) }
        if ($this.Definition.ContainsKey('Mute')) { if ($Mute) { $parts.Add('muted') } else { $parts.Add('unmuted') } }
        return ($parts -join ', ')
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        if (-not $Snapshot['Device']) { return 'Audio: no output device when applied, nothing to revert' }
        if (-not $Ctx.Audio.HasDevice()) { return 'Audio: no output device now, revert will be skipped' }
        return ('Audio: default output — currently {0} → will revert to {1}' -f $this.StateText($Ctx.Audio.GetVolume(), $Ctx.Audio.GetMute()), $this.StateText([int]$Snapshot['Level'], [bool]$Snapshot['Mute']))
    }
}

class TimerResolutionAction : ActionBase {
    TimerResolutionAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Resolution', 'Ensure'))
        if ([ActionBase]::ValidateEnsure($Def, $e, @('Resolution'))) { return $e.ToArray() }
        if ([ActionBase]::Required($Def, 'Resolution', $e) -and -not (Test-FaiHasPlaceholder $Def['Resolution'])) {
            $v = $Def['Resolution']
            if (-not (Test-FaiIsInteger $v) -or $v -lt 5000 -or $v -gt 156250) { $e.Add('Resolution: must be an integer from 5000 (0.5 ms) to 156250 (15.6 ms) (100 ns units)') }
        }
        return $e.ToArray()
    }

    [bool] Test([ExecutionContext] $Ctx) {
        $installed = $Ctx.TimerResolution.IsInstalled()
        if ($this.IsAbsent()) { return (-not $installed) }
        return ($installed -and $Ctx.TimerResolution.GetResolution() -eq [int]$this.Definition['Resolution'])
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        return @{ Installed = $Ctx.TimerResolution.IsInstalled(); Resolution = $Ctx.TimerResolution.GetResolution() }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        if ($this.IsAbsent()) {
            if ($Ctx.TimerResolution.IsInstalled()) { $Ctx.TimerResolution.Uninstall() }
            return
        }
        $Ctx.TimerResolution.Install([int]$this.Definition['Resolution'])
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $installed = $Ctx.TimerResolution.IsInstalled()
        if ($Snapshot['Installed']) {
            if (-not $installed -or $Ctx.TimerResolution.GetResolution() -ne [int]$Snapshot['Resolution']) { $Ctx.TimerResolution.Install([int]$Snapshot['Resolution']) }
        }
        elseif ($installed) {
            $Ctx.TimerResolution.Uninstall()
        }
    }

    [string] Describe() {
        if ($this.IsAbsent()) { return 'Timer resolution service is removed' }
        return ('Timer resolution service: {0} ms' -f ([double]$this.Definition['Resolution'] / 10000).ToString([System.Globalization.CultureInfo]::InvariantCulture))
    }

    [string] Preview([ExecutionContext] $Ctx) {
        if (-not $Ctx.TimerResolution.IsInstalled()) { return ('{0} [current: not installed]' -f $this.Describe()) }
        return ('{0} [current: installed, {1} × 100 ns]' -f $this.Describe(), $Ctx.TimerResolution.GetResolution())
    }

    static [string] StateText([bool] $Installed, [int] $Resolution) {
        if (-not $Installed) { return 'not installed' }
        return ('installed, {0} ms' -f ([double]$Resolution / 10000).ToString([System.Globalization.CultureInfo]::InvariantCulture))
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $now = [TimerResolutionAction]::StateText($Ctx.TimerResolution.IsInstalled(), $Ctx.TimerResolution.GetResolution())
        return ('Timer resolution service: currently {0} → will revert to {1}' -f $now, [TimerResolutionAction]::StateText([bool]$Snapshot['Installed'], [int]$Snapshot['Resolution']))
    }
}

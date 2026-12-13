# NvidiaDrsAction: NVIDIA sürücü ayar veritabanında (DRS) GENEL (base) profilin tek bir DWORD ayarı. Yalnız $Ctx.Nvidia
# üzerinden (NVIDIA'nın nvapi64.dll'i; uygulama / oyun profillerine dokunulmaz).
#   @{ Type='NvidiaDrs'; Setting=0x1057EB71; Value=1; Name='Power management mode'; ValueName='Prefer maximum performance' }
# Setting / Value: NvApiDriverSettings.h'deki kimlik ve değer (0..0xFFFFFFFF). psd1'de 0x80000000 ve üstü onaltılık sayı
# int32'ye taşar (0xFFFFFFF6 = -10): negatifse 2^32 eklenerek okunur. Name / ValueName rapor ve hata iletisi metni.
# NvAPI kullanılamıyorsa (DLL yok, başlatılamadı, sürücü eski) Unavailable nedeni döner: motor eylemi atlar, hata sayılmaz.
# Sürücü ayar kimliğini tanımıyorsa (SetSetting NVAPI_SETTING_NOT_FOUND döner) yalnız bu eylem atlanır (Skipped +
# 'update the NVIDIA driver'); motor kalan eylemleri yazar, tweak 'Partial'. Başka her NvAPI hatası istisnadır (ERROR).
# Snapshot ayarın önceki durumunu tutar: profilde yok ya da NVIDIA'nın önceden tanımlı değeri → geri almada ayar silinir
# (değer yazılmaz); kullanıcı ayarı → eski değer yazılır. Atlanan ayarın snapshot'ı "kayıtlı değil"dir: geri alma yazmaz.

class NvidiaDrsAction : ActionBase {
    # NvAPI_Status NVAPI_SETTING_NOT_FOUND: SetSetting'de "bu sürücü bu ayar kimliğini tanımıyor".
    static [int] $SettingNotFound = -160

    NvidiaDrsAction([hashtable] $Definition) : base($Definition) { }

    # Sağlayıcıya giden ad (yalnız hata iletisi; boşsa iletide yalnız kimlik).
    [string] SettingName() { return [string]$this.Definition['Name'] }

    # '0x0005F543 (Low Latency Mode (panel state))'
    [string] Label() {
        $l = [NvidiaDrsAction]::Hex($this.SettingId())
        if (-not [string]::IsNullOrWhiteSpace($this.SettingName())) { $l += (' ({0})' -f $this.SettingName()) }
        return $l
    }

    # SetSetting: 0 → yazıldı; SettingNotFound → $false (yazılmadı); başka kod → istisna (sağlayıcı zaten atar; savunma).
    # Yazmadan önce günlüğe hangi NvAPI giriş noktasıyla yazıldığı (tanı: -160 / hata yeni mi belgeli yolda mı).
    [bool] Write([ExecutionContext] $Ctx, [long] $Value) {
        $entry = [string]$Ctx.Nvidia.GetWriteEntry()
        if (-not $entry) { $entry = 'unknown entry' }
        $Ctx.Logger.Info(('NVIDIA global profile: writing {0} = {1} via {2}' -f $this.Label(), $Value, $entry))
        $st =[int]$Ctx.Nvidia.SetSetting($this.SettingId(), $Value, $this.SettingName())
        if ($st -eq [NvidiaDrsAction]::SettingNotFound) { return $false }
        if ($st -ne 0) { throw ('NvAPI_DRS_SetSetting {0} failed: NvAPI status {1}' -f $this.Label(), $st) }
        return $true
    }

    # İşaretli int32 ya da long → 0..0xFFFFFFFF.
    static [long] ToU32([object] $Value) {
        $l = [long]$Value
        if ($l -lt 0) { $l += 4294967296 }
        return $l
    }

    static [string] Hex([long] $Value) { return ('0x{0:X8}' -f $Value) }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Setting', 'Value', 'Name', 'ValueName'))
        foreach ($f in @('Setting', 'Value')) {
            if ([ActionBase]::Required($Def, $f, $e)) {
                $v = $Def[$f]
                if (-not (Test-FaiIsInteger $v) -or [long]$v -lt -2147483648 -or [long]$v -gt 4294967295) {
                    $e.Add(('{0}: must be a 32-bit DWORD (0 to 0xFFFFFFFF, from NvApiDriverSettings.h)' -f $f))
                }
            }
        }
        if ([ActionBase]::Required($Def, 'Name', $e) -and ($Def['Name'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Def['Name']))) {
            $e.Add('Name: must be the setting name (as in the NVIDIA Control Panel)')
        }
        if ($Def.Contains('ValueName') -and ($Def['ValueName'] -isnot [string] -or [string]::IsNullOrWhiteSpace($Def['ValueName']))) {
            $e.Add('ValueName: must be a non-empty string')
        }
        return $e.ToArray()
    }

    [long] SettingId() { return [NvidiaDrsAction]::ToU32($this.Definition['Setting']) }

    [long] Target() { return [NvidiaDrsAction]::ToU32($this.Definition['Value']) }

    [string] TargetText() {
        $v = [string]$this.Target()
        if ($this.Definition.ContainsKey('ValueName')) { return ('{0} ({1})' -f $this.Definition['ValueName'], $v) }
        return $v
    }

    # Ayar durumu metni (rapor): kayıtlı değil / NVIDIA ön ayarı / kullanıcı ayarı.
    static [string] StateText([hashtable] $State) {
        if (-not [bool]$State['Present']) { return 'not set (driver default)' }
        if ([bool]$State['UserSet']) { return ('{0} (user setting)' -f $State['Value']) }
        return ('{0} (NVIDIA preset)' -f $State['Value'])
    }

    [string] Unavailable([ExecutionContext] $Ctx) { return [string]$Ctx.Nvidia.GetUnavailableReason() }

    [bool] Test([ExecutionContext] $Ctx) {
        # Motor kullanılamayan eylemi zaten atlar; doğrudan çağrıda da okuma hatası yerine "yapılacak iş yok".
        if ($Ctx.Nvidia.GetUnavailableReason()) { return $true }
        $s = $Ctx.Nvidia.GetSetting($this.SettingId(), $this.SettingName())
        return ([bool]$s['Present'] -and [long]$s['Value'] -eq $this.Target())
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        $s = $Ctx.Nvidia.GetSetting($this.SettingId(), $this.SettingName())
        $snap = @{ Setting = $this.SettingId(); Present = [bool]$s['Present']; UserSet = [bool]$s['UserSet'] }
        if ($null -ne $s['Value']) { $snap['Value'] = [long]$s['Value'] }
        return $snap
    }

    [void] Apply([ExecutionContext] $Ctx) {
        if (-not $this.Write($Ctx, $this.Target())) {
            $this.Skipped = ('this driver does not know setting {0}; update the NVIDIA driver' -f $this.Label())
        }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $id = $this.SettingId()
        $now = $Ctx.Nvidia.GetSetting($id, $this.SettingName())
        if ([bool]$Snapshot['UserSet']) {
            # Kullanıcı ayarıydı: eski değer birebir yazılır. Sürücü artık tanımıyorsa (değişti) sessiz geçilmez.
            $old = [long]$Snapshot['Value']
            if ((-not [bool]$now['UserSet'] -or [long]$now['Value'] -ne $old) -and -not $this.Write($Ctx, $old)) {
                throw ('NvAPI_DRS_SetSetting {0} failed: this driver does not know the setting (NVAPI_SETTING_NOT_FOUND, -160)' -f $this.Label())
            }
            return
        }
        # Profilde yoktu ya da NVIDIA'nın önceden tanımlı değerindeydi: değer yazılmaz, ayar silinir. Atlanan (sürücünün
        # tanımadığı) ayar okumada "kayıtlı değil" görünür: hiçbir şey yazılmaz.
        if ([bool]$now['UserSet'] -or ([bool]$now['Present'] -and -not [bool]$Snapshot['Present'])) { $Ctx.Nvidia.DeleteSetting($id, $this.SettingName()) }
    }

    [string] UpToDateLine() { return ('already set: ' + $this.Describe()) }

    # -Status -Only tanı: '0x0005F543 Low Latency Mode (panel state): not set (driver default) (target 2)'. NvAPI yoksa
    # neden, okuma hatası satırda ('could not be read: <ileti>'). Yalnız GetSetting; yazma yok.
    [string] StatusLine([ExecutionContext] $Ctx) {
        $head = [NvidiaDrsAction]::Hex($this.SettingId())
        if (-not [string]::IsNullOrWhiteSpace($this.SettingName())) { $head += (' ' + $this.SettingName()) }
        $now = ''
        $why = ''
        try { $why = [string]$Ctx.Nvidia.GetUnavailableReason() }
        catch { $why = $_.Exception.Message }
        if ($why) { $now = 'NvAPI unavailable: ' + $why }
        else {
            try { $now = [NvidiaDrsAction]::StateText($Ctx.Nvidia.GetSetting($this.SettingId(), $this.SettingName())) }
            catch { $now = 'could not be read: ' + $_.Exception.Message }
        }
        return ('{0}: {1} (target {2})' -f $head, $now, $this.Target())
    }

    [string] Describe() {
        return ('NVIDIA global profile: {0} = {1} [setting {2}]' -f $this.Definition['Name'], $this.TargetText(), [NvidiaDrsAction]::Hex($this.SettingId()))
    }

    [string] Preview([ExecutionContext] $Ctx) {
        $why = $Ctx.Nvidia.GetUnavailableReason()
        if ($why) { return ('{0} [skipped: {1}]' -f $this.Describe(), $why) }
        $s = $Ctx.Nvidia.GetSetting($this.SettingId(), $this.SettingName())
        return ('{0} [{1} → {2}]' -f $this.Describe(), [NvidiaDrsAction]::StateText($s), $this.Target())
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $to = 'setting removed (back to driver default / NVIDIA preset)'
        if ([bool]$Snapshot['UserSet']) { $to = ('{0} (user setting)' -f $Snapshot['Value']) }
        $now = 'unknown'
        $why = $Ctx.Nvidia.GetUnavailableReason()
        if ($why) { $now = 'NvAPI unavailable: ' + $why }
        else { $now = [NvidiaDrsAction]::StateText($Ctx.Nvidia.GetSetting($this.SettingId(), $this.SettingName())) }
        return ('will revert: NVIDIA global profile: {0} [setting {1}]: {2} → {3}' -f $this.Definition['Name'], [NvidiaDrsAction]::Hex($this.SettingId()), $now, $to)
    }
}

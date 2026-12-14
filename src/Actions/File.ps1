# FileAction: metin dosyası yazar ya da dosya siler. Yalnız $Ctx.Files üzerinden.
#
#   @{ Type='File'; Path='%LOCALAPPDATA%\Uygulama\ayar.json'; Content='{ "a": 1 }' }              # UTF-8 (BOM'suz)
#   @{ Type='File'; Path='%USERPROFILE%\x.ini'; Content="a=1`r`n"; Encoding='Unicode' }
#   @{ Type='File'; Path='%PUBLIC%\Desktop\Edge.lnk'; Ensure='Absent' }                           # sil
#   @{ Type='File'; Path='%LOCALAPPDATA%\...\start2.bin'; Base64='AAEC...' }                        # ikili içerik
#   @{ Type='File'; Package='Yayinci.Uygulama_abcdefghijklm'; Path='%LOCALAPPDATA%\Packages\Yayinci.Uygulama_abcdefghijklm\LocalState\config.toml'
#      Content='dir = "%APPDATA%\\X"'; ExpandVariables='Backslash' }                                 # Store uygulamasının dosyası
# Encoding: UTF8 (BOM'suz, varsayılan) | UTF8BOM | Unicode (UTF-16 LE, BOM'lu) | ASCII.
# Package (isteğe bağlı; paket ailesi adı): dosya o Store paketinin. Paketin LocalState klasörü yoksa (kurulu değil) eylem
# yapılacak iş sayılmaz (Unavailable; geri almada da dokunulmaz). Yazmadan önce uygulama kapatılır, açıktıysa yazdıktan
# sonra kabuktan yeniden başlatılır (başlatılamazsa uyarı; dosya yazılmış kalır).
# ExpandVariables (isteğe bağlı, yalnız Content ile): içerikteki %DEĞİŞKEN%'ler yazma anında $Ctx.Files ile açılır.
# Raw = değer olduğu gibi; Backslash = değerdeki '\' iki katına çıkar (TOML / JSON çift tırnaklı metni).
# Snapshot dosyanın baytlarını (base64) tutar; geri alma birebir geri yazar ya da yeni oluşanı siler.
# Yedek sınırı MaxBackupBytes: daha büyük dosyaya dokunulmaz (Snapshot hata verir, eylem uygulanmaz).
# Not: oluşturulan üst klasörler geri almada silinmez.

class FileAction : ActionBase {
    static [long] $MaxBackupBytes = 5MB

    FileAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Encodings() { return [string[]]@('UTF8', 'UTF8BOM', 'Unicode', 'ASCII') }

    static [string[]] ExpandModes() { return [string[]]@('Raw', 'Backslash') }

    # Metindeki %DEĞİŞKEN%'ler $Ctx.Files ile açılır; Backslash kipinde açılan değerdeki '\' iki katına çıkar.
    # Tanımsız değişken olduğu gibi kalır.
    static [string] ExpandText([ExecutionContext] $Ctx, [string] $Text, [string] $Mode) {
        $out = New-Object System.Text.StringBuilder
        $last = 0
        foreach ($m in [regex]::Matches($Text, '%[A-Za-z_][A-Za-z0-9_()]*%')) {
            [void]$out.Append($Text.Substring($last, $m.Index - $last))
            $v = $Ctx.Files.ExpandVariables($m.Value)
            if ($v -ne $m.Value -and $Mode -eq 'Backslash') { $v = $v.Replace('\', '\\') }
            [void]$out.Append($v)
            $last = $m.Index + $m.Length
        }
        [void]$out.Append($Text.Substring($last))
        return $out.ToString()
    }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Path', 'Content', 'Base64', 'Encoding', 'Ensure', 'Package', 'ExpandVariables'))
        if ([ActionBase]::Required($Def, 'Path', $e) -and -not (Test-FaiWindowsPath $Def['Path'])) { $e.Add('Path: must be an absolute path (C:\..., %VARIABLE%\...)') }
        if ($Def.Contains('Package')) {
            $pkg = $Def['Package']
            if ($pkg -isnot [string] -or $pkg -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-]*_[a-z0-9]{13}$') { $e.Add('Package: must be a package family name (e.g. Microsoft.WindowsNotepad_8wekyb3d8bbwe)') }
            elseif ($Def['Path'] -is [string] -and $Def['Path'].IndexOf(('\Packages\{0}\' -f $pkg), [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { $e.Add('Path: must be inside the package folder (...\Packages\<Package>\...)') }
        }
        if ([ActionBase]::ValidateEnsure($Def, $e, @('Content', 'Base64', 'Encoding', 'ExpandVariables'))) { return $e.ToArray() }
        if ($Def.Contains('ExpandVariables') -and ($Def['ExpandVariables'] -isnot [string] -or [FileAction]::ExpandModes() -cnotcontains $Def['ExpandVariables'])) {
            $e.Add('ExpandVariables: must be one of ' + ([FileAction]::ExpandModes() -join ', '))
        }
        if ($Def.Contains('Base64')) {
            if ($Def.Contains('Content')) { $e.Add('Content: not allowed with Base64') }
            if ($Def.Contains('Encoding')) { $e.Add('Encoding: not allowed with Base64 (content is binary)') }
            if ($Def.Contains('ExpandVariables')) { $e.Add('ExpandVariables: not allowed with Base64 (content is binary)') }
            if (-not (Test-FaiHasPlaceholder $Def['Base64'])) {
                $ok = $Def['Base64'] -is [string]
                if ($ok) { try { [void][Convert]::FromBase64String($Def['Base64']) } catch { $ok = $false } }
                if (-not $ok) { $e.Add('Base64: must be valid base64 text') }
            }
            return $e.ToArray()
        }
        if (-not $Def.Contains('Content')) { $e.Add('Content: required field missing (or Base64)') }
        elseif ($Def['Content'] -isnot [string]) { $e.Add('Content: must be text') }
        if ($Def.Contains('Encoding') -and ($Def['Encoding'] -isnot [string] -or [FileAction]::Encodings() -cnotcontains $Def['Encoding'])) {
            $e.Add('Encoding: must be one of ' + ([FileAction]::Encodings() -join ', '))
        }
        return $e.ToArray()
    }

    static [byte[]] Encode([string] $Text, [string] $EncodingName) {
        $enc = $null
        switch ($EncodingName) {
            'UTF8BOM' { $enc = New-Object System.Text.UTF8Encoding($true) }
            'Unicode' { $enc = New-Object System.Text.UnicodeEncoding($false, $true) }
            'ASCII' { $enc = New-Object System.Text.ASCIIEncoding }
            default { $enc = New-Object System.Text.UTF8Encoding($false) }
        }
        $pre = $enc.GetPreamble()
        $body = $enc.GetBytes($Text)
        $all = New-Object byte[] ($pre.Length + $body.Length)
        [System.Array]::Copy($pre, 0, $all, 0, $pre.Length)
        [System.Array]::Copy($body, 0, $all, $pre.Length, $body.Length)
        return $all
    }

    static [bool] BytesEqual([byte[]] $A, [byte[]] $B) {
        if ($A.Length -ne $B.Length) { return $false }
        for ($i = 0; $i -lt $A.Length; $i++) { if ($A[$i] -ne $B[$i]) { return $false } }
        return $true
    }

    # Dosyanın tam bayt yedeği (AppxCleanup / GameAffinity da kullanır). Boyut sınırı aşılırsa hata.
    static [hashtable] BackupFile([ExecutionContext] $Ctx, [string] $FullPath) {
        if (-not $Ctx.Files.FileExists($FullPath)) { return @{ Exists = $false } }
        $size = $Ctx.Files.GetSize($FullPath)
        if ($size -gt [FileAction]::MaxBackupBytes) {
            throw ('File exceeds the backup limit ({0} bytes > {1}); left untouched: {2}' -f $size, [FileAction]::MaxBackupBytes, $FullPath)
        }
        return @{ Exists = $true; Bytes = [Convert]::ToBase64String($Ctx.Files.ReadBytes($FullPath)) }
    }

    static [void] RestoreFile([ExecutionContext] $Ctx, [string] $FullPath, [hashtable] $Snapshot) {
        if ($Snapshot['Exists']) {
            $bytes = [Convert]::FromBase64String([string]$Snapshot['Bytes'])
            $same = $Ctx.Files.FileExists($FullPath) -and [FileAction]::BytesEqual($Ctx.Files.ReadBytes($FullPath), $bytes)
            if (-not $same) { $Ctx.Files.WriteBytes($FullPath, $bytes) }
        }
        elseif ($Ctx.Files.FileExists($FullPath)) {
            $Ctx.Files.DeleteFile($FullPath)
        }
    }

    [string] FullPath() { return (Expand-FaiPath ([string]$this.Definition['Path'])) }

    # Tanımdaki içerik (değişkenler açılmamış; Describe için).
    [byte[]] WantBytes() {
        if ($this.Definition.ContainsKey('Base64')) { return [Convert]::FromBase64String([string]$this.Definition['Base64']) }
        return [FileAction]::Encode([string]$this.Definition['Content'], [string]$this.Definition['Encoding'])
    }

    # Diske yazılacak içerik (ExpandVariables varsa değişkenler açılmış).
    [byte[]] WantBytes([ExecutionContext] $Ctx) {
        if (-not $this.Definition.ContainsKey('ExpandVariables')) { return $this.WantBytes() }
        $text = [FileAction]::ExpandText($Ctx, [string]$this.Definition['Content'], [string]$this.Definition['ExpandVariables'])
        return [FileAction]::Encode($text, [string]$this.Definition['Encoding'])
    }

    [string] Package() { return [string]$this.Definition['Package'] }

    # Paketin LocalState klasörü yoksa (kurulu değil) nedeni; Package yoksa ya da kuruluysa boş.
    [string] Unavailable([ExecutionContext] $Ctx) {
        if (-not $this.Definition.ContainsKey('Package') -or $Ctx.AppSettings.HasLocalState($this.Package())) { return '' }
        return ('{0} is not installed (no LocalState folder)' -f $this.Package().Split('_')[0])
    }

    [bool] Test([ExecutionContext] $Ctx) {
        $why = $this.Unavailable($Ctx)
        if ($why) {
            $Ctx.Logger.Info(('{0}: skipped' -f $why))
            return $true
        }
        $p = $this.FullPath()
        $exists = $Ctx.Files.FileExists($p)
        if ($this.IsAbsent()) { return (-not $exists) }
        if (-not $exists) { return $false }
        return [FileAction]::BytesEqual($Ctx.Files.ReadBytes($p), $this.WantBytes($Ctx))
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) { return [FileAction]::BackupFile($Ctx, $this.FullPath()) }

    # Package varsa yazmadan önce uygulama kapatılır (dosyayı açıkken kendi ayarıyla ezmesin); açıktıysa $true.
    hidden [bool] CloseApp([ExecutionContext] $Ctx) {
        if (-not $this.Definition.ContainsKey('Package')) { return $false }
        return $Ctx.AppSettings.StopApp($this.Package())
    }

    # Yazmadan önce açık olan uygulama yeniden başlatılır; başlatılamazsa uyarı (dosya yazılmış kalır).
    hidden [void] ReopenApp([ExecutionContext] $Ctx, [bool] $WasRunning) {
        if (-not $WasRunning) { return }
        try { $Ctx.AppSettings.StartApp($this.Package()) }
        catch { $Ctx.Logger.Warn(('{0}: could not be restarted, start it manually: {1}' -f $this.Package().Split('_')[0], $_.Exception.Message)) }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        $p = $this.FullPath()
        if ($this.IsAbsent()) {
            if (-not $Ctx.Files.FileExists($p)) { return }
            $was = $this.CloseApp($Ctx)
            try { $Ctx.Files.DeleteFile($p) }
            finally { $this.ReopenApp($Ctx, $was) }
            return
        }
        $bytes = $this.WantBytes($Ctx)
        $was = $this.CloseApp($Ctx)
        try { $Ctx.Files.WriteBytes($p, $bytes) }
        finally { $this.ReopenApp($Ctx, $was) }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $why = $this.Unavailable($Ctx)
        if ($why) {
            $Ctx.Logger.Info(('{0}: nothing to revert' -f $why))
            return
        }
        $was = $this.CloseApp($Ctx)
        try { [FileAction]::RestoreFile($Ctx, $this.FullPath(), $Snapshot) }
        finally { $this.ReopenApp($Ctx, $was) }
    }

    [string] Describe() {
        if ($this.IsAbsent()) { return ('File: {0} is deleted' -f $this.Definition['Path']) }
        if ($this.Definition.ContainsKey('Base64')) { return ('File: {0} is written ({1} bytes, binary)' -f $this.Definition['Path'], $this.WantBytes().Length) }
        return ('File: {0} is written ({1} characters, {2})' -f $this.Definition['Path'], ([string]$this.Definition['Content']).Length, $this.TextOr('Encoding', 'UTF8'))
    }

    # Şu anki boyut metni (yoksa 'none'; salt okunur).
    [string] CurrentText([ExecutionContext] $Ctx) {
        $size = $Ctx.Files.GetSize($this.FullPath())
        if ($size -lt 0) { return 'none' }
        return ('{0} bytes' -f $size)
    }

    [string] Preview([ExecutionContext] $Ctx) { return ('{0} [current: {1}]' -f $this.Describe(), $this.CurrentText($Ctx)) }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $now = $this.CurrentText($Ctx)
        $will = 'file deleted (it did not exist before)'
        if ($Snapshot['Exists']) {
            $len = 0
            try { $len = [Convert]::FromBase64String([string]$Snapshot['Bytes']).Length } catch { $len = 0 }
            $will = 'previous content ({0} bytes) restored' -f $len
        }
        return ('File: {0} — currently {1} → will revert to {2}' -f $this.Definition['Path'], $now, $will)
    }
}

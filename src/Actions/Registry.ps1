# RegistryAction: kayıt defteri değeri yazar ya da siler. Yalnız $Ctx.Registry (IRegistryProvider) üzerinden.
#
#   @{ Type='Registry'; Path='HKCU:\Software\...'; Name='Ad'; Value=1; Kind='DWord' }
#   @{ Type='Registry'; Path='HKCU:\Software\...'; Name='Ad'; Ensure='Absent' }          # değeri sil
# Kind: String | ExpandString | Binary | DWord | MultiString | QWord. Value '{{parametre}}' olabilir (Tweak.Params).
# ExpandValue=$true (yalnız Kind String): değerdeki %DEĞİŞKEN%'ler yazmadan önce açılır (değeri açmayan ilkeler için).
# Part='Ad' (yalnız Kind String): değer 'ad=değer;' parçalarından oluşan dizedir; yalnız o parça Value olur (yoksa sona
#   eklenir), öbür parçalar sırasıyla korunur. Test yalnız o parçaya bakar. Undo bütün eski dizeyi geri yazar.
# Undo, uygulamadan önce var olmayan değeri siler; değer için oluşturulan anahtarlar (Snapshot.MissingFrom: ilk eksik
# üst anahtar) boş kaldıysa onları da aşağıdan yukarı siler. İçine başka değer yazılmış anahtara dokunulmaz.

class RegistryAction : ActionBase {
    RegistryAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Kinds() { return [string[]]@('String', 'ExpandString', 'Binary', 'DWord', 'MultiString', 'QWord') }

    # Şema hataları; her ileti '<alan>: <neden>' biçiminde (boşsa geçerli).
    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Path', 'Name', 'Value', 'Kind', 'Ensure', 'ExpandValue', 'Part'))
        if ([ActionBase]::Required($Def, 'Path', $e) -and ($Def['Path'] -isnot [string] -or $Def['Path'] -notmatch '^(HKLM|HKCU|HKCR|HKU|HKCC):\\.+')) {
            $e.Add('Path: must be in the form ''HKLM:\...'' (HKLM, HKCU, HKCR, HKU, HKCC)')
        }
        if ([ActionBase]::Required($Def, 'Name', $e) -and $Def['Name'] -isnot [string]) { $e.Add('Name: must be text (empty text = default value)') }
        if ([ActionBase]::ValidateEnsure($Def, $e, @('Value', 'Kind', 'ExpandValue', 'Part'))) { return $e.ToArray() }

        $kind = $null
        if ([ActionBase]::Required($Def, 'Kind', $e)) {
            if ($Def['Kind'] -isnot [string] -or [RegistryAction]::Kinds() -cnotcontains $Def['Kind']) { $e.Add('Kind: must be one of ' + ([RegistryAction]::Kinds() -join ', ')) }
            else { $kind = $Def['Kind'] }
        }

        if ($Def.Contains('ExpandValue')) {
            if ($Def['ExpandValue'] -isnot [bool]) { $e.Add('ExpandValue: must be $true or $false') }
            elseif ($null -ne $kind -and $kind -cne 'String') { $e.Add('ExpandValue: only allowed with Kind String') }
        }

        if ($Def.Contains('Part')) {
            if ($Def['Part'] -isnot [string] -or $Def['Part'] -notmatch '^[^=;\s][^=;]*$') { $e.Add('Part: must be non-empty text without ''='' or '';''') }
            if ($null -ne $kind -and $kind -cne 'String') { $e.Add('Part: only allowed with Kind String') }
            if ($Def.Contains('Value') -and @(Get-FaiPlaceholder -Value $Def['Value']).Count -eq 0 -and $Def['Value'] -isnot [string]) { $e.Add('Value: must be text when Part is used') }
        }

        if ([ActionBase]::Required($Def, 'Value', $e) -and $null -ne $kind -and @(Get-FaiPlaceholder -Value $Def['Value']).Count -eq 0) {
            $v = $Def['Value']
            switch ($kind) {
                'DWord' {
                    $ok = ($v -is [int] -or $v -is [long]) -and $v -ge -2147483648 -and $v -le 4294967295
                    if (-not $ok) { $e.Add('Value: must be a 32-bit integer for DWord') }
                }
                'QWord' { if (-not ($v -is [int] -or $v -is [long])) { $e.Add('Value: must be an integer for QWord') } }
                'String' { if ($v -isnot [string]) { $e.Add('Value: must be text for String') } }
                'ExpandString' { if ($v -isnot [string]) { $e.Add('Value: must be text for ExpandString') } }
                'MultiString' {
                    if (-not (Test-FaiIsList $v) -or @($v | Where-Object { $_ -isnot [string] }).Count -gt 0) { $e.Add('Value: must be a list of text for MultiString') }
                }
                'Binary' {
                    $bad = @($v | Where-Object { -not (($_ -is [int] -or $_ -is [long] -or $_ -is [byte]) -and $_ -ge 0 -and $_ -le 255) })
                    if (-not (Test-FaiIsList $v) -or $bad.Count -gt 0) { $e.Add('Value: must be a list of numbers from 0 to 255 for Binary') }
                }
            }
        }
        return $e.ToArray()
    }

    [string] Target() { return ('{0}\{1}' -f $this.Definition['Path'], $this.Definition['Name']) }

    # Yazılacak değer (ExpandValue ise ortam değişkenleri açılmış).
    [object] WantValue() {
        if ($this.Definition['ExpandValue']) { return (Expand-FaiPath ([string]$this.Definition['Value'])) }
        return $this.Definition['Value']
    }

    # 'ad=değer;' dizesindeki boş olmayan parçalar (olduğu gibi; sondaki ';' atılır).
    static [string[]] SplitParts([object] $Text) {
        if ($null -eq $Text) { return [string[]]@() }
        return [string[]]@(([string]$Text) -split ';' | Where-Object { $_.Trim() -ne '' })
    }

    # Parça adı (eşitlik işaretinden önce, kırpılmış).
    static [string] PartName([string] $Piece) {
        $i = $Piece.IndexOf('=')
        if ($i -lt 0) { return $Piece.Trim() }
        return $Piece.Substring(0, $i).Trim()
    }

    # Part'lı eylemde yazılacak bütün dize: mevcut dizede Part=Value; değişir ya da sona eklenir.
    static [string] MergePart([object] $Current, [string] $Part, [string] $Value) {
        $out = New-Object System.Collections.Generic.List[string]
        $done = $false
        foreach ($piece in [RegistryAction]::SplitParts($Current)) {
            if ([RegistryAction]::PartName($piece) -ieq $Part) {
                if (-not $done) { $out.Add($Part + '=' + $Value); $done = $true }
            }
            else { $out.Add($piece) }
        }
        if (-not $done) { $out.Add($Part + '=' + $Value) }
        return (($out | ForEach-Object { $_ + ';' }) -join '')
    }

    [bool] Test([ExecutionContext] $Ctx) {
        $path = [string]$this.Definition['Path']
        $name = [string]$this.Definition['Name']
        $exists = $Ctx.Registry.ValueExists($path, $name)
        if ($this.IsAbsent()) { return (-not $exists) }
        if (-not $exists) { return $false }
        $kind = [string]$this.Definition['Kind']
        if ($Ctx.Registry.GetValueKind($path, $name) -ne $kind) { return $false }
        if ($this.Definition.Contains('Part')) {
            $part = [string]$this.Definition['Part']
            foreach ($piece in [RegistryAction]::SplitParts($Ctx.Registry.GetValue($path, $name))) {
                if ([RegistryAction]::PartName($piece) -ieq $part) {
                    $i = $piece.IndexOf('=')
                    $have = ''
                    if ($i -ge 0) { $have = $piece.Substring($i + 1).Trim() }
                    return ($have -ceq ([string]$this.WantValue()))
                }
            }
            return $false
        }
        $want = ConvertTo-FaiRegistryValue -Value $this.WantValue() -Kind $kind
        return (Test-FaiValueEqual -Left $Ctx.Registry.GetValue($path, $name) -Right $want)
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        $path = [string]$this.Definition['Path']
        $name = [string]$this.Definition['Name']
        if (-not $Ctx.Registry.ValueExists($path, $name)) {
            $snap = @{ Exists = $false }
            if (-not $this.IsAbsent()) {
                $missing = [RegistryAction]::TopMissingKey($Ctx, $path)
                if ($missing) { $snap['MissingFrom'] = $missing }
            }
            return $snap
        }
        $kind = $Ctx.Registry.GetValueKind($path, $name)
        if ([RegistryAction]::Kinds() -cnotcontains $kind) {
            # REG_NONE / bilinmeyen tür: ham tür numarası + bayt (JSON'a yazılabilir int dizisi).
            $raw = $Ctx.Registry.GetRawValue($path, $name)
            if ($null -ne $raw) { return [RegistryAction]::RawSnapshot($raw) }
        }
        return @{
            Exists = $true
            Value  = $Ctx.Registry.GetValue($path, $name)
            Kind   = $kind
        }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        $path = [string]$this.Definition['Path']
        $name = [string]$this.Definition['Name']
        if ($this.IsAbsent()) {
            $Ctx.Registry.DeleteValue($path, $name)
            return
        }
        $kind = [string]$this.Definition['Kind']
        if ($this.Definition.Contains('Part')) {
            $cur = $null
            if ($Ctx.Registry.ValueExists($path, $name)) { $cur = $Ctx.Registry.GetValue($path, $name) }
            $text = [RegistryAction]::MergePart($cur, [string]$this.Definition['Part'], [string]$this.WantValue())
            $Ctx.Registry.SetValue($path, $name, $text, 'String')
            return
        }
        $value = ConvertTo-FaiRegistryValue -Value $this.WantValue() -Kind $kind
        $Ctx.Registry.SetValue($path, $name, $value, $kind)
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $path = [string]$this.Definition['Path']
        $name = [string]$this.Definition['Name']
        if ($Snapshot['Exists'] -and [string]$Snapshot['Kind'] -ceq 'Raw') {
            $Ctx.Registry.SetRawValue($path, $name, [int]$Snapshot['RawType'], [RegistryAction]::SnapshotBytes($Snapshot['Bytes']))
        }
        elseif ($Snapshot['Exists']) {
            $kind = [string]$Snapshot['Kind']
            $value = ConvertTo-FaiRegistryValue -Value $Snapshot['Value'] -Kind $kind
            $Ctx.Registry.SetValue($path, $name, $value, $kind)
        }
        else {
            if ($Ctx.Registry.ValueExists($path, $name)) { $Ctx.Registry.DeleteValue($path, $name) }
            if ($Snapshot['MissingFrom']) { [RegistryAction]::RemoveCreatedKeys($Ctx, $path, [string]$Snapshot['MissingFrom']) }
        }
    }

    # REG_NONE / bilinmeyen tür: ham tür numarası + bayt (JSON'a yazılabilir int dizisi). RegistryEach de kullanır.
    static [hashtable] RawSnapshot([hashtable] $Raw) {
        return @{ Exists = $true; Kind = 'Raw'; RawType = [int]$Raw['Type']; Bytes = [int[]]@($Raw['Bytes'] | ForEach-Object { [int]$_ }) }
    }

    # Snapshot'taki int dizisi → bayt dizisi; boş / null → 0 bayt (@($null) 1 baytlık 0 üretmesin).
    static [byte[]] SnapshotBytes([object] $List) {
        $src = @($List | Where-Object { $null -ne $_ })
        $bytes = New-Object 'byte[]' $src.Count
        for ($i = 0; $i -lt $src.Count; $i++) { $bytes[$i] = [byte][int]$src[$i] }
        return $bytes
    }

    # Yoldaki ilk eksik anahtar ('HKLM:\A\B' eksikse 'HKLM:\A\B'); hepsi varsa boş metin. Salt okunur.
    static [string] TopMissingKey([ExecutionContext] $Ctx, [string] $Path) {
        $m = [regex]::Match($Path.TrimEnd('\'), '^([A-Za-z]+:)\\(.+)$')
        if (-not $m.Success) { return '' }
        $cur = $m.Groups[1].Value
        foreach ($part in ($m.Groups[2].Value -split '\\')) {
            $cur = $cur + '\' + $part
            if (-not $Ctx.Registry.KeyExists($cur)) { return $cur }
        }
        return ''
    }

    # Path'ten Top'a (dahil) yukarı doğru boş kalan anahtarları siler; dolu anahtarda durur.
    static [void] RemoveCreatedKeys([ExecutionContext] $Ctx, [string] $Path, [string] $Top) {
        $cur = $Path.TrimEnd('\')
        $topLen = $Top.TrimEnd('\').Length
        while ($cur.Length -ge $topLen) {
            if ($Ctx.Registry.KeyExists($cur)) {
                $Ctx.Registry.DeleteEmptyKey($cur)
                if ($Ctx.Registry.KeyExists($cur)) { return }
            }
            $i = $cur.LastIndexOf('\')
            if ($i -lt 0) { return }
            $cur = $cur.Substring(0, $i)
        }
    }

    [string] Describe() {
        if ($this.IsAbsent()) { return ('Registry: {0} is deleted' -f $this.Target()) }
        $v = $this.WantValue()
        $shown =(@($v) | ForEach-Object { [string]$_ }) -join ','
        if ($this.Definition.Contains('Part')) { return ('Registry: {0} part {1} = {2} (String)' -f $this.Target(), $this.Definition['Part'], $shown) }
        return ('Registry: {0} = {1} ({2})' -f $this.Target(), $shown, $this.Definition['Kind'])
    }

    # Şu anki değer metni (yoksa 'none'; salt okunur).
    [string] CurrentText([ExecutionContext] $Ctx) {
        $path = [string]$this.Definition['Path']
        $name = [string]$this.Definition['Name']
        if (-not $Ctx.Registry.ValueExists($path, $name)) { return 'none' }
        return ((@($Ctx.Registry.GetValue($path, $name)) | ForEach-Object { [string]$_ }) -join ',')
    }

    [string] Preview([ExecutionContext] $Ctx) { return ('{0} [current: {1}]' -f $this.Describe(), $this.CurrentText($Ctx)) }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $now = $this.CurrentText($Ctx)
        $will = ''
        if (-not $Snapshot['Exists']) {
            $will = 'value deleted'
            if ($Snapshot['MissingFrom']) { $will += (', created key also deleted (' + [string]$Snapshot['MissingFrom'] + ')') }
        }
        elseif ([string]$Snapshot['Kind'] -ceq 'Raw') {
            $will = 'raw type {0}, {1} bytes restored' -f $Snapshot['RawType'], @($Snapshot['Bytes']).Count
        }
        else {
            $will = 'value {0} ({1}) restored' -f ((@($Snapshot['Value']) | ForEach-Object { [string]$_ }) -join ','), $Snapshot['Kind']
        }
        return ('Registry: {0} — currently {1} → will revert to {2}' -f $this.Target(), $now, $will)
    }
}

# RegistryEachAction: Path'in her doğrudan alt anahtarına aynı değeri yazar; Exclude kalıplarına (-like, büyük/küçük harf
# duyarsız) uyan alt anahtarlar atlanır. Örnek: bildirim gönderenlerinin hepsini kapat, istisna listesi hariç.
#
#   @{ Type='RegistryEach'; Path='HKCU:\Software\...\Notifications\Settings'; Name='Enabled'; Value=0; Kind='DWord'
#      Exclude=@('Windows.Defender*', '{{exceptions}}') }
# Exclude öğesi metin ya da (parametreden gelen) metin dizisi olabilir; düzleştirilir. Hedef, uygulama anında var olan alt
# anahtarlardır: yeni anahtar oluşturmaz, sonradan eklenen anahtar bir sonraki çalıştırmada yakalanır.
# Undo: snapshot'taki her alt anahtarın değeri eski haline döner (önceden yoksa silinir); arada silinmiş anahtar yeniden açılmaz.
# İsteğe bağlı süzgeçler (Faz 7; ör. ekran kartı sınıf anahtarı):
#   Include=@('[0-9][0-9][0-9][0-9]')                yalnız adı bu -like kalıplarından birine uyan alt anahtarlar
#   Match=@{ Name='ProviderName'; Like=@('NVIDIA*') } yalnız bu değeri kalıba uyan alt anahtarlar (değer yoksa hedef değil)
#   SubKey='UMD'                                     hedef <Path>\<alt>\<SubKey> (yalnız varsa; Match yine <alt>'ta bakılır)

class RegistryEachAction : ActionBase {
    RegistryEachAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Path', 'Name', 'Value', 'Kind', 'Exclude', 'Include', 'Match', 'SubKey'))
        # Path / Name / Value / Kind kuralları RegistryAction ile aynı (Ensure yok: her zaman yazar).
        $core = @{ Type = 'Registry' }
        foreach ($k in @('Path', 'Name', 'Value', 'Kind')) { if ($Def.Contains($k)) { $core[$k] = $Def[$k] } }
        foreach ($m in [RegistryAction]::Validate($core)) { $e.Add($m) }
        if ($Def.Contains('Exclude') -and -not (Test-FaiHasPlaceholder $Def['Exclude'])) {
            # Parametre açılınca öğe metin dizisi olabilir: bir düzey düzleştirilir (Patterns ile aynı).
            $flat = @(foreach ($item in @($Def['Exclude'])) { foreach ($p in @($item)) { $p } })
            if (-not (Test-FaiIsList $Def['Exclude']) -or -not [ActionBase]::IsTextList($flat)) { $e.Add('Exclude: must be a non-empty list of text (-like patterns)') }
        }
        if ($Def.Contains('Include') -and -not [ActionBase]::IsTextList($Def['Include'])) { $e.Add('Include: must be a non-empty list of text (-like patterns)') }
        if ($Def.Contains('SubKey')) {
            $sk = $Def['SubKey']
            if ($sk -isnot [string] -or [string]::IsNullOrWhiteSpace($sk) -or $sk.StartsWith('\') -or $sk.EndsWith('\')) { $e.Add('SubKey: must be a relative key path (e.g. UMD)') }
        }
        if ($Def.Contains('Match')) {
            $mt = $Def['Match']
            if ($mt -isnot [System.Collections.IDictionary]) { $e.Add('Match: must be @{ Name=''value name''; Like=@(''pattern'') }') }
            else {
                foreach ($m in (Get-FaiUnknownKeyError $mt @('Name', 'Like'))) { $e.Add('Match.' + $m) }
                if (-not $mt.Contains('Name') -or $mt['Name'] -isnot [string] -or [string]::IsNullOrWhiteSpace($mt['Name'])) { $e.Add('Match.Name: must be non-empty text') }
                $like = @()
                if ($mt.Contains('Like')) { $like = @($mt['Like']) }
                $bad = @($like | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) })
                if ($like.Count -eq 0 -or $bad.Count -gt 0) { $e.Add('Match.Like: must be non-empty text or a list of text (-like patterns)') }
            }
        }
        return $e.ToArray()
    }

    # Düzleştirilmiş Exclude kalıpları.
    [string[]] Patterns() {
        $out = New-Object 'System.Collections.Generic.List[string]'
        if (-not $this.Definition.ContainsKey('Exclude')) { return $out.ToArray() }
        foreach ($item in @($this.Definition['Exclude'])) {
            foreach ($p in @($item)) { if ($p -is [string] -and $p.Trim()) { $out.Add($p.Trim()) } }
        }
        return $out.ToArray()
    }

    [bool] IsExcluded([string] $KeyName) {
        foreach ($p in $this.Patterns()) { if ($KeyName -like $p) { return $true } }
        return $false
    }

    [bool] IsIncluded([string] $KeyName) {
        if (-not $this.Definition.ContainsKey('Include')) { return $true }
        foreach ($p in @($this.Definition['Include'])) { if ($KeyName -like [string]$p) { return $true } }
        return $false
    }

    # Alt anahtarın kendi yolu (Match buradan okunur).
    [string] ItemPath([string] $KeyName) { return ('{0}\{1}' -f ([string]$this.Definition['Path']).TrimEnd('\'), $KeyName) }

    # Değerin yazıldığı yol: alt anahtar ya da (SubKey varsa) onun altındaki anahtar.
    [string] KeyPath([string] $KeyName) {
        $p = $this.ItemPath($KeyName)
        if ($this.Definition.ContainsKey('SubKey')) { $p = '{0}\{1}' -f $p, ([string]$this.Definition['SubKey']) }
        return $p
    }

    [bool] IsMatch([ExecutionContext] $Ctx, [string] $KeyName) {
        if (-not $this.Definition.ContainsKey('Match')) { return $true }
        $mt = $this.Definition['Match']
        $p = $this.ItemPath($KeyName)
        $name = [string]$mt['Name']
        if (-not $Ctx.Registry.ValueExists($p, $name)) { return $false }
        $v = [string]$Ctx.Registry.GetValue($p, $name)
        foreach ($pat in @($mt['Like'])) { if ($v -like [string]$pat) { return $true } }
        return $false
    }

    # Süzgeçlerden (Include, Exclude, Match, SubKey varlığı) geçen alt anahtar adları (salt okunur).
    [string[]] Targets([ExecutionContext] $Ctx) {
        $out = New-Object 'System.Collections.Generic.List[string]'
        foreach ($n in @($Ctx.Registry.GetSubKeyNames([string]$this.Definition['Path']))) {
            if (-not $n -or $this.IsExcluded($n) -or -not $this.IsIncluded($n)) { continue }
            if (-not $this.IsMatch($Ctx, $n)) { continue }
            if ($this.Definition.ContainsKey('SubKey') -and -not $Ctx.Registry.KeyExists($this.KeyPath($n))) { continue }
            $out.Add($n)
        }
        return $out.ToArray()
    }

    # Değeri hedeften farklı olan alt anahtarlar (salt okunur).
    [string[]] Pending([ExecutionContext] $Ctx) {
        $name = [string]$this.Definition['Name']
        $kind = [string]$this.Definition['Kind']
        $want = ConvertTo-FaiRegistryValue -Value $this.Definition['Value'] -Kind $kind
        $out = New-Object 'System.Collections.Generic.List[string]'
        foreach ($k in $this.Targets($Ctx)) {
            $p = $this.KeyPath($k)
            $ok = $Ctx.Registry.ValueExists($p, $name) -and $Ctx.Registry.GetValueKind($p, $name) -eq $kind -and
            (Test-FaiValueEqual -Left $Ctx.Registry.GetValue($p, $name) -Right $want)
            if (-not $ok) { $out.Add($k) }
        }
        return $out.ToArray()
    }

    [bool] Test([ExecutionContext] $Ctx) { return (@($this.Pending($Ctx)).Count -eq 0) }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        $name = [string]$this.Definition['Name']
        $entries = New-Object System.Collections.ArrayList
        foreach ($k in $this.Targets($Ctx)) {
            $p = $this.KeyPath($k)
            if ($Ctx.Registry.ValueExists($p, $name)) {
                $vk = $Ctx.Registry.GetValueKind($p, $name)
                $raw = $null
                if ([RegistryAction]::Kinds() -cnotcontains $vk) { $raw = $Ctx.Registry.GetRawValue($p, $name) }
                if ($null -ne $raw) {
                    $entry = [RegistryAction]::RawSnapshot($raw)
                    $entry['Key'] = $k
                    [void]$entries.Add($entry)
                }
                else { [void]$entries.Add(@{ Key = $k; Exists = $true; Value = $Ctx.Registry.GetValue($p, $name); Kind = $vk }) }
            }
            else { [void]$entries.Add(@{ Key = $k; Exists = $false }) }
        }
        return @{ Keys = $entries.ToArray() }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        $name = [string]$this.Definition['Name']
        $kind = [string]$this.Definition['Kind']
        $value = ConvertTo-FaiRegistryValue -Value $this.Definition['Value'] -Kind $kind
        foreach ($k in $this.Pending($Ctx)) { $Ctx.Registry.SetValue($this.KeyPath($k), $name, $value, $kind) }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $name = [string]$this.Definition['Name']
        foreach ($entry in @($Snapshot['Keys'])) {
            if ($null -eq $entry) { continue }
            $p = $this.KeyPath([string]$entry['Key'])
            if (-not $Ctx.Registry.KeyExists($p)) { continue }
            if ($entry['Exists'] -and [string]$entry['Kind'] -ceq 'Raw') {
                $Ctx.Registry.SetRawValue($p, $name, [int]$entry['RawType'], [RegistryAction]::SnapshotBytes($entry['Bytes']))
            }
            elseif ($entry['Exists']) {
                $kind = [string]$entry['Kind']
                $Ctx.Registry.SetValue($p, $name, (ConvertTo-FaiRegistryValue -Value $entry['Value'] -Kind $kind), $kind)
            }
            elseif ($Ctx.Registry.ValueExists($p, $name)) { $Ctx.Registry.DeleteValue($p, $name) }
        }
    }

    [string] Describe() {
        $v = (@($this.Definition['Value']) | ForEach-Object { [string]$_ }) -join ','
        $sub = ''
        if ($this.Definition.ContainsKey('SubKey')) { $sub = '\' + [string]$this.Definition['SubKey'] }
        $text = 'Registry: {0}\*{1}\{2} = {3} ({4})' -f ([string]$this.Definition['Path']).TrimEnd('\'), $sub, $this.Definition['Name'], $v, $this.Definition['Kind']
        if ($this.Definition.ContainsKey('Include')) { $text += ' — only: ' + (@($this.Definition['Include']) -join ', ') }
        if ($this.Definition.ContainsKey('Match')) { $text += (' — {0}: {1}' -f $this.Definition['Match']['Name'], (@($this.Definition['Match']['Like']) -join ' / ')) }
        $pats = $this.Patterns()
        if ($pats.Count -gt 0) { $text += ' — excluding: ' + ($pats -join ', ') }
        return $text
    }

    [string] Preview([ExecutionContext] $Ctx) {
        $pending = @($this.Pending($Ctx))
        $shown = @($pending | Select-Object -First 8)
        $list = $shown -join ', '
        if ($pending.Count -gt $shown.Count) { $list += (', … +{0}' -f ($pending.Count - $shown.Count)) }
        return ('{0} [will change {1} subkeys: {2}]' -f $this.Describe(), $pending.Count, $list)
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $keys = @($Snapshot['Keys'] | Where-Object { $null -ne $_ })
        $del = @($keys | Where-Object { -not $_['Exists'] }).Count
        $write = $keys.Count - $del
        return ('Registry: {0}\*\{1} — {2} keys; on revert the previous value is restored on {3} keys, the value is deleted on {4} keys' -f ([string]$this.Definition['Path']).TrimEnd('\'), $this.Definition['Name'], $keys.Count, $write, $del)
    }
}

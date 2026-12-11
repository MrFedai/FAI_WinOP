#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# Katalog denetimi (tweaks/):
#   (a) çakışma: iki tweak aynı hedefe farklı değer yazamaz; aynı değeri yazan çiftler bilinen istisnalar listesinde olmalı.
#   (b) kullanıcı bağlamı: kayıt defteri değeri veri klasörünün kökündeki dosyayı gösteremez (kökü yalnız yönetici okur;
#       shared\ altı serbest) ve hiçbir tweak'te sabit 'C:\ProgramData' yolu kalmaz.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')
    $script:TweakRoot = Join-Path $script:FaiRepoRoot 'tweaks'
    $script:Catalog = Import-FaiTweakCatalog -Path $script:TweakRoot

    # Aynı hedefe AYNI değeri yazan, bilerek bırakılan çiftler: '<hedef> :: <tweak> + <tweak>'.
    # Bugün katalogda böyle çift yok.
    $script:KnownSame = @()

    function ConvertTo-LintPath([string] $Path) {
        return ($Path.ToLowerInvariant().TrimEnd('\') -replace '^c:\\programdata(?=\\|$)', '%programdata%')
    }

    # Eylemin yazdığı hedef + değer imzası; hedefi olmayan tür ya da parametreli değer için $null.
    function Get-LintWrite([hashtable] $Def) {
        $fields = @()
        switch ([string]$Def['Type']) {
            { $_ -in @('Registry', 'RegistryEach') } {
                $target = 'registry ' + (ConvertTo-LintPath $Def['Path']) + ' | ' + ([string]$Def['Name']).ToLowerInvariant()
                $fields = @('Ensure', 'Kind', 'Value')
            }
            'Service' {
                $target = 'service ' + ([string]$Def['Name']).ToLowerInvariant()
                $fields = @('StartType', 'State')
            }
            'ScheduledTask' {
                $target = 'task ' + ([string]$Def['Path']).ToLowerInvariant()
                $fields = @('State')
            }
            { $_ -in @('File', 'SolidImage') } {
                # SolidImage Directory kipi dosya yolu vermez.
                if (-not $Def.ContainsKey('Path')) { return $null }
                $target = 'file ' + (ConvertTo-LintPath $Def['Path'])
                $fields = @('Ensure', 'Content', 'Base64', 'Encoding', 'Color', 'Width', 'Height')
            }
            default { return $null }
        }
        $parts = New-Object 'System.Collections.Generic.List[string]'
        foreach ($f in $fields) {
            if (-not $Def.ContainsKey($f)) { continue }
            if (Test-FaiHasPlaceholder $Def[$f]) { return $null }
            $parts.Add(('{0}={1}' -f $f, (@($Def[$f]) -join ',')))
        }
        return @{ Target = $target; Value = ($parts -join ';') }
    }

    # Birden çok tweak'in yazdığı hedefler: Different (kırmızı) ve Same (istisna listesiyle karşılaştırılır).
    function Get-LintConflict([hashtable] $Catalog) {
        $writes = @{}
        foreach ($id in @($Catalog.Keys | Sort-Object)) {
            foreach ($def in $Catalog[$id].ActionDefs) {
                $w = Get-LintWrite $def
                if ($null -eq $w) { continue }
                if (-not $writes.ContainsKey($w.Target)) { $writes[$w.Target] = New-Object System.Collections.ArrayList }
                [void]$writes[$w.Target].Add(@{ Id = $id; Value = $w.Value })
            }
        }
        $different = New-Object 'System.Collections.Generic.List[string]'
        $same = New-Object 'System.Collections.Generic.List[string]'
        foreach ($target in @($writes.Keys | Sort-Object)) {
            $list = $writes[$target]
            for ($i = 0; $i -lt $list.Count; $i++) {
                for ($j = $i + 1; $j -lt $list.Count; $j++) {
                    if ($list[$i].Id -eq $list[$j].Id) { continue }
                    $pair = '{0} :: {1} + {2}' -f $target, $list[$i].Id, $list[$j].Id
                    if ($list[$i].Value -ceq $list[$j].Value) { $same.Add($pair) }
                    else { $different.Add(('{0} ({1} / {2})' -f $pair, $list[$i].Value, $list[$j].Value)) }
                }
            }
        }
        return @{ Different = @($different | Sort-Object -Unique); Same = @($same | Sort-Object -Unique) }
    }

    # Veri klasörünün kökündeki dosyayı gösteren String / ExpandString değerleri.
    function Get-LintRootFileRef([hashtable] $Catalog) {
        # Klasörden sonraki ilk parçanın ardından '\' gelmiyorsa o parça kökteki dosyadır (shared\... eşleşmez).
        $pattern = '(?i)(%ProgramData%|C:\\ProgramData)\\FAI_WinOP\\[^\\"\s,;]+(?![^"\s,;])'
        foreach ($id in @($Catalog.Keys | Sort-Object)) {
            foreach ($def in $Catalog[$id].ActionDefs) {
                if (@('Registry', 'RegistryEach') -notcontains $def['Type']) { continue }
                if (@('String', 'ExpandString') -notcontains $def['Kind']) { continue }
                if ([string]$def['Value'] -match $pattern) { '{0} :: {1}\{2} = {3}' -f $id, $def['Path'], $def['Name'], $def['Value'] }
            }
        }
    }

    # Sabit 'C:\ProgramData' geçen tweak dosyası satırları (açıklama dahil).
    function Get-LintHardPath([string] $Root) {
        Get-ChildItem -LiteralPath $Root -Recurse -File -Filter '*.psd1' |
            Select-String -SimpleMatch -Pattern 'C:\ProgramData' |
            ForEach-Object { '{0}:{1}' -f $_.Filename, $_.LineNumber }
    }
}

Describe 'Katalog denetimi: çakışma' {
    It 'iki tweak aynı hedefe farklı değer yazmıyor' {
        @((Get-LintConflict $script:Catalog).Different) -join "`n" | Should -BeNullOrEmpty
    }

    It 'aynı değeri yazan çiftler bilinen istisnalarla birebir' {
        $found = @((Get-LintConflict $script:Catalog).Same) -join "`n"
        $known = @($script:KnownSame | Sort-Object -Unique) -join "`n"
        $found | Should -BeExactly $known -Because 'yeni çift ya düzeltilir ya da KnownSame''e eklenir; kalkan çift listeden silinir'
    }
}

Describe 'Katalog denetimi: kullanıcı bağlamı' {
    It 'kayıt defteri değeri veri klasörünün kökündeki dosyayı göstermiyor' {
        @(Get-LintRootFileRef $script:Catalog) -join "`n" | Should -BeNullOrEmpty
    }

    It 'tweak''lerde sabit C:\ProgramData yolu yok' {
        @(Get-LintHardPath $script:TweakRoot) -join "`n" | Should -BeNullOrEmpty
    }
}

Describe 'Katalog denetimi kötü kataloğu yakalıyor' {
    BeforeAll {
        $script:BadRoot = Join-Path $TestDrive 'bad-tweaks'
        New-Item -ItemType Directory -Path $script:BadRoot -Force | Out-Null
        function Add-BadTweak([string] $Name, [string] $Actions) {
            $text = "@{ Id = 'bad.$Name'; Title = 't'; Description = 'd'; Category = 'bad'; Risk = 'Safe'`n Actions = @(`n$Actions`n) }"
            Set-Content -LiteralPath (Join-Path $script:BadRoot "$Name.psd1") -Value $text -Encoding UTF8
        }
        Add-BadTweak 'a' @'
@{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'Clash'; Value = 0; Kind = 'DWord' }
@{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'Twin'; Value = 1; Kind = 'DWord' }
@{ Type = 'Service'; Name = 'Svc'; StartType = 'Disabled' }
@{ Type = 'ScheduledTask'; Path = '\A\B'; State = 'Disabled' }
@{ Type = 'File'; Path = '%ProgramData%\x.txt'; Content = 'a' }
@{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\T'; Name = 'Root'; Value = '%ProgramData%\FAI_WinOP\Black.png'; Kind = 'String' }
@{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\T'; Name = 'Cmd'; Value = '"ps.exe" -File "C:\ProgramData\FAI_WinOP\x.ps1" "%1"'; Kind = 'ExpandString' }
@{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\T'; Name = 'Ok'; Value = '%ProgramData%\FAI_WinOP\shared\Black.png'; Kind = 'String' }
'@
        Add-BadTweak 'b' @'
@{ Type = 'RegistryEach'; Path = 'hkcu:\software\t'; Name = 'clash'; Value = 1; Kind = 'DWord' }
@{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'Twin'; Value = 1; Kind = 'DWord' }
@{ Type = 'Service'; Name = 'svc'; StartType = 'Manual' }
@{ Type = 'ScheduledTask'; Path = '\A\B'; State = 'Enabled' }
@{ Type = 'File'; Path = 'C:\ProgramData\x.txt'; Ensure = 'Absent' }
'@
        $script:Bad = Import-FaiTweakCatalog -Path $script:BadRoot
    }

    It 'farklı değer yazan Registry / Service / ScheduledTask / File hedefleri' {
        $c = Get-LintConflict $script:Bad
        @($c.Different).Count | Should -Be 4 -Because (@($c.Different) -join "`n")
        @($c.Same) | Should -Be @('registry hkcu:\software\t | twin :: bad.a + bad.b')
    }

    It 'veri kökündeki dosyayı gösteren değer yakalanır, shared\ serbest' {
        $refs = @(Get-LintRootFileRef $script:Bad)
        $refs.Count | Should -Be 2 -Because ($refs -join "`n")
        $refs -join "`n" | Should -Not -Match '\\Ok '
    }

    It 'sabit C:\ProgramData yolu yakalanır' {
        @(Get-LintHardPath $script:BadRoot).Count | Should -Be 2
    }

    It 'parametreli değer çakışma sayılmaz' {
        $fake = @{
            'x.a' = [pscustomobject]@{ ActionDefs = @(@{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'P'; Value = '{{p}}'; Kind = 'DWord' }) }
            'x.b' = [pscustomobject]@{ ActionDefs = @(@{ Type = 'Registry'; Path = 'HKCU:\Software\T'; Name = 'P'; Value = 1; Kind = 'DWord' }) }
        }
        $c = Get-LintConflict $fake
        @($c.Different).Count | Should -Be 0
        @($c.Same).Count | Should -Be 0
    }
}

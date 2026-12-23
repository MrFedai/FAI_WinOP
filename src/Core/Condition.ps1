# Koşul: tweak'in bu makinede uygulanıp uygulanmayacağını belirler (ISystemInfoProvider üzerinden, salt okunur).
#
# Tweak dosyasında yazım:
#   'IsLaptop'  'HasNvidia'  'HasAmdGpu'  'HasIntelGpu'      mantıksal koşullar
#   @{ Not = 'IsLaptop' }                                     olumsuzlama (yalnız mantıksal koşul adı)
#   @{ Edition = 'Pro' }  @{ Edition = @('Pro','Enterprise') } sürüm adı (büyük/küçük harf duyarsız)
#   @{ MinBuild = 22621 }  @{ MinRamGB = 16 }                 alt sınır (>=)

class Condition {
    [string] $Name
    [object] $Value
    [bool] $Negate = $false

    Condition() { }

    static [string[]] BooleanNames() { return [string[]]@('IsLaptop', 'HasNvidia', 'HasAmdGpu', 'HasIntelGpu') }
    static [string[]] ValuedNames() { return [string[]]@('Edition', 'MinBuild', 'MinRamGB') }

    # Ham tanım için hata iletileri (boşsa geçerli).
    static [string[]] Validate([object] $Raw) {
        $errors = New-Object 'System.Collections.Generic.List[string]'
        if ($Raw -is [string]) {
            if ([Condition]::BooleanNames() -notcontains $Raw) {
                $errors.Add("unknown condition '$Raw' (known: " + ([Condition]::BooleanNames() -join ', ') + ')')
            }
            return $errors.ToArray()
        }
        if ($Raw -isnot [System.Collections.IDictionary]) {
            $errors.Add('condition must be a string or a single-key hashtable')
            return $errors.ToArray()
        }
        $keys = @($Raw.Keys)
        if ($keys.Count -ne 1) {
            $errors.Add('condition hashtable must have exactly one key')
            return $errors.ToArray()
        }
        $key = [string]$keys[0]
        $val = $Raw[$keys[0]]
        switch ($key) {
            'Not' {
                if ($val -isnot [string] -or [Condition]::BooleanNames() -notcontains $val) {
                    $errors.Add("Not takes only a boolean condition name (" + ([Condition]::BooleanNames() -join ', ') + ')')
                }
            }
            'Edition' {
                $items = @($val)
                if ($items.Count -eq 0 -or @($items | Where-Object { $_ -isnot [string] -or -not $_ }).Count -gt 0) {
                    $errors.Add('Edition must be a string or an array of strings')
                }
            }
            { $_ -eq 'MinBuild' -or $_ -eq 'MinRamGB' } {
                $isNumber = $val -is [int] -or $val -is [long] -or $val -is [double] -or $val -is [decimal]
                if (-not $isNumber -or $val -lt 0) { $errors.Add("$key must be zero or a positive number") }
            }
            default {
                $errors.Add("unknown condition key '$key' (known: Not, " + ([Condition]::ValuedNames() -join ', ') + ')')
            }
        }
        return $errors.ToArray()
    }

    static [Condition] Parse([object] $Raw) {
        $errors = [Condition]::Validate($Raw)
        if ($errors.Count -gt 0) { throw ('Invalid condition: ' + ($errors -join '; ')) }
        $c = [Condition]::new()
        if ($Raw -is [string]) {
            $c.Name = $Raw
            return $c
        }
        $key = [string]@($Raw.Keys)[0]
        $val = $Raw[$key]
        if ($key -eq 'Not') {
            $c.Name = [string]$val
            $c.Negate = $true
        }
        else {
            $c.Name = $key
            $c.Value = $val
        }
        return $c
    }

    [bool] Test([ISystemInfoProvider] $Sys) {
        $result = $false
        switch ($this.Name) {
            'IsLaptop' { $result = $Sys.IsLaptop() }
            'HasNvidia' { $result = $Sys.HasNvidia() }
            'HasAmdGpu' { $result = $Sys.HasAmdGpu() }
            'HasIntelGpu' { $result = $Sys.HasIntelGpu() }
            'Edition' {
                $edition = $Sys.GetEdition()
                foreach ($want in @($this.Value)) {
                    if ([string]::Equals([string]$want, $edition, [System.StringComparison]::OrdinalIgnoreCase)) { $result = $true }
                }
            }
            'MinBuild' { $result = ($Sys.GetBuild() -ge [int]$this.Value) }
            'MinRamGB' { $result = ($Sys.GetRamGB() -ge [double]$this.Value) }
            default { throw "Unknown condition: $($this.Name)" }
        }
        if ($this.Negate) { return (-not $result) }
        return $result
    }

    # Gerekeni söyleyen metin, makineden bağımsız ('needs an NVIDIA GPU'): menü (Explain) ve PROFILES.md aynı kaynaktan.
    [string] Requirement() {
        switch ($this.Name) {
            'IsLaptop' { if ($this.Negate) { return 'not for laptops' }; return 'needs a laptop' }
            'HasNvidia' { if ($this.Negate) { return 'not for PCs with an NVIDIA GPU' }; return 'needs an NVIDIA GPU' }
            'HasAmdGpu' { if ($this.Negate) { return 'not for PCs with an AMD GPU' }; return 'needs an AMD GPU' }
            'HasIntelGpu' { if ($this.Negate) { return 'not for PCs with an Intel GPU' }; return 'needs an Intel GPU' }
            'Edition' {
                $want = @(@($this.Value) | ForEach-Object { [Condition]::EditionName([string]$_) })
                return ('needs Windows {0}' -f ($want -join ' or '))
            }
            'MinBuild' { return ('needs Windows build {0} or newer' -f $this.Value) }
            'MinRamGB' { return ('needs at least {0} GB RAM' -f $this.Value) }
        }
        return $this.Describe()
    }

    # Koşul sağlanmadığında kullanıcıya gösterilen metin: gerekeni ve olanı söyler ('needs Windows Home (this is Pro)').
    [string] Explain([ISystemInfoProvider] $Sys) {
        $text = $this.Requirement()
        switch ($this.Name) {
            'Edition' { return ('{0} (this is {1})' -f $text, [Condition]::EditionName($Sys.GetEdition())) }
            'MinBuild' { return ('{0} (this is {1})' -f $text, $Sys.GetBuild()) }
            'MinRamGB' { return ('{0} (this PC has {1} GB)' -f $text, [Math]::Round($Sys.GetRamGB(), 1)) }
        }
        return $text
    }

    # Sürüm kodunu (Core = Home) menü metnine uygun ada çevirir.
    static [string] EditionName([string] $Edition) {
        if ([string]::Equals($Edition, 'Core', [System.StringComparison]::OrdinalIgnoreCase)) { return 'Home' }
        return $Edition
    }

    [string] Describe() {
        $text = $this.Name
        if ($null -ne $this.Value) { $text = '{0} {1}' -f $this.Name, (@($this.Value) -join '/') }
        if ($this.Negate) { $text = 'not: ' + $text }
        return $text
    }
}

# Rapor: motorun her tweak için ne yaptığını (ya da yapacağını) toplar ve okunabilir metne çevirir.
#
# Durumlar:
#   Applied   uygulandı          Planned  önizleme (-DryRun): uygulanacak
#   UpToDate  zaten uygun        Skipped  atlandı (koşul / risk / onay)
#   Failed    hata               Reverted geri alındı (-Undo)
#   Partial   uygulandı ama doğrulama tutmadı (hata sayılmaz; neden Reason'da)

class ReportItem {
    [string] $TweakId
    [string] $Title
    [string] $Status
    [string] $Reason
    [string[]] $Lines

    ReportItem([string] $TweakId, [string] $Title, [string] $Status, [string] $Reason, [string[]] $Lines) {
        $this.TweakId = $TweakId
        $this.Title = $Title
        $this.Status = $Status
        $this.Reason = $Reason
        $this.Lines = $Lines
    }
}

class Reporter {
    [System.Collections.ArrayList] $Items = (New-Object System.Collections.ArrayList)
    [string] $Heading = 'Rapor'

    Reporter() { }

    [ReportItem] Add([string] $TweakId, [string] $Title, [string] $Status, [string] $Reason, [string[]] $Lines) {
        $item = [ReportItem]::new($TweakId, $Title, $Status, $Reason, $Lines)
        [void]$this.Items.Add($item)
        return $item
    }

    [int] Count([string] $Status) {
        $n = 0
        foreach ($i in $this.Items) { if ($i.Status -eq $Status) { $n++ } }
        return $n
    }

    [ReportItem] Find([string] $TweakId) {
        foreach ($i in $this.Items) { if ($i.TweakId -eq $TweakId) { return $i } }
        return $null
    }

    [bool] HasFailures() { return ($this.Count('Failed') -gt 0) }

    static [string] StatusLabel([string] $Status) {
        $label = $Status
        switch ($Status) {
            'Applied' { $label = 'APPLIED' }
            'Partial' { $label = 'PARTIAL' }
            'Planned' { $label = 'PREVIEW' }
            'UpToDate' { $label = 'ALREADY SET' }
            'Skipped' { $label = 'SKIPPED' }
            'Failed' { $label = 'ERROR' }
            'Reverted' { $label = 'REVERTED' }
        }
        return $label
    }

    # Tam metin (günlük): başlık, her kayıt ve işlem satırları, özet.
    [string] Render() {
        $nl = [Environment]::NewLine
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append($this.Heading + $nl)
        foreach ($line in $this.ItemLines($true)) { [void]$sb.Append($line['Text'] + $nl) }
        [void]$sb.Append($this.Summary() + $nl)
        return $sb.ToString()
    }

    # Kayıt satırları: @{ Text; Status } (Status renk için; işlem ayrıntısında boş).
    # Detailed (günlük, -Verbose): her kayıt ve işlem satırları. Değilse (ekran) tweak başına tek satır: 'zaten uygun'lar
    # yalnız özetteki sayıda; bir tweak'in aynı durum ve nedenli kayıtları (-Undo: eylem başına kayıt) tek satır.
    [object[]] ItemLines([bool] $Detailed) {
        $out = New-Object 'System.Collections.Generic.List[object]'
        $seen = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($i in $this.Items) {
            $title = $i.Title
            if (-not $Detailed) {
                if ($i.Status -eq 'UpToDate') { continue }
                if (-not $seen.Add(('{0}|{1}|{2}' -f $i.TweakId, $i.Status, $i.Reason))) { continue }
                # -Undo kayıtlarının başlığı eylem sırasıdır; tek satırda anlamı yok.
                if ($title -match '^action \d+') { $title = '' }
            }
            $line = '  [{0}] {1}' -f [Reporter]::StatusLabel($i.Status), $i.TweakId
            if ($title) { $line += ' — ' + $title }
            if ($i.Reason) { $line += ' (' + $i.Reason + ')' }
            if (-not $Detailed) { $line = $line -replace '\s*[\r\n]+\s*', ' ' }
            $out.Add(@{ Text = $line; Status = $i.Status })
            if ($Detailed) {
                foreach ($l in $i.Lines) { $out.Add(@{ Text = '      · ' + $l; Status = '' }) }
            }
        }
        return $out.ToArray()
    }

    [string] Summary() {
        $parts = New-Object 'System.Collections.Generic.List[string]'
        foreach ($s in @('Applied', 'Partial', 'Planned', 'UpToDate', 'Skipped', 'Failed', 'Reverted')) {
            $n = $this.Count($s)
            if ($n -gt 0) { $parts.Add(('{0}: {1}' -f [Reporter]::StatusLabel($s), $n)) }
        }
        if ($parts.Count -eq 0) { return 'Summary: no entries' }
        return 'Summary: ' + ($parts -join ' · ')
    }
}

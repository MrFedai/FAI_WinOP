# Ortak liste bileşeni (tuşla gezinme): tek seçim (bölüm listesi: Enter girer) ve çok seçim (Space işaretler,
# Enter onaylar). Ekrana yazma ve tuş okuma yalnız IPromptProvider'dan (testte FakePromptProvider kuyruğu / ekran kaydı).
#   ↑↓ gezin (devre dışı satır atlanır), PageUp/PageDown/Home/End, Space işaretle (çok seçim), a hepsi, n hiçbiri,
#   i ayrıntı aç/kapa, Enter onayla / gir, Esc geri (iptal). Girdi biterse ('') iptal sayılır (güvenli varsayılan); Result.InputEnded Esc'ten ayırır.
#   IgnoreEscape: Esc hiçbir şey yapmaz (ana ekran; çıkış yalnız Ctrl+C), girdi bitişi yine kapatır.
# Pencereden uzun liste kayar; kapanınca liste silinir, tek satır sonuç kalır (KeepResultLine).
# Etkileşimli değilse (IsInteractive $false) hiçbir şey çizmez, Status = 'NotInteractive' döner: çağıran ReadLine'a düşer.
# ReturnKeys: Enter gibi listeyi 'Ok' ile kapatan ek tuşlar (ör. ana ekranda Space); hangi tuşla kapandığı Result.Key'de.
# Satır nesneleri (ListPickerItem) çağıranda kalır: aynı liste yeniden gösterilince işaretler korunur
# (iptalde RevertOnCancel ise gösterim öncesine döner).

class ListPickerItem {
    [string] $Id = ''
    [string] $Label = ''
    # 'i' ile açılan ayrıntı metni (sarılır).
    [string] $Detail = ''
    # Satır sonuna gri ek (ör. neden seçilemez, kaç öğe seçili).
    [string] $Note = ''
    # Satır rengi (ConsoleColor adı) ya da '' (varsayılan). İmleç satırı ve devre dışı satır kendi rengini alır.
    [string] $Color = ''
    # Gri, seçilemez: imleç üzerine gelmez, işaretlenmez, sonuçta yer almaz.
    [bool] $Disabled = $false
    [bool] $Checked = $false
    # Çağıranın serbest verisi (ör. tweak / bölüm nesnesi).
    [object] $Tag = $null

    ListPickerItem() { }
    ListPickerItem([string] $Id, [string] $Label) {
        $this.Id = $Id
        $this.Label = $Label
    }
}

class ListPickerResult {
    # 'Ok' (Enter) | 'Cancelled' (Esc / girdi bitti) | 'NotInteractive' (çizilmedi)
    [string] $Status = 'Cancelled'
    # İmlecin durduğu satır (tek seçimde seçilen); seçilebilir satır yoksa -1.
    [int] $Index = -1
    [string] $Id = ''
    # Çok seçim: işaretli ve devre dışı olmayan satırlar, liste sırasıyla.
    [string[]] $SelectedIds = @()
    [int[]] $SelectedIndexes = @()
    # Listeyi kapatan tuş ('Enter' ya da ReturnKeys'ten biri); iptalde boş.
    [string] $Key = ''
    # Girdi bitti (EOF / boş tuş): Status 'Cancelled' ama kullanıcı Esc'e basmadı. Çağıran bunu kapanma nedeni sayar.
    [bool] $InputEnded = $false
}

class ListPicker {
    [string] $Title = ''
    [bool] $Multi = $false
    # ListPickerItem listesi.
    [System.Collections.ArrayList] $Items = (New-Object System.Collections.ArrayList)
    # Başlangıç / son imleç satırı (yeniden gösterimde kalınan yerden sürer).
    [int] $Cursor = 0
    # Görünen ilk satır (kaydırma).
    [int] $Top = 0
    [bool] $ShowDetail = $false
    # Boşsa kipe göre varsayılan yardım satırı.
    [string] $Help = ''
    [bool] $KeepResultLine = $true
    [bool] $RevertOnCancel = $true
    # Ayrıntı en çok bu kadar satır.
    [int] $MaxDetailLines = 4
    # Son çizimde görünen satır sayısı (PageUp / PageDown adımı buradan).
    [int] $LastViewport = 1
    # Seçilebilir satırdayken listeyi 'Ok' ile kapatan ek tuşlar (HandleKey adlarıyla, ör. 'Space').
    [string[]] $ReturnKeys = @()
    # Listeyi son kapatan tuş (Result.Key).
    [string] $LastKey = ''
    # $true ise Esc listeyi kapatmaz, hiçbir şey yapmaz (ana ekran: çıkış yalnız Ctrl+C). Girdi bitişi yine kapatır.
    [bool] $IgnoreEscape = $false
    # Son kapanış girdi bitişinden mi (Result.InputEnded).
    [bool] $LastInputEnded = $false

    ListPicker() { }
    ListPicker([string] $Title, [bool] $Multi) {
        $this.Title = $Title
        $this.Multi = $Multi
    }

    [ListPickerItem] Add([string] $Id, [string] $Label) {
        $item = [ListPickerItem]::new($Id, $Label)
        [void]$this.Items.Add($item)
        return $item
    }

    [string] DefaultHelp() {
        if ($this.Multi) { return '↑↓ move · Space mark · a all · n none · i details · Enter confirm · Esc back' }
        return '↑↓ move · Enter open · i details · Esc back'
    }

    [int] SelectedCount() {
        $n = 0
        foreach ($it in $this.Items) { if ($it.Checked -and -not $it.Disabled) { $n++ } }
        return $n
    }

    # --- Gezinme -------------------------------------------------------------------------------------------------

    [bool] IsSelectable([int] $Index) {
        if ($Index -lt 0 -or $Index -ge $this.Items.Count) { return $false }
        return (-not $this.Items[$Index].Disabled)
    }

    [int] FirstSelectable() {
        for ($i = 0; $i -lt $this.Items.Count; $i++) { if ($this.IsSelectable($i)) { return $i } }
        return -1
    }

    [int] LastSelectable() {
        for ($i = $this.Items.Count - 1; $i -ge 0; $i--) { if ($this.IsSelectable($i)) { return $i } }
        return -1
    }

    # From'dan başlayıp Step yönünde ilk seçilebilir satır (From dahil); yoksa -1.
    [int] FindSelectable([int] $From, [int] $Step) {
        $i = $From
        while ($i -ge 0 -and $i -lt $this.Items.Count) {
            if ($this.IsSelectable($i)) { return $i }
            $i += $Step
        }
        return -1
    }

    # İmleci geçerli bir satıra oturtur (devre dışıysa ileri, yoksa geri).
    [void] NormalizeCursor() {
        $c = $this.Cursor
        if ($c -lt 0) { $c = 0 }
        if ($c -ge $this.Items.Count) { $c = $this.Items.Count - 1 }
        $f = $this.FindSelectable($c, 1)
        if ($f -lt 0) { $f = $this.FindSelectable($c, -1) }
        $this.Cursor = $f
    }

    # Delta kadar ilerle; hedef devre dışıysa aynı yönde sonraki seçilebilir, yoksa ters yönde en yakın; sınırda durur.
    [void] Move([int] $Delta) {
        if ($this.Cursor -lt 0 -or $Delta -eq 0) { return }
        $step = 1
        if ($Delta -lt 0) { $step = -1 }
        $target = $this.Cursor + $Delta
        if ($target -lt 0) { $target = 0 }
        if ($target -ge $this.Items.Count) { $target = $this.Items.Count - 1 }
        $f = $this.FindSelectable($target, $step)
        if ($f -lt 0) { $f = $this.FindSelectable($target, -$step) }
        if ($f -ge 0) { $this.Cursor = $f }
    }

    # Görünür satır sayısı: pencere − başlık − ayrıntı − yardım − 1 boş (son satıra yazıp kaydırmamak için).
    [int] ViewportSize([int] $WindowHeight, [int] $DetailLines) {
        $reserved = 2 + $DetailLines
        if ($this.Title) { $reserved++ }
        $size = $WindowHeight - $reserved
        if ($size -lt 1) { $size = 1 }
        if ($size -gt $this.Items.Count) { $size = [Math]::Max(1, $this.Items.Count) }
        return $size
    }

    # İmleci görünür tutar; ilk / son seçilebilir satırdayken öncesindeki / sonrasındaki devre dışı satırlar da görünür.
    [void] EnsureVisible([int] $Size) {
        $maxTop = [Math]::Max(0, $this.Items.Count - $Size)
        if ($this.Cursor -ge 0) {
            if ($this.Cursor -lt $this.Top) { $this.Top = $this.Cursor }
            if ($this.Cursor -ge $this.Top + $Size) { $this.Top = $this.Cursor - $Size + 1 }
            if ($this.Cursor -eq $this.FirstSelectable()) { $this.Top = 0 }
            if ($this.Cursor -eq $this.LastSelectable() -and $this.Cursor -ge $this.Top + $Size - 1) { $this.Top = $maxTop }
        }
        if ($this.Top -gt $maxTop) { $this.Top = $maxTop }
        if ($this.Top -lt 0) { $this.Top = 0 }
    }

    # Tuşu uygular: '' (sürüyor), 'Ok' ya da 'Cancelled'. PageSize: PageUp / PageDown adımı.
    [string] HandleKey([string] $Key, [int] $PageSize) {
        if ($Key -and $this.ReturnKeys -ccontains $Key -and $this.IsSelectable($this.Cursor)) {
            $this.LastKey = $Key
            return 'Ok'
        }
        switch -CaseSensitive ($Key) {
            'Up' { $this.Move(-1) }
            'Down' { $this.Move(1) }
            'PageUp' { $this.Move(0 - [Math]::Max(1, $PageSize)) }
            'PageDown' { $this.Move([Math]::Max(1, $PageSize)) }
            'Home' { $f = $this.FirstSelectable(); if ($f -ge 0) { $this.Cursor = $f } }
            'End' { $l = $this.LastSelectable(); if ($l -ge 0) { $this.Cursor = $l } }
            'Space' {
                if ($this.Multi -and $this.IsSelectable($this.Cursor)) {
                    $it = $this.Items[$this.Cursor]
                    $it.Checked = -not $it.Checked
                }
            }
            'a' { if ($this.Multi) { foreach ($it in $this.Items) { if (-not $it.Disabled) { $it.Checked = $true } } } }
            'n' { if ($this.Multi) { foreach ($it in $this.Items) { if (-not $it.Disabled) { $it.Checked = $false } } } }
            'i' { $this.ShowDetail = -not $this.ShowDetail }
            'Enter' {
                # Tek seçimde seçilebilir satır yoksa Enter bir şey yapmaz (yalnız Esc çıkar).
                if ($this.Multi -or $this.Cursor -ge 0) {
                    $this.LastKey = 'Enter'
                    return 'Ok'
                }
            }
            'Escape' { if (-not $this.IgnoreEscape) { return 'Cancelled' } }
            '' { $this.LastInputEnded = $true; return 'Cancelled' }
        }
        return ''
    }

    # --- Çizim ---------------------------------------------------------------------------------------------------

    static [string] Fit([string] $Text, [int] $Width) {
        if ($Width -lt 2) { $Width = 2 }
        if ($Text.Length -le $Width) { return $Text }
        return $Text.Substring(0, $Width - 1) + '…'
    }

    # Kelime sınırından sarar; en çok MaxLines satır (fazlası '…' ile kesilir).
    static [string[]] Wrap([string] $Text, [int] $Width, [int] $MaxLines) {
        $out = New-Object 'System.Collections.Generic.List[string]'
        if ($Width -lt 10) { $Width = 10 }
        foreach ($para in ($Text -split "`r?`n")) {
            $line = ''
            foreach ($word in ($para -split ' ')) {
                if ($word -eq '') { continue }
                if ($line -eq '') { $line = $word }
                elseif (($line.Length + 1 + $word.Length) -le $Width) { $line = $line + ' ' + $word }
                else { $out.Add($line); $line = $word }
                while ($line.Length -gt $Width) { $out.Add($line.Substring(0, $Width)); $line = $line.Substring($Width) }
            }
            $out.Add($line)
        }
        if ($out.Count -gt $MaxLines) {
            $cut = $out.GetRange(0, $MaxLines)
            $cut[$MaxLines - 1] = [ListPicker]::Fit($cut[$MaxLines - 1] + ' …', $Width)
            return $cut.ToArray()
        }
        return $out.ToArray()
    }

    hidden [string[]] DetailLines([int] $Width) {
        if (-not $this.ShowDetail) { return @() }
        $text = ''
        if ($this.Cursor -ge 0) { $text = [string]$this.Items[$this.Cursor].Detail }
        if (-not $text) { $text = '(no details)' }
        $lines = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in [ListPicker]::Wrap($text, $Width - 4, $this.MaxDetailLines)) { $lines.Add('    ' + $l) }
        return $lines.ToArray()
    }

    # Ekrana yazılacak satırlar: @{ Text; Color } listesi (başlık, görünen satırlar, ayrıntı, yardım). Top güncellenir.
    [object[]] Render([int] $WindowHeight, [int] $WindowWidth) {
        $width = [Math]::Max(10, $WindowWidth - 1)
        $detail = $this.DetailLines($width)
        $size = $this.ViewportSize($WindowHeight, $detail.Count)
        $this.LastViewport = $size
        $this.EnsureVisible($size)
        $out = New-Object 'System.Collections.Generic.List[object]'

        if ($this.Title) {
            $head = $this.Title
            $total = $this.Items.Count
            if ($total -gt $size) {
                $pos = $this.Cursor + 1
                if ($pos -lt 1) { $pos = 1 }
                $head += ('  ({0}/{1})' -f $pos, $total)
            }
            if ($this.Multi) { $head += ('  · {0} selected' -f $this.SelectedCount()) }
            $out.Add(@{ Text = [ListPicker]::Fit($head, $width); Color = 'White' })
        }

        $last = [Math]::Min($this.Items.Count, $this.Top + $size) - 1
        for ($i = $this.Top; $i -le $last; $i++) {
            $it = $this.Items[$i]
            $mark = ' '
            if ($i -eq $this.Cursor) { $mark = '>' }
            # Kaydırma ipucu: görünmeyen satır varsa ilk / son görünen satırın imleç sütununda ok.
            if ($mark -eq ' ' -and $i -eq $this.Top -and $this.Top -gt 0) { $mark = '↑' }
            if ($mark -eq ' ' -and $i -eq $last -and $last -lt $this.Items.Count - 1) { $mark = '↓' }
            $box = ''
            if ($this.Multi) {
                if ($it.Disabled) { $box = '[-] ' }
                elseif ($it.Checked) { $box = '[x] ' }
                else { $box = '[ ] ' }
            }
            $text = '{0} {1}{2}' -f $mark, $box, $it.Label
            if ($it.Note) { $text += ('  — ' + $it.Note) }
            $color = [string]$it.Color
            if ($it.Disabled) { $color = 'DarkGray' }
            elseif ($i -eq $this.Cursor) { $color = 'Cyan' }
            $out.Add(@{ Text = [ListPicker]::Fit($text, $width); Color = $color })
        }

        foreach ($d in $detail) { $out.Add(@{ Text = $d; Color = 'Gray' }) }
        $helpText = $this.Help
        if (-not $helpText) { $helpText = $this.DefaultHelp() }
        $out.Add(@{ Text = [ListPicker]::Fit($helpText, $width); Color = 'DarkGray' })
        return $out.ToArray()
    }

    [string] ResultLine([ListPickerResult] $Result) {
        $prefix = ''
        if ($this.Title) { $prefix = $this.Title + ': ' }
        if ($Result.Status -ne 'Ok') { return $prefix + 'cancelled' }
        if ($this.Multi) {
            $n = 0
            foreach ($it in $this.Items) { if (-not $it.Disabled) { $n++ } }
            return $prefix + ('{0} of {1} selected' -f $Result.SelectedIds.Count, $n)
        }
        if ($Result.Index -ge 0) { return $prefix + $this.Items[$Result.Index].Label }
        return $prefix + 'done'
    }

    # --- Döngü ---------------------------------------------------------------------------------------------------

    [ListPickerResult] Show([IPromptProvider] $Ui) {
        $result = [ListPickerResult]::new()
        if (-not $Ui.IsInteractive()) {
            $result.Status = 'NotInteractive'
            return $result
        }
        $this.NormalizeCursor()
        $this.LastKey = ''
        $this.LastInputEnded = $false
        $before = New-Object 'System.Collections.Generic.List[bool]'
        foreach ($it in $this.Items) { $before.Add([bool]$it.Checked) }

        $status = ''
        $drawn = 0
        $Ui.SetCursorVisible($false)
        try {
            while ($status -eq '') {
                $lines = $this.Render($Ui.GetWindowHeight(), $Ui.GetWindowWidth())
                $Ui.ClearLines($drawn)
                foreach ($l in $lines) { $Ui.WriteLine([string]$l['Text'], [string]$l['Color']) }
                $drawn = $lines.Count
                $status = $this.HandleKey($Ui.ReadKey(), $this.LastViewport - 1)
            }
        }
        finally {
            # Hata / Ctrl+C'de de liste silinir ve imleç geri gelir.
            $Ui.ClearLines($drawn)
            $Ui.SetCursorVisible($true)
        }

        if ($status -eq 'Cancelled' -and $this.RevertOnCancel) {
            for ($i = 0; $i -lt $this.Items.Count; $i++) { $this.Items[$i].Checked = $before[$i] }
        }
        $result.Status = $status
        $result.InputEnded = $this.LastInputEnded
        if ($status -eq 'Ok') { $result.Key = $this.LastKey }
        $result.Index = $this.Cursor
        if ($this.Cursor -ge 0) { $result.Id = $this.Items[$this.Cursor].Id }
        if ($status -eq 'Ok' -and $this.Multi) {
            $ids = New-Object 'System.Collections.Generic.List[string]'
            $idx = New-Object 'System.Collections.Generic.List[int]'
            for ($i = 0; $i -lt $this.Items.Count; $i++) {
                $it = $this.Items[$i]
                if ($it.Checked -and -not $it.Disabled) { $ids.Add($it.Id); $idx.Add($i) }
            }
            $result.SelectedIds = $ids.ToArray()
            $result.SelectedIndexes = $idx.ToArray()
        }
        if ($this.KeepResultLine) {
            $color = ''
            if ($status -ne 'Ok') { $color = 'DarkGray' }
            $Ui.WriteLine([ListPicker]::Fit($this.ResultLine($result), [Math]::Max(10, $Ui.GetWindowWidth() - 1)), $color)
        }
        return $result
    }
}

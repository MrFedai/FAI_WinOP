#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# 7.7: tuş okuma altyapısı (IPromptProvider.ReadKey / IsInteractive / ekran yazma) ve ortak liste bileşeni (ListPicker).
# Tuşlar FakePromptProvider kuyruğundan gelir; her tuş okunmadan önce ekranda duranlar Frames'e kaydedilir.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')

    function New-Picker([bool] $Multi, [int] $Count) {
        $p = [ListPicker]::new('Pick', $Multi)
        for ($i = 1; $i -le $Count; $i++) { [void]$p.Add(('id{0}' -f $i), ('Item {0}' -f $i)) }
        return $p
    }

    function New-Ui([string[]] $Keys) {
        $u = [FakePromptProvider]::new()
        $u.EnqueueKeys($Keys)
        return $u
    }
}

Describe 'IPromptProvider: tuş ve ekran yöntemleri' {
    It 'arayüz tabanı yeni yöntemlerde NotImplementedException atar' {
        $b = [IPromptProvider]::new()
        { $b.IsInteractive() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { $b.ReadKey() } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { $b.WriteLine('a', '') } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { $b.ClearLines(1) } | Should -Throw -ExceptionType ([System.NotImplementedException])
        { $b.GetWindowHeight() } | Should -Throw -ExceptionType ([System.NotImplementedException])
    }

    It 'Fake: varsayılan etkileşimsiz; EnqueueKeys etkileşimli yapar, kuyruk bitince boş tuş' {
        $u = [FakePromptProvider]::new()
        $u.IsInteractive() | Should -BeFalse
        $u.EnqueueKeys(@('Down', 'a'))
        $u.IsInteractive() | Should -BeTrue
        $u.ReadKey() | Should -Be 'Down'
        $u.ReadKey() | Should -Be 'a'
        $u.ReadKey() | Should -Be ''
        $u.KeysRead.Count | Should -Be 3
    }

    It 'Fake: WriteLine / ClearLines ekranı ve işlem kaydını tutar' {
        $u = [FakePromptProvider]::new()
        $u.WriteLine('one', '')
        $u.WriteLine('two', 'Cyan')
        $u.WriteLine('three', '')
        $u.ClearLines(2)
        $u.ScreenText() | Should -Be @('one')
        $u.ClearLines(10)
        $u.Screen.Count | Should -Be 0
        @($u.ScreenLog | Where-Object { $_.Op -eq 'Clear' }).Count | Should -Be 2
        $u.ScreenLog[1]['Color'] | Should -Be 'Cyan'
        $u.SetCursorVisible($false)
        $u.CursorVisible | Should -BeFalse
    }
}

Describe 'ListPicker: tek seçim' {
    It 'etkileşimsizse hiçbir şey çizmez, NotInteractive döner' {
        $p = New-Picker $false 3
        $u = [FakePromptProvider]::new()
        $r = $p.Show($u)
        $r.Status | Should -Be 'NotInteractive'
        $u.ScreenLog.Count | Should -Be 0
        $u.KeysRead.Count | Should -Be 0
    }

    It '↓↓ Enter üçüncü satırı seçer; liste silinir, tek satır sonuç kalır' {
        $p = New-Picker $false 3
        $u = New-Ui @('Down', 'Down', 'Enter')
        $r = $p.Show($u)
        $r.Status | Should -Be 'Ok'
        $r.Index | Should -Be 2
        $r.Id | Should -Be 'id3'
        $u.ScreenText() | Should -Be @('Pick: Item 3')
        $u.CursorVisible | Should -BeTrue
        $u.Frames[0] | Should -Contain '> Item 1'
        $u.Frames[2] | Should -Contain '> Item 3'
    }

    It 'gezinme sınırda durur (sarmaz)' {
        $p = New-Picker $false 3
        $r = $p.Show((New-Ui @('Up', 'Up')))
        $r.Index | Should -Be 0
        $p = New-Picker $false 3
        $r = $p.Show((New-Ui @('Down', 'Down', 'Down', 'Down', 'Down', 'Enter')))
        $r.Index | Should -Be 2
    }

    It 'Esc ve girdi sonu iptal döner; sonuç satırı cancelled' {
        $p = New-Picker $false 3
        $u = New-Ui @('Down', 'Escape')
        $r = $p.Show($u)
        $r.Status | Should -Be 'Cancelled'
        $u.ScreenText() | Should -Be @('Pick: cancelled')
        $r = (New-Picker $false 3).Show((New-Ui @('Down')))
        $r.Status | Should -Be 'Cancelled'
    }

    It 'Esc ile girdi bitişi ayrılır: Esc → InputEnded yok, girdi sonu → InputEnded' {
        $r = (New-Picker $false 3).Show((New-Ui @('Escape')))
        $r.Status | Should -Be 'Cancelled'
        $r.InputEnded | Should -BeFalse
        $r = (New-Picker $false 3).Show((New-Ui @('Down')))
        $r.Status | Should -Be 'Cancelled'
        $r.InputEnded | Should -BeTrue
    }

    It 'IgnoreEscape: Esc listeyi kapatmaz (menü sürer), girdi bitince kapanır' {
        $p = New-Picker $false 3
        $p.IgnoreEscape = $true
        $u = New-Ui @('Escape', 'Down', 'Escape', 'Enter')
        $r = $p.Show($u)
        $r.Status | Should -Be 'Ok'
        $r.Id | Should -Be 'id2'
        $p2 = New-Picker $false 3
        $p2.IgnoreEscape = $true
        $r2 = $p2.Show((New-Ui @('Escape', 'Escape')))
        $r2.Status | Should -Be 'Cancelled'
        $r2.InputEnded | Should -BeTrue
    }

    It 'Space / a / n tek seçimde bir şey işaretlemez' {
        $p = New-Picker $false 3
        $r = $p.Show((New-Ui @('Space', 'a', 'Enter')))
        $r.Status | Should -Be 'Ok'
        $r.SelectedIds.Count | Should -Be 0
        @($p.Items | Where-Object { $_.Checked }).Count | Should -Be 0
    }

    It 'ReturnKeys: ek tuş listeyi Ok ile kapatır, Result.Key hangi tuş olduğunu söyler; devre dışı satırda çalışmaz' {
        $p = New-Picker $false 3
        $p.ReturnKeys = @('Space')
        $r = $p.Show((New-Ui @('Down', 'Space')))
        $r.Status | Should -Be 'Ok'
        $r.Key | Should -Be 'Space'
        $r.Id | Should -Be 'id2'
        $r2 = $p.Show((New-Ui @('Enter')))
        $r2.Key | Should -Be 'Enter'
        $r3 = $p.Show((New-Ui @('Escape')))
        $r3.Status | Should -Be 'Cancelled'
        $r3.Key | Should -Be ''
        $q = New-Picker $false 2
        $q.ReturnKeys = @('Space')
        foreach ($it in $q.Items) { $it.Disabled = $true }
        $r4 = $q.Show((New-Ui @('Space', 'Escape')))
        $r4.Status | Should -Be 'Cancelled'
    }

    It 'KeepResultLine kapalıysa ekranda hiçbir şey kalmaz' {
        $p = New-Picker $false 3
        $p.KeepResultLine = $false
        $u = New-Ui @('Enter')
        [void]$p.Show($u)
        $u.Screen.Count | Should -Be 0
    }
}

Describe 'ListPicker: çok seçim' {
    It 'Space işaretler / kaldırır, Enter onaylar' {
        $p = New-Picker $true 4
        $r = $p.Show((New-Ui @('Space', 'Down', 'Down', 'Space', 'Down', 'Space', 'Space', 'Enter')))
        $r.Status | Should -Be 'Ok'
        $r.SelectedIds | Should -Be @('id1', 'id3')
        $r.SelectedIndexes | Should -Be @(0, 2)
    }

    It 'a hepsini, n hiçbirini işaretler; devre dışı satır etkilenmez ve sonuçta yer almaz' {
        $p = New-Picker $true 4
        $p.Items[2].Disabled = $true
        $p.Items[2].Checked = $true
        $u = New-Ui @('a', 'Enter')
        $r = $p.Show($u)
        $r.SelectedIds | Should -Be @('id1', 'id2', 'id4')
        $u.ScreenText() | Should -Be @('Pick: 3 of 3 selected')

        $p = New-Picker $true 4
        $p.Items[2].Disabled = $true
        $p.Items[2].Checked = $true
        $r = $p.Show((New-Ui @('a', 'n', 'Enter')))
        $r.SelectedIds.Count | Should -Be 0
        $p.Items[2].Checked | Should -BeTrue
    }

    It 'varsayılan işaretliler korunur ve çizimde [x] görünür' {
        $p = New-Picker $true 3
        $p.Items[1].Checked = $true
        $u = New-Ui @('Enter')
        $r = $p.Show($u)
        $r.SelectedIds | Should -Be @('id2')
        $u.Frames[0] | Should -Contain '> [ ] Item 1'
        $u.Frames[0] | Should -Contain '  [x] Item 2'
        $u.Frames[0][0] | Should -Be 'Pick  · 1 selected'
    }

    It 'Esc iptal: işaretler gösterim öncesine döner (RevertOnCancel kapalıysa kalır)' {
        $p = New-Picker $true 3
        $p.Items[2].Checked = $true
        $r = $p.Show((New-Ui @('Space', 'Down', 'Down', 'Space', 'Escape')))
        $r.Status | Should -Be 'Cancelled'
        $r.SelectedIds.Count | Should -Be 0
        $p.Items[0].Checked | Should -BeFalse
        $p.Items[2].Checked | Should -BeTrue

        $p = New-Picker $true 3
        $p.RevertOnCancel = $false
        [void]$p.Show((New-Ui @('Space', 'Escape')))
        $p.Items[0].Checked | Should -BeTrue
    }

    It 'aynı liste yeniden gösterilince imleç ve işaretler kaldığı yerden sürer' {
        $p = New-Picker $true 5
        [void]$p.Show((New-Ui @('Down', 'Down', 'Space', 'Enter')))
        $u = New-Ui @('Enter')
        $r = $p.Show($u)
        $r.Index | Should -Be 2
        $r.SelectedIds | Should -Be @('id3')
        $u.Frames[0] | Should -Contain '> [x] Item 3'
    }
}

Describe 'ListPicker: devre dışı satır' {
    It '↑↓ devre dışı satırları atlar; çizimde [-] ve gri' {
        $p = New-Picker $true 5
        $p.Items[1].Disabled = $true
        $p.Items[2].Disabled = $true
        $p.Items[2].Note = 'not applicable'
        $u = New-Ui @('Down', 'Up', 'Down', 'Space', 'Enter')
        $r = $p.Show($u)
        $r.Index | Should -Be 3
        $r.SelectedIds | Should -Be @('id4')
        $u.Frames[1] | Should -Contain '> [ ] Item 4'
        $u.Frames[2] | Should -Contain '> [ ] Item 1'
        $u.Frames[0] | Should -Contain '  [-] Item 3  — not applicable'
        $grey = @($u.ScreenLog | Where-Object { $_.Op -eq 'Write' -and $_.Text -like '*Item 2' })
        $grey[0]['Color'] | Should -Be 'DarkGray'
    }

    It 'baştaki devre dışı satırda başlamaz; sondaki devre dışıya inilmez' {
        $p = New-Picker $false 4
        $p.Items[0].Disabled = $true
        $p.Items[3].Disabled = $true
        $r = $p.Show((New-Ui @('Enter')))
        $r.Index | Should -Be 1
        $p = New-Picker $false 4
        $p.Items[0].Disabled = $true
        $p.Items[3].Disabled = $true
        $r = $p.Show((New-Ui @('Down', 'Down', 'Down', 'End', 'Enter')))
        $r.Index | Should -Be 2
        $p = New-Picker $false 4
        $p.Items[0].Disabled = $true
        $r = $p.Show((New-Ui @('Down', 'Home', 'Up', 'Enter')))
        $r.Index | Should -Be 1
    }

    It 'seçilebilir satır yoksa tek seçimde Enter bir şey yapmaz, yalnız Esc çıkar' {
        $p = New-Picker $false 2
        foreach ($it in $p.Items) { $it.Disabled = $true }
        $u = New-Ui @('Enter', 'Down', 'Escape')
        $r = $p.Show($u)
        $r.Status | Should -Be 'Cancelled'
        $r.Index | Should -Be -1
        $u.KeysRead.Count | Should -Be 3
    }
}

Describe 'ListPicker: kaydırma' {
    It 'pencereden uzun liste kayar; çizim pencereye sığar' {
        $p = New-Picker $false 30
        $keys = @()
        for ($i = 0; $i -lt 10; $i++) { $keys += 'Down' }
        $u = New-Ui ($keys + 'Enter')
        $u.WindowHeight = 10
        $r = $p.Show($u)
        $r.Index | Should -Be 10
        # Görünen satır: 10 − başlık − yardım − 1 = 7
        $u.Frames[0].Count | Should -Be 9
        $u.Frames[0][0] | Should -Be 'Pick  (1/30)'
        $u.Frames[0] | Should -Contain '> Item 1'
        $u.Frames[0] | Should -Contain '↓ Item 7'
        $u.Frames[0] | Should -Not -Contain '  Item 8'
        $u.Frames[10] | Should -Contain '> Item 11'
        $u.Frames[10] | Should -Contain '↑ Item 5'
        $u.Frames[10] | Should -Not -Contain '  Item 4'
        foreach ($f in $u.Frames) { $f.Count | Should -BeLessOrEqual ($u.WindowHeight - 1) }
    }

    It 'kaydırma sınırı: End son sayfayı gösterir, ↓ ötesine geçmez' {
        $p = New-Picker $false 30
        $u = New-Ui @('End', 'Down', 'Down', 'Enter')
        $u.WindowHeight = 10
        $r = $p.Show($u)
        $r.Index | Should -Be 29
        $p.Top | Should -Be 23
        $u.Frames[3] | Should -Contain '> Item 30'
        $u.Frames[3] | Should -Contain '↑ Item 24'
        $u.Frames[3][0] | Should -Be 'Pick  (30/30)'
    }

    It 'PageDown / PageUp görünen satır − 1 kadar ilerler' {
        $p = New-Picker $false 30
        $u = New-Ui @('PageDown', 'PageDown', 'PageUp', 'Enter')
        $u.WindowHeight = 10
        $r = $p.Show($u)
        $r.Index | Should -Be 6
    }

    It 'uzun etiket pencere genişliğine kesilir' {
        $p = [ListPicker]::new('', $false)
        [void]$p.Add('x', ('L' * 200))
        $u = New-Ui @('Enter')
        $u.WindowWidth = 40
        [void]$p.Show($u)
        foreach ($l in $u.Frames[0]) { $l.Length | Should -BeLessOrEqual 39 }
        $u.Frames[0][0] | Should -Match '…$'
    }
}

Describe 'ListPicker: ayrıntı ve yardım' {
    It 'i ayrıntıyı açar / kapatır; ayrıntı imleçle değişir' {
        $p = New-Picker $false 3
        $p.Items[0].Detail = 'First item explains itself.'
        $u = New-Ui @('i', 'Down', 'i', 'Enter')
        [void]$p.Show($u)
        $u.Frames[1] | Should -Contain '    First item explains itself.'
        $u.Frames[2] | Should -Contain '    (no details)'
        $u.Frames[3] | Should -Not -Contain '    (no details)'
    }

    It 'alt satırda kipe göre tek satır yardım' {
        $u = New-Ui @('Enter')
        [void](New-Picker $true 2).Show($u)
        $u.Frames[0][-1] | Should -Match 'Space mark'
        $u = New-Ui @('Enter')
        [void](New-Picker $false 2).Show($u)
        $u.Frames[0][-1] | Should -Match 'Enter open'
        $u.Frames[0][-1] | Should -Not -Match 'Space'
    }

    It 'Wrap kelime sınırından sarar ve satır sınırında keser' {
        $lines = [ListPicker]::Wrap('aaa bbb ccc ddd eee', 10, 2)
        $lines.Count | Should -Be 2
        $lines[0] | Should -Be 'aaa bbb'
        $lines[1] | Should -Match '…$'
    }
}

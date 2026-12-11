#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# Faz 1 kabul kriterleri (docs/ROADMAP.md): koşul atlama · Caution onay red / kabul · Risk'in -Unattended'da asla uygulanmaması ·
# snapshot → undo başlangıç durumunu birebir geri getirmesi · dry-run'da sıfır yazma. Hepsi Fake sağlayıcılara karşı.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')

    $script:Key = 'HKCU:\Software\FAI_WinOP_Test\Unit'
    $script:Seq = 0

    # Yeni bağlam: Fake sağlayıcılar + TestDrive altında ayrı yedek kökü.
    function New-Env {
        param([string[]] $Answers = @(), [switch] $DryRun, [switch] $Unattended)
        $script:Seq++
        $root = Join-Path $TestDrive ("backup{0}" -f $script:Seq)
        return (New-FakeContext -BackupRoot $root -Answers $Answers -DryRun:$DryRun -Unattended:$Unattended)
    }

    # Aynı sağlayıcıları ve yedek kökünü paylaşan ikinci bağlam (örn. dry-run ya da undo için; yeni BackupStore = diskten okur).
    function Copy-Env([ExecutionContext] $From, [switch] $DryRun, [switch] $Unattended, [string[]] $Answers = @()) {
        $c = [ExecutionContext]::new()
        $c.Registry = $From.Registry
        $c.Services = $From.Services
        $c.Tasks = $From.Tasks
        $c.Appx = $From.Appx
        $c.Packages = $From.Packages
        $c.SystemInfo = $From.SystemInfo
        $p = [FakePromptProvider]::new()
        if ($Answers.Count -gt 0) { $p.Enqueue($Answers) }
        $c.Prompt = $p
        $c.Backup = [BackupStore]::new($From.Backup.Root)
        $c.DryRun = $DryRun.IsPresent
        $c.Unattended = $Unattended.IsPresent
        return $c
    }

    function New-Tweak {
        param([string] $Id, [string] $Risk = 'Safe', [object[]] $Conditions = @(), [object[]] $Actions, [string] $Warning = '', [hashtable] $Params = @{})
        $d = @{ Id = $Id; Title = "Tweak $Id"; Description = 'test'; Category = 'test'; Risk = $Risk; Actions = $Actions }
        if ($Conditions.Count -gt 0) { $d['Conditions'] = $Conditions }
        if ($Warning) { $d['Confirm'] = $Warning }
        if ($Params.Count -gt 0) { $d['Params'] = $Params }
        return [Tweak]::FromHashtable($d, 'test')
    }

    function New-Profile([string[]] $Ids, [string[]] $AutoConfirm = @()) {
        $d = @{ name = 'unit'; tweaks = @($Ids) }
        if ($AutoConfirm.Count -gt 0) { $d['autoConfirm'] = @($AutoConfirm) }
        return [Profile]::FromHashtable($d, 'test')
    }

    function New-Catalog([Tweak[]] $Tweaks) {
        $c = @{}
        foreach ($t in $Tweaks) { $c[$t.Id] = $t }
        return $c
    }

    function RegSet([string] $Name, $Value, [string] $Kind = 'DWord') {
        return @{ Type = 'Registry'; Path = $script:Key; Name = $Name; Value = $Value; Kind = $Kind }
    }

    # Bütün Fake durumunun (kayıt defteri + servisler) tek metinlik dökümü.
    function Get-State([ExecutionContext] $Ctx) {
        return ((@($Ctx.Registry.Dump()) + @($Ctx.Services.Dump())) -join "`n")
    }
}

Describe 'Koşul atlama' {
    It 'koşul sağlanmıyorsa tweak atlanır ve hiçbir şey yazılmaz' {
        $ctx = New-Env   # Fake sistemde NVIDIA yok
        $t = New-Tweak -Id 'test.nv' -Conditions @('HasNvidia') -Actions @(RegSet 'Nv' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.nv')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.nv').Status | Should -Be 'Skipped'
        $r.Find('test.nv').Reason | Should -Match 'Condition not met: HasNvidia'
        Get-FakeWriteCount $ctx | Should -Be 0
        $ctx.Registry.ValueExists($script:Key, 'Nv') | Should -BeFalse
        $ctx.Backup.SessionsOpened | Should -Be 0
    }

    It 'koşul sağlanıyorsa tweak uygulanır' {
        $ctx = New-Env
        $ctx.SystemInfo.Nvidia = $true
        $t = New-Tweak -Id 'test.nv' -Conditions @('HasNvidia') -Actions @(RegSet 'Nv' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.nv')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.nv').Status | Should -Be 'Applied'
        $ctx.Registry.GetValue($script:Key, 'Nv') | Should -Be 1
    }

    It 'birden çok koşuldan biri sağlanmıyorsa atlanır, sebep o koşulu söyler' {
        $ctx = New-Env
        $ctx.SystemInfo.Laptop = $true
        $ctx.SystemInfo.Build = 19045
        $t = New-Tweak -Id 'test.multi' -Conditions @('IsLaptop', @{ MinBuild = 22000 }) -Actions @(RegSet 'M' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.multi')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.multi').Status | Should -Be 'Skipped'
        $r.Find('test.multi').Reason | Should -Match 'MinBuild 22000'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'Not / Edition / MinRamGB koşulları değerlendirilir' {
        $sys = [FakeSystemInfoProvider]::new()
        $sys.Edition = 'Pro'
        $sys.RamGB = 32
        $sys.Laptop = $false
        [Condition]::Parse(@{ Not = 'IsLaptop' }).Test($sys) | Should -BeTrue
        [Condition]::Parse(@{ Edition = @('Core', 'pro') }).Test($sys) | Should -BeTrue -Because 'sürüm adı büyük/küçük harf duyarsız'
        [Condition]::Parse(@{ Edition = 'Core' }).Test($sys) | Should -BeFalse
        [Condition]::Parse(@{ MinRamGB = 16 }).Test($sys) | Should -BeTrue
        [Condition]::Parse(@{ MinRamGB = 64 }).Test($sys) | Should -BeFalse
    }
}

Describe 'Caution onayı' {
    It 'kullanıcı reddederse (H) tweak uygulanmaz, hiçbir şey yazılmaz, oturum açılmaz' {
        $ctx = New-Env -Answers 'H'
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Warning 'Pil ve ısı artar.' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.caut').Status | Should -Be 'Skipped'
        $r.Find('test.caut').Reason | Should -Match 'declined'
        $ctx.Prompt.Asked.Count | Should -Be 1
        Get-FakeWriteCount $ctx | Should -Be 0
        $ctx.Backup.SessionsOpened | Should -Be 0
    }

    It 'kullanıcı kabul ederse (E) tweak uygulanır' {
        $ctx = New-Env -Answers 'Y'
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.caut').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked.Count | Should -Be 1
        $ctx.Prompt.Asked[0]['Kind'] | Should -Be 'ReadLine'
        $ctx.Registry.GetValue($script:Key, 'C') | Should -Be 1
    }

    It 'soru tek satır "<Title>: apply? [Y/n]"; uyarı yalnız i ile gösterilir, sonra aynı soru yeniden sorulur' {
        $ctx = New-Env -Answers 'i', 'H'
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Warning 'dizüstünde pil ve ısı artar' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)
        $ctx.Prompt.Asked.Count | Should -Be 2
        $ctx.Prompt.Asked[0]['Message'] | Should -BeExactly 'Tweak test.caut: apply? [Y/n]'
        $ctx.Prompt.Asked[1]['Message'] | Should -BeExactly 'Tweak test.caut: apply? [Y/n]'
        $screen = @($ctx.Prompt.Screen | ForEach-Object { [string]$_['Text'] }) -join "`n"
        $screen | Should -Match 'dizüstünde pil ve ısı artar'
        $screen | Should -Match '(?m)^  test$' -Because 'i açıklamayı (Description) da gösterir'
        $r.Find('test.caut').Status | Should -Be 'Skipped'
    }

    It 'Enter (boş yanıt) gerçek konsolda evet sayılır' {
        $ctx = New-Env -Answers ''
        $ctx.Prompt.Interactive = $true
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.caut').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked.Count | Should -Be 1
    }

    It 'Enter (boş yanıt) yönlendirilmiş girdide hayır sayılır' {
        $ctx = New-Env -Answers ''
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.caut').Status | Should -Be 'Skipped'
    }

    It 'her tweak için ayrı sorulur: biri reddedilir, öteki kabul edilir' {
        $ctx = New-Env -Answers 'N', 'Y'
        $a = New-Tweak -Id 'test.a' -Risk 'Caution' -Actions @(RegSet 'A' 1)
        $b = New-Tweak -Id 'test.b' -Risk 'Caution' -Actions @(RegSet 'B' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.b')) -Context $ctx -Catalog (New-Catalog $a, $b)
        $r.Find('test.a').Status | Should -Be 'Skipped'
        $r.Find('test.b').Status | Should -Be 'Applied'
    }
}

Describe 'Sorular başta (7.10)' {
    BeforeAll {
        function New-Custom([string] $Id, [hashtable] $Extra, [object[]] $Actions) {
            $d = @{ Id = $Id; Title = "Tweak $Id"; Description = 'test'; Category = 'test'; Risk = 'Safe'; Actions = $Actions }
            foreach ($k in $Extra.Keys) { $d[$k] = $Extra[$k] }
            return [Tweak]::FromHashtable($d, 'test')
        }
        # Günlükte ilk eşleşen kaydın sırası (yoksa -1).
        function Get-LogIndex([ExecutionContext] $Ctx, [string] $Pattern) {
            for ($i = 0; $i -lt $Ctx.Logger.Entries.Count; $i++) { if ($Ctx.Logger.Entries[$i].Message -match $Pattern) { return $i } }
            return -1
        }
    }

    It 'bütün sorular hiçbir eylem uygulanmadan önce art arda sorulur, sonra uygulama kesintisiz' {
        $ctx = New-Env -Answers 'Y', 'YES'
        $a = New-Tweak -Id 'test.a' -Risk 'Caution' -Actions @(RegSet 'A' 1)
        $s = New-Tweak -Id 'test.s' -Actions @(RegSet 'S' 1)
        $b = New-Tweak -Id 'test.b' -Risk 'Risk' -Actions @(RegSet 'B' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.s', 'test.b')) -Context $ctx -Catalog (New-Catalog $a, $s, $b)

        $ctx.Prompt.Asked.Count | Should -Be 2
        $ctx.Prompt.Asked[0]['Message'] | Should -BeExactly 'Tweak test.a: apply? [Y/n]'
        $ctx.Prompt.Asked[1]['Message'] | Should -BeLike '⛔ Tweak test.b:*YES*'
        $lastQuestion = Get-LogIndex $ctx 'test\.b: Risk: "YES" typed'
        $firstApply = Get-LogIndex $ctx ': applied \('
        $lastQuestion | Should -BeGreaterThan -1
        $firstApply | Should -BeGreaterThan $lastQuestion -Because 'ilk Apply son sorudan sonra'
        @($r.Items | ForEach-Object { $_.TweakId }) | Should -Be @('test.a', 'test.s', 'test.b')
        $r.Count('Applied') | Should -Be 3
        @($ctx.Prompt.Screen | Where-Object { $_['Text'] -match 'Questions first' }).Count | Should -Be 1 -Because 'açıklama satırı bir kez'
    }

    It 'sorulmaz: Safe, zaten uygun, koşulu tutmayan, autoConfirm''li Caution, izinsiz araç' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'Same', 1, 'DWord')
        $cat = New-Catalog @(
            (New-Tweak -Id 'test.safe' -Actions @(RegSet 'S' 1))
            (New-Tweak -Id 'test.same' -Risk 'Caution' -Actions @(RegSet 'Same' 1))
            (New-Tweak -Id 'test.nv' -Risk 'Risk' -Conditions @('HasNvidia') -Actions @(RegSet 'Nv' 1))
            (New-Tweak -Id 'test.auto' -Risk 'Caution' -Actions @(RegSet 'Auto' 1))
            (New-Custom 'test.tool' @{ Risk = 'Caution'; Tool = $true } @(RegSet 'Tool' 1))
        )
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.safe', 'test.same', 'test.nv', 'test.auto', 'test.tool') @('test.auto')) -Context $ctx -Catalog $cat
        $ctx.Prompt.Asked.Count | Should -Be 0
        @($ctx.Prompt.Screen).Count | Should -Be 0
        $r.Find('test.safe').Status | Should -Be 'Applied'
        $r.Find('test.same').Status | Should -Be 'UpToDate'
        $r.Find('test.nv').Status | Should -Be 'Skipped'
        $r.Find('test.auto').Status | Should -Be 'Applied'
        $r.Find('test.tool').Status | Should -Be 'Skipped'
    }

    It 'bloat tweak''inde l bekleyen eylemlerin tablosunu gösterir, sonra aynı soru' {
        $ctx = New-Env -Answers 'l', 'n'
        $t = New-Custom 'test.bl' @{ Risk = 'Caution'; Category = 'bloat' } @((RegSet 'L1' 1), (RegSet 'L2' 2))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.bl')) -Context $ctx -Catalog (New-Catalog $t)
        $ctx.Prompt.Asked.Count | Should -Be 2
        $screen = @($ctx.Prompt.Screen | ForEach-Object { [string]$_['Text'] }) -join "`n"
        $screen | Should -Match 'To do \(2\)'
        $screen | Should -Match '1\. .*L1'
        $screen | Should -Match '2\. .*L2'
        $r.Find('test.bl').Status | Should -Be 'Skipped'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'bilinmeyen yanıt hayır sayılır (yeniden sorulmaz)' {
        $ctx = New-Env -Answers 'x', 'Y'
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.caut').Status | Should -Be 'Skipped'
        $ctx.Prompt.Asked.Count | Should -Be 1
    }

    It 'elle adımı olan (DefaultBrowser) tweak en sona alınır; sorusu da sonda, Ayarlar onayı uygulamada' {
        $ctx = New-Env -Answers 'Y', 'Y', 'Y'
        $assoc = [DefaultBrowserAction]::AssocPath
        $ctx.Registry.Seed("$assoc\UserChoiceLatest\ProgId", 'ProgId', 'MSEdgeHTM', 'String')
        $reg = $ctx.Registry
        $ctx.Shell.OnOpen = { $reg.Seed("$assoc\UserChoiceLatest\ProgId", 'ProgId', 'ChromeHTML', 'String') }.GetNewClosure()
        $browser = New-Custom 'test.browser' @{ Risk = 'Caution' } @(@{ Type = 'DefaultBrowser'; ProgId = 'ChromeHTML'; AppName = 'Google Chrome' })
        $a = New-Tweak -Id 'test.a' -Risk 'Caution' -Actions @(RegSet 'A' 1)
        $s = New-Tweak -Id 'test.s' -Actions @(RegSet 'S' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.browser', 'test.a', 'test.s')) -Context $ctx -Catalog (New-Catalog $browser, $a, $s)

        @($r.Items | ForEach-Object { $_.TweakId }) | Should -Be @('test.a', 'test.s', 'test.browser')
        $r.Count('Applied') | Should -Be 3
        $ctx.Prompt.Asked[0]['Message'] | Should -BeExactly 'Tweak test.a: apply? [Y/n]'
        $ctx.Prompt.Asked[1]['Message'] | Should -BeExactly 'Tweak test.browser: apply? [Y/n]'
        $ctx.Prompt.Asked[2]['Kind'] | Should -Be 'Confirm' -Because 'Ayarlar sayfasındaki tıklama uygulama sırasında beklenir'
    }

    It 'soru sonrası tweak uygun hale gelirse sessizce UpToDate' {
        $ctx = New-Env -Answers 'Y'
        $s = New-Tweak -Id 'test.s' -Actions @(RegSet 'Shared' 1)
        $c = New-Tweak -Id 'test.c' -Risk 'Caution' -Actions @(RegSet 'Shared' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.s', 'test.c')) -Context $ctx -Catalog (New-Catalog $s, $c)
        $ctx.Prompt.Asked.Count | Should -Be 1 -Because 'planda test.c bekliyordu'
        $r.Find('test.c').Status | Should -Be 'UpToDate'
        $r.Find('test.c').Reason | Should -BeNullOrEmpty
    }

    It 'planda uygun olup çalıştırmada bekleyen hale gelen onaylı tweak ortada sorulmaz, atlanır' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'X', 1, 'DWord')
        $s = New-Tweak -Id 'test.s' -Actions @(@{ Type = 'Registry'; Path = $script:Key; Name = 'X'; Ensure = 'Absent' })
        $c = New-Tweak -Id 'test.c' -Risk 'Caution' -Actions @(RegSet 'X' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.s', 'test.c')) -Context $ctx -Catalog (New-Catalog $s, $c)
        $ctx.Prompt.Asked.Count | Should -Be 0
        $r.Find('test.c').Status | Should -Be 'Skipped'
        $r.Find('test.c').Reason | Should -Match 'Not confirmed'
    }

    It 'RunTweaks (kod içi tweak''ler) da önce sorar, sonra uygular' {
        $ctx = New-Env -Answers 'n', 'Y'
        $a = New-Tweak -Id 'test.a' -Risk 'Caution' -Actions @(RegSet 'A' 1)
        $b = New-Tweak -Id 'test.b' -Risk 'Caution' -Actions @(RegSet 'B' 1)
        $r = ([Engine]::new($ctx, @{})).RunTweaks('unit', [Tweak[]]@($a, $b))
        $ctx.Prompt.Asked.Count | Should -Be 2
        $r.Find('test.a').Status | Should -Be 'Skipped'
        $r.Find('test.b').Status | Should -Be 'Applied'
        (Get-LogIndex $ctx ': applied \(') | Should -BeGreaterThan (Get-LogIndex $ctx 'test\.b: Caution: confirmed')
    }
}

Describe 'Risk ve -Unattended' {
    It 'Risk -Unattended modda ASLA uygulanmaz ve soru da sorulmaz' {
        $ctx = New-Env -Unattended -Answers 'YES'
        $t = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @(RegSet 'R' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.risk')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.risk').Status | Should -Be 'Skipped'
        $r.Find('test.risk').Reason | Should -Match 'Unattended mode: Risk is never'
        $ctx.Prompt.Asked.Count | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
        $ctx.Backup.SessionsOpened | Should -Be 0
    }

    It 'Risk -Unattended modda profilde autoConfirm olsa bile uygulanmaz' {
        $ctx = New-Env -Unattended
        $t = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @(RegSet 'R' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.risk') @('test.risk')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.risk').Status | Should -Be 'Skipped'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'Caution -Unattended modda profilde autoConfirm yoksa atlanır (soru sorulmaz)' {
        $ctx = New-Env -Unattended -Answers 'Y'
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.caut').Status | Should -Be 'Skipped'
        $r.Find('test.caut').Reason | Should -Match 'needs autoConfirm'
        $ctx.Prompt.Asked.Count | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'Caution -Unattended modda profilde autoConfirm varsa uygulanır (soru sorulmaz)' {
        $ctx = New-Env -Unattended
        $t = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @(RegSet 'C' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut') @('test.caut')) -Context $ctx -Catalog (New-Catalog $t)

        $r.Find('test.caut').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked.Count | Should -Be 0
        $ctx.Registry.GetValue($script:Key, 'C') | Should -Be 1
    }

    It 'Safe -Unattended modda doğrudan uygulanır' {
        $ctx = New-Env -Unattended
        $t = New-Tweak -Id 'test.safe' -Actions @(RegSet 'S' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.safe')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.safe').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked.Count | Should -Be 0
    }

    It 'Risk etkileşimli modda yalnız tam "YES" yazılırsa uygulanır' {
        $ctx = New-Env -Answers 'YES'
        $t = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @(RegSet 'R' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.risk')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.risk').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked[0]['Kind'] | Should -Be 'ReadLine'
        $ctx.Prompt.Asked[0]['Message'] | Should -BeLike '⛔ Tweak test.risk: apply?*YES*'
    }

    It 'Risk: i uyarıyı gösterir, sonra YES yine istenir' {
        $ctx = New-Env -Answers 'i', 'YES'
        $t = New-Tweak -Id 'test.risk' -Risk 'Risk' -Warning 'sistem açılmayabilir' -Actions @(RegSet 'R' 1)
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.risk')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.risk').Status | Should -Be 'Applied'
        $ctx.Prompt.Asked.Count | Should -Be 2
        @($ctx.Prompt.Screen | Where-Object { $_['Text'] -match 'sistem açılmayabilir' })[0]['Color'] | Should -Be 'Red'
    }

    It 'Risk: "Y", "yes" ya da boş yanıt yetmez' {
        foreach ($answer in 'Y', 'yes', 'Yes', 'EVET', '') {
            $ctx = New-Env -Answers $answer
            $t = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @(RegSet 'R' 1)
            $r = Invoke-FaiEngine -Profile (New-Profile @('test.risk')) -Context $ctx -Catalog (New-Catalog $t)
            $r.Find('test.risk').Status | Should -Be 'Skipped' -Because "'$answer' yanıtı onay sayılmamalı"
            Get-FakeWriteCount $ctx | Should -Be 0
        }
    }
}

Describe 'Snapshot → Undo' {
    BeforeAll {
        # Başlangıç: bir değer var (Existing=1), bir değer silinecek (Obsolete), servis çalışıyor; New* değerleri yok.
        function New-SeededEnv {
            $ctx = New-Env
            $ctx.Registry.Seed($script:Key, 'Existing', 1, 'DWord')
            $ctx.Registry.Seed($script:Key, 'Obsolete', 'eski', 'String')
            $ctx.Registry.Seed($script:Key, 'Untouched', 7, 'DWord')
            $ctx.Registry.Seed('HKCU:\Software\FAI_WinOP_Test\Other', 'Blob', @(9, 8), 'Binary')
            $ctx.Services.Seed('FaiSvc', 'Automatic', 'Running')
            return $ctx
        }
        function New-BigTweak {
            return (New-Tweak -Id 'test.big' -Actions @(
                    (RegSet 'Existing' 2)
                    (RegSet 'NewString' 'Açılış' 'String')
                    (RegSet 'NewQWord' 4294967296 'QWord')
                    (RegSet 'NewMulti' @('a', 'b') 'MultiString')
                    (RegSet 'NewBinary' @(1, 2, 255) 'Binary')
                    (RegSet 'NewExpand' '%USERPROFILE%\x' 'ExpandString')
                    @{ Type = 'Registry'; Path = $script:Key; Name = 'Obsolete'; Ensure = 'Absent' }
                    @{ Type = 'Service'; Name = 'FaiSvc'; StartType = 'Disabled'; State = 'Stopped' }
                ))
        }
    }

    It 'uygulama durumu değiştirir; Undo başlangıç durumunu birebir geri getirir' {
        $ctx = New-SeededEnv
        $before = Get-State $ctx
        $cat = New-Catalog (New-BigTweak)

        $r = Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat
        $r.Find('test.big').Status | Should -Be 'Applied'
        Get-State $ctx | Should -Not -Be $before
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 2
        $ctx.Registry.ValueExists($script:Key, 'Obsolete') | Should -BeFalse
        $ctx.Services.GetStatus('FaiSvc') | Should -Be 'Stopped'

        # Undo: yeni BackupStore (diskten okur), aynı sağlayıcılar
        $undoCtx = Copy-Env $ctx
        $u = Invoke-FaiEngine -Context $undoCtx -Catalog $cat -Undo
        $u.Count('Reverted') | Should -Be 8
        $u.HasFailures() | Should -BeFalse
        Get-State $undoCtx | Should -Be $before
    }

    It 'önceden olmayan değer Undo''da silinir (her tür için)' {
        $ctx = New-SeededEnv
        $cat = New-Catalog (New-BigTweak)
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat)
        foreach ($n in 'NewString', 'NewQWord', 'NewMulti', 'NewBinary', 'NewExpand') {
            $ctx.Registry.ValueExists($script:Key, $n) | Should -BeTrue -Because "$n uygulamadan sonra var olmalı"
        }
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        foreach ($n in 'NewString', 'NewQWord', 'NewMulti', 'NewBinary', 'NewExpand') {
            $ctx.Registry.ValueExists($script:Key, $n) | Should -BeFalse -Because "$n önceden yoktu, Undo silmeli"
        }
    }

    It 'silinen değer Undo''da türü ve içeriğiyle geri gelir' {
        $ctx = New-SeededEnv
        $cat = New-Catalog (New-BigTweak)
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat)
        $ctx.Registry.ValueExists($script:Key, 'Obsolete') | Should -BeFalse
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        $ctx.Registry.GetValue($script:Key, 'Obsolete') | Should -Be 'eski'
        $ctx.Registry.GetValueKind($script:Key, 'Obsolete') | Should -Be 'String'
    }

    It 'dokunulmayan değerler uygulamadan ve Undo''dan etkilenmez' {
        $ctx = New-SeededEnv
        $cat = New-Catalog (New-BigTweak)
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat)
        $ctx.Registry.GetValue($script:Key, 'Untouched') | Should -Be 7
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        $ctx.Registry.GetValue($script:Key, 'Untouched') | Should -Be 7
        $ctx.Registry.GetValue('HKCU:\Software\FAI_WinOP_Test\Other', 'Blob').Count | Should -Be 2
    }

    It 'aynı değeri değiştiren ardışık eylemler TERS sırada geri alınır' {
        $ctx = New-SeededEnv
        $t = New-Tweak -Id 'test.chain' -Actions @((RegSet 'Existing' 10), (RegSet 'Existing' 20), (RegSet 'Existing' 30))
        $cat = New-Catalog $t
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.chain')) -Context $ctx -Catalog $cat)
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 30

        $ctx.Registry.WriteLog.Clear()
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 1 -Because '10 ve 20 ara durumlardan geçip ilk değere dönmeli'
    }

    It 'Undo rapordaki sıra uygulamanın tersidir' {
        $ctx = New-SeededEnv
        $a = New-Tweak -Id 'test.first' -Actions @((RegSet 'Existing' 5))
        $b = New-Tweak -Id 'test.second' -Actions @((RegSet 'NewA' 1), (RegSet 'NewB' 1))
        $cat = New-Catalog $a, $b
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.first', 'test.second')) -Context $ctx -Catalog $cat)
        $u = Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo
        ($u.Items | ForEach-Object { '{0}#{1}' -f $_.TweakId, $_.Title }) -join ' | ' |
            Should -Be 'test.second#action 2 | test.second#action 1 | test.first#action 1'
    }

    It 'Undo en son geri alınmamış oturumu alır; ikinci Undo bir önceki oturumu' {
        $ctx = New-SeededEnv
        $initial = Get-State $ctx
        $t1 = New-Tweak -Id 'test.one' -Actions @((RegSet 'Existing' 2))
        $t2 = New-Tweak -Id 'test.two' -Actions @((RegSet 'Existing' 3))
        $cat = New-Catalog $t1, $t2

        [void](Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat)
        $afterOne = Get-State $ctx
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.two')) -Context $ctx -Catalog $cat)
        $ctx.Backup.ListSessionIds().Count | Should -Be 2

        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        Get-State $ctx | Should -Be $afterOne
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        Get-State $ctx | Should -Be $initial
    }

    It 'geri alınan oturum işaretlenir; geri alınacak oturum kalmayınca Undo bunu söyler' {
        $ctx = New-SeededEnv
        $cat = New-Catalog (New-BigTweak)
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat)
        $undoCtx = Copy-Env $ctx
        [void](Invoke-FaiEngine -Context $undoCtx -Catalog $cat -Undo)
        $undoCtx.Backup.GetLatest() | Should -BeNullOrEmpty

        $again = Copy-Env $ctx
        $writesBefore = Get-FakeWriteCount $again
        $r = Invoke-FaiEngine -Context $again -Catalog $cat -Undo
        $r.Find('(session)').Title | Should -Match 'No session to undo'
        Get-FakeWriteCount $again | Should -Be $writesBefore
    }

    It 'Undo belirli bir oturum kimliğiyle de çalışır' {
        $ctx = New-SeededEnv
        $t1 = New-Tweak -Id 'test.one' -Actions @((RegSet 'Existing' 2))
        $cat = New-Catalog $t1
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat)
        $id = $ctx.Backup.ListSessionIds()[0]
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo -Session $id)
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 1
    }

    It 'yarım kalan (hata veren) tweak da Undo ile geri alınır' {
        $ctx = New-SeededEnv
        $before = Get-State $ctx
        $ctx.Registry.FailOnName = 'Boom'
        $t = New-Tweak -Id 'test.half' -Actions @((RegSet 'Existing' 99), (RegSet 'Boom' 1), (RegSet 'After' 1))
        $cat = New-Catalog $t
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.half')) -Context $ctx -Catalog $cat

        $r.Find('test.half').Status | Should -Be 'Failed'
        $r.Find('test.half').Reason | Should -Match 'Simulated write error'
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 99
        $ctx.Registry.ValueExists($script:Key, 'After') | Should -BeFalse -Because 'hatadan sonraki eylem çalışmamalı'

        $ctx.Registry.FailOnName = ''
        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        Get-State $ctx | Should -Be $before
    }

    It 'snapshot uygulamadan ÖNCE diske yazılır' {
        $ctx = New-SeededEnv
        $ctx.Registry.FailOnName = 'Existing'
        $t = New-Tweak -Id 'test.early' -Actions @((RegSet 'Existing' 2))
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.early')) -Context $ctx -Catalog (New-Catalog $t))
        $s = $ctx.Backup.Load($ctx.Backup.ListSessionIds()[0])
        $s.Entries.Count | Should -Be 1
        $s.Entries[0]['Snapshot']['Value'] | Should -Be 1
    }

    It 'zaten hedef durumda olan tweak için snapshot / oturum üretilmez (ZATEN UYGUN)' {
        $ctx = New-SeededEnv
        $t = New-Tweak -Id 'test.same' -Risk 'Caution' -Actions @((RegSet 'Existing' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.same')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.same').Status | Should -Be 'UpToDate'
        $ctx.Prompt.Asked.Count | Should -Be 0 -Because 'yapılacak iş yoksa soru sorulmaz'
        $ctx.Backup.SessionsOpened | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'denetimde uygun olup önceki eylemce bozulan eylem yine uygulanır; Undo başlangıca döner' {
        # Edge kaldırıcısı microsoft-edge sınıfını siler: baştaki denetimde uygun sayılan değer kaybolmamalı.
        $ctx = New-SeededEnv
        $before = Get-State $ctx
        $t = New-Tweak -Id 'test.side' -Actions @(
            @{ Type = 'Registry'; Path = $script:Key; Name = 'Existing'; Ensure = 'Absent' }
            (RegSet 'Existing' 1)
            (RegSet 'Untouched' 7)
        )
        $cat = New-Catalog $t
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.side')) -Context $ctx -Catalog $cat
        $r.Find('test.side').Status | Should -Be 'Applied'
        $r.Find('test.side').Lines.Count | Should -Be 2 -Because 'bozulmayan 3. eylem yeniden uygulanmaz'
        $ctx.Registry.GetValue($script:Key, 'Existing') | Should -Be 1

        [void](Invoke-FaiEngine -Context (Copy-Env $ctx) -Catalog $cat -Undo)
        Get-State $ctx | Should -Be $before
    }
}

Describe 'Dry-run' {
    It 'hiçbir sağlayıcıya yazma çağrısı yapılmaz, durum değişmez' {
        $ctx = New-Env -DryRun
        $ctx.Registry.Seed($script:Key, 'Existing', 1, 'DWord')
        $ctx.Services.Seed('FaiSvc', 'Automatic', 'Running')
        $ctx.Tasks.Seed('\FAI\Task', 'Enabled')
        $ctx.Appx.Seed(@('Some.App'), @('Some.App'))
        $before = Get-State $ctx
        $cat = New-Catalog (New-Tweak -Id 'test.big' -Actions @(
                (RegSet 'Existing' 2), (RegSet 'New' 'x' 'String'),
                @{ Type = 'Service'; Name = 'FaiSvc'; StartType = 'Disabled'; State = 'Stopped' }))

        $r = Invoke-FaiEngine -Profile (New-Profile @('test.big')) -Context $ctx -Catalog $cat

        $r.Find('test.big').Status | Should -Be 'Planned'
        $ctx.Registry.WriteCount | Should -Be 0
        $ctx.Services.WriteCount | Should -Be 0
        $ctx.Tasks.WriteCount | Should -Be 0
        $ctx.Appx.WriteCount | Should -Be 0
        $ctx.Packages.WriteCount | Should -Be 0
        Get-FakeWriteCount $ctx | Should -Be 0
        Get-State $ctx | Should -Be $before
    }

    It 'BackupStore oturumu da açılmaz (oturum sayısı 0, yedek klasörü oluşmaz)' {
        $ctx = New-Env -DryRun
        $cat = New-Catalog (New-Tweak -Id 'test.one' -Actions @((RegSet 'A' 1)))
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat)
        $ctx.Backup.SessionsOpened | Should -Be 0
        Test-Path -LiteralPath $ctx.Backup.Root | Should -BeFalse
        $ctx.Backup.ListSessionIds().Count | Should -Be 0
    }

    It 'rapor her tweak için "şu an → olacak" değişiklik listesi verir' {
        $ctx = New-Env -DryRun
        $ctx.Registry.Seed($script:Key, 'Existing', 1, 'DWord')
        $cat = New-Catalog (New-Tweak -Id 'test.one' -Actions @((RegSet 'Existing' 2), (RegSet 'New' 'x' 'String')))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat
        $lines = $r.Find('test.one').Lines
        $lines.Count | Should -Be 2
        $lines[0] | Should -Match 'Existing = 2 \(DWord\) \[current: 1\]'
        $lines[1] | Should -Match 'New = x \(String\) \[current: none\]'
        $r.Render() | Should -Match 'PREVIEW'
    }

    It 'Caution / Risk için soru sormaz; sorulacağını rapora yazar' {
        $ctx = New-Env -DryRun -Answers 'Y', 'YES'
        $c = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @((RegSet 'C' 1))
        $k = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @((RegSet 'R' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut', 'test.risk')) -Context $ctx -Catalog (New-Catalog $c, $k)
        $ctx.Prompt.Asked.Count | Should -Be 0
        $r.Find('test.caut').Status | Should -Be 'Planned'
        $r.Find('test.caut').Reason | Should -Match 'confirm'
        $r.Find('test.risk').Status | Should -Be 'Planned'
        $r.Find('test.risk').Reason | Should -Match 'YES'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'dry-run + Unattended: Risk ve autoConfirm''siz Caution atlanır olarak önizlenir' {
        $ctx = New-Env -DryRun -Unattended
        $c = New-Tweak -Id 'test.caut' -Risk 'Caution' -Actions @((RegSet 'C' 1))
        $k = New-Tweak -Id 'test.risk' -Risk 'Risk' -Actions @((RegSet 'R' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.caut', 'test.risk')) -Context $ctx -Catalog (New-Catalog $c, $k)
        $r.Find('test.caut').Status | Should -Be 'Skipped'
        $r.Find('test.risk').Status | Should -Be 'Skipped'
    }

    It 'koşulu sağlanmayan tweak dry-run''da da atlanır olarak görünür' {
        $ctx = New-Env -DryRun
        $t = New-Tweak -Id 'test.nv' -Conditions @('HasNvidia') -Actions @((RegSet 'Nv' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.nv')) -Context $ctx -Catalog (New-Catalog $t)
        $r.Find('test.nv').Status | Should -Be 'Skipped'
    }

    It 'Undo -DryRun: sıfır yazma, durum aynı, oturum geri alınmış sayılmaz' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'Existing', 1, 'DWord')
        $cat = New-Catalog (New-Tweak -Id 'test.one' -Actions @((RegSet 'Existing' 2), (RegSet 'New' 1)))
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat)
        $applied = Get-State $ctx
        $writes = Get-FakeWriteCount $ctx

        $dry = Copy-Env $ctx -DryRun
        $r = Invoke-FaiEngine -Context $dry -Catalog $cat -Undo
        $r.Count('Planned') | Should -Be 2
        Get-FakeWriteCount $dry | Should -Be $writes
        Get-State $dry | Should -Be $applied
        $dry.Backup.SessionsOpened | Should -Be 0
        (Copy-Env $ctx).Backup.GetLatest() | Should -Not -BeNullOrEmpty
    }

    It 'Undo -DryRun: önizleme snapshot''taki önceki değeri gösterir (dönülecek durum), sıfır yazma' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'Existing', 7, 'DWord')
        $cat = New-Catalog (New-Tweak -Id 'test.one' -Actions @((RegSet 'Existing' 2), (RegSet 'New' 1)))
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.one')) -Context $ctx -Catalog $cat)
        $writes = Get-FakeWriteCount $ctx

        $dry = Copy-Env $ctx -DryRun
        $r = Invoke-FaiEngine -Context $dry -Catalog $cat -Undo
        $text = ($r.Items | ForEach-Object { $_.Lines }) -join "`n"
        $text | Should -Match 'will revert to value 7 \(DWord\) restored'
        $text | Should -Match 'will revert to value deleted'
        Get-FakeWriteCount $dry | Should -Be $writes
    }
}

Describe 'Motor — diğer davranışlar' {
    It 'profildeki katalogda olmayan tweak Failed olur, öteki tweak''ler uygulanmaya devam eder' {
        $ctx = New-Env
        $cat = New-Catalog (New-Tweak -Id 'test.ok' -Actions @((RegSet 'Ok' 1)))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.missing', 'test.ok')) -Context $ctx -Catalog $cat
        $r.Find('test.missing').Status | Should -Be 'Failed'
        $r.Find('test.ok').Status | Should -Be 'Applied'
        $r.HasFailures() | Should -BeTrue
    }

    It 'hata veren tweak sonrakileri durdurmaz' {
        $ctx = New-Env
        $ctx.Registry.FailOnName = 'Boom'
        $a = New-Tweak -Id 'test.boom' -Actions @((RegSet 'Boom' 1))
        $b = New-Tweak -Id 'test.fine' -Actions @((RegSet 'Fine' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.boom', 'test.fine')) -Context $ctx -Catalog (New-Catalog $a, $b)
        $r.Find('test.boom').Status | Should -Be 'Failed'
        $r.Find('test.fine').Status | Should -Be 'Applied'
    }

    It 'profil parametresi tweak varsayılanını geçersiz kılar; tanımsız parametre Failed olur' {
        $ctx = New-Env
        $t = New-Tweak -Id 'test.param' -Params @{ level = 15 } -Actions @((RegSet 'Level' '{{level}}'))
        $cat = New-Catalog $t
        $p = [Profile]::FromHashtable(@{ name = 'p'; tweaks = @(@{ id = 'test.param'; params = @{ level = 40 } }) }, 'test')
        [void](Invoke-FaiEngine -Profile $p -Context $ctx -Catalog $cat)
        $ctx.Registry.GetValue($script:Key, 'Level') | Should -Be 40

        $ctx2 = New-Env
        $bad = [Profile]::FromHashtable(@{ name = 'p'; tweaks = @(@{ id = 'test.param'; params = @{ nope = 1 } }) }, 'test')
        $r = Invoke-FaiEngine -Profile $bad -Context $ctx2 -Catalog $cat
        $r.Find('test.param').Status | Should -Be 'Failed'
        $r.Find('test.param').Reason | Should -Match 'undefined parameter'
        Get-FakeWriteCount $ctx2 | Should -Be 0
    }

    It 'olmayan servis için ServiceAction no-op: uygulanmaz, Undo hata vermez' {
        $ctx = New-Env
        $t = New-Tweak -Id 'test.nosvc' -Actions @(@{ Type = 'Service'; Name = 'Yok'; StartType = 'Disabled' })
        $cat = New-Catalog $t
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.nosvc')) -Context $ctx -Catalog $cat
        $r.Find('test.nosvc').Status | Should -Be 'UpToDate'
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'rapor özeti durum sayılarını verir' {
        $ctx = New-Env
        $a = New-Tweak -Id 'test.a' -Actions @((RegSet 'A' 1))
        $b = New-Tweak -Id 'test.b' -Conditions @('HasNvidia') -Actions @((RegSet 'B' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.b')) -Context $ctx -Catalog (New-Catalog $a, $b)
        $r.Summary() | Should -Be 'Summary: APPLIED: 1 · SKIPPED: 1'
    }

    It 'ekran satırları: tweak başına tek satır, zaten uygun ve işlem ayrıntısı yok; ayrıntılı kipte hepsi var' {
        $r = [Reporter]::new()
        [void]$r.Add('a.b', 'action 2', 'Reverted', '', [string[]]@('x'))
        [void]$r.Add('a.b', 'action 1', 'Reverted', '', [string[]]@('y'))
        [void]$r.Add('c.d', 'C', 'UpToDate', '', [string[]]@())
        [void]$r.Add('e.f', 'E', 'Failed', "ilk`r`nikinci", [string[]]@())
        $short = @($r.ItemLines($false) | ForEach-Object { $_['Text'] })
        $short | Should -Be @('  [REVERTED] a.b', '  [ERROR] e.f — E (ilk ikinci)')
        @($r.ItemLines($true)).Count | Should -Be 6
    }

    It 'günlükçü uygulama ve atlama kayıtlarını tutar' {
        $ctx = New-Env
        $a = New-Tweak -Id 'test.a' -Actions @((RegSet 'A' 1))
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a')) -Context $ctx -Catalog (New-Catalog $a))
        # @(): 5.1'de tek PSCustomObject'in .Count'u yok ($null)
        @($ctx.Logger.Entries | Where-Object { $_.Message -match 'test\.a: applied' }).Count | Should -Be 1
    }
}

Describe 'Faz 7 tweak alanları: First, AlwaysConfirm, Tool ve eylem koşulu When' {
    BeforeAll {
        function New-FlagTweak([string] $Id, [hashtable] $Extra, [object[]] $Actions) {
            $d = @{ Id = $Id; Title = "Tweak $Id"; Description = 'test'; Category = 'test'; Risk = 'Safe'; Actions = $Actions }
            foreach ($k in $Extra.Keys) { $d[$k] = $Extra[$k] }
            return [Tweak]::FromHashtable($d, 'test')
        }
    }

    It 'şema: bayraklar mantıksal olmalı; When koşul sözdizimiyle doğrulanır' {
        $base = @{ Id = 'test.f'; Title = 'T'; Description = 'D'; Category = 'test'; Risk = 'Safe'; Actions = @(RegSet 'A' 1) }
        $bad = $base.Clone()
        $bad['First'] = 'evet'
        $bad['Tool'] = 1
        $msgs = (Get-FaiTweakError -Data $bad) -join "`n"
        $msgs | Should -Match 'First: '
        $msgs | Should -Match 'Tool: '
        $ok = $base.Clone()
        $ok['AlwaysConfirm'] = $true
        $ok['Actions'] = @(@{ Type = 'Registry'; Path = $script:Key; Name = 'A'; Value = 1; Kind = 'DWord'; When = @{ Not = 'IsLaptop' } })
        Get-FaiTweakError -Data $ok | Should -BeNullOrEmpty
        $ok['Actions'] = @(@{ Type = 'Registry'; Path = $script:Key; Name = 'A'; Value = 1; Kind = 'DWord'; When = 'IsDesktop' })
        ((Get-FaiTweakError -Data $ok) -join "`n") | Should -Match 'Actions\[0\]\.When: unknown condition'
    }

    It 'First işaretli tweak profildeki sırasından bağımsız önce işlenir' {
        $ctx = New-Env
        $cat = New-Catalog @(
            (New-FlagTweak 'test.a' @{} @(RegSet 'A' 1))
            (New-FlagTweak 'test.first' @{ First = $true } @(RegSet 'F' 1))
        )
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.first')) -Context $ctx -Catalog $cat
        @($r.Items | ForEach-Object { $_.TweakId }) | Should -Be @('test.first', 'test.a')
        $r.Count('Applied') | Should -Be 2
    }

    It 'AlwaysConfirm: autoConfirm''e rağmen her çalıştırmada sorulur; -Unattended''da atlanır (P0 kabulü)' {
        $t = New-FlagTweak 'test.p0' @{ Risk = 'Caution'; AlwaysConfirm = $true; Confirm = 'pil ve ısı' } @(RegSet 'P0' 1)
        $cat = New-Catalog @($t)
        $p = New-Profile @('test.p0') -AutoConfirm @('test.p0')

        $ctx = New-Env -Answers @('H')
        $r = Invoke-FaiEngine -Profile $p -Context $ctx -Catalog $cat
        $r.Find('test.p0').Status | Should -Be 'Skipped'
        $ctx.Prompt.Asked.Count | Should -Be 1
        $ctx.Prompt.Asked[0]['Message'] | Should -BeExactly 'Tweak test.p0: apply? [Y/n]'

        $ctx2 = Copy-Env $ctx -Answers @('Y')
        (Invoke-FaiEngine -Profile $p -Context $ctx2 -Catalog $cat).Find('test.p0').Status | Should -Be 'Applied'
        $ctx2.Prompt.Asked.Count | Should -Be 1

        $ctx.Registry.DeleteValue($script:Key, 'P0')
        $u = Copy-Env $ctx -Unattended
        $ru = Invoke-FaiEngine -Profile $p -Context $u -Catalog $cat
        $ru.Find('test.p0').Status | Should -Be 'Skipped'
        $ru.Find('test.p0').Reason | Should -Match 'Unattended'
        $ctx.Registry.ValueExists($script:Key, 'P0') | Should -BeFalse

        # Aynı Caution tweak AlwaysConfirm olmadan autoConfirm ile sorulmadan uygulanır.
        $plain = New-Catalog @(New-FlagTweak 'test.p0' @{ Risk = 'Caution' } @(RegSet 'P0' 1))
        (Invoke-FaiEngine -Profile $p -Context (Copy-Env $ctx -Unattended) -Catalog $plain).Find('test.p0').Status | Should -Be 'Applied'
    }

    It 'Tool: profille atlanır, AllowTools ile çalışır' {
        $ctx = New-Env
        $cat = New-Catalog @(New-FlagTweak 'test.tool' @{ Tool = $true } @(RegSet 'T' 1))
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.tool')) -Context $ctx -Catalog $cat
        $r.Find('test.tool').Status | Should -Be 'Skipped'
        $r.Find('test.tool').Reason | Should -Match 'Tool'
        Get-FakeWriteCount $ctx | Should -Be 0
        $r2 = Invoke-FaiEngine -Profile (New-Profile @('test.tool')) -Context $ctx -Catalog $cat -AllowTools
        $r2.Find('test.tool').Status | Should -Be 'Applied'
    }

    It 'When: koşulu sağlanmayan eylem atlanır, oturum kaydında When yok, -Undo birebir' {
        $acts = @(
            (RegSet 'Her' 1)
            @{ Type = 'Registry'; Path = $script:Key; Name = 'Dizustu'; Value = 1; Kind = 'DWord'; When = 'IsLaptop' }
        )
        $cat = New-Catalog @(New-FlagTweak 'test.when' @{} $acts)
        $cat['test.when'].Actions[1].When.Name | Should -Be 'IsLaptop'
        $cat['test.when'].Actions[1].Definition.ContainsKey('When') | Should -BeFalse

        $ctx = New-Env
        $before = $ctx.Registry.Dump() -join "`n"
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.when')) -Context $ctx -Catalog $cat
        @($r.Find('test.when').Lines).Count | Should -Be 1
        $ctx.Registry.ValueExists($script:Key, 'Dizustu') | Should -BeFalse
        (Invoke-FaiEngine -Profile (New-Profile @('test.when')) -Context $ctx -Catalog $cat).Find('test.when').Status | Should -Be 'UpToDate'

        $ctx.SystemInfo.Laptop = $true
        $dry = Invoke-FaiEngine -Profile (New-Profile @('test.when')) -Context (Copy-Env $ctx -DryRun) -Catalog $cat
        @($dry.Find('test.when').Lines) -join "`n" | Should -Match 'Dizustu'
        (Invoke-FaiEngine -Profile (New-Profile @('test.when')) -Context $ctx -Catalog $cat).Find('test.when').Status | Should -Be 'Applied'
        $ctx.Registry.GetValue($script:Key, 'Dizustu') | Should -Be 1
        $s = $ctx.Backup.GetLatest()
        $s.Entries[0]['Action'].ContainsKey('When') | Should -BeFalse

        $u1 = Invoke-FaiEngine -Undo -Context $ctx -Catalog $cat
        $u1.HasFailures() | Should -BeFalse
        $u2 = Invoke-FaiEngine -Undo -Context $ctx -Catalog $cat
        $u2.HasFailures() | Should -BeFalse
        $ctx.Registry.Dump() -join "`n" | Should -Be $before
    }
}

Describe 'v0.1.1 geri alma sağlamlığı: kayıt başına geri alındı, -SkipFailed, devam aynı oturuma' {
    BeforeAll {
        # A, B, C = 1; tweak üçünü 2 yapar. B'nin geri alınması (SetValue B 1) FailOnName ile patlatılır.
        function New-ThreeEnv {
            $ctx = New-Env
            foreach ($n in 'A', 'B', 'C') { $ctx.Registry.Seed($script:Key, $n, 1, 'DWord') }
            $cat = New-Catalog (New-Tweak -Id 'test.three' -Actions @((RegSet 'A' 2), (RegSet 'B' 2), (RegSet 'C' 2)))
            [void](Invoke-FaiEngine -Profile (New-Profile @('test.three')) -Context $ctx -Catalog $cat 6>$null)
            return @{ Ctx = $ctx; Cat = $cat; Id = $ctx.Backup.ListSessionIds()[0] }
        }
        function New-ResumeCatalog {
            return (New-Catalog @((New-Tweak -Id 'test.r1' -Actions @((RegSet 'A' 2))), (New-Tweak -Id 'test.r2' -Actions @((RegSet 'B' 2)))))
        }
    }

    It 'başarısız kayıt oturumu açık bırakır; yeniden -Undo yalnız kalanları dener' {
        $g = New-ThreeEnv
        $g.Ctx.Registry.FailOnName = 'B'
        $u1ctx = Copy-Env $g.Ctx
        $u1 = Invoke-FaiEngine -Undo -Context $u1ctx -Catalog $g.Cat 6>$null
        @($u1.Items | Where-Object { $_.Status -eq 'Reverted' }).Count | Should -Be 2
        @($u1.Items | Where-Object { $_.Status -eq 'Failed' }).Count | Should -Be 1
        $u1ctx.Prompt.Asked.Count | Should -Be 1 -Because 'etkileşimli kipte atlama sorulur (yanıt yok = hayır)'
        $s = ([BackupStore]::new($g.Ctx.Backup.Root)).Load($g.Id)
        $s.IsUndone() | Should -BeFalse
        $s.IsEntryUndone(0) | Should -BeTrue
        $s.IsEntryUndone(1) | Should -BeFalse
        $s.IsEntryUndone(2) | Should -BeTrue

        # Geri alınan değerler sonradan değişirse ikinci deneme onlara dokunmamalı.
        $g.Ctx.Registry.Seed($script:Key, 'A', 5, 'DWord')
        $g.Ctx.Registry.Seed($script:Key, 'C', 5, 'DWord')
        $g.Ctx.Registry.FailOnName = ''
        $u2 = Invoke-FaiEngine -Undo -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        $u2.HasFailures() | Should -BeFalse
        @($u2.Items | Where-Object { $_.Status -eq 'Reverted' }).Count | Should -Be 1
        $u2.Find('(session)').Reason | Should -Be '2 entries'
        $g.Ctx.Registry.GetValue($script:Key, 'B') | Should -Be 1
        $g.Ctx.Registry.GetValue($script:Key, 'A') | Should -Be 5
        $g.Ctx.Registry.GetValue($script:Key, 'C') | Should -Be 5
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It '-Unattended: soru sorulmaz, atlanmaz, oturum açık kalır' {
        $g = New-ThreeEnv
        $g.Ctx.Registry.FailOnName = 'B'
        $uctx = Copy-Env $g.Ctx -Unattended
        $r = Invoke-FaiEngine -Undo -Context $uctx -Catalog $g.Cat 6>$null
        $r.HasFailures() | Should -BeTrue
        $uctx.Prompt.Asked.Count | Should -Be 0
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest().Id | Should -Be $g.Id
    }

    It '-SkipFailed hatalıyı atlar, oturumu kapatır, atlananı raporda gösterir' {
        $g = New-ThreeEnv
        $g.Ctx.Registry.FailOnName = 'B'
        $uctx = Copy-Env $g.Ctx -Unattended
        $r = Invoke-FaiEngine -Undo -SkipFailed -Context $uctx -Catalog $g.Cat 6>$null
        $r.HasFailures() | Should -BeFalse
        $uctx.Prompt.Asked.Count | Should -Be 0
        $row = @($r.Items | Where-Object { $_.TweakId -eq 'test.three' -and $_.Status -eq 'Skipped' })
        $row.Count | Should -Be 1
        $row[0].Title | Should -Be 'action 2'
        $row[0].Reason | Should -BeLike 'could not revert, skipped: *Simulated write error*'
        @($r.Items | Where-Object { $_.Title -like 'Failed entries skipped*' }).Count | Should -Be 1
        $s = ([BackupStore]::new($g.Ctx.Backup.Root)).Load($g.Id)
        $s.IsUndone() | Should -BeTrue
        [string]$s.Entries[1]['UndoSkippedAt'] | Should -Not -BeNullOrEmpty
        $g.Ctx.Registry.GetValue($script:Key, 'A') | Should -Be 1
        $g.Ctx.Registry.GetValue($script:Key, 'C') | Should -Be 1
    }

    It 'etkileşimli onay (Y) hatalıları atlar ve oturumu kapatır' {
        $g = New-ThreeEnv
        $g.Ctx.Registry.FailOnName = 'B'
        $uctx = Copy-Env $g.Ctx -Answers @('y')
        $r = Invoke-FaiEngine -Undo -Context $uctx -Catalog $g.Cat 6>$null
        $uctx.Prompt.Asked[0].Message | Should -BeLike '*Entries not reverted: 1 (test.three)*'
        $r.HasFailures() | Should -BeFalse
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It 'oturum dosyası eylem başına bir kez yazılır (snapshot uygulamadan önce, ikinci tam yazım yok)' {
        $ctx = New-Env
        $cat = New-Catalog (New-Tweak -Id 'test.two' -Actions @((RegSet 'X' 1), (RegSet 'Y' 1)))
        $engine = [Engine]::new($ctx, $cat)
        [void]$engine.Run((New-Profile @('test.two')))
        $engine.Session.SaveCount | Should -Be 3 -Because 'oturum açılışı + eylem başına bir kayıt'
    }

    It 'devam: -Session ile aynı oturuma yazar, tek -Undo hepsini geri alır, devam komutuna kimlik eklenir' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'A', 1, 'DWord')
        $ctx.Registry.Seed($script:Key, 'B', 1, 'DWord')
        $before = Get-State $ctx
        $cat = New-ResumeCatalog
        $c1 = Copy-Env $ctx
        $c1.ResumeCommand = 'powershell.exe -File "x.ps1" -Profile "p"'
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.r1')) -Context $c1 -Catalog $cat 6>$null)
        $id = $ctx.Backup.ListSessionIds()[0]
        $c1.ResumeCommand | Should -Be ('powershell.exe -File "x.ps1" -Profile "p" -Session "{0}"' -f $id)

        $c2 = Copy-Env $ctx
        $c2.ResumeCommand = $c1.ResumeCommand
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.r2')) -Context $c2 -Catalog $cat -Session $id 6>$null)
        $c2.Backup.SessionsOpened | Should -Be 0
        $ctx.Backup.ListSessionIds() | Should -Be @($id)
        ([regex]::Matches($c2.ResumeCommand, '-Session')).Count | Should -Be 1
        ([BackupStore]::new($ctx.Backup.Root)).Load($id).Entries.Count | Should -Be 2

        $r = Invoke-FaiEngine -Undo -Context (Copy-Env $ctx) -Catalog $cat 6>$null
        $r.HasFailures() | Should -BeFalse
        Get-State $ctx | Should -Be $before
    }

    It 'devam: <Case> oturuma yazılmaz; yeni oturum, raporda uyarı' -ForEach @(
        @{ Case = 'geri alınmış' }, @{ Case = 'güvenilmeyen' }, @{ Case = 'olmayan' }
    ) {
        $ctx = New-Env
        $cat = New-ResumeCatalog
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.r1')) -Context $ctx -Catalog $cat 6>$null)
        $id = $ctx.Backup.ListSessionIds()[0]
        $c2 = Copy-Env $ctx
        if ($Case -eq 'geri alınmış') { [void](Invoke-FaiEngine -Undo -Context (Copy-Env $ctx) -Catalog $cat 6>$null) }
        if ($Case -eq 'güvenilmeyen') {
            $sec = [FakeFileSecurityProvider]::new()
            $sec.SeedFile((Join-Path $ctx.Backup.Root ($id + '.json')), 'S-1-5-21-1000-1000-1000-1001')
            $c2.Backup.Security = $sec
        }
        $want = $id
        if ($Case -eq 'olmayan') { $want = '20990101-000000-000-00' }
        $r = Invoke-FaiEngine -Profile (New-Profile @('test.r2')) -Context $c2 -Catalog $cat -Session $want 6>$null
        $c2.Backup.SessionsOpened | Should -Be 1
        $ctx.Backup.ListSessionIds().Count | Should -Be 2
        $r.Find('(backup)').Title | Should -Be 'Resume session not used'
        $r.Find('test.r2').Status | Should -Be 'Applied'
    }
}

Describe '7.6 seçili geri alma (-Undo -Only)' {
    BeforeAll {
        # A, B, C = 1. test.a: A=2; test.bc: B=2, C=2 (iki eylem).
        function New-PairEnv {
            $ctx = New-Env
            foreach ($n in 'A', 'B', 'C') { $ctx.Registry.Seed($script:Key, $n, 1, 'DWord') }
            $cat = New-Catalog @(
                (New-Tweak -Id 'test.a' -Actions @((RegSet 'A' 2)))
                (New-Tweak -Id 'test.bc' -Actions @((RegSet 'B' 2), (RegSet 'C' 2)))
            )
            return @{ Ctx = $ctx; Cat = $cat }
        }
        function Get-Val([ExecutionContext] $Ctx, [string] $Name) { return $Ctx.Registry.GetValue($script:Key, $Name) }
    }

    It 'tek oturum: yalnız seçili tweak ters sırada geri alınır, oturum açık kalır; tam -Undo kalanı alır ve kapatır' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $id = $g.Ctx.Backup.ListSessionIds()[0]

        $r = Invoke-FaiEngine -Undo -Only @('test.bc') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        $r.HasFailures() | Should -BeFalse
        ($r.Items | ForEach-Object { '{0}#{1}#{2}' -f $_.TweakId, $_.Title, $_.Status }) -join ' | ' |
            Should -Be 'test.bc#action 2#Reverted | test.bc#action 1#Reverted'
        $r.Heading | Should -BeLike 'Selected tweaks (test.bc) — undo*'
        Get-Val $g.Ctx 'B' | Should -Be 1
        Get-Val $g.Ctx 'C' | Should -Be 1
        Get-Val $g.Ctx 'A' | Should -Be 2
        $s = ([BackupStore]::new($g.Ctx.Backup.Root)).Load($id)
        $s.IsUndone() | Should -BeFalse
        $s.IsEntryUndone(0) | Should -BeFalse
        $s.IsEntryUndone(1) | Should -BeTrue
        $s.IsEntryUndone(2) | Should -BeTrue

        $u = Invoke-FaiEngine -Undo -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        @($u.Items | Where-Object { $_.Status -eq 'Reverted' } | ForEach-Object { $_.TweakId }) | Should -Be @('test.a')
        $u.Find('(session)').Reason | Should -Be '2 entries'
        Get-Val $g.Ctx 'A' | Should -Be 1
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It 'seçili tweak oturumun son bekleyen kaydıysa oturum kapanır' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        [void](Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null)
        [void](Invoke-FaiEngine -Undo -Only @('test.bc') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null)
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
        Get-Val $g.Ctx 'A' | Should -Be 1
        Get-Val $g.Ctx 'B' | Should -Be 1
    }

    It 'iki oturumda aynı kimlik: hepsi yeniden eskiye geri alınır (ilk duruma döner); -Session yalnız o oturum' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        # Kullanıcı arada değeri değiştirdi; profil (test.bc ile) yeniden uygulandı.
        $g.Ctx.Registry.Seed($script:Key, 'A', 5, 'DWord')
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $ids = $g.Ctx.Backup.ListSessionIds()
        $ids.Count | Should -Be 2

        # -Session: yalnız ikinci oturumun test.a kaydı (A=5'e döner); birinci oturum dokunulmadan kalır.
        $dry = Copy-Env $g.Ctx -DryRun
        $p = Invoke-FaiEngine -Undo -Only @('test.a') -Context $dry -Catalog $g.Cat 6>$null
        @($p.Items | Where-Object { $_.Status -eq 'Planned' }).Count | Should -Be 2 -Because 'önizleme iki oturumu da gösterir'
        @($p.Items | Where-Object { $_.Title -like 'action 1 (session *' }).Count | Should -Be 2
        $g.Ctx.Registry.WriteLog.Clear()
        $r1 = Invoke-FaiEngine -Undo -Only @('test.a') -Session $ids[1] -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        @($r1.Items | Where-Object { $_.Status -eq 'Reverted' }).Count | Should -Be 1
        $r1.Heading | Should -BeLike ('Session {0}, selected tweaks (test.a)*' -f $ids[1])
        Get-Val $g.Ctx 'A' | Should -Be 5
        $store = [BackupStore]::new($g.Ctx.Backup.Root)
        $store.Load($ids[0]).IsEntryUndone(0) | Should -BeFalse

        # -Session'sız: kalan (birinci oturumdaki) kayıt da alınır; birinci oturum kapanır, ikinci (test.bc) açık.
        $r2 = Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        @($r2.Items | Where-Object { $_.Status -eq 'Reverted' }).Count | Should -Be 1
        Get-Val $g.Ctx 'A' | Should -Be 1
        $store = [BackupStore]::new($g.Ctx.Backup.Root)
        $store.Load($ids[0]).IsUndone() | Should -BeTrue
        $store.Load($ids[1]).IsUndone() | Should -BeFalse
        Get-Val $g.Ctx 'B' | Should -Be 2

        # Tam -Undo kalanları (test.bc) alır.
        [void](Invoke-FaiEngine -Undo -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null)
        Get-Val $g.Ctx 'B' | Should -Be 1
        Get-Val $g.Ctx 'C' | Should -Be 1
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It 'iki oturumda geri alma sırası: yeniden eskiye (aynı değer ilk duruma döner)' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $g.Ctx.Registry.Seed($script:Key, 'A', 5, 'DWord')
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $r = Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        $ids = $g.Ctx.Backup.ListSessionIds()
        @($r.Items | Where-Object { $_.Status -eq 'Reverted' } | ForEach-Object { $_.Title }) |
            Should -Be @(('action 1 (session {0})' -f $ids[1]), ('action 1 (session {0})' -f $ids[0]))
        Get-Val $g.Ctx 'A' | Should -Be 1
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It 'kaydı olmayan kimlik: katalogdaysa atlandı, bilinmiyorsa hata; hiçbir yazma, oturum açık' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $c = Copy-Env $g.Ctx
        $writes = Get-FakeWriteCount $c
        $r = Invoke-FaiEngine -Undo -Only @('test.bc', 'test.yok') -Context $c -Catalog $g.Cat 6>$null
        Get-FakeWriteCount $c | Should -Be $writes
        $r.Find('test.bc').Status | Should -Be 'Skipped'
        $r.Find('test.bc').Reason | Should -BeLike 'No backup entry in an open session*'
        $r.Find('test.yok').Status | Should -Be 'Failed'
        $r.Find('test.yok').Reason | Should -BeLike 'Unknown ID*'
        $r.HasFailures() | Should -BeTrue
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -Not -BeNullOrEmpty
        Get-Val $g.Ctx 'A' | Should -Be 2

        # Önceden geri alınmış kimlik ayrıca söylenir; açık oturum kalmasa da -Only 'oturum yok' demez, kimliği raporlar.
        [void](Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null)
        $again = Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        $again.Find('test.a').Status | Should -Be 'Skipped'
        $again.Find('test.a').Reason | Should -BeLike 'No backup entry*'
    }

    It 'oturum içinde önceden geri alınmış seçili kimlik: "already reverted"' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        [void](Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null)
        $r = Invoke-FaiEngine -Undo -Only @('test.a') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        $r.Find('test.a').Status | Should -Be 'Skipped'
        $r.Find('test.a').Reason | Should -BeLike 'already reverted*'
        $r.HasFailures() | Should -BeFalse
    }

    It '-DryRun: yalnız seçili kayıtlar önizlenir, sıfır yazma, hiçbir kayıt işaretlenmez' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $dry = Copy-Env $g.Ctx -DryRun
        $writes = Get-FakeWriteCount $dry
        $r = Invoke-FaiEngine -Undo -Only @('test.a') -Context $dry -Catalog $g.Cat 6>$null
        Get-FakeWriteCount $dry | Should -Be $writes
        @($r.Items | ForEach-Object { '{0}#{1}' -f $_.TweakId, $_.Status }) | Should -Be @('test.a#Planned')
        $r.Heading | Should -BeLike '*PREVIEW*'
        $s = ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest()
        @(0..2 | Where-Object { $s.IsEntryDone($_) }).Count | Should -Be 0
    }

    It '-SkipFailed: seçili hatalı kayıt atlanır, diğer tweak oturumu açık tutar; tam -Undo kalanı alır' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $g.Ctx.Registry.FailOnName = 'B'
        $c = Copy-Env $g.Ctx -Unattended
        $r = Invoke-FaiEngine -Undo -Only @('test.bc') -SkipFailed -Context $c -Catalog $g.Cat 6>$null
        $r.HasFailures() | Should -BeFalse
        $c.Prompt.Asked.Count | Should -Be 0
        $r.Find('(session)').Title | Should -Be 'Failed entries skipped, session left open for the other entries'
        Get-Val $g.Ctx 'C' | Should -Be 1
        $s = ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest()
        $s | Should -Not -BeNullOrEmpty
        [string]$s.Entries[1]['UndoSkippedAt'] | Should -Not -BeNullOrEmpty

        $g.Ctx.Registry.FailOnName = ''
        $u = Invoke-FaiEngine -Undo -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        @($u.Items | Where-Object { $_.Status -eq 'Reverted' } | ForEach-Object { $_.TweakId }) | Should -Be @('test.a')
        Get-Val $g.Ctx 'B' | Should -Be 2 -Because 'atlanan kayıt sonraki -Undo''da yeniden denenmez'
        ([BackupStore]::new($g.Ctx.Backup.Root)).GetLatest() | Should -BeNullOrEmpty
    }

    It 'seçili hata (soru: hayır) kaydı bekletir; yeniden -Undo -Only yalnız onu dener' {
        $g = New-PairEnv
        [void](Invoke-FaiEngine -Profile (New-Profile @('test.a', 'test.bc')) -Context $g.Ctx -Catalog $g.Cat 6>$null)
        $g.Ctx.Registry.FailOnName = 'B'
        $c = Copy-Env $g.Ctx -Answers @('n')
        $r = Invoke-FaiEngine -Undo -Only @('test.bc') -Context $c -Catalog $g.Cat 6>$null
        $r.HasFailures() | Should -BeTrue
        $c.Prompt.Asked[0].Message | Should -BeLike '*Entries not reverted: 1 (test.bc)*a later -Undo will not retry*'
        $g.Ctx.Registry.FailOnName = ''
        $r2 = Invoke-FaiEngine -Undo -Only @('test.bc') -Context (Copy-Env $g.Ctx) -Catalog $g.Cat 6>$null
        @($r2.Items | Where-Object { $_.Status -eq 'Reverted' }).Count | Should -Be 1
        Get-Val $g.Ctx 'B' | Should -Be 1
        Get-Val $g.Ctx 'A' | Should -Be 2
    }
}

Describe 'Uygulama sonrası doğrulama' {
    BeforeAll {
        # Deneme eylemi (yalnız bu testler; Fake sağlayıcılarla "uygulandı ama tutmadı" kurulamaz): Test hep $false,
        # Apply bir şey yazmaz. Kip: NotHolding | Boom (Apply'dan sonra Test hata atar) | Exempt (VerifyAfterApply $false).
        # FixedTweak: motor eylemleri WithParams ile tanımdan yeniden kurar; deneme eylemi kalsın diye kendini döndürür.
        $script:ProbeType, $script:FixedTweakType = & ([scriptblock]::Create(@'
class VerifyProbeAction : ActionBase {
    [string] $Mode
    [bool] $Applied = $false
    [int] $TestCount = 0

    VerifyProbeAction([string] $Mode) : base(@{ Type = 'Probe' }) { $this.Mode = $Mode }

    [bool] Test([ExecutionContext] $Ctx) {
        $this.TestCount++
        if ($this.Mode -eq 'Boom' -and $this.Applied) { throw 'boom' }
        return $false
    }
    [hashtable] Snapshot([ExecutionContext] $Ctx) { return @{} }
    [void] Apply([ExecutionContext] $Ctx) { $this.Applied = $true }
    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) { }
    [string] Describe() { return 'Probe action' }
    [bool] VerifyAfterApply() { return ($this.Mode -ne 'Exempt') }
}

class FixedTweak : Tweak {
    [Tweak] WithParams([hashtable] $Overrides) { return $this }
}
[VerifyProbeAction]
[FixedTweak]
'@))

        function New-Probe([string] $Mode = 'NotHolding') { return $script:ProbeType::new($Mode) }

        # Eylemler: tanım (hashtable) ya da hazır eylem (deneme); hazır eylemin yerine önce yer tutucu tanım kurulur.
        function Invoke-One([ExecutionContext] $Ctx, [object[]] $Actions) {
            $defs = @(foreach ($a in $Actions) { if ($a -is [ActionBase]) { RegSet 'Placeholder' 0 } else { $a } })
            $built = New-Tweak -Id 'test.verify' -Actions $defs
            $t = $script:FixedTweakType::new()
            foreach ($p in $built.PSObject.Properties) { $t.($p.Name) = $p.Value }
            for ($i = 0; $i -lt $Actions.Count; $i++) { if ($Actions[$i] -is [ActionBase]) { $t.Actions[$i] = $Actions[$i] } }
            return (Invoke-FaiEngine -Profile (New-Profile @('test.verify')) -Context $Ctx -Catalog (New-Catalog $t) 6>$null)
        }
    }

    It 'Apply sonrası hedef tutmuyorsa Partial + neden; hata sayılmaz, kalan eylemler uygulanır' {
        $ctx = New-Env
        $r = Invoke-One $ctx @((RegSet 'V1' 1), (New-Probe), (RegSet 'V2' 2))

        $item = $r.Find('test.verify')
        $item.Status | Should -Be 'Partial'
        $item.Reason | Should -Be 'action 2 (Probe) not in effect after apply'
        $item.Lines.Count | Should -Be 3
        $ctx.Registry.GetValue($script:Key, 'V2') | Should -Be 2
        $r.HasFailures() | Should -BeFalse
        $r.Summary() | Should -Match 'PARTIAL: 1'
        $lines = @($r.ItemLines($false))
        $lines.Count | Should -Be 1
        $lines[0]['Text'] | Should -BeLike '*`[PARTIAL`] test.verify*not in effect after apply*'
    }

    It 'tutmayan her eylem nedende ayrı yazılır' {
        $r = Invoke-One (New-Env) @((New-Probe), (New-Probe))
        $r.Find('test.verify').Reason | Should -Be 'action 1 (Probe) not in effect after apply; action 2 (Probe) not in effect after apply'
    }

    It 'hedef tutuyorsa Applied, neden boş' {
        $r = Invoke-One (New-Env) @(RegSet 'V1' 1)
        $r.Find('test.verify').Status | Should -Be 'Applied'
        $r.Find('test.verify').Reason | Should -BeNullOrEmpty
    }

    It 'muaf eylem doğrulanmaz (VerifyAfterApply $false, Test hep $false)' {
        $r = Invoke-One (New-Env) @(New-Probe 'Exempt')
        $r.Find('test.verify').Status | Should -Be 'Applied'
    }

    It 'Apply sonrası Test hata fırlatırsa Partial + neden' {
        $r = Invoke-One (New-Env) @(New-Probe 'Boom')

        $r.Find('test.verify').Status | Should -Be 'Partial'
        $r.Find('test.verify').Reason | Should -BeLike 'action 1 (Probe) could not be verified after apply: *boom*'
        $r.HasFailures() | Should -BeFalse
    }

    It '-DryRun: doğrulama yok (Test yalnız bekleyen denetiminde bir kez)' {
        $ctx = New-Env -DryRun
        $probe = New-Probe
        $r = Invoke-One $ctx @($probe)
        $r.Find('test.verify').Status | Should -Be 'Planned'
        $probe.TestCount | Should -Be 1
    }

    It 'muaf türler' {
        $exempt = @(
            @{ Type = 'RestorePoint'; Description = 'x' }
            @{ Type = 'Reboot'; Firmware = $true }
            @{ Type = 'OpenSettings'; Uri = 'ms-settings:activation'; Message = 'x' }
            @{ Type = 'WindowsUpdate' }
            @{ Type = 'MMAgent'; Feature = 'MemoryCompression'; Enabled = $false }
            @{ Type = 'MMAgent'; Feature = 'PageCombining'; Enabled = $false }
        )
        foreach ($d in $exempt) { (New-FaiAction -Definition $d).VerifyAfterApply() | Should -BeFalse -Because $d.Type }
        $checked = @(
            (RegSet 'V' 1)
            @{ Type = 'MMAgent'; Feature = 'OperationAPI'; Enabled = $false }
        )
        foreach ($d in $checked) { (New-FaiAction -Definition $d).VerifyAfterApply() | Should -BeTrue -Because $d.Type }
    }
}

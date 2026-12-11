#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# -Status (7.15): katalogdaki tweak'lerin makinedeki durumu; salt okunur. Fake sağlayıcılar.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Load-Fakes.ps1')

    $script:Key = 'HKCU:\Software\FAI_WinOP_Test\Status'
    $script:Seq = 0

    # Erişim reddi: 'Secret' adlı değer okunamaz. Taban sınıf bundle yüklenince var olduğu için sınıf sonradan derlenir.
    . ([scriptblock]::Create(@'
class DenyingRegistryProvider : FakeRegistryProvider {
    [bool] ValueExists([string] $Path, [string] $Name) {
        if ($Name -eq 'Secret') { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        return ([FakeRegistryProvider]$this).ValueExists($Path, $Name)
    }
}
function New-DenyingRegistry { return [DenyingRegistryProvider]::new() }
'@))

    function New-Env {
        $script:Seq++
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive ("st{0}" -f $script:Seq))
        $ctx.Registry = New-DenyingRegistry
        return $ctx
    }

    function New-T {
        param([string] $Id, [string[]] $Names, [object[]] $Conditions = @())
        $actions = @($Names | ForEach-Object { @{ Type = 'Registry'; Path = $script:Key; Name = $_; Value = 1; Kind = 'DWord' } })
        $d = @{ Id = $Id; Title = "Title $Id"; Description = 'test'; Category = 'ui'; Risk = 'Safe'; Actions = $actions }
        if ($Conditions.Count -gt 0) { $d['Conditions'] = $Conditions }
        return [Tweak]::FromHashtable($d, 'test')
    }

    function New-TestCatalog {
        $c = @{}
        foreach ($t in @(
                (New-T -Id 'ui.applied' -Names 'A'),
                (New-T -Id 'ui.extra' -Names 'E'),
                (New-T -Id 'ui.extra-two' -Names 'F'),
                (New-T -Id 'ui.partial' -Names 'A', 'Missing'),
                (New-T -Id 'ui.clean' -Names 'Missing', 'Missing2'),
                (New-T -Id 'ui.other-machine' -Names 'A' -Conditions @(@{ MinRamGB = 4096 })),
                (New-T -Id 'ui.denied' -Names 'A', 'Secret')
            )) { $c[$t.Id] = $t }
        return $c
    }

    function Set-Applied([ExecutionContext] $Ctx, [string[]] $Names) {
        foreach ($n in $Names) { $Ctx.Registry.Seed($script:Key, $n, 1, 'DWord') }
    }

    function Write-Profile([string] $Name, [string[]] $Ids) {
        $path = Join-Path $TestDrive ($Name + '.json')
        $json = @{ name = $Name; tweaks = @($Ids) } | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
        return $path
    }

    function Get-Screen([scriptblock] $Body) {
        return @(& $Body 6>&1 | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { [string]$_ })
    }
}

Describe 'Get-FaiTweakStatus' {
    BeforeAll {
        $script:Ctx = New-Env
        Set-Applied $script:Ctx @('A', 'E', 'F')
        $fp = Import-FaiProfileFile -Path (Write-Profile 'mine' @('ui.applied', 'ui.clean'))
        $script:Rows = @{}
        foreach ($r in (Get-FaiTweakStatus -FaiProfile $fp -Context $script:Ctx -Catalog (New-TestCatalog))) { $script:Rows[$r['Id']] = $r }
    }

    It '<Id> → <State>' -ForEach @(
        @{ Id = 'ui.applied'; State = 'Applied' }
        @{ Id = 'ui.partial'; State = 'Partial' }
        @{ Id = 'ui.clean'; State = 'NotApplied' }
        @{ Id = 'ui.other-machine'; State = 'NotApplicable' }
        @{ Id = 'ui.denied'; State = 'Unknown' }
    ) {
        $script:Rows[$Id]['State'] | Should -Be $State
    }

    It 'katalogdaki her tweak bir satır; profil işareti doğru' {
        $script:Rows.Count | Should -Be 7
        @($script:Rows.Values | Where-Object { $_['InProfile'] } | ForEach-Object { $_['Id'] } | Sort-Object) | Should -Be @('ui.applied', 'ui.clean')
    }

    It 'erişim reddinin nedeni satırda' {
        $script:Rows['ui.denied']['Reason'] | Should -Match 'Access is denied'
    }

    It 'yazma çağrısı ve yedek oturumu yok' {
        Get-FakeWriteCount $script:Ctx | Should -Be 0
        @($script:Ctx.Backup.GetOpen()).Count | Should -Be 0
    }

    It 'profilin parametreleriyle denetler' {
        $ctx = New-Env
        $ctx.Registry.Seed($script:Key, 'Level', 7, 'DWord')
        $t = [Tweak]::FromHashtable(@{
                Id = 'ui.level'; Title = 'Level'; Description = 'test'; Category = 'ui'; Risk = 'Safe'; Params = @{ level = 1 }
                Actions = @(@{ Type = 'Registry'; Path = $script:Key; Name = 'Level'; Value = '{{level}}'; Kind = 'DWord' })
            }, 'test')
        $fp = [Profile]::new()
        $fp.Name = 'p'
        $fp.Tweaks = @(@{ Id = 'ui.level'; Params = @{ level = 7 } })
        (Get-FaiTweakStatus -FaiProfile $fp -Context $ctx -Catalog @{ 'ui.level' = $t })[0]['State'] | Should -Be 'Applied'
    }
}

Describe '-Status (CLI)' {
    It 'satırlar, sayılar; profil dışı uygulanmışlar vurgulanır ve tek -Undo -Only satırı' {
        $ctx = New-Env
        Set-Applied $ctx @('A', 'E', 'F')
        $path = Write-Profile 'mine' @('ui.applied', 'ui.clean')
        $lines = Get-Screen { Invoke-FaiCli -Bound @{ Status = $true; Profile = $path } -Context $ctx -Catalog (New-TestCatalog) }
        $screen = $lines -join "`n"
        $screen | Should -Match '\* applied\s+ui\.applied'
        $screen | Should -Match '\* not applied\s+ui\.clean'
        $screen | Should -Match 'partial\s+ui\.partial'
        $screen | Should -Match 'not applicable\s+ui\.other-machine'
        $screen | Should -Match 'unknown\s+ui\.denied'
        $screen | Should -Match 'ui\.extra .*<- not in profile'
        $screen | Should -Not -Match 'ui\.applied .*<- not in profile'
        $screen | Should -Match 'Summary: applied: 3, partial: 1, not applied: 1, not applicable: 1, unknown: 1'
        @($lines | Where-Object { $_ -match '-Undo -Only' }) | Should -Be @('To revert what FAI_WinOP changed: -Undo -Only ui.extra,ui.extra-two')
        Get-FakeWriteCount $ctx | Should -Be 0
    }

    It 'profil dışında uygulanmış yoksa -Undo önerisi yok' {
        $ctx = New-Env
        $path = Write-Profile 'bos' @('ui.clean')
        $screen = (Get-Screen { Invoke-FaiCli -Bound @{ Status = $true; Profile = $path } -Context $ctx -Catalog (New-TestCatalog) }) -join "`n"
        $screen | Should -Not -Match '-Undo'
    }

    It '-Profile verilmezse fedai; gömülü katalogun tamamında yazma yok, çıkış 0' {
        $ctx = New-FakeContext -BackupRoot (Join-Path $TestDrive 'st-full')
        $out = @(Invoke-FaiCli -Bound @{ Status = $true } -Context $ctx 6>&1)
        $out[-1] | Should -Be 0
        ($out | Out-String) | Should -Match "in profile 'fedai'"
        Get-FakeWriteCount $ctx | Should -Be 0
        @($ctx.Backup.GetOpen()).Count | Should -Be 0
    }
}

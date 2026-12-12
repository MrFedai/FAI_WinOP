<#
.SYNOPSIS
    WinOP akışını Linux / WSL'de (pwsh 7) gerçek konsolla dener; Windows'a ve bu makineye hiçbir şey yazmaz.

.DESCRIPTION
    Fake sağlayıcılı bundle'ı (dist/install.fakes.ps1) üretir, yükler; Fake bağlamın soru sağlayıcısını gerçek konsol
    (WindowsPromptProvider: Read-Host + Console.ReadKey) ile değiştirip Invoke-FaiCli'yi install.ps1 ile aynı
    parametrelerle çağırır. Sorular, menü, Y/n / YES onayları, PARTIAL okuma ve rapor gerçekteki gibi akar;
    bütün "yazma"lar bellekteki Fake sağlayıcılara gider. Yedek (BackupStore) geçici klasörde, sonunda silinir.
    Fake sistem temiz Windows 11 görünümüyle başlar (Initialize-FakeShellState); geri kalanı boş, durum okuması
    "uygulanmamış" görür. Simüle edilen PC bütün koşulları tutar (NVIDIA + AMD GPU, Windows Home): menüde gri satır
    kalmaz; gerçek makinede koşulu tutmayan satır gri olur.

.EXAMPLE
    pwsh -NoProfile -File tools/Try-Flow.ps1                      # menü (tuşlu liste)
    pwsh -NoProfile -File tools/Try-Flow.ps1 -Profile fedai       # profil soru akışı
    pwsh -NoProfile -File tools/Try-Flow.ps1 -Profile fedai -DryRun
    pwsh -NoProfile -File tools/Try-Flow.ps1 -List
#>
[CmdletBinding()]
param(
    [Alias('Profile')] [string] $FaiProfile = '',
    [switch] $DryRun,
    [switch] $Unattended,
    [switch] $Undo,
    [string] $Session = '',
    [switch] $SkipFailed,
    [string[]] $Only = @(),
    [string[]] $Skip = @(),
    [switch] $UpdatesOn,
    [switch] $UpdatesOff,
    [switch] $List,
    [switch] $Status
)

$ErrorActionPreference = 'Stop'
# Bundle'ı nokta-kaynak yapmak onun param bloğunu bu kapsamda çalıştırır (aynı adlı değişkenler ezilir): önce kopyala.
$tryBound = @{}
foreach ($k in @($PSBoundParameters.Keys)) { $tryBound[[string]$k] = $PSBoundParameters[$k] }
$tryRepo = Split-Path -Parent $PSScriptRoot
$tryBundle = Join-Path (Join-Path $tryRepo 'dist') 'install.fakes.ps1'

Write-Host 'Building fakes bundle...' -ForegroundColor DarkGray
& (Join-Path (Join-Path $tryRepo 'build') 'Bundle.ps1') -OutFile $tryBundle -IncludeFakes 6>&1 | Out-Null
. $tryBundle

$tryBackup = Join-Path ([System.IO.Path]::GetTempPath()) ('fai-tryflow-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tryBackup -Force)
$tryCode = 1
try {
    $tryCtx = New-FakeContext -BackupRoot $tryBackup
    Initialize-FakeShellState -Ctx $tryCtx
    $tryCtx.Prompt = [WindowsPromptProvider]::new()
    # Bütün koşulları tutan makine: her menü satırı görünür ve seçilebilir (NVIDIA + AMD + Home).
    $tryCtx.SystemInfo.Nvidia = $true
    $tryCtx.SystemInfo.Amd = $true
    $tryCtx.SystemInfo.Edition = 'Core'
    Write-Host 'SIMULATION: Fake providers, nothing is written to Windows or to this machine.' -ForegroundColor Magenta
    Write-Host 'Simulated PC: NVIDIA + AMD GPU, Windows Home, so every menu row is available (a real PC greys out rows it does not match). Exit: Ctrl+C.' -ForegroundColor Magenta
    $tryCode = Invoke-FaiCli -Bound $tryBound -Context $tryCtx
    Write-Host ''
    Write-Host ('SIMULATION done: exit code {0}, fake writes {1}.' -f $tryCode, (Get-FakeWriteCount $tryCtx)) -ForegroundColor Magenta
}
finally {
    Remove-Item -LiteralPath $tryBackup -Recurse -Force -ErrorAction SilentlyContinue
}
exit $tryCode

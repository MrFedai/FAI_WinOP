# Risk politikası (docs/ROADMAP.md 2.2):
#   Safe     doğrudan uygulanır
#   Caution  tek satır soru '<Title>: apply? [Y/n]' (Enter = evet; girdi yönlendirilmişse hayır); -Unattended'da profilde autoConfirm yoksa atlanır
#   Risk     '⛔ <Title>: ...' + "YES" yazdırılır; -Unattended'da ASLA uygulanmaz (autoConfirm de işlemez)
# Sorular çalıştırmanın BAŞINDA toplanır (Engine: plan → sorular → kesintisiz uygulama): Decide soru sormaz, soru
# gerekiyorsa NeedsAnswer döndürür; motor Ask ile sorar ve yanıtı uygulama aşamasına taşır.
# Soruda 'i' uzun açıklamayı ve uyarıyı, 'l' yapılacaklar tablosunu (bloat: kaldırılacak paketler) gösterir; ardından
# aynı soru yeniden sorulur. Başka her yanıt hayır.
# -DryRun'da soru sorulmaz; karar "sorulacak" notuyla önizlenir.

class RiskDecision {
    [bool] $Apply
    [string] $Reason
    # Gerçek çalışmada kullanıcıya sorulacak mı / soruldu mu.
    [bool] $Prompted = $false
    # Etkileşimli soru gerekiyor (Decide): yanıtı motor çalıştırma başında Ask ile alır.
    [bool] $NeedsAnswer = $false

    RiskDecision([bool] $Apply, [string] $Reason) {
        $this.Apply = $Apply
        $this.Reason = $Reason
    }
}

class RiskPolicy {
    # 'i' / 'l' ile ayrıntı istemenin üst sınırı (bitmeyen girdi akışına karşı); aşılırsa yanıt hayır sayılır.
    static [int] $MaxRetries = 20

    static [string[]] Levels() { return [string[]]@('Safe', 'Caution', 'Risk') }

    # '  To do (N):' + '  1. ...' satırları; boşsa boş metin.
    static [string] FormatDetails([string[]] $Details) {
        $rows = @($Details | Where-Object { $_ })
        if ($rows.Count -eq 0) { return '' }
        $width = ([string]$rows.Count).Length
        $lines = New-Object 'System.Collections.Generic.List[string]'
        $lines.Add(('  To do ({0}):' -f $rows.Count))
        for ($i = 0; $i -lt $rows.Count; $i++) { $lines.Add(('  {0}. {1}' -f ([string]($i + 1)).PadLeft($width), $rows[$i])) }
        return (($lines -join "`n") + "`n")
    }

    # Soru sormadan karar. Etkileşimli Caution / Risk'te Apply $false + NeedsAnswer $true döner (soru Ask ile).
    static [RiskDecision] Decide([ExecutionContext] $Ctx, [string] $Risk, [bool] $AutoConfirm) {
        if ($Risk -eq 'Safe') { return [RiskDecision]::new($true, 'Safe') }

        if ($Risk -eq 'Caution') {
            if ($AutoConfirm) { return [RiskDecision]::new($true, 'Caution: autoConfirm in profile') }
            if ($Ctx.Unattended) { return [RiskDecision]::new($false, 'Unattended mode: Caution needs autoConfirm in the profile') }
            if ($Ctx.DryRun) {
                $d = [RiskDecision]::new($true, 'Caution: will ask to confirm (Y/n) at the start of the run')
                $d.Prompted = $true
                return $d
            }
            if ($null -eq $Ctx.Prompt) { return [RiskDecision]::new($false, 'No prompt provider') }
            $q = [RiskDecision]::new($false, 'Caution: not confirmed')
            $q.NeedsAnswer = $true
            return $q
        }

        if ($Risk -eq 'Risk') {
            if ($Ctx.Unattended) { return [RiskDecision]::new($false, 'Unattended mode: Risk is never applied') }
            if ($Ctx.DryRun) {
                $d = [RiskDecision]::new($true, 'Risk: will ask you to type "YES" at the start of the run')
                $d.Prompted = $true
                return $d
            }
            if ($null -eq $Ctx.Prompt) { return [RiskDecision]::new($false, 'No prompt provider') }
            $q = [RiskDecision]::new($false, 'Risk: not confirmed')
            $q.NeedsAnswer = $true
            return $q
        }

        return [RiskDecision]::new($false, "Unknown risk level: $Risk")
    }

    # Tek satır soru (Prompt sağlayıcısının ReadLine'ı). Caution: Enter (yalnız IsInteractive) / y / yes = evet. Risk: yalnız tam 'YES'.
    # 'i': Description + Confirm uyarısı; 'l': Details tablosu (boşsa bilgi satırı). Sonra aynı soru yeniden.
    static [RiskDecision] Ask([ExecutionContext] $Ctx, [string] $Risk, [string] $Title, [string] $Description, [string] $ConfirmText, [string[]] $Details) {
        $isRisk = ($Risk -eq 'Risk')
        $question = '{0}: apply? [Y/n]' -f $Title
        if ($isRisk) { $question = '⛔ {0}: apply? Type YES to confirm' -f $Title }
        $yes = $false
        for ($n = 0; $n -le [RiskPolicy]::MaxRetries; $n++) {
            $answer = [string]$Ctx.Prompt.ReadLine($question)
            $a = $answer.Trim()
            $key = $a.ToLowerInvariant()
            if ($key -eq 'i') {
                [RiskPolicy]::ShowInfo($Ctx, $isRisk, $Description, $ConfirmText)
                continue
            }
            if ($key -eq 'l') {
                [RiskPolicy]::ShowList($Ctx, $Details)
                continue
            }
            if ($isRisk) { $yes = ($a -ceq 'YES') }
            # Enter yalnız gerçek konsolda evet: yönlendirilmiş girdide (boru, EOF) boş yanıt hayır sayılır.
            elseif ($key -eq '') { $yes = [bool]$Ctx.Prompt.IsInteractive() }
            else { $yes = (@('y', 'yes') -contains $key) }
            break
        }
        $r = $null
        if ($isRisk) {
            $r = [RiskDecision]::new($yes, 'Risk: "YES" typed')
            if (-not $yes) { $r.Reason = 'Risk: not confirmed' }
        }
        else {
            $r = [RiskDecision]::new($yes, 'Caution: confirmed by user')
            if (-not $yes) { $r.Reason = 'Caution: declined by user' }
        }
        $r.Prompted = $true
        return $r
    }

    hidden static [void] ShowInfo([ExecutionContext] $Ctx, [bool] $IsRisk, [string] $Description, [string] $ConfirmText) {
        $shown = $false
        if ($Description) {
            $Ctx.Prompt.WriteLine(('  ' + $Description), '')
            $shown = $true
        }
        if ($ConfirmText) {
            $color = 'Yellow'
            $mark = '⚠'
            if ($IsRisk) {
                $color = 'Red'
                $mark = '⛔'
            }
            $Ctx.Prompt.WriteLine(('  {0} {1}' -f $mark, $ConfirmText), $color)
            $shown = $true
        }
        if (-not $shown) { $Ctx.Prompt.WriteLine('  No further details.', '') }
    }

    hidden static [void] ShowList([ExecutionContext] $Ctx, [string[]] $Details) {
        $table = [RiskPolicy]::FormatDetails($Details)
        if (-not $table) {
            $Ctx.Prompt.WriteLine('  No list for this item.', '')
            return
        }
        foreach ($line in ($table.TrimEnd("`n") -split "`n")) { $Ctx.Prompt.WriteLine($line, '') }
    }
}

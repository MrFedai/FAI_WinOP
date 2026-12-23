# EdgeRemoveAction (bloat.edge-remove): Microsoft Edge'i (Chromium) kaldırır; WebView2 Runtime ve EdgeUpdate'e dokunmaz
# (WebView2 güncellemeleri EdgeUpdate ile gelir; WhatsApp ve birçok uygulama WebView2'ye bağlı). Yalnız $Ctx.Edge üzerinden.
#
#   @{ Type='EdgeRemove' }
# Edge'in yeniden kurulmasını engelleyen EdgeUpdate ilkesi ve microsoft-edge: yönlendirmesi tweak'te ayrı Registry /
# File eylemleridir. Tweak'te bu eylem ilkeden ÖNCE gelmeli: geri alma ters sırada çalışır, ilke kalkınca Edge kurulur.
# Uygulama sonrası Edge hâlâ kuruluysa hata; WebView2 kaybolduysa yüksek sesli uyarı (Edge kaldırıcısı onu silmemeli).

class EdgeRemoveAction : ActionBase {
    EdgeRemoveAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] Validate([object] $Def) {
        return [ActionBase]::NewErrors($Def, @('Type')).ToArray()
    }

    [bool] Test([ExecutionContext] $Ctx) { return (-not $Ctx.Edge.GetEdgeVersion()) }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        return @{ EdgeVersion = $Ctx.Edge.GetEdgeVersion(); WebView2Version = $Ctx.Edge.GetWebView2Version() }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        $webView = $Ctx.Edge.GetWebView2Version()
        if (-not $webView) { $Ctx.Logger.Warn('WebView2 Runtime is not installed; apps such as WhatsApp need it (removing Edge does not change this).') }
        $Ctx.Edge.UninstallEdge()
        $left = $Ctx.Edge.GetEdgeVersion()
        if ($left) { throw "Edge could not be removed (still installed: $left)" }
        if ($webView -and -not $Ctx.Edge.GetWebView2Version()) {
            $Ctx.Logger.Error('WARNING: WebView2 Runtime not found after Edge removal; WhatsApp may not work. Reinstall WebView2.')
        }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        if (-not $Snapshot['EdgeVersion']) { return }
        if ($Ctx.Edge.GetEdgeVersion()) { return }
        $Ctx.Edge.InstallEdge()
    }

    [string] Describe() { return 'Microsoft Edge is removed (WebView2 Runtime and its updater stay)' }

    [string] Preview([ExecutionContext] $Ctx) {
        $edge = $Ctx.Edge.GetEdgeVersion()
        if (-not $edge) { $edge = 'none' }
        $wv = $Ctx.Edge.GetWebView2Version()
        if (-not $wv) { $wv = 'none' }
        return ('{0} [current Edge: {1}; WebView2: {2}]' -f $this.Describe(), $edge, $wv)
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        $now = $Ctx.Edge.GetEdgeVersion()
        $old = [string]$Snapshot['EdgeVersion']
        $shown = $now
        if (-not $now) { $shown = 'not installed' }
        $will = 'be installed again (was {0}; the current version is installed)' -f $old
        if (-not $old) { $will = 'be left as it is (Edge was not installed before)' }
        elseif ($now) { $will = 'be left as it is (Edge is installed)' }
        return ('Microsoft Edge: currently {0} → will {1}' -f $shown, $will)
    }
}

# ScheduledTaskAction: zamanlanmış görevi etkinleştirir / devre dışı bırakır. Yalnız $Ctx.Tasks üzerinden.
#
#   @{ Type='ScheduledTask'; Path='\Microsoft\Windows\Customer Experience Improvement Program\Consolidator'; State='Disabled' }
# Path: klasör + görev adı, '\' ile başlar. State: Enabled | Disabled. Görev yoksa eylem atlanır (servis gibi).

class ScheduledTaskAction : ActionBase {
    ScheduledTaskAction([hashtable] $Definition) : base($Definition) { }

    static [string[]] States() { return [string[]]@('Enabled', 'Disabled') }

    static [string[]] Validate([object] $Def) {
        $e = [ActionBase]::NewErrors($Def, @('Type', 'Path', 'State'))
        if ([ActionBase]::Required($Def, 'Path', $e) -and ($Def['Path'] -isnot [string] -or $Def['Path'] -notmatch '^\\(.+\\)?[^\\]+$')) {
            $e.Add('Path: must be in the form ''\Folder\Task'' (starts with \, does not end with \)')
        }
        if ([ActionBase]::Required($Def, 'State', $e) -and ($Def['State'] -isnot [string] -or [ScheduledTaskAction]::States() -cnotcontains $Def['State'])) {
            $e.Add('State: must be one of ' + ([ScheduledTaskAction]::States() -join ', '))
        }
        return $e.ToArray()
    }

    [string] TaskPath() { return [string]$this.Definition['Path'] }

    [bool] Test([ExecutionContext] $Ctx) {
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) { return $true }
        return ($now -eq [string]$this.Definition['State'])
    }

    [hashtable] Snapshot([ExecutionContext] $Ctx) {
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) { return @{ Exists = $false } }
        return @{ Exists = $true; State = $now }
    }

    [void] Apply([ExecutionContext] $Ctx) {
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) {
            $Ctx.Logger.Warn('Scheduled task not found, skipped: ' + $this.TaskPath())
            return
        }
        $want = [string]$this.Definition['State']
        if ($now -ne $want) { $Ctx.Tasks.SetTaskEnabled($this.TaskPath(), ($want -eq 'Enabled')) }
    }

    [void] Revert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        if (-not $Snapshot['Exists']) { return }
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) { return }
        $want = [string]$Snapshot['State']
        if ($now -ne $want) { $Ctx.Tasks.SetTaskEnabled($this.TaskPath(), ($want -eq 'Enabled')) }
    }

    [string] Describe() {
        $word = 'disabled'
        if ([string]$this.Definition['State'] -eq 'Enabled') { $word = 'enabled' }
        return ('Scheduled task: {0} → {1}' -f $this.TaskPath(), $word)
    }

    [string] Preview([ExecutionContext] $Ctx) {
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) { return ('{0} [task not found, will be skipped]' -f $this.Describe()) }
        return ('{0} [current: {1}]' -f $this.Describe(), $now)
    }

    [string] PreviewRevert([ExecutionContext] $Ctx, [hashtable] $Snapshot) {
        if (-not $Snapshot['Exists']) { return ('Scheduled task {0}: was not in the backup, left untouched on revert' -f $this.TaskPath()) }
        $now = $Ctx.Tasks.GetTaskState($this.TaskPath())
        if (-not $now) { return ('Scheduled task {0}: current: none, revert will be skipped' -f $this.TaskPath()) }
        return ('Scheduled task {0}: currently {1} → will revert to {2}' -f $this.TaskPath(), $now, $Snapshot['State'])
    }
}

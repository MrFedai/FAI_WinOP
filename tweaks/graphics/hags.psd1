@{
    Id          = 'graphics.hags'
    Title       = 'Hardware-accelerated GPU scheduling on'
    Description = 'Turns on hardware-accelerated GPU scheduling (HAGS): GraphicsDrivers HwSchMode = 2. Restart required. Takes effect only with a supported GPU and driver; on an unsupported one the value is ignored. Can lower latency in some games, but some drivers or games stutter and VR can have problems. Undo: -Undo -Only graphics.hags.'
    Category    = 'graphics'
    Risk        = 'Caution'
    Confirm     = 'Hardware-accelerated GPU scheduling will be turned on (restart required). Some drivers or games may stutter and VR may have problems. To turn it off again: -Undo -Only graphics.hags'
    Actions     = @(
        @{ Type = 'Registry'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name = 'HwSchMode'; Value = 2; Kind = 'DWord' }
    )
}

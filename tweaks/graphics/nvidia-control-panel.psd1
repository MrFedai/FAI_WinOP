@{
    Id          = 'graphics.nvidia-control-panel'
    Title       = 'NVIDIA Control Panel: install from Microsoft Store'
    Description = 'Installs NVIDIA Control Panel (Microsoft Store package NVIDIACorp.NVIDIAControlPanel) with winget. Needed because with automatic Store downloads off (setup.store-optimize) the panel of a DCH driver does not arrive on its own. An installed panel is left as it is. Neither NVIDIA App nor GeForce Experience is installed.'
    Category    = 'graphics'
    Risk        = 'Safe'
    Conditions  = @('HasNvidia')
    # winget msstore kurulumu Store'un AutoDownload ilkesinden bağımsız; sıra önemli değil.
    Actions     = @(
        @{ Type = 'App'; Id = '9NF8H0H7WMLT'; Source = 'msstore' }
    )
}

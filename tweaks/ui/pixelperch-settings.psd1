@{
    Id          = 'ui.pixelperch-settings'
    Title       = 'PixelPerch settings'
    Description = 'PixelPerch (Store version, catalog app pixelperch) gets a prepared settings file (config.toml in its LocalState folder): taskbar pins, widgets and appearance as in the fedai setup. Pinned paths are stored as %APPDATA% and resolved to the real folder when the file is written; the weather location is left empty. PixelPerch is closed while the file is written and started again if it was running. If PixelPerch is not installed, the tweak is not applicable (nothing to do). The previous config.toml is backed up; Undo puts it back byte for byte (or deletes the file if there was none).'
    Category    = 'ui'
    Risk        = 'Safe'
    Actions     = @(
        # Kaynak: kullanıcının canlı config.toml'unun ayıklanmış kopyası (hava durumu konumu boş, yollar %APPDATA%).
        @{ Type = 'File'; Package = 'Rover1218.PixelPerch_307vtpx71x2z8'; Path = '%LOCALAPPDATA%\Packages\Rover1218.PixelPerch_307vtpx71x2z8\LocalState\config.toml'; ExpandVariables = 'Backslash'; Content = @'
__PIXELPERCH_CONFIG_TOML__
'@ }
    )
}

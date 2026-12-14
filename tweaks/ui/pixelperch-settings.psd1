@{
    Id          = 'ui.pixelperch-settings'
    Title       = 'PixelPerch settings'
    Description = 'PixelPerch (Store version, catalog app pixelperch) gets a prepared settings file (config.toml in its LocalState folder): taskbar pins, widgets and appearance as in the fedai setup. Pinned paths are stored as %APPDATA% and resolved to the real folder when the file is written; the weather location is left empty. PixelPerch is closed while the file is written and started again if it was running. If PixelPerch is not installed, the tweak is not applicable (nothing to do). The previous config.toml is backed up; Undo puts it back byte for byte (or deletes the file if there was none).'
    Category    = 'ui'
    Risk        = 'Safe'
    Actions     = @(
        # Kaynak: kullanıcının canlı config.toml'unun ayıklanmış kopyası (hava durumu konumu boş, yollar %APPDATA%).
        @{ Type = 'File'; Package = 'Rover1218.PixelPerch_307vtpx71x2z8'; Path = '%LOCALAPPDATA%\Packages\Rover1218.PixelPerch_307vtpx71x2z8\LocalState\config.toml'; ExpandVariables = 'Backslash'; Content = @'
theme = "black"
panels = ["music", "widgets", "clipboard", "notes", "todo", "calendar", "shelf", "tools", "taskmgr", "screentime", "notifications", "controls"]
panels_version = 2
[general]
show_tray_icon = false
follow = "primary"
language = "tr"

[island]
hide_in_fullscreen = true
dodge = "off"
idle = "clock"
music_line = false
music_title = true
slim_h = 8
reserve = false
solid = true
shape = "hanging"
collapsed_w = 238
collapsed_h = 31
expanded_w = 600
expanded_h = 250
radius_collapsed = 17
radius_expanded = 18
top_offset = 7
hover_delay_ms = 100
collapse_delay_ms = 500

[popups]
mic = false

[taskbar]
edge = "auto"
enabled = true
pinned = ["%APPDATA%\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\File Explorer.lnk", "%APPDATA%\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Google Chrome.lnk"]
windows_pins = ["%APPDATA%\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\File Explorer.lnk", "%APPDATA%\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Google Chrome.lnk"]
shape = "notch"
width = "full"
autohide = true
hide = "maximized"
under = false
start_logo = "accent"
badges = false
mic = false
start = true
net_speed = true
battery = "island"
quick = "auto"
clock = true
wheel_volume = true
desktop = true
speed = "quick"
height = 32
icons = 100
gap = 18

[widgets]
place = ""
units = "celsius"

[search]
key = "off"

[screenshots]
key = "off"

[taskmgr]
rows = 6

[music]
tint = false
icons_only = false
lyrics = false
'@ }
    )
}

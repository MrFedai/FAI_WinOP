@{
    Id          = 'gaming.windows'
    Title       = 'Windows gaming: Game Mode on, Game Bar recording off'
    Description = 'Game Mode is on (GameBar AutoGameModeEnabled / AllowAutoGameMode = 1). Game Bar background recording and capture are off (GameDVR_Enabled = 0, AppCaptureEnabled = 0), and optimizations for windowed games are on (SwapEffectUpgradeEnable=1 inside DirectXUserGlobalSettings; the other fields of that value are kept). Side effect: Game Bar clips and background recording no longer work.'
    Category    = 'gaming'
    Risk        = 'Safe'
    Actions     = @(
        @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AutoGameModeEnabled'; Value = 1; Kind = 'DWord' }
        @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\GameBar'; Name = 'AllowAutoGameMode'; Value = 1; Kind = 'DWord' }
        @{ Type = 'Registry'; Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Value = 0; Kind = 'DWord' }
        @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; Name = 'AppCaptureEnabled'; Value = 0; Kind = 'DWord' }
        # Değer 'ad=değer;' parçalarından oluşur; yalnız SwapEffectUpgradeEnable parçası yazılır, öbürleri korunur.
        @{ Type = 'Registry'; Path = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; Name = 'DirectXUserGlobalSettings'; Part = 'SwapEffectUpgradeEnable'; Value = '1'; Kind = 'String' }
    )
}

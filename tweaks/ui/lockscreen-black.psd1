@{
    Id          = 'ui.lockscreen-black'
    Title       = 'Lock and sign-in screen black'
    Description = 'A plain black image (%ProgramData%\FAI_WinOP\shared\Black.png, 1920x1080) is generated and assigned by policy (PersonalizationCSP) as the lock screen image; Windows Spotlight and lock screen tips are disabled by this image, and the user cannot change it from Settings. The blurred (acrylic) background on the sign-in screen is turned off, so the sign-in screen also looks black. The policy value does not expand environment variables, so the full path is written to it. An image left in the data folder root by an earlier version is deleted. The effect shows at the next lock.'
    Category    = 'ui'
    Risk        = 'Safe'
    Actions     = @(
        @{ Type = 'SolidImage'; Path = '%ProgramData%\FAI_WinOP\shared\Black.png'; Color = '000000'; Width = 1920; Height = 1080 }
        @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImagePath'; Value = '%ProgramData%\FAI_WinOP\shared\Black.png'; Kind = 'String'; ExpandValue = $true }
        @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageUrl'; Value = '%ProgramData%\FAI_WinOP\shared\Black.png'; Kind = 'String'; ExpandValue = $true }
        @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageStatus'; Value = 1; Kind = 'DWord' }
        # Oturum açma ekranında akrilik bulanıklık yok
        @{ Type = 'Registry'; Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Name = 'DisableAcrylicBackgroundOnLogon'; Value = 1; Kind = 'DWord' }
        # Önceki sürümün veri kökündeki görseli (kullanıcı bağlamı okuyamaz)
        @{ Type = 'File'; Path = '%ProgramData%\FAI_WinOP\Black.png'; Ensure = 'Absent' }
    )
}

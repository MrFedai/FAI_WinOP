@{
    Id          = 'gaming.mouse-accel-off'
    Title       = 'Mouse: enhance pointer precision off'
    Description = 'Turns off "Enhance pointer precision" (mouse acceleration): MouseSpeed, MouseThreshold1 and MouseThreshold2 are 0. The mouse feels different, which is a personal preference. Sign out and back in may be needed for it to take effect.'
    Category    = 'gaming'
    Risk        = 'Caution'
    Confirm     = 'Mouse acceleration will be turned off. The pointer will feel different; sign out and back in if it does not apply.'
    Actions     = @(
        @{ Type = 'Registry'; Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseSpeed'; Value = '0'; Kind = 'String' }
        @{ Type = 'Registry'; Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold1'; Value = '0'; Kind = 'String' }
        @{ Type = 'Registry'; Path = 'HKCU:\Control Panel\Mouse'; Name = 'MouseThreshold2'; Value = '0'; Kind = 'String' }
    )
}

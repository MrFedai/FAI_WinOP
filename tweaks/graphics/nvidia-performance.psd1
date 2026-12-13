@{
    Id          = 'graphics.nvidia-performance'
    Title       = 'NVIDIA Control Panel: performance settings (global profile)'
    Description = 'NVIDIA Control Panel 3D settings, written with NVIDIA''s own signed nvapi64.dll that comes with the driver (nothing is downloaded) to the global (base) profile of the driver settings database; application / game profiles are not touched. Power management mode = Prefer maximum performance (desktop only: the driver database has no AC / battery split, so on a laptop this one setting is skipped and the GPU keeps saving power on battery); Low Latency Mode = On (Maximum pre-rendered frames = 1; not Ultra); Texture filtering - Quality = High performance. Vertical sync and Max Frame Rate are not touched. The shader cache size is not set (its setting id could not be verified against NVIDIA''s header). Before writing, each setting''s previous state is backed up (user value, NVIDIA preset or not set); after writing it is read back (Partial if it does not stick). -Undo writes a previous user value back, otherwise deletes the setting so the driver default / preset returns. If nvapi64.dll is missing, not validly signed, cannot be started or the driver is too old, the tweak is skipped with the reason. Not verified on real NVIDIA hardware: see docs/NVIDIA-TEST.md.'
    Category    = 'graphics'
    Risk        = 'Caution'
    Conditions  = @('HasNvidia')
    # Kimlik ve değerler NVIDIA NVAPI SDK'sındaki NvApiDriverSettings.h'den (github.com/NVIDIA/nvapi); yalnız genel profil.
    Actions     = @(
        # Güç yönetimi modu: PREFERRED_PSTATE_ID = 0x1057EB71, PREFERRED_PSTATE_PREFER_MAX = 1. DRS'te pil / priz ayrımı yok:
        # dizüstünde atlanır (power.plan'daki AC / DC yaklaşımı: pilde güç tasarrufu kalır).
        @{ Type = 'NvidiaDrs'; Setting = 0x1057EB71; Value = 1; Name = 'Power management mode'; ValueName = 'Prefer maximum performance'; When = @{ Not = 'IsLaptop' } }
        # Düşük gecikme modu = Açık: PRERENDERLIMIT_ID = 0x007BA09E ('Maximum pre-rendered frames') = 1. NVIDIA: "On" eski
        # sürücülerdeki Max_Prerendered_Frames = 1 ile aynı. Ultra (just-in-time) değil.
        @{ Type = 'NvidiaDrs'; Setting = 0x007BA09E; Value = 1; Name = 'Low Latency Mode (Maximum pre-rendered frames)'; ValueName = 'On (1 frame)' }
        # Doku süzme - Kalite: QUALITY_ENHANCEMENTS_ID = 0x00CE2691, QUALITY_ENHANCEMENTS_HIGHPERFORMANCE = 0x14 (20).
        @{ Type = 'NvidiaDrs'; Setting = 0x00CE2691; Value = 0x14; Name = 'Texture filtering - Quality'; ValueName = 'High performance' }
    )
}

@{
    Id          = 'graphics.nvidia-performance'
    Title       = 'NVIDIA Control Panel: performance settings (global profile)'
    Description = 'NVIDIA Control Panel 3D settings, written with NVIDIA''s own signed nvapi64.dll that comes with the driver (nothing is downloaded) to the global (base) profile of the driver settings database; application / game profiles are not touched. Power management mode = Prefer maximum performance (on laptops too: the driver database has no AC / battery split, so it also applies on battery and battery life may get shorter); Low Latency Mode = On (Maximum pre-rendered frames = 1; not Ultra); Texture filtering - Quality = High performance; OpenGL GDI compatibility = Prefer performance. Vertical sync and Max Frame Rate are not touched. The shader cache size is not set (its setting id could not be verified against NVIDIA''s header). Before writing, each setting''s previous state is backed up (user value, NVIDIA preset or not set); after writing it is read back (Partial if it does not stick). -Undo writes a previous user value back, otherwise deletes the setting so the driver default / preset returns. If nvapi64.dll is missing, not validly signed, cannot be started or the driver is too old, the tweak is skipped with the reason. Not verified on real NVIDIA hardware: see docs/NVIDIA-TEST.md.'
    Category    = 'graphics'
    Risk        = 'Caution'
    Conditions  = @('HasNvidia')
    # Kimlik ve değerler NVIDIA NVAPI SDK'sındaki NvApiDriverSettings.h'den (github.com/NVIDIA/nvapi); yalnız genel profil.
    Actions     = @(
        # Güç yönetimi modu: PREFERRED_PSTATE_ID = 0x1057EB71, PREFERRED_PSTATE_PREFER_MAX = 1. DRS'te pil / priz ayrımı yok:
        # dizüstünde de yazılır ve pilde de geçerlidir (kullanıcı kararı).
        @{ Type = 'NvidiaDrs'; Setting = 0x1057EB71; Value = 1; Name = 'Power management mode'; ValueName = 'Prefer maximum performance' }
        # Düşük gecikme modu = Açık: PRERENDERLIMIT_ID = 0x007BA09E ('Maximum pre-rendered frames') = 1. NVIDIA: "On" eski
        # sürücülerdeki Max_Prerendered_Frames = 1 ile aynı. Ultra (just-in-time) değil.
        @{ Type = 'NvidiaDrs'; Setting = 0x007BA09E; Value = 1; Name = 'Low Latency Mode (Maximum pre-rendered frames)'; ValueName = 'On' }
        # Doku süzme - Kalite: QUALITY_ENHANCEMENTS_ID = 0x00CE2691, QUALITY_ENHANCEMENTS_HIGHPERFORMANCE = 0x14 (20).
        @{ Type = 'NvidiaDrs'; Setting = 0x00CE2691; Value = 0x14; Name = 'Texture filtering - Quality'; ValueName = 'High performance' }
        # OpenGL GDI uyumluluğu: OGL_CPL_GDI_COMPATIBILITY_ID = 0x2072C5A3, PREFER_DISABLED = 0 (GDI uyumluluğu kapalı =
        # Denetim Masası'ndaki "Performansı tercih et"; ENABLED = 1 uyumluluk, AUTO = 2 varsayılan).
        @{ Type = 'NvidiaDrs'; Setting = 0x2072C5A3; Value = 0; Name = 'OpenGL GDI compatibility'; ValueName = 'Prefer performance' }
    )
}

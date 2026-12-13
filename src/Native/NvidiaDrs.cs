// FAI_WinOP — NVIDIA sürücü ayar veritabanı (DRS: Denetim Masası'nın 3B ayarları), YALNIZ genel (base) profil, DWORD ayarlar.
// NVIDIA'nın sürücüyle gelen imzalı nvapi64.dll'i (System32) kullanılır; repoya ikili girmez, indirilmez.
// WindowsNvidiaSettingsProvider bunu Add-Type ile bellekte derler. Windows PowerShell 5.1'in derleyicisi C# 5'tir:
// ifade gövdeli üye, 'out var', metin enterpolasyonu, nameof vb. KULLANILMAZ.
//
// nvapi64.dll yalnız nvapi_QueryInterface(kimlik) dışa aktarır; fonksiyonlar kimlikle istenir. Kimlikler NVIDIA'nın açık
// NVAPI SDK'sındaki nvapi_interface.h'den (github.com/NVIDIA/nvapi), yapı düzeni nvapi.h NVDRS_SETTING_V1, durum kodları
// nvapi_lite_common.h. Kimliği bulunmayan fonksiyon (eski sürücü) çağrılmaz: Open nedenini döndürür.
// İstisna: SetSetting için önce başlıkta OLMAYAN yeni giriş noktası (0x8A2CF5F5) istenir, yoksa belgeli 0x577DD202.
// Yalnız kimlik ve imza nvidiaProfileInspector'dan (Native/NVAPI/NvapiDrsWrapper.cs: yeni imza iki ek uint alır, ikisi
// de 0 verilir); kod alınmadı. Belgesiz: gerçek kartta doğrulanacak (docs/NVIDIA-TEST.md).
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace FaiWinOP.Native
{
    // Genel profildeki ayarın durumu.
    public sealed class NvidiaDrsValue
    {
        // Genel profilde kayıtlı mı (değilse sürücünün kendi varsayılanı geçerli; Value anlamsız).
        public bool Present;
        // Değer NVIDIA'nın önceden tanımlı (preset) değeri mi; değilse kullanıcı / bir araç değiştirmiş.
        public bool Predefined;
        public uint Value;
    }

    public static class NvidiaDrs
    {
        // nvapi_interface.h
        private const uint IdInitialize = 0x0150E828;
        private const uint IdGetErrorMessage = 0x6C2D048C;
        private const uint IdCreateSession = 0x0694D52E;
        private const uint IdDestroySession = 0xDAD9CFF8;
        private const uint IdLoadSettings = 0x375DBD6B;
        private const uint IdSaveSettings = 0xFCBC7E14;
        private const uint IdGetBaseProfile = 0xDA8466A0;
        private const uint IdGetSetting = 0x73BF8338;
        private const uint IdSetSetting = 0x577DD202;
        // Belgesiz yeni SetSetting (nvidiaProfileInspector): (oturum, profil, NVDRS_SETTING*, uint, uint); son ikisi 0. Eski
        // giriş noktasının -160 ile reddettiği başlık dışı kimlikleri (0x0005F543) bunun kabul ettiği varsayılıyor.
        private const uint IdSetSettingEx = 0x8A2CF5F5;
        private const uint IdDeleteProfileSetting = 0xE4A26362;

        // nvapi_lite_common.h (NvAPI_Status)
        private const int StatusOk = 0;
        // NVAPI_SETTING_NOT_FOUND: okumada / silmede "profilde kayıtlı değil", yazmada "bu sürücü bu ayar kimliğini tanımıyor".
        // Set bunu hata atmadan döndürür (çağıran ayarı atlar); öbür bütün hatalar istisnadır.
        public const int StatusSettingNotFound = -160;

        // nvapi.h NVDRS_SETTING_V1 (pack 8; bütün alanlar 4 bayt hizalı): version, settingName (NvAPI_UnicodeString =
        // 2048 × NvU16), settingId, settingType, settingLocation, isCurrentPredefined, isPredefinedValid, önceden tanımlı
        // değer birleşimi, şu anki değer birleşimi (birleşim: NvU32 | NVDRS_BINARY_SETTING (4 + 4096) | NvAPI_UnicodeString
        // = 4100 bayt). Birleşimler yerine bayt ofsetiyle okunur / yazılır.
        private const int OffSettingId = 4100;
        private const int OffSettingType = 4104;
        private const int OffLocation = 4108;
        private const int OffIsCurrentPredefined = 4112;
        private const int OffCurrentValue = 8220;
        private const int SettingSize = 12320;
        // MAKE_NVAPI_VERSION(NVDRS_SETTING_V1, 1) = sizeof | (1 << 16)
        private const uint SettingVersion1 = (uint)SettingSize | (1u << 16);
        private const int DwordType = 0;               // NVDRS_DWORD_TYPE
        private const int CurrentProfileLocation = 0;  // NVDRS_CURRENT_PROFILE_LOCATION

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate IntPtr QueryInterfaceFn(uint id);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int InitializeFn();
        // NvAPI_ShortString = char[64]
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetErrorMessageFn(int status, [Out] byte[] text);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int CreateSessionFn(out IntPtr session);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int SessionFn(IntPtr session);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetBaseProfileFn(IntPtr session, out IntPtr profile);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetSettingFn(IntPtr session, IntPtr profile, uint settingId, IntPtr setting);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int SetSettingFn(IntPtr session, IntPtr profile, IntPtr setting);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int SetSettingExFn(IntPtr session, IntPtr profile, IntPtr setting, uint x, uint y);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int DeleteSettingFn(IntPtr session, IntPtr profile, uint settingId);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr LoadLibraryW(string path);

        [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true, BestFitMapping = false)]
        private static extern IntPtr GetProcAddress(IntPtr module, string name);

        private static readonly object Gate = new object();
        private static bool ready;
        private static QueryInterfaceFn queryInterface;
        private static GetErrorMessageFn getErrorMessage;
        private static CreateSessionFn createSession;
        private static SessionFn destroySession;
        private static SessionFn loadSettings;
        private static SessionFn saveSettings;
        private static GetBaseProfileFn getBaseProfile;
        private static GetSettingFn getSetting;
        private static SetSettingFn setSetting;
        private static SetSettingExFn setSettingEx;
        private static uint setSettingId;
        private static DeleteSettingFn deleteSetting;

        // DLL'i tam yolundan yükler, NvAPI'yi başlatır ve DRS fonksiyonlarını bulur. Kullanılabiliyorsa boş metin, değilse
        // neden (hata atmaz). Başarı bu süreçte saklanır; başarısızlık bir sonraki çağrıda yeniden denenir.
        public static string Open(string dllPath)
        {
            lock (Gate)
            {
                if (ready) { return ""; }
                string name = string.IsNullOrEmpty(dllPath) ? "nvapi64.dll" : Path.GetFileName(dllPath);
                if (string.IsNullOrEmpty(dllPath) || !File.Exists(dllPath))
                {
                    return name + " not found: no NVIDIA driver installed";
                }
                try
                {
                    IntPtr module = LoadLibraryW(dllPath);
                    if (module == IntPtr.Zero)
                    {
                        return name + " could not be loaded (Win32 error " + Marshal.GetLastWin32Error() + ")";
                    }
                    IntPtr qi = GetProcAddress(module, "nvapi_QueryInterface");
                    if (qi == IntPtr.Zero) { return name + ": nvapi_QueryInterface export not found"; }
                    queryInterface = (QueryInterfaceFn)Marshal.GetDelegateForFunctionPointer(qi, typeof(QueryInterfaceFn));
                    InitializeFn initialize = Fn<InitializeFn>(IdInitialize);
                    if (initialize == null) { return "NVIDIA driver too old: NvAPI_Initialize not available"; }
                    getErrorMessage = Fn<GetErrorMessageFn>(IdGetErrorMessage);
                    int st = initialize();
                    if (st != StatusOk) { return "NvAPI_Initialize failed: " + Describe(st); }
                    createSession = Fn<CreateSessionFn>(IdCreateSession);
                    destroySession = Fn<SessionFn>(IdDestroySession);
                    loadSettings = Fn<SessionFn>(IdLoadSettings);
                    saveSettings = Fn<SessionFn>(IdSaveSettings);
                    getBaseProfile = Fn<GetBaseProfileFn>(IdGetBaseProfile);
                    getSetting = Fn<GetSettingFn>(IdGetSetting);
                    setSettingId = PickSetSetting(queryInterface(IdSetSettingEx), queryInterface(IdSetSetting));
                    setSettingEx = null;
                    setSetting = null;
                    if (setSettingId == IdSetSettingEx) { setSettingEx = Fn<SetSettingExFn>(IdSetSettingEx); }
                    else if (setSettingId == IdSetSetting) { setSetting = Fn<SetSettingFn>(IdSetSetting); }
                    deleteSetting = Fn<DeleteSettingFn>(IdDeleteProfileSetting);
                    string missing = Missing();
                    if (missing != null) { return "NVIDIA driver too old: " + missing + " not available"; }
                    // Salt okunur deneme: oturum, genel profil ve NVDRS_SETTING_V1 düzeni bu sürücüde tutuyor mu (yapı sürümü
                    // reddedilirse ya da yanıttaki kimlik tutmazsa hiçbir şey yazılmadan atlanır).
                    string probe = Probe();
                    if (probe != null) { return probe; }
                    ready = true;
                    return "";
                }
                catch (Exception e)
                {
                    return "NvAPI could not be started: " + e.Message;
                }
            }
        }

        // Genel profildeki ayar (salt okunur). Profilde yoksa Present = false. name yalnız hata iletisi için (boş olabilir).
        public static NvidiaDrsValue Get(uint settingId, string name)
        {
            lock (Gate)
            {
                RequireReady();
                IntPtr profile;
                IntPtr session = OpenSession(out profile);
                IntPtr buffer = NewSetting();
                try
                {
                    NvidiaDrsValue v = new NvidiaDrsValue();
                    int st = getSetting(session, profile, settingId, buffer);
                    if (st == StatusSettingNotFound) { return v; }
                    Check(st, "NvAPI_DRS_GetSetting", settingId, name);
                    uint gotId = (uint)Marshal.ReadInt32(buffer, OffSettingId);
                    if (gotId != settingId)
                    {
                        throw new InvalidOperationException(string.Format("NvAPI_DRS_GetSetting returned setting 0x{0:X8} for {1}", gotId, Label(settingId, name)));
                    }
                    int type = Marshal.ReadInt32(buffer, OffSettingType);
                    if (type != DwordType)
                    {
                        throw new InvalidOperationException(string.Format("setting {0} is not a DWORD setting (type {1})", Label(settingId, name), type));
                    }
                    // Değer başka bir yerden (sürücü varsayılanı) geliyorsa genel profilde kayıtlı değildir.
                    if (Marshal.ReadInt32(buffer, OffLocation) != CurrentProfileLocation) { return v; }
                    v.Present = true;
                    v.Predefined = Marshal.ReadInt32(buffer, OffIsCurrentPredefined) != 0;
                    v.Value = (uint)Marshal.ReadInt32(buffer, OffCurrentValue);
                    return v;
                }
                finally
                {
                    Marshal.FreeHGlobal(buffer);
                    destroySession(session);
                }
            }
        }

        // Genel profile DWORD değer yazar ve veritabanını kaydeder. YAZMA. Dönüş: StatusOk = yazıldı; StatusSettingNotFound =
        // bu sürücü kimliği tanımıyor (hiçbir şey yazılmadı, kaydedilmedi). Başka her durum istisna (iletide kimlik + ad).
        public static int Set(uint settingId, uint value, string name)
        {
            lock (Gate)
            {
                RequireReady();
                IntPtr profile;
                IntPtr session = OpenSession(out profile);
                IntPtr buffer = NewSetting();
                try
                {
                    Marshal.WriteInt32(buffer, OffSettingId, unchecked((int)settingId));
                    Marshal.WriteInt32(buffer, OffSettingType, DwordType);
                    Marshal.WriteInt32(buffer, OffLocation, CurrentProfileLocation);
                    Marshal.WriteInt32(buffer, OffCurrentValue, unchecked((int)value));
                    int st = setSettingEx != null ? setSettingEx(session, profile, buffer, 0, 0) : setSetting(session, profile, buffer);
                    if (st == StatusSettingNotFound) { return st; }
                    Check(st, "NvAPI_DRS_SetSetting", settingId, name);
                    Check(saveSettings(session), "NvAPI_DRS_SaveSettings", settingId, name);
                    return StatusOk;
                }
                finally
                {
                    Marshal.FreeHGlobal(buffer);
                    destroySession(session);
                }
            }
        }

        // Ayarı genel profilden siler (NVIDIA'nın önceden tanımlı değeri varsa ona döner) ve kaydeder; yoksa sessiz. YAZMA.
        public static void Delete(uint settingId, string name)
        {
            lock (Gate)
            {
                RequireReady();
                IntPtr profile;
                IntPtr session = OpenSession(out profile);
                try
                {
                    int st = deleteSetting(session, profile, settingId);
                    if (st == StatusSettingNotFound) { return; }
                    Check(st, "NvAPI_DRS_DeleteProfileSetting", settingId, name);
                    Check(saveSettings(session), "NvAPI_DRS_SaveSettings", settingId, name);
                }
                finally
                {
                    destroySession(session);
                }
            }
        }

        // SetSetting giriş noktası seçimi (saf; Open kullanır, test doğrudan çağırır): yeni giriş noktasının işaretçisi varsa o,
        // yoksa belgeli; ikisi de yoksa 0 (Open 'driver too old' döner).
        public static uint PickSetSetting(IntPtr extended, IntPtr documented)
        {
            if (extended != IntPtr.Zero) { return IdSetSettingEx; }
            if (documented != IntPtr.Zero) { return IdSetSetting; }
            return 0;
        }

        // Open'ın seçtiği SetSetting giriş noktası (günlük metni); Open başarılı olmadan boş.
        public static string SetSettingEntry
        {
            get { lock (Gate) { return ready ? EntryText(setSettingId) : ""; } }
        }

        public static string EntryText(uint id)
        {
            if (id == IdSetSettingEx) { return "NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)"; }
            if (id == IdSetSetting) { return "NvAPI_DRS_SetSetting entry 0x577DD202 (documented, 4 arguments)"; }
            return "";
        }

        private static T Fn<T>(uint id) where T : class
        {
            IntPtr p = queryInterface(id);
            if (p == IntPtr.Zero) { return null; }
            return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
        }

        // Güç yönetimi ayarını (PREFERRED_PSTATE_ID, her sürücüde var) okur; sorun yoksa null, varsa neden.
        private static string Probe()
        {
            const uint probeId = 0x1057EB71;
            IntPtr profile;
            IntPtr session = OpenSession(out profile);
            IntPtr buffer = NewSetting();
            try
            {
                int st = getSetting(session, profile, probeId, buffer);
                if (st == StatusSettingNotFound) { return null; }
                if (st != StatusOk) { return "NvAPI_DRS_GetSetting failed: " + Describe(st); }
                uint gotId = (uint)Marshal.ReadInt32(buffer, OffSettingId);
                if (gotId != probeId) { return string.Format("unexpected NVDRS_SETTING layout (setting 0x{0:X8} read as 0x{1:X8})", probeId, gotId); }
                return null;
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
                destroySession(session);
            }
        }

        private static string Missing()
        {
            if (createSession == null) { return "NvAPI_DRS_CreateSession"; }
            if (destroySession == null) { return "NvAPI_DRS_DestroySession"; }
            if (loadSettings == null) { return "NvAPI_DRS_LoadSettings"; }
            if (saveSettings == null) { return "NvAPI_DRS_SaveSettings"; }
            if (getBaseProfile == null) { return "NvAPI_DRS_GetBaseProfile"; }
            if (getSetting == null) { return "NvAPI_DRS_GetSetting"; }
            if (setSetting == null && setSettingEx == null) { return "NvAPI_DRS_SetSetting"; }
            if (deleteSetting == null) { return "NvAPI_DRS_DeleteProfileSetting"; }
            return null;
        }

        private static void RequireReady()
        {
            if (!ready) { throw new InvalidOperationException("NvAPI is not open (call Open first)"); }
        }

        // Oturum: oluştur → sürücünün kayıtlı ayarlarını yükle → genel profil.
        private static IntPtr OpenSession(out IntPtr profile)
        {
            IntPtr session;
            Check(createSession(out session), "NvAPI_DRS_CreateSession");
            try
            {
                Check(loadSettings(session), "NvAPI_DRS_LoadSettings");
                Check(getBaseProfile(session, out profile), "NvAPI_DRS_GetBaseProfile");
                return session;
            }
            catch
            {
                destroySession(session);
                throw;
            }
        }

        // Sıfırlanmış NVDRS_SETTING_V1 (sürüm alanı dolu); çağıran FreeHGlobal ile bırakır.
        private static IntPtr NewSetting()
        {
            IntPtr p = Marshal.AllocHGlobal(SettingSize);
            Marshal.Copy(new byte[SettingSize], 0, p, SettingSize);
            Marshal.WriteInt32(p, 0, unchecked((int)SettingVersion1));
            return p;
        }

        private static void Check(int status, string function)
        {
            if (status != StatusOk) { throw new InvalidOperationException(function + " failed: " + Describe(status)); }
        }

        // Ayarın iletideki adı: '0x0005F543 (Low Latency Mode (panel state))'; ad boşsa yalnız kimlik.
        public static string Label(uint settingId, string name)
        {
            string id = string.Format("0x{0:X8}", settingId);
            if (string.IsNullOrEmpty(name) || name.Trim().Length == 0) { return id; }
            return id + " (" + name + ")";
        }

        // Ayara bağlı NvAPI hatasının iletisi: '<işlev> <ayar> failed: <durum>'.
        public static string Failure(string function, uint settingId, string name, int status)
        {
            return function + " " + Label(settingId, name) + " failed: " + Describe(status);
        }

        private static void Check(int status, string function, uint settingId, string name)
        {
            if (status != StatusOk) { throw new InvalidOperationException(Failure(function, settingId, name, status)); }
        }

        private static string Describe(int status)
        {
            if (getErrorMessage != null)
            {
                byte[] text = new byte[64];
                if (getErrorMessage(status, text) == StatusOk)
                {
                    int n = Array.IndexOf(text, (byte)0);
                    if (n < 0) { n = text.Length; }
                    string s = Encoding.ASCII.GetString(text, 0, n).Trim();
                    if (s.Length > 0) { return s + " (" + status + ")"; }
                }
            }
            return "NvAPI status " + status;
        }
    }
}

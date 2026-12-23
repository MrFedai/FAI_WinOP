# graphics.nvidia-performance — gerçek kartta deneme listesi

Bu tweak NVIDIA Denetim Masası'nın 3B ayarlarını sürücünün ayar veritabanına (DRS) **genel (base) profilde** yazar.
NVIDIA'nın sürücüyle gelen imzalı `nvapi64.dll`'i kullanılır (System32'den, tam yoldan, imzası geçerliyse); hiçbir şey
indirilmez, uygulama / oyun profillerine dokunulmaz. Birim testleri sahte sağlayıcıyla geçti; **gerçek kartta
denenmedi.** Aşağıdaki sıra bir kez baştan sona yürütülür, sonuç (ekran görüntüsü ya da rapor satırları) geri bildirilir.

## Ne değişir

| Ayar (Denetim Masası) | Kimlik (`NvApiDriverSettings.h`) | Yeni değer | Not |
|---|---|---|---|
| Güç yönetimi modu | `PREFERRED_PSTATE_ID` 0x1057EB71 | 1 = En yüksek performansı tercih et | Dizüstünde de yazılır, pilde de geçerli (pil süresi kısalabilir) |
| Düşük gecikme modu (panel durumu) | 0x0005F543 (başlıkta yok; nvidiaProfileInspector adı "Ultra Low Latency - CPL State") | 2 = Ultra | Gerçek kartta doğrulanacak |
| Düşük gecikme (Ultra anahtarı) | 0x10835000 (başlıkta yok; "Ultra Low Latency - Enabled") | 1 = Açık | Gerçek kartta doğrulanacak |
| Düşük gecikme (önceden işlenen kare) | `PRERENDERLIMIT_ID` 0x007BA09E | 1 | Ultra ile birlikte yazılır |
| Doku süzme - Kalite | `QUALITY_ENHANCEMENTS_ID` 0x00CE2691 | 20 = Yüksek performans | Görüntü denetimi aşağıda |
| OpenGL GDI uyumluluğu | `OGL_CPL_GDI_COMPATIBILITY_ID` 0x2072C5A3 | 0 = Performansı tercih et | |

Dokunulmayanlar: Dikey eşitleme (V-Sync), En yüksek kare hızı, gölgelendirici önbellek boyutu (kimliği doğrulanamadı).

## Hazırlık

1. Yönetici PowerShell açın. **NVIDIA Denetim Masası kapalı olsun** (açıkken kendi kopyasını tutar, kapanırken üzerine
   yazabilir).
2. Henüz yayında değilse geliştirme kopyası: GitHub > Actions > CI > `dev`'in son yeşil koşusu > Artifacts > `install-ps1`; zip'i
   `%USERPROFILE%\Downloads\install-ps1` klasörüne açın. (`tools/Sync-ToWindows.sh` yalnız WSL'de çalışır.)
   Aşağıdaki komutlarda `FAI` yerine şunu kullanın:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\Downloads\install-ps1\install.ps1"
   ```

   Yayından sonra: `& ([scriptblock]::Create((irm https://github.com/MrFedai/FAI_WinOP/releases/latest/download/get.ps1)))`
3. Denetim Masası > 3B ayarları yönet > **Genel Ayarlar**: şu anki dört değeri not edin (ya da ekran görüntüsü). Genel ön
   ayar açılır listesi "Temel profil" (Base Profile) değilse not edin: araç yalnız temel profili değiştirir.

## Sıra

1. **Önizleme (hiçbir şey yazılmaz):**

   ```powershell
   FAI -Only graphics.nvidia-performance -DryRun
   ```

   Beklenen: `PREVIEW`, her ayar için bir satır, sonunda `[eski → yeni]`: `not set (driver default) → 1`,
   `0 (NVIDIA preset) → 20` ya da `3 (user setting) → 1` gibi. Masaüstünde de dizüstünde de 6 satır.
   `SKIPPED` + `Not available on this machine: ...` görünürse nedeni bildirin, devam etmeyin.
   Eski değerler 3. adımda not ettiklerinizle uyuşmalı (ör. Denetim Masası "Kapalı" diyorsa düşük gecikme `not set` ya da 0).

2. **Uygula:**

   ```powershell
   FAI -Only graphics.nvidia-performance
   ```

   Sarı (Caution) onay sorulur. Beklenen: `APPLIED`. `PARTIAL` görünürse neden satırını bildirin (yazılan değer geri
   okunamadı ya da bir ayar atlandı).

   **Ayar atlandıysa** (`PARTIAL`, neden `5 applied, 1 skipped: action 2 (NvidiaDrs): this driver does not know setting
   0x0005F543 (...); update the NVIDIA driver`): kurulu sürücü o ayar kimliğini tanımıyor (NvAPI `NVAPI_SETTING_NOT_FOUND`,
   -160). Yalnız o ayar yazılmaz, kalanlar yazılır; hata değildir. NVIDIA sürücüsünü güncelleyin (GeForce Experience /
   NVIDIA App ya da nvidia.com), sonra aynı komutu yeniden çalıştırın; yazılmış ayarlar `already set` görünür, yalnız
   atlanan yeniden denenir. Güncel sürücüde de atlanıyorsa kimliği ve sürücü sürümünü bildirin. Başka bir NvAPI hatası
   `ERROR` olur ve iletide hangi ayar olduğu yazar (`NvAPI_DRS_SetSetting 0x... (<ad>) failed: ...`): ileti satırını
   bildirin.

   **Tanı (güncel sürücüde de atlanıyorsa):** hiçbir şey yazmadan sürücünün her ayar için ne okuduğunu gösterir.
   Denetim Masası > Genel Ayarlar'da elle **Low Latency Mode = Ultra** seçip Uygula'ya basın, Denetim Masası'nı kapatın,
   sonra:

   ```powershell
   FAI -Status -Only graphics.nvidia-performance
   ```

   Tweak satırının altında ayar başına bir satır: kimlik, ad, sürücüdeki şu anki değer, hedef (ör.
   `0x0005F543 Low Latency Mode (panel state): not set (driver default) (target 2)`). `0x0005F543` için `2` okunuyorsa
   kimlik doğru, yazma reddediliyor; `not set` ise panel Ultra'yı başka bir kimlikte tutuyor. NvAPI kullanılamıyorsa
   satırda neden, okunamayan ayarda `could not be read: <ileti>` yazar. Bu satırların tamamını bildirin.

3. **Denetim Masası'nda bakın:** açın > Genel Ayarlar.
   - Güç yönetimi modu: En yüksek performansı tercih et (dizüstünde de)
   - Low Latency Mode = **Ultra** görünmeli. Yazma önce NvAPI'nin belgesiz yeni `NvAPI_DRS_SetSetting` giriş noktasıyla
     (0x8A2CF5F5; nvidiaProfileInspector'ın kullandığı) yapılır, sürücüde yoksa belgeli 0x577DD202 ile. Ultra
     **görünmüyorsa** şu iki çıktıyı bildirin:

     ```powershell
     FAI -Status -Only graphics.nvidia-performance
     ```

     ve son günlükteki nvidia satırları (komut aşağıda). Günlükte her ayar için
     `NVIDIA global profile: writing 0x0005F543 (Low Latency Mode (panel state)) = 2 via NvAPI_DRS_SetSetting entry 0x8A2CF5F5 (newer, 5 arguments)`
     gibi bir satır olur: hangi giriş noktasının kullanıldığını söyler (`0x577DD202 (documented, 4 arguments)` ise sürücüde
     yeni giriş noktası yok).
   - Power management mode = Prefer maximum performance (dizüstünde de)
   - Texture filtering - Quality = High performance
   - OpenGL GDI compatibility = Prefer performance
   - Tutmayan olursa son günlükte nvidia satırlarına bakın:

     ```powershell
     Get-ChildItem "$env:ProgramData\FAI_WinOP\logs" -Filter *.log | Sort-Object LastWriteTime | Select-Object -Last 1 | Get-Content | Select-String 'nvidia'
     ```
   - Bir oyun profilini (Program Ayarları) açıp değişmediğine bakın.

4. **Görüntü denetimi (doku süzme):** bir oyunda yere / duvara eğik bakan ince dokulara bakın (kumlanma, titreme,
   bulanık geçiş). Belirgin bozulma varsa bildirin: o satır tweak'ten çıkarılır.

5. **Durum:** `FAI -Status` → `graphics.nvidia-performance` uygulanmış görünmeli. Denetim Masası'nı kapatın.

6. **Geri al:**

   ```powershell
   FAI -Undo -Only graphics.nvidia-performance
   ```

   Beklenen: hata yok. Önceden kullanıcı ayarı olan değer birebir geri yazılır; ön ayar / kayıtlı olmayan ayar silinir
   (sürücü varsayılanına döner).

7. **Yeniden bakın:** Denetim Masası > Genel Ayarlar, 3. hazırlık adımındaki değerlerle birebir aynı olmalı.
   Önizleme yeniden çalıştırılınca (`-DryRun`) 1. adımdaki eski değerler görünmeli.

## Geri bildirim

- Ekran kartı, sürücü sürümü, masaüstü / dizüstü.
- 1, 2, 6. adımların rapor satırları; 3 ve 7. adımın ekran görüntüsü.
- Doku süzmede görüntü bozulması var mı.

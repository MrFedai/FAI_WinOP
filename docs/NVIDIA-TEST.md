# graphics.nvidia-performance — gerçek kartta deneme listesi

Bu tweak NVIDIA Denetim Masası'nın 3B ayarlarını sürücünün ayar veritabanına (DRS) **genel (base) profilde** yazar.
NVIDIA'nın sürücüyle gelen imzalı `nvapi64.dll`'i kullanılır (System32'den, tam yoldan, imzası geçerliyse); hiçbir şey
indirilmez, uygulama / oyun profillerine dokunulmaz. Birim testleri sahte sağlayıcıyla geçti; **gerçek kartta
denenmedi.** Aşağıdaki sıra bir kez baştan sona yürütülür, sonuç (ekran görüntüsü ya da rapor satırları) geri bildirilir.

## Ne değişir

| Ayar (Denetim Masası) | Kimlik (`NvApiDriverSettings.h`) | Yeni değer | Not |
|---|---|---|---|
| Güç yönetimi modu | `PREFERRED_PSTATE_ID` 0x1057EB71 | 1 = En yüksek performansı tercih et | Dizüstünde de yazılır, pilde de geçerli (pil süresi kısalabilir) |
| Düşük gecikme modu | `PRERENDERLIMIT_ID` 0x007BA09E | 1 = Açık (önceden işlenen en çok 1 kare) | Ultra değil |
| Doku süzme - Kalite | `QUALITY_ENHANCEMENTS_ID` 0x00CE2691 | 20 = Yüksek performans | Görüntü denetimi aşağıda |
| OpenGL GDI uyumluluğu | `OGL_CPL_GDI_COMPATIBILITY_ID` 0x2072C5A3 | 0 = Performansı tercih et | |

Dokunulmayanlar: Dikey eşitleme (V-Sync), En yüksek kare hızı, gölgelendirici önbellek boyutu (kimliği doğrulanamadı).

## Hazırlık

1. Yönetici PowerShell açın. **NVIDIA Denetim Masası kapalı olsun** (açıkken kendi kopyasını tutar, kapanırken üzerine
   yazabilir).
2. Henüz yayında değilse geliştirme kopyası: WSL'de `tools/Sync-ToWindows.sh` → `%USERPROFILE%\FAI_WinOP_test\repo\dist\install.ps1`.
   Aşağıdaki komutlarda `FAI` yerine şunu kullanın:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\FAI_WinOP_test\repo\dist\install.ps1"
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
   `0 (NVIDIA preset) → 20` ya da `3 (user setting) → 1` gibi. Masaüstünde de dizüstünde de 4 satır.
   `SKIPPED` + `Not available on this machine: ...` görünürse nedeni bildirin, devam etmeyin.
   Eski değerler 3. adımda not ettiklerinizle uyuşmalı (ör. Denetim Masası "Kapalı" diyorsa düşük gecikme `not set` ya da 0).

2. **Uygula:**

   ```powershell
   FAI -Only graphics.nvidia-performance
   ```

   Sarı (Caution) onay sorulur. Beklenen: `APPLIED`. `PARTIAL` görünürse neden satırını bildirin (yazılan değer geri
   okunamadı).

3. **Denetim Masası'nda bakın:** açın > Genel Ayarlar.
   - Güç yönetimi modu: En yüksek performansı tercih et (dizüstünde de)
   - Düşük gecikme modu: Açık. **Kapalı görünürse bildirin**: Denetim Masası bu satırı ayrı bir gösterim ayarından okuyor
     olabilir (o ayarın kimliği NVIDIA'nın açık başlığında yok, eklenmedi); asıl ayar "önceden işlenen kare = 1" yazılmıştır.
   - Doku süzme - Kalite: Yüksek performans
   - OpenGL GDI uyumluluğu: Performansı tercih et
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

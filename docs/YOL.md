# FAI_WinOP — yol haritası (v0.5.0 → v1.0.0)

> **TASLAK: kararlar kullanıcı onayı bekliyor (23.12.2026 09:00).** Kullanıcı yokken yazıldı; soru sorulmadı, her karar aşağıda varsayım.
> Onay: "tamam" ya da "K12 değişsin: …". Onaydan önce hiçbir sürüm başlamaz.

Kaynak: `/yol`, 23.12.2026 (insansız). Değiştirme: `/yol guncelle`. Yürütme: `/surum vX.Y.Z`. Yayın kullanıcıda.
Biten fazlar ve sürümler: [ROADMAP.md](ROADMAP.md).
<!-- Tabloyu betikler okur (skills/yol/on.py): işaretler ve dört sütun adı değişmez. Durum: hazır | taslak | bitti.
     hazır = `/surum` soru sormadan başlar · taslak = kararlar tam, iş kaba; önce `/yol guncelle`. -->

<!-- yol:tablo -->
| Sürüm | Liste | Durum | Tema |
|---|---|---|---|
| v0.5.0 | `~/fai_notes/fai-winop/V050_LISTE.md` | hazır | Geri alma ve tespit: bilinen hatalar |
| v0.6.0 | `~/fai_notes/fai-winop/V060_LISTE.md` | hazır | Uçtan uca deneme: CI + bu Ubuntu'da Windows 11 VM'i |
| v0.7.0 | `~/fai_notes/fai-winop/V070_LISTE.md` | taslak | Temiz Windows 11'de çıkan hatalar (Store uygulamaları, Edge, güç, izinler) |
| v0.8.0 | `~/fai_notes/fai-winop/V080_LISTE.md` | taslak | Başkası da kendi profilini yazabilsin |
| v0.9.0 | `~/fai_notes/fai-winop/V090_LISTE.md` | taslak | Gerçek donanım: NVIDIA ve AMD ayarları |
| v1.0.0 | `~/fai_notes/fai-winop/V100_LISTE.md` | taslak | Sertleştirme ve yayın hazırlığı |
<!-- /yol:tablo -->

## Varsayımlar (onay bekleyen tek liste)
<!-- Numara kalıcıdır; listeler "K14" diye anar. Onaylanınca bu tablo "Kararlar"a taşınır, Kim = kullanıcı. -->
| No | Seçilen öneri | Neden | Öbür seçenekler | Sürüm |
|---|---|---|---|---|
| K9 | Altı basamak: hatalar → deneme ortamı → bulgular → profil → donanım → yayın | v0.5.0 kullanıcıdan hiçbir adım istemez, hemen başlar; ortamsız hiçbir şey doğrulanamıyor | Deneme ortamı en başta · profil işi atlanır, 5 basamak | hepsi |
| K10 | v1.0.0 tanımı aşağıdaki 9 satır; ölçü "temiz makinede uygula, geri al, fark yok" | Ürünün sözü bu, bugüne dek uçtan uca hiç denenmedi | Daha dar: yalnız `recommended` · daha geniş: grafik arayüz | hepsi |
| K11 | Destek: Windows 11 24H2 ve üstü, x64 | Hedef makine ve CI bu aralıkta | 23H2'yi de sayma · yalnız en yeni sürüm | v1.0.0 |
| K12 | Deneme makinesi bu Ubuntu'da KVM; Windows 11 Enterprise 90 günlük resmi deneme ISO'su, kullanıcı indirir | Yeniden başlatmadan, elle iş olmadan tekrarlanır; test için verilen lisans | Etkinleştirilmemiş Windows 11 Pro ISO'su (Store uygulamaları daha gerçekçi) · Windows tarafında Hyper-V | v0.6.0+ |
| K13 | VM yoksa yedek: elle tetiklenen CI işi (Windows Server + Windows 11 ARM), sürüm başına en çok 3 | Kullanıcı adımı gelmese de sürüm kapanır; CI kotası korunur | Yalnız VM · her push'ta koş | v0.6.0+ |
| K14 | winget "yok" derse Kaldır listesindeki birebir ada bakılır; bulunursa kurulu sayılır, geri alma kaldırmaz | Chrome ikinci kez kurulmaya çalışılıyor | Chrome'u profilden çıkar | v0.5.0 |
| K15 | Spotify, TradingView, WhatsApp açılışta başlamaz; PixelPerch'e dokunulmaz; `keepAutostart` = dokunma | Öbür uygulamalardaki kuralla aynı; PixelPerch görev çubuğunun yerine geçiyor | Store uygulamalarına hiç dokunma | v0.5.0 |
| K16 | Discord'un Başlat klasörü düzleştirilmez | Discord her güncellemede geri getiriyor, satır sürekli yarım görünüyor | Bugünkü gibi kalsın | v0.5.0 |
| K17 | Görev çubuğu geri alınırken tutmazsa bir kez daha yazılır, sonra hata satırı | CI'da arada bir geri dönmedi; neden kanıtlı değil | Yalnız uyar | v0.5.0 |
| K18 | Sürekli çalışan yeni bileşen eklenmez; geri gelen ayar yeniden çalıştırmayla düzelir | Optimizer'ın kendisi yük olmasın | Açılışta denetleyen görev | v0.5.0+ |
| K19 | Profil "şu uygulamalar kalsın" diyebilir; kaldırılacak yeni paket ekleyemez | Saat, Yapışkan Notlar isteyen var; yanlış paket silme riski açılmaz | Tam serbest liste | v0.8.0 |
| K20 | Ses %15 ★'dan çıkar, `fedai`'de kalır | Herkes için düşük olabilir, kişisel tercih | ★'da kalsın | v0.8.0 |
| K21 | AltSnap açılışta normal yetkiyle başlar | Kurulu ama çalışmıyorsa işe yaramıyor; yönetici yetkisi gereksiz risk | Yalnız kurulum · yönetici olarak | v0.8.0 |
| K22 | `input.mouse` eklenir, `fedai`'de, ★ dışı | ROADMAP 3.2'de istenmiş, yazılmamış | Hiç ekleme | v0.8.0 |
| K23 | Menü sade kalır: oyun listesi ve düzen satırı yok | v0.4.4'te oyun satırı istek üzerine kalktı | Düzen satırı ekle | v0.8.0 |
| K24 | Kural: NVIDIA ayarlarının 6'sı da yazılır ve panelde Ultra görünürse ★'da kalır; değilse ya da denenmezse ★ dışı | Gerçek kartta son hâli hiç görülmedi | Denenmese de ★'da kalsın | v0.9.0 |
| K25 | Her tweak'in nerede doğrulandığı belgede yazar; v1.0.0'da ★'da doğrulanmamış satır yok | Kullanıcı neye güveneceğini görür | Yalnız iç notlarda tut | v0.7.0, v1.0.0 |
| K26 | Kural: AMD ayarı tek başına denenir, açılış logosu bozulmazsa katalogda kalır; bozulursa ya da denenmezse katalogdan kalkar | 16.12.2026'da logo bozulmasının tek güçlü şüphelisi | Hemen kaldır · uyarıyla bırak | v0.9.0 |
| K27 | GitHub kaynak kanıtı (attestation) eklenir; ücretli kod imzası yok | Ücretsiz, hesap istemez | Kod imzası sertifikası al | v1.0.0 |
| K28 | v1.0.0'da yok: grafik arayüz, Windows 10, Intel ayarları, OneDrive kaldırma, kod imzası | Deneme makinesi ya da istek yok | Birini içeri al | v1.0.0 |
| K29 | Kural: Widgets paketi güncellemeyle geri gelirse kalıcı temizlik listesine girer | Paket kaldırma kararı kullanıcının (27.11.2026), kalıcılığı belirsiz | Her seferinde yeniden çalıştır | v0.7.0 |
| K30 | Kural: Edge kaldırma WebView2'yi ya da WhatsApp'ı bozarsa ★'dan çıkar | Yeniden başlatma sonrası hiç görülmedi | Bozulsa da ★'da kalsın | v0.7.0 |

## v1.0.0 tanımı
1. Temiz Windows 11 x64'te tek satır komutla `recommended` uygulanır: 0 hata; atlanan her satırın nedeni yazılı.
2. Yeniden başlatma sonrası ikinci önizlemede her satır "zaten uygun" (araçlar ve her seferinde sorulanlar hariç).
3. `-Undo` sonrası makine başlangıç durumunda; tek istisnalar belgede yazılı olanlar.
4. `fedai` profili için 1–3 aynen geçerli, düzen (görev çubuğu, masaüstü, Başlat) dahil.
5. Her tweak'in doğrulandığı yer `TWEAKS.md`'de yazar; ★'da doğrulanmamış satır yok.
6. Başka biri `PROFILES.md`'ye bakıp kendi profilini yazar ve yükler; hatalı alanın adı söylenir; "şu uygulamalar kalsın" diyebilir.
7. Bozuk indirme çalışmaz, başka yönetici hesabında durur, sürüm dosyasının kaynağı GitHub'da doğrulanabilir.
8. Lint, birim testleri, Windows 5.1 CI ve uçtan uca tur aynı commit'te yeşil.
9. Kullanıcıya görünen her metin ve belge İngilizce ve güncel (yol haritaları hariç).
- v1.0.0'da yok: K28'dekiler · oyun başına ayarın menüsü · bellek bütünlüğü / Defender kapatma · sürücü kurma.

## Kararlar
<!-- Önceden verilmiş, yazılı kararlar; yeniden sorulmaz. Değişen karar: ~~eski~~ → yeni (tarih, neden). -->
| No | Karar | Bağladığı sürüm | Kim · tarih |
|---|---|---|---|
| K1 | Varsayılan profil `recommended`, `fedai` kişisel | hepsi | kullanıcı · 12.12.2026 |
| K2 | Korsan aktivasyon, imzasız üçüncü parti ikili, Defender / bellek bütünlüğü kapatma yok | hepsi | yazılı (CLAUDE.md, ROADMAP 3.3) |
| K3 | Arayüz ve belgeler yalnız İngilizce | hepsi | yazılı (v0.2.0) · 27.11.2026 |
| K4 | `graphics.amd-settings` tek başına denenene dek ★ dışı, katalogda | v0.9.0 | yazılı (5afeb81) · 16.12.2026 |
| K5 | PixelPerch ve AltSnap ★'da; hava durumu konumu depoya girmez | hepsi | kullanıcı · 14.12.2026 |
| K6 | Menüde işaretlemek onaydır; yalnız Risk ve "her seferinde sor" satırları sorulur | hepsi | yazılı (v0.4.1) · 13.12.2026 |
| K7 | Dil, bölge, klavye ve saat dilimine dokunulmaz | hepsi | kullanıcı · ROADMAP 3.2 |
| K8 | Widgets paketi kaldırılır; UCPD kapatılmaz | v0.7.0 | kullanıcı · 27.11.2026 |

## Yetki sınırı
**Orkestratör kendi karar verir** (sormaz, durum notuna tek satır yazar):
- Dosya / modül yapısı, adlandırma, test tasarımı, maddeyi görevlere bölme, sıra ve öne çekme.
- Kararlarda yazmayan, geri alınabilir ayrıntı: en yalın seçenek; "Sorulmadan" diye yazılır.
- Bitti şartını bozmayan küçük kapsam kesimi: kalan iş sonraki listenin "Sonra bak"ına.
- Kural-kararın hangi dalının geçerli olduğu (ölçüm sonucu).

**Mutlaka durur, sorar:**
- v1.0.0 tanımını ya da bir sürümün temasını değiştiren şey; buradaki bir kararla çelişen bulgu.
- Para, yeni dış hizmet / hesap, ISO indirme ve lisans onayı, kişisel veri, lisansı belirsiz içerik.
- Yeni tweak'in ★'a girmesi; korunan uygulama listesinin daraltılması; geri alınamayan yeni eylem.
- Güvenlik gevşetme; gerçek makinede kayıt defteri ya da servis değiştiren deneme.
- main, etiket, publish: her zaman kullanıcıda.

## Açık kararlar
<!-- Yalnız bilgisi gerçekten olmayanlar; bağlı sürüm taslak kalır. -->
- **A1 (v0.7.0):** 16.12.2026 temiz kurulumunun günlüğü duruyor mu (`%ProgramData%\FAI_WinOP\logs`). Claude ve Discord satırları yarım kalmıştı; nedeni yalnız orada.
- **A2 (v0.9.0):** Açılış logosu bozulması sürüyor mu, AMD ayarı geri alınınca düzeldi mi. Düzeldiyse K26 beklemeden "katalogdan kalkar" olur.

## Kullanıcının elle adımları
- v0.6.0 öncesi: `swtpm`, `swtpm-tools`, `xorriso` kurulumu ve Windows 11 deneme ISO'su. Gelmezse sürüm CI ile kapanır (K13).
- v0.9.0 sırasında: Windows'a geçip ekran kartı denemesi, tek komut. Gelmezse K24 ve K26'nın "denenmedi" dalı işler.
- Her sürüm sonunda: main, etiket, yayın.

## Geçmiş
- 23.12.2026: ilk kurulum, insansız (0 soru; 22 varsayım, 2 açık karar).

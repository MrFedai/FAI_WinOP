# FAI_WinOP — yol haritası (v0.5.0 → v1.0.0)

Kaynak: `/yol`, 23.12.2026 (insansız yazıldı, kullanıcı aynı gün onayladı). Değiştirme: `/yol guncelle`. Yürütme: `/surum vX.Y.Z`. Yayın kullanıcıda.
Biten fazlar ve sürümler: [ROADMAP.md](ROADMAP.md).
<!-- Tabloyu betikler okur (skills/yol/on.py): işaretler ve dört sütun adı değişmez. Durum: hazır | taslak | bitti.
     hazır = `/surum` soru sormadan başlar · taslak = kararlar tam, iş kaba; önce `/yol guncelle`. -->

<!-- yol:tablo -->
| Sürüm | Liste | Durum | Tema |
|---|---|---|---|
| v0.5.0 | `~/fai_notes/fai-winop/V050_LISTE.md` | hazır | Geri alma ve tespit: bilinen hatalar |
| v0.6.0 | `~/fai_notes/fai-winop/V060_LISTE.md` | hazır | Uçtan uca deneme: CI + bu Ubuntu'da Windows 11 VM'i |
| v0.7.0 | `~/fai_notes/fai-winop/V070_LISTE.md` | hazır | Temiz Windows 11'de çıkan hatalar (Store uygulamaları, Edge, güç, izinler) |
| v0.8.0 | `~/fai_notes/fai-winop/V080_LISTE.md` | hazır | Başkası da kendi profilini yazabilsin |
| v0.9.0 | `~/fai_notes/fai-winop/V090_LISTE.md` | hazır | Gerçek donanım: NVIDIA ve AMD ayarları |
| v1.0.0 | `~/fai_notes/fai-winop/V100_LISTE.md` | hazır | Sertleştirme ve yayın hazırlığı |
<!-- /yol:tablo -->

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
<!-- Verilmiş kararlar; yeniden sorulmaz. Numara kalıcıdır, listeler "K14" diye anar. Değişen karar: ~~eski~~ → yeni (tarih, neden). -->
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
| K9 | Altı basamak: hatalar → deneme ortamı → bulgular → profil → donanım → yayın. Neden: v0.5.0 kullanıcıdan hiçbir adım istemez, hemen başlar; ortamsız hiçbir şey doğrulanamıyor | hepsi | kullanıcı · 23.12.2026 |
| K10 | v1.0.0 tanımı yukarıdaki 9 satır; ölçü "temiz makinede uygula, geri al, fark yok". Neden: ürünün sözü bu, bugüne dek uçtan uca hiç denenmedi | hepsi | kullanıcı · 23.12.2026 |
| K11 | Destek: Windows 11 24H2 ve üstü, x64. Neden: hedef makine ve CI bu aralıkta | v1.0.0 | kullanıcı · 23.12.2026 |
| K12 | Deneme makinesi bu Ubuntu'da KVM; Windows 11 Enterprise 90 günlük resmi deneme ISO'su, kullanıcı indirir. Neden: yeniden başlatmadan, elle iş olmadan tekrarlanır; test için verilen lisans | v0.6.0+ | kullanıcı · 23.12.2026 |
| K13 | VM yoksa yedek: elle tetiklenen CI işi (Windows Server + Windows 11 ARM), sürüm başına en çok 3. Neden: kullanıcı adımı gelmese de sürüm kapanır; CI kotası korunur | v0.6.0+ | kullanıcı · 23.12.2026 |
| K14 | winget "yok" derse Kaldır listesindeki birebir ada bakılır; bulunursa kurulu sayılır, geri alma kaldırmaz. Neden: Chrome ikinci kez kurulmaya çalışılıyor | v0.5.0 | kullanıcı · 23.12.2026 |
| K15 | Spotify, TradingView, WhatsApp açılışta başlamaz; PixelPerch'e dokunulmaz; `keepAutostart` = dokunma. Neden: öbür uygulamalardaki kuralla aynı; PixelPerch görev çubuğunun yerine geçiyor | v0.5.0 | kullanıcı · 23.12.2026 |
| K16 | Discord'un Başlat klasörü düzleştirilmez. Neden: Discord her güncellemede geri getiriyor, satır sürekli yarım görünüyor | v0.5.0 | kullanıcı · 23.12.2026 |
| K17 | Görev çubuğu geri alınırken tutmazsa bir kez daha yazılır, sonra hata satırı. Neden: CI'da arada bir geri dönmedi; neden kanıtlı değil | v0.5.0 | kullanıcı · 23.12.2026 |
| K18 | Sürekli çalışan yeni bileşen eklenmez; geri gelen ayar yeniden çalıştırmayla düzelir. Neden: optimizer'ın kendisi yük olmasın | v0.5.0+ | kullanıcı · 23.12.2026 |
| K19 | Profil "şu uygulamalar kalsın" diyebilir; kaldırılacak yeni paket ekleyemez. Neden: Saat, Yapışkan Notlar isteyen var; yanlış paket silme riski açılmaz | v0.8.0 | kullanıcı · 23.12.2026 |
| K20 | Ses %15 ★'dan çıkar, `fedai`'de kalır. Neden: herkes için düşük olabilir, kişisel tercih | v0.8.0 | kullanıcı · 23.12.2026 |
| K21 | AltSnap açılışta normal yetkiyle başlar. Neden: kurulu ama çalışmıyorsa işe yaramıyor; yönetici yetkisi gereksiz risk | v0.8.0 | kullanıcı · 23.12.2026 |
| K22 | `input.mouse` eklenir, `fedai`'de, ★ dışı. Neden: ROADMAP 3.2'de istenmiş, yazılmamış | v0.8.0 | kullanıcı · 23.12.2026 |
| K23 | Menü sade kalır: oyun listesi ve düzen satırı yok. Neden: v0.4.4'te oyun satırı istek üzerine kalktı | v0.8.0 | kullanıcı · 23.12.2026 |
| K24 | Kural: NVIDIA ayarlarının 6'sı da yazılır ve panelde Ultra görünürse ★'da kalır; değilse ya da denenmezse ★ dışı. Neden: gerçek kartta son hâli hiç görülmedi | v0.9.0 | kullanıcı · 23.12.2026 |
| K25 | Her tweak'in nerede doğrulandığı belgede yazar; v1.0.0'da ★'da doğrulanmamış satır yok. Neden: kullanıcı neye güveneceğini görür | v0.7.0, v1.0.0 | kullanıcı · 23.12.2026 |
| K26 | Kural: AMD ayarı tek başına denenir, açılış logosu bozulmazsa katalogda kalır; bozulursa ya da denenmezse katalogdan kalkar. Neden: 16.12.2026'da logo bozulmasının tek güçlü şüphelisi | v0.9.0 | kullanıcı · 23.12.2026 |
| K27 | GitHub kaynak kanıtı (attestation) eklenir; ücretli kod imzası yok. Neden: ücretsiz, hesap istemez | v1.0.0 | kullanıcı · 23.12.2026 |
| K28 | v1.0.0'da yok: grafik arayüz, Windows 10, Intel ayarları, OneDrive kaldırma, kod imzası. Neden: deneme makinesi ya da istek yok | v1.0.0 | kullanıcı · 23.12.2026 |
| K29 | Kural: Widgets paketi güncellemeyle geri gelirse kalıcı temizlik listesine girer. Neden: paket kaldırma kararı kullanıcının (27.11.2026), kalıcılığı belirsiz | v0.7.0 | kullanıcı · 23.12.2026 |
| K30 | Kural: Edge kaldırma WebView2'yi ya da WhatsApp'ı bozarsa ★'dan çıkar. Neden: yeniden başlatma sonrası hiç görülmedi | v0.7.0 | kullanıcı · 23.12.2026 |
| K31 | Kural: 16.12.2026 temiz kurulumunun günlüğü projeye konursa Claude ve Discord satırlarının yarım kalma nedeni oradan okunur; konmazsa hata sanal makinede yeniden üretilir; üretilemezse madde "nedeni doğrulanmadı" notuyla, savunmacı düzeltmeyle kapanır (her adımın sonucu günlüğe yazılır, yarım kalan adım bir kez yeniden denenir). Neden: neden yalnız o günlükte olabilir, koşu onu beklemez | v0.7.0 | sorulmadan · 24.12.2026 |
| K32 | Kural: kullanıcı "AMD ayarı geri alınınca açılış logosu düzeldi" yazarsa ayar deneme beklenmeden katalogdan kalkar; bilgi gelmezse K26 aynen işler (tek başına deneme; bozulursa ya da denenmezse katalogdan kalkar). Neden: bilgi K26'yı yalnız öne çeker, koşu onu beklemez | v0.9.0 | sorulmadan · 24.12.2026 |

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
yok

Kapananlar: ~~A1~~ → K31 (24.12.2026) · ~~A2~~ → K32 (24.12.2026)

## Kullanıcının elle adımları
- v0.6.0 öncesi: `swtpm`, `swtpm-tools`, `xorriso` kurulumu ve Windows 11 deneme ISO'su. Gelmezse sürüm CI ile kapanır (K13).
- v0.9.0 sırasında: Windows'a geçip ekran kartı denemesi, tek komut. Gelmezse K24 ve K26'nın "denenmedi" dalı işler.
- Her sürüm sonunda: main, etiket, yayın.

## Geçmiş
- 23.12.2026: ilk kurulum, insansız (0 soru; 22 varsayım, 2 açık karar). Kullanıcı 22 varsayımın hepsini onayladı.
- 24.12.2026: v0.7.0–v1.0.0 hazır yapıldı (kullanıcı: bütün taslaklar hazır olsun); A1, A2 kural-karara çevrildi.

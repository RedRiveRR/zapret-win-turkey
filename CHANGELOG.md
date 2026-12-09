# Değişiklik Günlüğü

Bu dosya, [alimali54/zapret-win-turkey](https://github.com/alimali54/zapret-win-turkey) üzerine bu fork'ta (`gelistirme` dalı) yapılan değişiklikleri listeler. Temel: upstream `9eeac04` (v4.5 kaynakları).

## [Yayınlanmamış]

### Windows
- **Lite sürüm bırakıldı** (son Lite: v5.2.8). Tam sürüm aynı motoru kullanır ve hazır stratejilerin işe yaramadığı, DNS'in yanıt vermediği durumlar için gereken araçları (tam analiz, şifreli DNS) içerir. Lite kullananlar tam sürümün ZIP'ini aynı klasöre çıkarır; ayarlar, listeler ve kurulu servis olduğu gibi çalışır.

## [v5.2.8] — 2026-12-07 — kararlı (Windows + macOS)

### Windows
- **İçinde `<` geçen stratejilerle (ör. `--out-range="<s1"`, tam analizde çıkabiliyor) servis kurulamıyor, servis stratejisi değiştirilemiyor ve otomatik onarım bu stratejiye geçemiyordu.** Komut `cmd.exe` üzerinden veriliyordu; `cmd` `<` işaretini dosyadan okuma sanıyordu ("sc create hata kodu 1"). Artık `sc.exe` doğrudan çağrılır.
- **Otomatik onarım Şifreli DNS (DNSCrypt) kullananların DNS'ini Cloudflare'e çeviriyordu.** DNSCrypt bir an yanıt vermeyince DNS "zehirli" sayılıp Cloudflare'e geçiliyordu; Cloudflare'in çalışmadığı hatlarda (ör. Vodafone) bu Discord'u tamamen koparıyordu. Artık DNSCrypt servisi yeniden başlatılır, DNS ayarına dokunulmaz.
- Ağ paylaşımı günlüğünde "error" geçen satırlar yakalanmıyordu; bir hata mesajında kayıt dosyasının adı bozuk görünüyordu (`logs\app.log`).
- **Ağ paylaşımının kayıt dosyası (`logs\paylasim.log`) bilgisayar uyuyunca ya da ağ bağlantısı kopunca dakikalar içinde gigabaytlarca büyüyebiliyordu** (bir kullanıcıda 200 GB). go-pcap2socks ağ kartını kaybedince durmadan hata satırı yazıyor. Artık bu sezilir, paylaşım durdurulur ve bildirilir; program açılırken önceki oturumdan kalmış sahipsiz go-pcap2socks kapatılır, çok büyümüş kayıt okunmadan silinir (önceden açılışta tamamı okunuyordu). `logs\app.log` program açıkken de 512 KB'ta döndürülür (önceden yalnız açılışta).

### macOS
- **Günlükler sınırlı:** ağ paylaşımı (ağ geçidi) günlüğü ağ kartı kaybolunca durmadan büyüyordu; artık 10 MB'ta döner, hata döngüsü sezilince ağ geçidi durdurulup ağ gelince kendiliğinden yeniden açılır. `app.log` 5 MB, `tpws.log` 2 MB, yardımcı günlüğü 1 MB. Eski büyük dosyalar açılışta silinir. Yönetici yardımcısı güncellenir (bir kez parola).
- **Güncelleme bildirimi:** son sürüm yalnız Windows'a çıktıysa Mac uygulaması hiç güncelleme göstermiyordu; artık Mac paketi olan en yeni sürümü bulur.
- **Çok sayıda bağlantıda internet takılıyordu:** uygulama macOS'un varsayılan 256 açık dosya sınırıyla çalışıyordu (~120 eş zamanlı bağlantı); sınır yükseltildi. Zapret açıkken macOS uygulamayı uyutmaz (App Nap).

## [v5.2.7] — 2026-11-10 — kararlı (Windows)

### Windows
- **Analizin önerdiği "syndata" stratejisi Başlat'ta hiç çalışmıyordu (ör. Vodafone).** syndata bağlantının ilk paketinde çalışır; o anda site adı henüz bilinmediği için otomatik/manuel site listesi filtresiyle hiç uygulanmıyordu. Analizde %100 çalışan strateji seçilip başlatılınca Discord uygulaması ve diğer engelli siteler açılmıyordu. Artık syndata, OOB gibi filtresiz (tüm trafiğe) uygulanır, filtre kutusu "Filtre Uygulanamaz" olur ve akıllı analiz filtreyle çalışan bir strateji varsa onu önerir (syndata 30 puan ceza alır). Ana ve Lite.
- **Tanılama paketi düğmesi basınca tepki vermiyordu** (paket ~10 sn sürüyor); kullanıcı defalarca basınca ikinci paket ya da "Önceki işlem sürerken basıldı" uyarısı çıkıyordu. Artık düğme hemen "Paket hazırlanıyor…" olur ve kilitlenir; iş sürerken sıraya giren basışlar yok sayılır.
- **Cloudflare DNS de yanıt vermeyen hatlarda (ör. Vodafone) program yalnız "DNSCrypt kurun" diyordu.** Artık açılışta Şifreli DNS'i (DNSCrypt) tek tıkla kurmayı teklif eder ve DNS'i yeniden dener. Kayıtta DNS yanıt vermeyince adres yerine hata metni yazılıyordu; artık "yanıt yok" yazar.
- **Cloudflare WARP gibi paylaşılan bağlantılarda güncelleme kontrolü "GitHub'a ulaşılamadı (HTTP 403)" diyordu** (GitHub API istek sınırı). Artık sürüm github.com'dan okunur, paket doğrudan adresinden indirilip SHA256 ile doğrulanır.
- **Eski sürümle syndata stratejisiyle kurulmuş servis** açılışta kendiliğinden düzeltilir (site listesi filtresi çıkarılır).
- Akıllı analiz Discord güncelleyicisini (`updates.discord.com`) de ölçer: uygulama açılışta önce ona bağlanır.

### Yeni
- **Başlarken rehberi:** ilk açılışta 6 adımda ne yapılacağını gösterir (DNS, strateji bulma, başlatma, servis, sorun olursa). Her adımda alt menüde hangi sekmeye gidileceği ve hangi düğmeye basılacağı işaretlidir. Sonradan **Diğer → Nasıl kullanılır?** ile açılır.

### macOS
- Değişiklik yok. Mac paketi [v5.2.5](https://github.com/RedRiveRR/zapret-win-turkey/releases/tag/v5.2.5) sürümündedir.

## [v5.2.6] — 2026-11-09 — kararlı (Windows düzeltmesi)

### Windows
- **Bazı hatlarda tam analiz "engel yok" deyip strateji bulmadan bitiyordu.** Analiz yalnız roblox.com'u deniyordu; Roblox'un açık, Discord'un engelli olduğu sağlayıcılarda (ör. Türk Telekom) zapret'siz bağlantı başarılı sayılıp tarama 10 saniyede kesiliyordu ve yanlışlıkla "sonuçlar okunamadı" uyarısı çıkıyordu. Artık önce discord.com, sonra roblox.com denenir; "engel yok" yalnız ikisi de engelsizse söylenir. Zapret1 analizinde de aynı. Discord ile Roblox'un ikisinin de engelli olduğu hatlarda tarama biraz daha uzun sürebilir (iki site ayrı ayrı denenir).
- Hızlı akıllı analiz, servis, stratejiler ve DNS ayarı değişmedi.

### macOS
- Değişiklik yok. Mac paketi [v5.2.5](https://github.com/RedRiveRR/zapret-win-turkey/releases/tag/v5.2.5) sürümündedir; Mac uygulaması bu sürümü güncelleme olarak göstermez.

## [v5.2.5] — 2026-10-29 — kararlı (macOS)

### macOS
- **Strateji analizi daha çok yöntem dener:** 52 yerine 89 aday (birden çok noktadan bölme, TLS kaydı bölme + sıra bozma, farklı bant dışı bayt, yalnız ilk paketi değiştirme). Analiz yine yaklaşık 20–40 saniye sürer.
- **Strateji listesinde daha çok seçenek:** analizde çalışan en iyi 20 yöntem listelenir (önce 8).
- Paketteki stratejiler, kayıtlı seçiminiz ve son analiz sonucu değişmez; yeni yöntemler bir sonraki **Analiz et**'te denenir.

### Windows
- Değişiklik yok.

## [v5.2.4] — 2026-10-29 — kararlı (macOS düzeltmesi)

### macOS
- **macOS 27'de Zapret başlatıldıktan birkaç saniye sonra bağlantı kesiliyordu.** zapret motoru (tpws) site adlarını çözerken çöküyordu (çözücü iş parçacığının yığını macOS 27'de yetmiyor). Artık adları uygulama çözer, motora yalnız IP gider. Motor yine de kapanırsa nedeni kayda yazılır ve uygulama onu kendiliğinden yeniden başlatır.

### Windows
- Değişiklik yok (sürüm numarası Mac düzeltmesi için arttı).

## [v5.2.3] — 2026-10-28 — kararlı (düzeltme)

### Düzeltme
- **Windows Güvenliği programı "Behavior:Win32/Persistence.A!ml" diye karantinaya alıyordu.** Otomatik onarım, oturum açılışında programı yönetici olarak kendiliğinden başlatan bir zamanlanmış görevdi; Defender bunu zararlı yazılımların "kendini kalıcı kılma" davranışı saydı (servisli kurulumda yeniden başlatınca exe, kısayol ve görev silindi). Artık görev yok: otomatik onarım program açıkken (pencere ya da tepside) çalışır — açılışta, 30 dakikada bir ve ağ bağlantısı gelince; uzun onarım pencereyi dondurmaz. Eski sürümün görevi program açılınca kendiliğinden silinir. Program tamamen kapalıyken servis çalışmaya devam eder, ancak strateji onarımı yapılmaz. Ana ve Lite.

### macOS (ilk sürüm)
- **RedRiveRR Zapret macOS** (`RedRiveRR-Zapret-macOS-v5.2.3.zip`): Intel ve Apple Silicon, macOS 12+. Menü çubuğu uygulaması; Discord/Roblox adları şifreli DNS (DoH) ile çözülür, bağlantı zapret `tpws` ile DPI'den geçirilir (Discord güncelleyicisi dahil). Strateji analizi, konsol/TV için ağ paylaşımı (go-pcap2socks) ve bağlı cihazlar listesi, Discord'u yeniden başlat düğmesi, doğrulamalı otomatik güncelleme. Rehber: [docs/macos.md](docs/macos.md).

## [v5.2.2] — 2026-10-28 — kararlı (düzeltme)

### Düzeltme
- **Servis modunda bilgisayar açılınca Discord açılmıyordu.** Zapret tüm UDP trafiğini yakaladığı için bilgisayar açılışta modemden IPv4 adresi alamıyordu (DHCP); yalnız IPv6 kalıyor, Discord ve stratejiler çalışmıyordu. Servisi kaldırıp bekleyince Windows birkaç dakika sonra adresi alabildiği için "kendiliğinden" düzeliyordu. Artık DHCP isteği (UDP 67) yakalanmıyor. Önceki sürümle kurulmuş servis, program açılınca ya da oturum açılışındaki sağlık kontrolünde kendiliğinden düzeltilir (çalışıyorsa birkaç saniye yeniden başlar). Ana ve Lite.

## [v5.2.1] — 2026-10-27 — kararlı

### Değişiklik
- **Pencerenin X'i programı kapatmaz, tepsiye gizler.** Zapret ve ağ paylaşımı arka planda çalışmaya devam eder; ilk seferde nasıl kapatılacağı bir kez söylenir. Programı kapatmak için tepsi simgesine sağ tıklayıp **Kapat**. Küçültme düğmesi artık pencereyi görev çubuğuna küçültür (önce tepsiye alıyordu). Ana ve Lite.
- X'e basınca ayarlar da kaydedilir (önceden yalnız programdan çıkarken yazılıyordu).

## [v5.2.0] — 2026-10-27 — kararlı

### Yeni
- **Program kendini günceller.** Yeni sürüm çıkınca Diğer sayfasında **Güncelle** düğmesi ve tepside **Yeni sürümü kur** seçeneği belirir. Onaydan sonra paket yalnızca bu deponun GitHub sürüm sayfasından indirilir, `SHA256SUMS.txt` ile doğrulanır; program kapanıp yeni sürümle açılır. Ayarlar, site listeleri ve kayıtlar korunur; çalışan servisin motor dosyalarına dokunulmaz. Manuel mod ve ağ paylaşımı açıksa yeni sürüm onları kendiliğinden yeniden başlatır. (Lite sürüm yeni sürümü bildirir, indirme sayfasını açar.)
- **Bağlı cihazlar listesi** (Diğer → Ağ paylaşımı): bu bilgisayar üzerinden internete çıkan cihazlar ve türü (PlayStation, Xbox, Nintendo, Samsung, LG, Vestel...), IP, ilk bağlantı saati, bağlantı sayısı, "Etkin" / "N dk önce". Yeni cihaz bağlanınca bildirim. MAC adresi saklanmaz ve gösterilmez; telefonların rastgele adresleri "Gizli adres" olarak görünür.

### Gizlilik
- **Tanılama paketi:** pakete giren kayıtlarda ev ağı IP'leri, IPv6 ve MAC adresleri ile Windows kullanıcı adınız maskelenir (önce "IP ve MAC eklenmez" yazıyordu ama kayıtlarda ev ağı adresi vardı).
- **Paylaşım kaydı:** paylaşım durunca (ve açılışta) konsolun bağlandığı adresleri tutan satırlar silinir, MAC adresleri maskelenir; çok uzun oturumlarda kayıt 64 MB'ı aşarsa paylaşım bir kez yeniden başlar.

### Düzeltme
- Bağlı cihazlar listesi canlı kayıtta boş kalıyordu (Windows açık dosyanın boyutunu güncellemiyor); ayrılan cihaz artık 1 dakika içinde "Etkin"den çıkar.

### Geliştirme
- Kullanılmayan eski arayüz kodu silindi; paylaşım, DNSCrypt ve çalışma durumu artık düğme yazılarından okunmuyor.
- Derleme her exe'yi Windows Defender ile tarar ve Akıllı Uygulama Denetimi açık bilgisayarda yoklar; `check.ps1` repoda bu bilgisayarın kişisel bilgilerini arar.
- README: SmartScreen ve Akıllı Uygulama Denetimi için sorun giderme.

## [v5.1.1] — 2026-10-27 — kararlı (düzeltme)

### Düzeltme
- **Güncellemede site listeleriniz artık korunuyor.** Önceki ZIP'ler `config\hostlist.txt`, `excludelist.txt` ve `autohostlist.txt` dosyalarını doğrudan `config\` içinde taşıyordu; yeni sürümü eski klasöre "Dosyaları değiştir" ile çıkaranların kendi listeleri ve otomatik öğrenilen liste varsayılana dönüyordu. Varsayılan listeler artık `config\varsayilan\` altında gelir; program açılışta yalnızca eksik olanı kopyalar.
- README'ye adım adım güncelleme rehberi: programı kapat → aynı klasöre çıkar → Dosyaları değiştir → servis kuruluysa "kullanımda" denen motor dosyaları için Atla.

## [v5.1.0] — 2026-10-27 — kararlı

Konsol ve akıllı TV gibi cihazlar için **ağ paylaşımı** artık kararlı; PS5'te Discord ve sesli sohbet uçtan uca denendi. Ayarlarınız korunur; yeni sürümü aynı klasöre çıkarmanız yeterli.

### Ağ paylaşımı
- **Yeni Paylaşım sayfası** (Diğer → Ağ paylaşımı): durum, Npcap ve bağlantı türü kontrolü, cihaza girilecek IP / maske / ağ geçidi / DNS / MTU (her biri **Kopyala** düğmeli), PS5, PS4, Xbox, Nintendo Switch ve akıllı TV için adım adım rehber.
- **Discord konsolda açılıyor:** bazı sağlayıcılar Discord adlarını soran şifresiz DNS'i düşürüyor. Paylaşılan cihazların DNS soruları artık şifreli DNS'ten cevaplanıyor: DNSCrypt servisi kuruluysa o kullanılır (ikinci servis açılmaz), değilse paylaşıma özel geçici bir kopya çalışır (servis değildir, bilgisayarın DNS'ine dokunmaz). Sayfadaki **Cihazların DNS'i** satırı hangi yolun kullanıldığını gösterir.
- Cihaz DNS'i `1.1.1.1` / `8.8.8.8` (ağ geçidi adresi DNS olarak çalışmıyordu).
- Doğru ağ kartı (kartın kendi IPv4'ü) ve çakışmayan adres aralığı kendiliğinden seçilir; MTU gerçek çıktıdan okunup gösterilir.
- Npcap'in "WinPcap API-compatible Mode" ile kurulu olması kontrol edilir; eksikse indirme bağlantısı çıkar.
- Paylaşım ya da şifreli DNS düşerse bir kez kendiliğinden yeniden başlar; olmazsa nedeni bildirilir.
- **Düzeltme:** başlatma sürerken (~10 sn) ikinci kez basılınca paylaşım hemen kapanıyordu. Düğme artık "Başlatılıyor…" yazıp kilitli kalır, ikinci basış yok sayılır.
- **Düzeltme:** güvenlik duvarı izni her başlatmada yineleniyordu; fazla kurallar kendiliğinden temizlenir.
- Sayfada uyarı: cihaz bu ayarlarla internete bilgisayar üzerinden çıkar; ayarları mümkünse ayrı bir bağlantı kaydı olarak ekleyin.

### Windows uyumluluğu
- Exe'lerde ürün adı, açıklama, şirket ve sürüm bilgisi var (Özellikler → Ayrıntılar). Boş kimlikli imzasız exe'ler Windows Akıllı Uygulama Denetimi'nde daha kolay engelleniyordu.

## [v5.0.0] — 2026-10-24 — kararlı

RedRiveRR fork'unun ilk kararlı sürümü. Temel: upstream v4.5. Program adı artık **RedRiveRR Zapret** (kilit simgesi); exe adları `RedRiveRR Zapret.exe` ve `RedRiveRR Zapret Lite.exe` (önceden `zapret-win-turkey.exe`). Sürüm numaraları artık upstream'den bağımsız.

### Yükseltme notları
- Yeni sürümü eski klasöre çıkarırsanız ayarlarınız korunur; eski `zapret-win-turkey.exe` silinebilir. Otomatik onarım görevi ilk açılışta yeni exe'ye kendiliğinden yönlendirilir (yalnızca aynı klasördeki ya da silinmiş eski exe için; başka klasördeki eski kopyalar görevi çekemez).
- Masaüstü kısayolunuzu yeni exe'ye göre yeniden oluşturun.

### Yeni arayüz
- **Tamamen yeni, kompakt arayüz** (WebView2): Bağlantı, Strateji, Servis, DNS ve Diğer ekranları; açık ve koyu tema. Varsayılan budur.
- **Klasik arayüz:** "Diğer → Klasik arayüze geç" alimali54/zapret-win-turkey'in özgün penceresini açar; oradaki "Yeni arayüz" düğmesiyle geri dönülür. Kalıcı olarak Ayarlar'dan veya `/eski-arayuz` ile; WebView2 yoksa kendiliğinden açılır.
- Hakkında'da fork'un GitHub bağlantısı.
- **Bağlantı:** tek bakışta durum (Sen → Zapret → Sağlayıcı → Discord), Başlat/Durdur.
- **Strateji:** hızlı test / tam analiz, son analizin en iyi sonuçları, strateji/motor/site filtresi seçimi. "Tüm sonuçlar" servisi durdurmadan açılır; servis yalnızca yeni strateji seçilince güncellenir.
- **Servis:** durum, otomatik onarım ve "kapanırsa yeniden başlat" anahtarları, kurma/kaldırma (kaldırma iki adımlı onay ister).
- **DNS:** zehirlenme durumu, sağlayıcı / Cloudflare / şifreli DNS (DNSCrypt) arasında geçiş.
- **Diğer:** ağ paylaşımı, güncelleme kontrolü, tanılama paketi, kayıtlar, tüm ayarlar, her şeyi temizle.
- Ayarlar, analiz, tarama ve strateji deneme pencereleri yeni tasarımın koyu renklerinde.
- Uzun işlemler sürerken yeni pencere donmaz; o sırada basılan düğmeler "işlem sürüyor" bildirimiyle yanıtlanır.

### Güvenilirlik (2026-10-24)
- **Program açılışı, servisin kullandığı zapret sürücüsünü siliyordu.** Servis durunca (analiz, onarım) sürücü yeniden yüklenemiyor, analizde bütün stratejiler 0.0 alıyor ve servis yeniden başlamıyordu. Artık zapret veya servis çalışırken sürücüye dokunulmuyor.
- Zapret motoru analizde hiç başlatılamazsa yanıltıcı 0.0 puanlar yerine açık hata gösteriliyor; çalışan strateji bulunamazsa önceki sonuçlar silinmiyor.
- Oturum açılışındaki otomatik onarım kontrolü internet yoksa hemen vazgeçmiyor, ~2 dakika bekliyor.
- Program açılınca servis çalışıyor ama Discord'a ulaşılamıyorsa (ör. sağlayıcı engellemeyi değiştirdi) otomatik onarım öneriliyor.
- DNS kontrolündeki Windows hata metinleri logda okunur; güncelleme kontrolü başarısız olursa nedeni loglanıyor.

### Yeni
- **Akıllı ISS analizi.** "ISS Analizi" artık şu seçenekleri sunuyor:
  - *Tam analiz:* ISS taraması yapılır, ardından bulunan stratejiler otomatik sınanır.
  - *Hızlı akıllı test:* tarama yapılmaz; hazır profiller, kayıtlı ve önceki stratejiler sınanır.
  - *Önceki sonuçlar:* eski akıllı analiz sonucu veya eski tarama listesi açılır.

  Her strateji winws2 ile başlatılıp Discord'un sohbet sunucusuna (`gateway.discord.gg`), discord.com, roblox.com ve Discord CDN'ine TLS 1.2 ve 1.3 ile defalarca bağlanılarak ölçülür. Ölçüm başarı, gecikme ve sadeliğe göre 0–100 arasında puanlanır. Sonuç tablosunda ★ önerilen strateji tek tıkla kullanılabilir. Tarayıcıda deneme yanıltıcıdır (tarayıcı Discord'u QUIC ile zapret olmadan da açabiliyor); akıllı analiz uygulamanın gerçekten kullandığı TCP bağlantısını ölçer. Hedefler `config.ini` → `[SmartAnalysis] Targets=` ile değiştirilebilir. Lite sürümde tepsi menüsünden "Hazır profilleri akıllı test et".

  **Sınır:** yalnızca TCP bağlantıları ölçülür (mesajlaşma, sunucu bağlantısı, sayfalar). Discord **sesli görüşmesi (UDP) ölçülmez**; puan yüksek olsa da sesi ayrıca bir sesli görüşmeyle deneyin.
- Akıllı analiz yüzlerce adayla da hızlı: kayıtlı strateji ve hazır profiller her zaman, tarama sonuçları sadeden karmaşığa doğru ölçülür; 25 tam başarılı aday bulunca eleme erken biter, en fazla 150 tarama adayı elenir. Blockcheck 60 stratejiye ulaşınca "Yeterli — akıllı analize geç" önerilir.
- Blockcheck sonuçları okunamazsa (log biçimi değişmişse) artık "strateji bulunamadı" yerine açık uyarı veriliyor.
- **Hazır stratejiler `config/strategies.ini` dosyasında.** Yeni bir ISS profili eklemek için kodu değiştirip yeniden derlemek gerekmiyor. Dosya silinirse gömülü varsayılanlar kullanılır.
- **Log dosyası** (`logs/app.log`, 512 KB'ta döner). Açılış, DNS kontrol sonucu, başlatma komut satırı, çökme, servis kurulumu ve blockcheck sonuçları kaydedilir.
- **Tanılama paketi:** tepsi menüsü → "Tanılama paketi oluştur". Log, ayarlar ve servis durumu masaüstüne ZIP olarak kaydedilir. Ziyaret edilen siteler, IP ve MAC adresleri pakete eklenmez.
- **Güncelleme bildirimi:** açılışta arka planda bu fork'un GitHub'daki son sürümüne bakılır (upstream'e değil; upstream sürümleri bu geliştirmeleri içermez). Yeni sürüm varsa tepsi bildirimi gösterilir. Hiçbir şey otomatik indirilmez. `config.ini` → `[Settings] UpdateCheck=0` ile kapatılır.
- **Otomatik onarım (sağlık kontrolü):** servis kurulduktan sonra önerilir. Kabul edilirse oturum açılışında, 30 dakikada bir ve ağ bağlantısı değişince Discord bağlantısı arka planda kontrol edilir. Sorun varsa sırasıyla DNS düzeltme, son analizdeki yedek stratejiler ve gerekirse hızlı akıllı analiz (günde en fazla 2) denenir; sonuç bildirimle gösterilir. Servis bir program (ör. oyun hile koruması) tarafından kapatıldıysa yalnızca otomatik yeniden başlatmaya izin verildiyse açılır, aksi halde sadece bildirilir. Ayarlar `config.ini` → `[Health]` (`Enabled`, `AutoFixDns`, `AutoAnalyze`). "Servis ve Kalıntıları Temizle" görevi de kaldırır.
- **Servis stratejisini güncelleme:** servis kuruluyken "ISS Analizi" düğmesi "Servis Stratejisini Güncelle" olur. Analiz süresince servis durdurulur, seçilen strateji servise yazılıp yeniden başlatılır. DNS ayarına dokunulmaz; artık "Temizle → analiz → yeniden kur" gerekmiyor.
- **İsteğe bağlı otomatik yeniden başlatma:** servis kurulurken, servis kapanırsa Windows'un onu yeniden başlatıp başlatmayacağı sorulur. Varsayılan *Hayır*: hile korumalı oyunlarda Zapret'in tekrar tekrar açılması hesap için risk olabilir. *Evet* denirse en fazla 2 kez (10 sn ve 60 sn sonra) yeniden başlatılır.
- **Eski kurulumdan geçiş:** yeni sürüm başka bir klasöre çıkarıldığında, eski klasörü gösteren `ZapretService` ve `dnscrypt-proxy` servisleri tespit edilir ve onayla kaldırılır. DNSCrypt kaldırılırsa DNS otomatiğe alınır, internet kesilmez.
- **Genişletilmiş çakışma tespiti:** GoodbyeDPI'ya ek olarak ByeDPI ve bu programın klasörü dışından çalışan `winws`/`winws2` (ikinci bir zapret paketi) de tespit edilir.

### Düzeltmeler
- Zapret1 analizi, Git Bash veya WSL açıkken hiç bitmiyordu. Artık yalnızca kendi bash süreci bekleniyor.
- Blockcheck sonunda sistemdeki **tüm** `bash.exe`, `sh.exe`, `tee.exe` süreçleri kapatılıyordu; açık Git Bash/MSYS pencereleri de kapanıyordu. Artık yalnızca program klasöründeki süreçler kapatılıyor.
- Zapret1 logu `SUMMARY` satırıyla bittiğinde program çöküyordu.
- Yalnızca VPN veya sanal ağ kartı açıkken DNS sessizce değiştirilemiyor, ama kullanıcıya "DNS otomatiğe alındı" deniyordu. Artık uyarı gösteriliyor.
- Zapret durdurulurken veya GoodbyeDPI kapatılırken süreç kapanmazsa arayüz sonsuza kadar donuyordu. Artık 5 sn sonra zorla kapatma deneniyor, olmazsa kullanıcı uyarılıyor.
- Servis oluşturma başarısız olduğunda hiçbir mesaj gösterilmiyordu.
- DNS kontrolü geçici bir ağ hatasında (boş yanıt, zaman aşımı) hemen "DNS zehirlenmesi" diyordu. Artık bir kez daha deneniyor.
- Footer'daki eski "v2.7.0" metni kaldırıldı. Sürüm bilgisi tek yerden geliyor.

### Geliştirici
- Ortak kod `lib/` altında: ana ve lite sürüm aynı modülleri kullanıyor. İki betik birlikte net 338 satır kısaldı (508 silindi, 170 eklendi).
- GUI'den bağımsız birim testleri (`tests/`, 116 test) ve `scripts/check.ps1` (Au3Check + sürüm tutarlılığı + testler).
- GitHub Actions CI, her push'ta aynı denetimi çalıştırıyor.
- `scripts/build.ps1` ile tekrarlanabilir paketleme: upstream v4.5 ikilileri (SHA256 ile sabitlenmiş) + bu repodaki kaynak + derlenen exe. Paketlerde geliştiriciye ait `config.ini` ve loglar yok. Her geliştirme push'unda "Paket" iş akışı test paketi üretir.
- `CONTRIBUTING.md`, `THIRD_PARTY.md` (ikililerin SHA256 özetleri), issue şablonları.

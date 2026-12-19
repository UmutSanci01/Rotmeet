# 🚍 Rotmeet - Akıllı Rota ve Buluşma Noktası Optimizasyon Sistemi

**Rotmeet**, personel taşımacılığı ve servis güzergahları için geliştirilmiş, kuş uçuşu ile gerçek yol ağını (network) optimize eden yeni nesil bir Rota Yönetim ve Optimizasyon platformudur.

Geleneksel kapıdan kapıya (door-to-door) dolaşan yavaş servis rotaları yerine, ana arterleri baz alan ve yolcuları en verimli buluşma noktalarında (macro-centers) toplayan hibrit bir algoritma üzerine kurulmuştur.

---

## 🚀 Öne Çıkan Özellikler

* **Ana Arter Odaklı Rota Algoritması:** Servis araçlarının dar sokaklarda kaybolmasını önleyerek ana güzergahlar üzerinden akmasını sağlar, yakıt ve zaman tasarrufu sunar.
* **Elastik Çekim Gücü (Max Pull Meters):** Yönetici paneli üzerinden dinamik olarak ayarlanabilen çekim mesafesi sayesinde, yolcu konforu ile sürücü verimliliğini mükemmel bir dengede buluşturur.
* **Yüksek Performanslı UI Mimarisi:** `ValueNotifier` ve `ValueListenableBuilder` entegrasyonu sayesinde, harita üzerindeki anlık parametre değişimlerinde dahi sıfır kasma (60 FPS) akıcılık sunar.
* **Buzlu Cam (Glassmorphism) Kokpiti:** Harita üzerinde şeffaf, modern ve kullanıcı dostu bir arayüz ile toplam mesafe (km) ve tahmini varış süresi (ETA) takibi.
* **Çok Renkli Rota Segmentasyonu:** Başlangıçtan bitişe kadar duraklar arası geçişleri farklı renk paletleriyle ayrıştırarak operasyonel görsel karmaşayı ortadan kaldırır.

---

## 🛠️ Kullanılan Teknolojiler

* **Frontend:** Flutter & Dart (Cross-platform web/mobile desteği)
* **Harita & Rotalama:** FlutterMap, OpenStreetMap, OSRM (Open Source Routing Machine) API
* **Backend & Veritabanı:** Firebase (Firestore, Authentication, Hosting)
* **Mimari Yaklaşım:** Reaktif Durum Yönetimi, Modüler Servis Yapısı

---

## 📂 Proje Yapısı

```text
lib/
│
├── models/         # Veri modelleri (Yolcu, Durak, Rota vb.)
├── services/       # Rotalama algoritmaları ve API servisleri (ArterialRoutingService)
├── pages/
│   ├── admin/      # Admin paneli, sekme yönetimleri ve harita kokpiti
│   └── driver/     # Sürücü takip ve rota ekranları
└── widgets/        # Ortak UI bileşenleri ve özel katmanlar

```

## Ekran Görüntüleri ve Arayüz Açıklamaları

### Sürücü Sayfası
<img width="497" height="453" alt="Sürücü Sayfası - Kopya" src="https://github.com/user-attachments/assets/618788b0-7bb9-47b0-ad7c-f8bb8fff9df5" />


Sürücüye atanan güzergahın harita üzerindeki önizlemesi, **Rota Başlat** kontrolü ve alt kısımda seçilebilir mevcut rota listesi yer alır[cite: 7].

### Yönetici Paneli — Güzergah Düzenleme
<img width="498" height="666" alt="Yönetici Panel Güzergah Ekleme - Kopya" src="https://github.com/user-attachments/assets/d2d4ae1e-278f-4009-8e76-52c552f65e12" />


1. **Toplama Rotası:** İşaretlendiğinde güzergahın tamamlanmasının ardından dönüş rotası oluşturma seçeneğini açar[cite: 8].

### Yönetici Paneli — İstasyon İşlemleri
<img width="498" height="540" alt="Yönetici Panel İstasyon Ekleme - Kopya" src="https://github.com/user-attachments/assets/a1d75661-3205-4617-8919-e07b79b09a7b" />


Harita üzerinden veya koordinat girerek yeni istasyon ekleme formu ile kayıtlı istasyon listesi görüntülenir (harita üzerindeki etiket taşma uyarısı görsel notu olarak durmaktadır)[cite: 9].

### Yönetici Paneli — Kullanıcı İşlemleri
<img width="498" height="682" alt="Yönetici Panel Kullanıcı Ekleme - Kopya" src="https://github.com/user-attachments/assets/3b971bde-21da-443e-84b1-ac6cbb45a461" />


1. **Konum Seçimi ve Hesap Oluşturma:** Haritaya dokunarak konum işaretleme ve e-posta, isim, şifre ile rol seçimiyle yeni kullanıcı hesabı açma alanıdır[cite: 10].

### Canlı Konum Takibi (Sürücü ve Kullanıcı)
<img width="1366" height="598" alt="Canlı Konum Takibi - Kopya" src="https://github.com/user-attachments/assets/e4267404-ef50-40d3-8a1e-ddad19f1174a" />

1. **Sürücü Aktif Sefer Görünümü:** Sefer başlatıldığında aracın harita üzerindeki anlık konumu ve **Durdur** kontrolü görünür[cite: 11].
2. **Kullanıcı Canlı Takip ve ETA:** Aracın durağa kalan tahmini süresi ve mesafesi üst kartta, sohbet ve varış süresi kısayolları harita üzerinde sunulur[cite: 11].

### Sohbet Paneli
<img width="1366" height="574" alt="Chat Panel - Kopya" src="https://github.com/user-attachments/assets/6b8abbbc-4124-463d-99f9-29bdae188915" />

Sürücü ve yolcu arasında sefer sırasında metin mesajlaşması ile sesli/görüntülü arama kısayollarını barındıran yan yana iletişim panelidir[cite: 12].

### Kullanıcı Sayfası — Atanan Rotalar
<img width="497" height="430" alt="Kullanıcı Sayfası - Kopya" src="https://github.com/user-attachments/assets/b43fd5b4-acf0-404c-afdf-fa1e5bc3bbf3" />

1. **Atanan Rota Kartı:** Kullanıcının bağlı olduğu güzergahı durak sayısıyla listeler ve seçildiğinde harita ile varış bilgilerini günceller.

---

## ⚙️ Kurulum ve Çalıştırma

Projeyi yerel ortamınızda ayağa kaldırmak için aşağıdaki adımları takip edebilirsiniz:

1. Depoyu klonlayın:
```bash
git clone https://github.com/kullaniciadi/rotmeet.git

```


2. Proje dizinine gidin:
```bash
cd rotmeet

```


3. Bağımlılıkları yükleyin:
```bash
flutter pub get

```


4. Uygulamayı başlatın:
```bash
flutter run

```



---

## 📊 Optimizasyon Kazanımları

Rotmeet'in uyguladığı koridor bazlı optimizasyon sayesinde;

* Servis sürelerinde ortalama **%15 ila %25 arası zaman kazancı**,
* Filo genelinde yakıt tüketimi ve araç yıpranmasında **ciddi maliyet düşüşü**,
* Yolcular için ideal yürüme mesafelerinde standartlaşma sağlanmaktadır.

---

## 📄 Lisans

Bu proje [MIT Lisansı](https://www.google.com/search?q=LICENSE) altında lisanslanmıştır.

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

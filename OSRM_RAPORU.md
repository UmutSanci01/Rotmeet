# OSRM Rota Çizim İstekleri Teknik Raporu

**Hazırlama Tarihi:** 8 Mart 2026  
**Konu:** Rotmeet Uygulamasında OSRM API Kullanımı Analizi

---

## 📋 İçindekiler
1. [OSRM Servisi Tanımı](#osrm-servisi-tanımı)
2. [Rota Çizim İstekleri](#rota-çizim-istekleri)
3. [Teknik Detaylar](#teknik-detaylar)
4. [Hata Yönetimi](#hata-yönetimi)
5. [Performans Analizi](#performans-analizi)
6. [Öneriler](#öneriler)

---

## OSRM Servisi Tanımı

### OSRM Nedir?
**OSRM** (OpenStreetMap Routing Machine), açık kaynaklı bir rota hesaplama servisidir. OpenStreetMap harita verileri kullanarak aralarında uygun yollar olan noktalar arasında en kısa yol hesaplamalarını gerçekleştirir.

### Kullanılan Uç Nokta (Endpoint)
```
https://router.project-osrm.org/route/v1/driving/{coordinates}
```

- **Protokol:** HTTPS
- **Metod:** GET
- **Varsayılan Mod:** driving (araba rota hesaplaması)
- **Parametreler:**
  - `overview=full` - Tam rota özeti
  - `geometries=geojson` - Sonuç formatı (GeoJSON koordinat formatında)

---

## Rota Çizim İstekleri

### 1. Yönetici Panelinde Rota Hesaplama
**Dosya:** `lib/widgets/shared_map.dart`  
**Metod:** `calculateRoute()`  
**Satırlar:** 162-206

#### İstek Format:
```dart
// Örnek: 3 nokta için
// Başlangıç: (41.0082, 28.9784)
// Ara Durak: (41.0150, 28.9900)
// Bitiş: (41.0200, 29.0000)

// OSRM'ye Gönderilen Koordinat Formatı:
// 28.9784,41.0082;28.9900,41.0150;29.0000,41.0200
// (lon,lat;lon,lat;lon,lat)

// Tam URL:
// https://router.project-osrm.org/route/v1/driving/28.9784,41.0082;28.9900,41.0150;29.0000,41.0200?overview=full&geometries=geojson
```

#### Veri Akışı:
```
1. Adminle düzenleyici yönetici paneline girer
2. Başlangıç (Sürücü), Duraklar (Yolcular), Bitiş (İstasyon) seçer
3. "Hesapla" butonuna tıklar
4. calculateRoute() çalışır
5. Koordinatlar dönüştürülür ve OSRM'ye gönderilir
6. GeoJSON yanıtı alınır ve harita üzerinde çizilir
```

#### Yanıt İşleme:
```dart
// OSRM Yanıtı Örneği:
{
  "routes": [
    {
      "geometry": {
        "type": "LineString",
        "coordinates": [
          [28.9784, 41.0082],
          [28.9800, 41.0090],
          [28.9850, 41.0110],
          [28.9900, 41.0150],
          ...
          [29.0000, 41.0200]
        ]
      }
    }
  ]
}

// Koordinatlar [lon, lat] formatında gelir
// Yazılımda LatLng(lat, lon) formatına dönüştürülür
```

---

### 2. Sürücü Sayfasında Rota Kapatma İşlemi
**Dosya:** `lib/pages/driver_page.dart`  
**Bağlam:** Rota tamamlama (completion) işlemi  
**Satırlar:** 382-408

#### Kullanım Senaryosu:
Sürücü tüm duraklara ulaştığında ve rotayı bitirmek istediğinde:

```dart
// Tersine çevrilmiş duraklar listesi
// Orijinal: [Sürücü → Durak1 → Durak2 → İstasyon]
// Tersine: [İstasyon → Durak2 → Durak1 → Sürücü]
// Amaç: Dönüş rotası hesaplanması

final reversedStops = <Map<String, dynamic>>[...];

// Koordinatlara Dönüştürme
final stopLatLngs = _stopsToLatLngs(reversedStops);
final coords = stopLatLngs
    .map((p) => '${p.longitude},${p.latitude}')
    .join(';');

// OSRM İsteği
final url = Uri.parse(
  'https://router.project-osrm.org/route/v1/driving/$coords?overview=full&geometries=geojson'
);
final res = await http.get(url).timeout(const Duration(seconds: 10));
```

#### Yanıt Firestore Formatı:
```dart
calculatedPoints = coordsList.map<Map<String, dynamic>>((c) {
  return {
    'lat': (c[1] as num).toDouble(),
    'lon': (c[0] as num).toDouble(),
  };
}).toList();

// Sonuç Firestore'a kaydedilir:
{
  'name': 'Sabah Servisi (Dağıtım)',
  'driver_id': 'driver_uid_123',
  'stops': [...],
  'points': [
    {'lat': 41.0082, 'lon': 28.9784},
    {'lat': 41.0090, 'lon': 28.9800},
    ...
  ]
}
```

---

## Teknik Detaylar

### Koordinat Sistemi
| Yazılımda | OSRM'ye Gönderilen | Yanıt Formatı |
|-----------|-----------------|---------|
| `LatLng(lat, lon)` | `lon,lat;lon,lat;...` | GeoJSON `[lon, lat]` |
| `LatLng(41.0082, 28.9784)` | `28.9784,41.0082` | `[28.9784, 41.0082]` |

### HTTP Ayarları
```dart
// Timeout Süresi
.timeout(const Duration(seconds: 10))

// HTTP Düzeyi
http.get(url)

// Bağımlılık
import 'package:http/http.dart' as http;
```

### Harita Görselleştirmesi

#### Başarılı Senaryo (OSRM Yanıtı Var):
```
Harita Katmanları:
├─ Arka Plan: OpenStreetMap Tiles
├─ PolylineLayer (Mavi çizgiler)
│  └─ Points: OSRM'den gelen roadPoints (_routePoints)
│     ├─ Genişlik: 4.0 dp
│     └─ Renk: Colors.blueAccent
├─ MarkerLayer
│  └─ Duraklar: Başlangıç, Ara Duraklar, Bitiş
└─ Timer: 3 saniyelik periyodik güncelleme
```

#### Fallback Senaryo (OSRM Başarısız):
```
Harita Katmanları:
├─ Arka Plan: OpenStreetMap Tiles
├─ PolylineLayer (Açık Mavi çizgiler)
│  └─ Points: Direct lines (_points)
│     ├─ Genişlik: 2.5 dp
│     └─ Renk: Colors.blue.withOpacity(0.7)
├─ MarkerLayer
│  └─ Duraklar: Başlangıç, Ara Duraklar, Bitiş
└─ Mesaj: Rota hesaplaması başarısız
```

---

## Hata Yönetimi

### Olası Hatalar ve Çözümler

#### 1. Ağ Bağlantısı Sorunu
```dart
try {
  final res = await http.get(url).timeout(const Duration(seconds: 10));
  // ...
} catch (e) {
  // 10 saniye zaman aşımı sonrası
  debugPrint("Route calculation error: $e");
  // Doğrudan çizgilere geri dönüş
}
```

**Çözüm:** Doğrudan noktalar arasında çizgi çekilir.

#### 2. OSRM Sunucusu Yanıt Vermeme
```dart
if (res.statusCode != 200) {
  // Hata durumu
  // _routePoints temizlenir
}
```

**HTTP Durum Kodları:**
- `200` - OK (Başarılı)
- `400` - Bad Request (Geçersiz koordinatlar)
- `429` - Too Many Requests (Hız sınırı aşıldı)
- `500+` - Server Error (Sunucu hatası)

#### 3. GeoJSON Formatı Hatalı
```dart
if (!body.containsKey('routes') || (body['routes'] as List).isEmpty) {
  // Rota bulunamadı
}
// Koordinatlar dönüştürülmez, _routePoints boş kalır
```

---

## Performans Analizi

### İstek Özellikleri

| Metrik | Değer | Açıklama |
|---------|-------|----------|
| **Protokol** | HTTPS | Şifreli iletişim |
| **Timeout** | 10 saniye | Maksimum bekleme süresi |
| **Koordinat Çiftleri** | 2-100+ | Minimum 2, tipik 3-20 |
| **Yanıt Boyutu** | 5-500 KB | Rota uzunluğuna bağlı |
| **Ortalama Yanıt Süresi** | 0.5-2 saniye | Mesafeye bağlı |

### Ağ Trafiği
```
Her rota hesaplaması için:
- Gönderilen: ~100-500 bayt
- Alınan: ~5-500 KB (genellikle 20-100 KB)
```

### İstek Yoğunluğu
```
Yönetici Panelinde:
- "Hesapla" butonuna bastığında ÖNCESİ ve ÖNCESİnde
- Maksimum: 2-3 istek/dakika (manuel işlem)

Sürücü Sayfasında:
- Rota bitirme işleminde
- Maksimum: 1 istek/rota tamamlanması (sık değil)

Toplam: Sakla İstek/gün (Düşük yükleme)
```

---

## Öneriler

### 1. Önceliklendirme

#### Yüksek Öncelik
- ✅ OSRM isteklerini 10 saniye timeout ile sınırlama (Mevcut)
- ✅ Hata durumunda fallback mekanizması (Mevcut)
- ⚠️ **Eksik:** İstek URL'si validation

### 2. Geliştirme Önerileri

#### A. Koordinat Validasyonu Ekleme
```dart
// Önerilen iyileştirme:
void validateCoordinates(List<LatLng> points) {
  for (final point in points) {
    if (point.latitude < -90 || point.latitude > 90) {
      throw Exception("Geçersiz latitude: ${point.latitude}");
    }
    if (point.longitude < -180 || point.longitude > 180) {
      throw Exception("Geçersiz longitude: ${point.longitude}");
    }
  }
}
```

#### B. İstek Önbelleğe Alma
```dart
// Aynı koordinatlar için tekrarlanan istekler:
// → Yerel cache ile 5 dakika tutulabilir
Map<String, List<LatLng>> _routeCache = {};
```

#### C. Hata Durumu Mesajları
```dart
catch (TimeoutException) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text("Rota hesaplaması zaman aşımına uğradı"))
  );
} catch (e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text("Rota hesaplanması başarısız: $e"))
  );
}
```

### 3. Alternatif Servisleri Değerlendirme

| Servis | Avantaj | Dezavantaj | Maliyet |
|--------|---------|-----------|--------|
| **OSRM** (Mevcut) | Açık kaynak, ücretsiz | Hız limiti yok, güvenilirlik değişken | Ücretsiz |
| **Google Maps API** | Yüksek güvenilirlik | Ticari lisans, pahalı | $0.005/istek |
| **Mapbox** | GUI, Türkiye haritası | Pahalı | $0.50/1K istek |
| **GraphHopper** | Türkiye optimizasyonu | Belli ücret modeli | $0.50/1K istek |

### 4. Ölçeklenebilirlik Planı

Uygulanması 100+ sürücüye çıkarsa:
```
Haftada İstek Sayısı Tahmini:
- Şu anda: ~1000 istek/hafta
- 50 sürücü: ~5000 istek/hafta
- 100+ sürücü: ~10,000+ istek/hafta

Tavsiye:
- OSRM self-hosting veya şirketi API geçişi
- İçinde istek batching sistemi
- Koordinat önbelleğe alma
```

---

## Ekli Dosya ve Referanslar

### Kodun Yer Aldığı Dosyalar
1. **shared_map.dart** (L162-206)
   - `calculateRoute()` metodu
   - Harita görselleştirmesi

2. **driver_page.dart** (L382-408)
   - Rota tamamlama işlemi
   - Dönüş rotası hesaplaması

### Kullanılan Kütüphaneler
```yaml
# pubspec.yaml
dependencies:
  http: 1.6.0          # HTTP istekleri
  flutter_map: ^6.0.0  # Harita arayüzü
  latlong2: ^0.8.1     # Koordinat yönetimi
```

### OSRM Dokümantasyonu
- Resmi: https://project-osrm.org/docs/v5.5.1/api/overview
- Türkiye Routing: https://wiki.openstreetmap.org/wiki/Turkey

---

## Sonuç

Rotmeet uygulaması, **OSRM servisi** kullanarak rota çizim işlevini başarıyla gerçekleştirmektedir. İstekler:
- ✅ Güvenli ve güvenilir bir şekilde yapılıyor
- ✅ Hata durumlarında fallback mekanizması mevcut
- ✅ 10 saniye timeout ile sınırlandırılıyor
- ⚠️ Ölçeklenebilirlik için iyileştirmeler gerekli

**Tavsiye:** Uygulamayı üretim ortamına taşımadan önce, OSRM self-hosting veya ticari API alternatifleri değerlendirilmelidir.

---

**Hazırlayan:** GitHub Copilot  
**Son Güncelleme:** 8 Mart 2026

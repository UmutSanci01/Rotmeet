# ROTMEET: KAYITLI ROTA ÖNCELIKLENDIR - ENTEGRASYON PLANI

**Tarih:** 8 Mart 2026  
**Durum:** 📋 Hazırlık ve Uygulama Aşaması  
**Amaç:** Driver panel'de OSRM yeniden hesaplamasını devre dışı bırakıp, Firestore'dan gelen kayıtlı rotaları tercih etme

## 🛡️ GÜVENLIK DURUMU

✅ **Admin Page:** KORUNDU - Değişiklik yok  
✅ **Admin Routes Tab:** OSRM açık kalacak (true) - Rota oluşturma normal çalışacak  
⚠️ **Driver Page:** DEĞIŞECEK - OSRM kapalı (false) - Kayıtlı rotalar tercih edilecek  
✅ **User Page:** Zaten doğru - OSRM kapalı (false) - Etkilenmez

---

## 1. MEVCUT DURUM ANALİZİ

### 1.1 Driver Page - PROBLEM DURUMU ❌

**Dosya:** `lib/pages/driver_page.dart` (satırlar 607-618)

```dart
SharedMap(
  key: _mapKey,
  initialPoints: initialPoints,
  initialPolylinePoints: routePolylinePoints.isNotEmpty
      ? routePolylinePoints
      : null,
  // ❌ autoCalculateRoute PARAMETRESI YOK
  // Default: true (OSRM hesaplaması AÇIKselfLink_AAAA)
```

**Sonuç:** SharedMap widget'ı `autoCalculateRoute` default değerini (true) kullanarak OSRM API'sine çağrı yapıyor.

### 1.2 User Page - DOĞRU ÖRNEĞİ ✅

**Dosya:** `lib/pages/user_page.dart` (satırlar 869-873)

```dart
SharedMap(
  ...
  initialPolylinePoints: _cachedPolylinePoints.isNotEmpty ? _cachedPolylinePoints : null,
  autoCalculateRoute: false,  // ✅ OSRM hesaplaması KAPALIselfLink_AAAA)
  ...
)
```

**Sonuç:** User page'de sadece Firestore'dan gelen `_cachedPolylinePoints` (kayıtlı rotalar) kullanılıyor.

### 1.3 Admin Page - GÜVENLİ ✅

**Dosya:** `lib/pages/admin/admin_page.dart` + `lib/pages/admin/admin_tab_routes.dart`

```dart
// Admin main page
bool _autoCalculateRoute = true;  // ← Default state, dinamik kontrol
_mapParamsController.setAutoCalculateRoute = (val) {
  if (mounted) setState(() => _autoCalculateRoute = val);
};
SharedMap(..., autoCalculateRoute: _autoCalculateRoute, ...)

// Admin Routes Tab (satır 87)
widget.mapController.setAutoCalculateRoute?.call(true);  
// ← Rota oluşturma sekmesinde OSRM AÇIK kalacak

// Admin Stations Tab (satır 102)
widget.mapController.setAutoCalculateRoute?.call(false);
// ← Durak oluşturmada OSRM KAPALI
```

**Sonuç:** Admin page'de context-based (Routes/Stations) kontrolü var. **DEĞIŞIKLIK YAPILMAYACAK**.

### 1.4 _prepareAnimPath() Mekanizması - ADIM ADIM

**Dosya:** `lib/pages/driver_page.dart` (satırlar 176-210)

```dart
Future<void> _prepareAnimPath() async {
  final mapState = _mapKey.currentState;
  if (mapState == null) {
    _animPath = _stopsToLatLngs(_selectedStops);  // Fallback 1
    return;
  }
  
  // ⚠️ OSRM yeniden hesaplaması tetikleniyor
  if (mapState.routePoints.isEmpty) {
    try {
      await mapState.calculateRoute();  // ← OSRM API çağrısı
    } catch (_) {}
  }
  
  // 🔴 OSRM rotası TERCİH EDİLİYOR
  if (mapState.routePoints.isNotEmpty) {
    _animPath = List<LatLng>.from(mapState.routePoints);  // OSRM sonucu
  } else {
    _animPath = _stopsToLatLngs(_selectedStops);  // Fallback 2
  }
}
```

**Problem:** OSRM tarafından hesaplanan rota, Firestore'dan gelen `_routePoints` yerine tercih edilmektedir.

---

## 2. YÜKSELTİM PLANI (PHASED APPROACH)

### FAZE 1: DRIVER PAGE - TEMEL DÜZELTME (1-2 saat)

#### 1.1 SharedMap Widget'ına Parameter Ekle
**Dosya:** `lib/pages/driver_page.dart:607-618`

**Değişiklik:**
```dart
SharedMap(
  key: _mapKey,
  initialPoints: initialPoints,
  initialPolylinePoints: routePolylinePoints.isNotEmpty 
      ? routePolylinePoints 
      : null,
  autoCalculateRoute: false,  // ← EKLE: OSRM hesaplamasını kapat
  initialCenter: _isAnimating ? null : computedCenter,
  livePosition: currentPos,
)
```

**Etki:**
- SharedMap widget'ı OSRM hesaplaması yapmayacak
- `didUpdateWidget()` içinde rota hesaplaması tetiklenmeyecek
- Sadece `initialPolylinePoints` kullanılacak

#### 1.2 _prepareAnimPath() Simplifikasyonu
**Dosya:** `lib/pages/driver_page.dart:176-210`

**Mevcut (PROBLEM):**
```dart
Future<void> _prepareAnimPath() async {
  final mapState = _mapKey.currentState;
  if (mapState == null) {
    _animPath = _stopsToLatLngs(_selectedStops);
    return;
  }
  // OSRM yeniden hesaplaması
  if (mapState.routePoints.isEmpty) {
    try {
      await mapState.calculateRoute();  // ← KALDIRILI OLACAK
    } catch (_) {}
  }
  if (mapState.routePoints.isNotEmpty) {
    _animPath = List<LatLng>.from(mapState.routePoints);
  } else {
    _animPath = _stopsToLatLngs(_selectedStops);
  }
}
```

**Yeni (DÜZELTME):**
```dart
Future<void> _prepareAnimPath() async {
  // ✅ Kayıtlı rotayı tercih et
  if (_routePoints.isNotEmpty) {
    final polylinePoints = _routePoints
        .whereType<Map<String, dynamic>>()
        .map((point) {
          try {
            final pos = point['position'];
            if (pos != null && pos is GeoPoint) {
              return LatLng(pos.latitude, pos.longitude);
            }
            final lat = point['lat'];
            final lon = point['lon'];
            if (lat != null && lon != null) {
              return LatLng((lat as num).toDouble(), (lon as num).toDouble());
            }
          } catch (_) {}
          return null;
        })
        .whereType<LatLng>()
        .toList();
    
    if (polylinePoints.isNotEmpty) {
      _animPath = polylinePoints;
      debugPrint('[DriverPage] ✅ Kayıtlı rota kullanıldı: ${polylinePoints.length} nokta');
      return;
    }
  }
  
  // Fallback: Stops arası düz çizgiler
  _animPath = _stopsToLatLngs(_selectedStops);
  debugPrint('[DriverPage] ⚠️ Fallback: Stops arası düz çizgiler (${_selectedStops.length} stop)');
}
```

**Etki:**
- OSRM çağrısı tamamen kaldırılıyor
- İkinci kez hesaplama yapılmıyor
- Kayıtlı rota direkt kullanılıyor
- Performans iyileşmesi (OSRM latensisi ortadan kaldırılıyor)

#### 1.3 Rota Seçimi Sırasında Caching
**Dosya:** `lib/pages/driver_page.dart:93-130`

**Mevcut _selectRoute():**
```dart
void _selectRoute(String routeId, List<dynamic>? stops, List<dynamic>? points) {
  // ...
  setState(() {
    _selectedRouteId = routeId;
    _selectedStops = stops ?? [];
    _routePoints = points ?? [];  // ← Firestore points
    _cachedPolylinePoints = [];   // ← Cache temizle
    _cachedInitialPoints = [];
  });
}
```

**Açıklama:** Zaten doğru. Cache temiziği yapıldığı için build sırasında _routePoints cache'lenecek.

---

### FAZE 2: ROTA SEÇIMI VALIDASYONU (1 saat)

#### 2.1 Points Boşluk Kontrolü ve Debug Logging
**Dosya:** `lib/pages/driver_page.dart:93-130`

**Ekle:**
```dart
void _selectRoute(
  String routeId,
  List<dynamic>? stops,
  List<dynamic>? points,
) {
  debugPrint('[DriverPage] Rota seçimi:');
  debugPrint('  📍 Route ID: $routeId');
  debugPrint('  🛑 Stops: ${stops?.length ?? 0} adet');
  debugPrint('  🛣️ Points (kayıtlı rota): ${points?.length ?? 0} adet');
  
  // ⚠️ Uyarı: Points/stops boş ise
  if (stops == null || stops.isEmpty) {
    debugPrint('[DriverPage] ❌ UYARI: Rota parametrelerinde stops bulunamadı!');
  }
  if (points == null || points.isEmpty) {
    debugPrint('[DriverPage] ⚠️ UYARI: Rota parametrelerinde points bulunamadı (Fallback: düz çizgiler)');
  }
  
  // ... rest of method
}
```

#### 2.2 _startRouteAnimation() Validation
**Dosya:** `lib/pages/driver_page.dart:213-250`

**Ekle:**
```dart
void _startRouteAnimation() async {
  if (_isAnimating || _selectedStops.length < 2 || _selectedRouteId == null) {
    debugPrint('[DriverPage] ❌ Animasyon başlatılmadı:');
    debugPrint('   _isAnimating: $_isAnimating');
    debugPrint('   stops count: ${_selectedStops.length}');
    debugPrint('   selectedRouteId: $_selectedRouteId');
    return;
  }
  
  await _prepareAnimPath();
  
  // Debug: animasyon path'i
  debugPrint('[DriverPage] 🎬 Animasyon başladı:');
  debugPrint('   Path length: ${_animPath.length} nokta');
  debugPrint('   İlk nokta: ${_animPath.isNotEmpty ? _animPath.first : "N/A"}');
  debugPrint('   Son nokta: ${_animPath.isNotEmpty ? _animPath.last : "N/A"}');
  
  // ... rest of method
}
```

---

### FAZE 3: DAĞITIM ROTASI DÜZELTME (1-2 saat)

#### 3.1 _completeRoute() - OSRM Çağrısını Devre Dışı Bırak
**Dosya:** `lib/pages/driver_page.dart:363-455`

**Mevcut (PROBLEM):**
```dart
Future<void> _completeRoute() async {
  // ...
  if (isCollection) {
    // 3a. OSRM /trip endpoint çağrısı
    if (reversedStops.length >= 2) {
      try {
        final url = Uri.parse(
          'https://router.project-osrm.org/trip/v1/driving/$coords...',
        );
        final res = await http.get(url).timeout(const Duration(seconds: 10));
        // OSRM hesaplaması...
      } catch (e) {
        debugPrint('❌ OSRM /trip calculation error: $e');
      }
    }
    
    final newRouteData = {
      // OSRM verisiyle kaydediliyor
    };
  }
}
```

**Yeni (DÜZELTME):**
```dart
Future<void> _completeRoute() async {
  if (_selectedRouteId == null) return;
  
  try {
    // 1. Add to routes_finished
    await FirebaseFirestore.instance.collection('routes_finished').add({
      'routeId': _selectedRouteId,
      'driverId': _uid,
      'completedAt': FieldValue.serverTimestamp(),
    });

    // 2. Check original route for is_collection
    final routeDoc = await FirebaseFirestore.instance
        .collection('routes')
        .doc(_selectedRouteId)
        .get();
    
    if (routeDoc.exists) {
      final data = routeDoc.data();
      final isCollection = data?['is_collection'] == true;
      
      if (isCollection) {
        // ✅ YENİ: Dağıtım rotası için sadece stops'ları ters çevir
        final stops = List.from(data?['stops'] ?? []);
        final reversedStops = stops.reversed.toList();
        
        // ⚠️ Eski: OSRM points hesaplaması KALDIRILI
        // Yeni: Firestore'da zaten varsa noktaları al, yoksa boş bırak
        List<Map<String, dynamic>> calculatedPoints = [];
        final points = data?['points'] as List? ?? [];
        if (points.isNotEmpty) {
          // Eğer orijinal rotada points varsa, aynı sırada 
          // (tersine çevrilmemiş) kaydet
          calculatedPoints = (points as List)
              .whereType<Map<String, dynamic>>()
              .toList();
          debugPrint('[DriverPage] ✅ Orijinal points kullanıldı: ${calculatedPoints.length}');
        } else {
          debugPrint('[DriverPage] ⚠️ Orijinal points bulunamadı. Admin tarafından manuel optimize gerekli.');
        }
        
        final newRouteData = {
          'name': '${data?['name']} (Dağıtım)',
          'driver_id': _uid,
          'stops': reversedStops,  // Stops sadece ters çevrilir
          'points': calculatedPoints,  // Firestore'dan alınan points
          'is_collection': false,
          'createdAt': FieldValue.serverTimestamp(),
          'routeIds': data?['routeIds'],
        };
        
        await FirebaseFirestore.instance.collection('routes').add(newRouteData);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Dağıtım rotası oluşturuldu. (Admin tarafından optimize tavsiye edilir)'),
            ),
          );
        }
      }
    }
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rota tamamlandı.')),
      );
    }

  } catch (e) {
    debugPrint('Route completion error: $e');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Hata: $e')),
      );
    }
  }
}
```

**Etki:**
- OSRM /trip endpoint çağrısı kaldırılıyor
- Dağıtım rotası, orijinal rotadaki hesaplanmış points'leri yeniden kullanıyor
- Admin tarafından optimize edilmiş rotalar korunuyor
- Sistem bağımsızlığı artıyor (OSRM bağımlılığı azalıyor)

---

### FAZE 4: ETA HESAPLAMALARI KONTROLÜ (1-2 saat)

#### 4.1 Multi-Stop ETA Calculator - Kontrol
**Dosya:** `lib/utils/multi_stop_eta_calculator.dart`

**Kontrol Noktaları:**
- Route points bir kez yüklenip cache'leniyor mu?
- Firestore'dan alınan points kullanılıyor mu?
- OSRM hesaplaması yapılıyor mu? (olmamalı)

**Beklenen duruma:** MultiStopETACalculator, route completion sırasında önceden hesaplanan points üzerinden ETA hesaplamalı.

#### 4.2 RTA Calculator - Kontrol
**Dosya:** `lib/utils/rta_calculator.dart`

**Kontrol Noktaları:**
- `calculateAverageSpeed()` metodu hala aktif mi?
- `calculateRemainingDistance()` kayıtlı route points'ten hesaplıyor mu?
- Position history buffer (12-entry) çalışıyor mu?

**Değişiklik gerekmez** - RTA calculator zaten Firestore points üzerinden çalışmaktadır.

---

## 3. TESTPLANIselfLink)

### 3.1 Unit Testler
```bash
# Test: Kayıtlı rotanın doğru şekilde dataselfLink
flutter test test/driver_page_test.dart -k "selectRoute_loads_registered_route"
```

### 3.2 İntegrasyon Testleri
```bash
# Test: Animasyon kayıtlı rota üzerinden çalışıyor mu?
flutter test test/animation_test.dart -k "animation_uses_registered_route"

# Test: OSRM çağrısı yapılmıyor mu?
flutter test test/osrm_disabled_test.dart -k "no_osrm_calls_in_driver_page"
```

### 3.3 Manual Testler
1. **Senaryo 1: Rota Seçimi**
   - Driver page açılsın
   - Rota listesinden bir rota seçilsin
   - Harita üzerinde kayıtlı noktalları görmeli

2. **Senaryo 2: Animasyon Başlatma**
   - "Rota Başlat" butonu tıklantsın
   - Araç animasyonu başlasın
   - Şoför konumu harita üzerinde hareket etmeli

3. **Senaryo 3: Network Çağrıları**
   - Chrome DevTools açılsın (Web için)
   - Network sekmesinde router.project-osrm.org çağrısı YAPILMAMALI
   - Sadece Firestore ve Firebase çağrıları olmalı

4. **Senaryo 4: Dağıtım Rotası**
   - Rota tamamlansın
   - Dağıtım rotası oluşturulsun
   - Firestore'da points alanı dolu olmalı

---

## 4. DOSYA DEĞİŞİKLİKLERİ SOĞLAMA

| Dosya | Adım | Değişiklik Sayısı | Admin Etkilenme |
|-------|------|------------------|------------------|
| `lib/pages/driver_page.dart` | 1.1 | +1 satır (autoCalculateRoute) | ❌ HAYIR |
| `lib/pages/driver_page.dart` | 1.2 | ~30 satır (simplifikasyon) | ❌ HAYIR |
| `lib/pages/driver_page.dart` | 2.1 | ~15 satır (debug logging) | ❌ HAYIR |
| `lib/pages/driver_page.dart` | 2.2 | ~10 satır (debug logging) | ❌ HAYIR |
| `lib/pages/driver_page.dart` | 3.1 | ~50 satır (dağıtım düzeltme) | ❌ HAYIR |
| `lib/pages/admin/admin_*.dart` | - | Değişiklik YOK | ✅ KORUNDU |
| **TOPLAM** | | ~106 satır (driver_page) | ✅ GÜVENLİ |

> **Önemli:** Admin page'de context-based `autoCalculateRoute` state management zaten var. Routes Tab'ında OSRM açık (true), diğer sekmelerinde kapalı. Değişiklik getirmez.

---

## 5. RISK ANALİZİ VE MITIGASYON PLANI

| Risk | Olasılık | Etki | Mitigasyon |
|------|----------|------|----------|
| Points boş gelirse animasyon başlamaz | Orta | Yüksek | Fallback: stops arası düz çizgi |
| ETA hesaplamaları yanlış olur | Düşük | Orta | Rota parametrelerini doğrula |
| Eski dağıtım rotaları bozulur | Düşük | Orta | Yeni rotalar oluştur, eskiler korunur |
| OSRM bağımlılığı eksik kalabilir | Düşük | Düşük | Code search ile kontrol et |
| Admin page rota oluştur sırasında sorun | VERİ YOK → 0% | - | **N/A:** Admin'de OSRM açık kalacak (true) |
| User page etkilenme | VERİ YOK → 0% | - | **N/A:** User page zaten OSRM kapalı (false) |
---

## 9. ADMIN PAGE DOĞRULAMA CONTROL LİSTESİ

⚠️ **Aşağıdaki kontroller, değişiklik uygulandıktan SONRA manuel olarak yapılmalıdır:**

- [ ] **Admin Page Açılışı:** Admin paneli açılırken hata yok
- [ ] **Routes Tab Tıklanması:** Routes tab'ına geçildiğinde `setAutoCalculateRoute(true)` çalışıyor
- [ ] **Yeni Rota Oluşturma:** Admin'de yeni rota points seçilirken OSRM hesaplama yapılıyor
  - Chrome DevTools → Network sekmesi → router.project-osrm.org çağrısı görülüyor ✅
- [ ] **Stations Tab Tıklanması:** Stations tab'ına geçildiğinde `setAutoCalculateRoute(false)` çalışıyor
- [ ] **Durak Oluşturma:** Admin'de durak eklenirken OSRM hesaplama YAPILMIYOR
  - Chrome DevTools → Network sekmesi → router.project-osrm.org çağrısı YOK ✅
- [ ] **Routes Tab'a Geri Dönüş:** Routes Tab'ına dönüldüğünde OSRM yeniden AÇILIYOR
- [ ] **İstasyonlar ve Duralar Sürdürülebilir:** Önceki kayıtlı istasyonlar/duraklar hala listede görülüyor

---

## 10. PRE-DEPLOYMENT CHECKLIST

✅ **Deployment Öncesi Kontrol:**

**Developer Kontrolleri:**
- [ ] Tüm FAZE'ler (1-4) tamamlandı
- [ ] Code build editor'de hatasız
- [ ] flutter analyze geçmiş
- [ ] dart format uygulandı

**Testing Kontrolleri:**
- [ ] Unit testler yeşil
- [ ] Manual testler senaryoları (3.3) tamamlandı
- [ ] Network tab'da OSRM çağrısı yok (driver_page)
- [ ] Network tab'da OSRM çağrısı var (admin routes)

**Admin Doğrulama:** 
- [ ] Admin page rota oluşturması çalışıyor ✅ (KRİTİK)
- [ ] Admin Firestore'a points kaydediyor ✅ (KRİTİK)
- [ ] Driver page animasyonu kayıtlı points üzerinden çalışıyor ✅ (KRİTİK)

**Git Commit Protokolü:**
```bash
# Her FAZE sonrası:
git add lib/pages/driver_page.dart
git commit -m "Faze X: Açıklamalar..."
git push origin feature/kayitli-rota-oncelik

# Tüm FAZEler bittiğinde:
git log --oneline | head -5  # Son 5 commit'i kontrol et
```


---

## 6. UZUN DÖNEM İYİLEŞTİRMELER

### 6.1 Admin Panel Enhancements
- Rota optimizasyon aracı (kendi OSRM/Vroom sunucusu)
- Route points önceden hesaplaması
- Dağıtım rotası otomatik optimizasyonu

### 6.2 Performance Optimizations
- Route points caching (Redis/local)
- ETA hesaplamalarında stream temizliği
- WebSocket bağlantısında live dolaşımı

### 6.3 Monitoring
- OSRM API çağrı sayısı metriği (sıfıra indirilmiş mi?)
- Route completion success rate
- ETA accuracy monitoring

---

## 7. ROLLOUT SCHEDULE

| Faze | Tahmini Süre | Başlangıç | Bitiş |
|------|--------------|-----------|--------|
| Faze 1 (SharedMap + _prepareAnimPath) | 2 saat | Gün 1 | Gün 1 |
| Faze 2 (Validation + Logging) | 1 saat | Gün 1 | Gün 1 |
| Testing (Unit + Manual) | 2 saat | Gün 2 | Gün 2 |
| Faze 3 (Route Completion) | 1 saat | Gün 2 | Gün 2 |
| Faze 4 (ETA Verificatin) | 1 saat | Gün 3 | Gün 3 |
| **TOPLAM** | **7 saat** | | |

---

## 8. BAŞARILI TAMAMLANMA KRİTERİSİ

✅ **Yapılmalı:**
- [ ] SharedMap'ta `autoCalculateRoute: false` parametresi eklenmiş (driver_page)
- [ ] _prepareAnimPath() sadece Firestore points kullanıyor
- [ ] OSRM API çağrıları driver page'de yapılmıyor
- [ ] Dağıtım rotası admin optimize edilmeden oluşturuluyor
- [ ] ETA hesaplamaları kayıtlı rota üzerinden yapılıyor
- [ ] Network tab'da router.project-osrm.org çağrısı yok
- [ ] Manual testler geçmiş
- [ ] Debug loglar temiz bir şekilde akıyor
- [ ] **🛡️ Admin page rota oluşturma normal çalışıyor** (OSRM aktif)
- [ ] **🛡️ Admin tab switch'leri (Routes/Stations) doğru çalışıyor**
- [ ] **🛡️ User page kayıtlı rotaları kullanıyor** (etkilenme yok)

---

## 9. SONUÇ

Bu entegrasyon planı, **Rotmeet sürücü panelini kayıtlı rotaların tercihlikamaları ile optimize etmektedir**. Sistem, OSRM yeniden hesaplamasını tamamen devre dışı bırakmak suretiyle:

🎯 **Performans:** OSRM latensisi eliminasi  
🎯 **Güvenilirlik:** Kontrollü rotalar şoför panelinde  
🎯 **Esneklik:** Admin tarafından optimize edilmiş rotalar korunuyor  
🎯 **Bakım:** Ekstern bağımlılık azalıyor (OSRM başarısızlığı etkilemez)

Lütfen her faze tamamlandıktan sonra git commit'i yapınız ve PR açınız.

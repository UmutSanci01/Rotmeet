import 'package:latlong2/latlong.dart';
import 'dart:math' as math;

/// Gerçek zamanlı ETA hesaplaması için ileri düzey helper sınıfı
/// Tüm kenar durumları ve hata senaryolarını ele alır
class RTACalculator {
  /// Dünya yarıçapı (km cinsinden)
  static const double earthRadiusKm = 6371.0;

  /// Minimum hız eşiği (m/s cinsinden) - bu altında statik sayılır
  static const double minSpeedThreshold = 0.5; // ~1.8 km/h

  /// Son konumları ve zamanları tutma (hız hesaplama için)
  final List<Map<String, dynamic>> _positionHistory = [];

  /// Tutulacak maksimum geçmiş sayısı (30-60 saniye ~ 6-12 konumu 5s aralıkla)
  static const int maxHistoryCount = 12;

  /// Haversine formülü kullanarak iki koordinat arasındaki mesafeyi km cinsinden hesaplar
  static double haversineDistance(LatLng from, LatLng to) {
    final lat1Rad = from.latitude * math.pi / 180.0;
    final lat2Rad = to.latitude * math.pi / 180.0;
    final deltaLatRad = (to.latitude - from.latitude) * math.pi / 180.0;
    final deltaLonRad = (to.longitude - from.longitude) * math.pi / 180.0;

    final a =
        math.sin(deltaLatRad / 2) * math.sin(deltaLatRad / 2) +
        math.cos(lat1Rad) *
            math.cos(lat2Rad) *
            math.sin(deltaLonRad / 2) *
            math.sin(deltaLonRad / 2);

    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  /// Route polyline üzerinde sürücünün en yakın noktasını bulur
  /// Döndürür: {point, index, distance}
  Map<String, dynamic> getNearestPointOnRoute(
    LatLng currentLocation,
    List<LatLng> routePoints,
  ) {
    // Validasyon: En az 1 route point gerekli
    if (routePoints.isEmpty) {
      print('[RTACalculator] ❌ HATA: Route points listesi boş');
      return {'point': currentLocation, 'index': 0, 'distance': 0.0};
    }

    if (routePoints.length == 1) {
      print('[RTACalculator] ⚠️ UYARI: Route sadece 1 point içeriyor');
      return {'point': routePoints[0], 'index': 0, 'distance': 0.0};
    }

    double minDistance = double.infinity;
    int nearestIndex = 0;
    LatLng nearestPoint = routePoints[0];

    // Tüm route noktalardan en yakın olanı bul
    for (int i = 0; i < routePoints.length; i++) {
      final distance = haversineDistance(currentLocation, routePoints[i]);
      if (distance < minDistance) {
        minDistance = distance;
        nearestIndex = i;
        nearestPoint = routePoints[i];
      }
    }

    print(
      '[RTACalculator] 📍 En yakın route noktası: Index=$nearestIndex, Mesafe=${minDistance.toStringAsFixed(3)}km',
    );

    return {
      'point': nearestPoint,
      'index': nearestIndex,
      'distance': minDistance,
    };
  }

  /// En yakın route noktasından yolcu durağına kadar route boyunca kalan mesafeyi hesaplar
  /// Döndürür: Kalan toplam mesafe (km)
  double calculateRemainingDistance(
    int startIndex,
    List<LatLng> routePoints,
    LatLng passengerStop,
  ) {
    // Validasyon
    if (routePoints.isEmpty) {
      print(
        '[RTACalculator] ❌ HATA: Route points boş, kalan mesafe hesaplanamıyor',
      );
      return 0.0;
    }

    if (startIndex < 0 || startIndex >= routePoints.length) {
      print(
        '[RTACalculator] ❌ HATA: Invalid startIndex=$startIndex, routeLength=${routePoints.length}',
      );
      return 0.0;
    }

    double remainingDistance = 0.0;

    // startIndex'ten son noktaya kadar ardışık noktaları topla
    for (int i = startIndex; i < routePoints.length - 1; i++) {
      final segmentDistance = haversineDistance(
        routePoints[i],
        routePoints[i + 1],
      );
      remainingDistance += segmentDistance;
      print(
        '[RTACalculator] 📏 Route segment: ${i}->${i + 1} = ${segmentDistance.toStringAsFixed(3)}km',
      );
    }

    // Son route noktasından yolcu durağına mesafe ekle
    if (routePoints.isNotEmpty) {
      final lastSegmentDistance = haversineDistance(
        routePoints.last,
        passengerStop,
      );
      remainingDistance += lastSegmentDistance;
      print(
        '[RTACalculator] 📏 Son segment (route end -> durağa): ${lastSegmentDistance.toStringAsFixed(3)}km',
      );
    }

    print(
      '[RTACalculator] 📊 TOPLAM KALAN MESAFE: ${remainingDistance.toStringAsFixed(3)}km',
    );
    return remainingDistance;
  }

  /// Sürücünün mevcut hızını hesaplar (GPS hızı veya konum farkından)
  /// Döndürür: Hız (km/h) veya 0 eğer yeterli veri yok
  double calculateAverageSpeed(
    LatLng currentLocation,
    DateTime currentTimestamp,
    double? gpsSpeed,
  ) {
    // 1. GPS hızı varsa ve mantıklıysa kullan
    if (gpsSpeed != null && gpsSpeed > minSpeedThreshold) {
      final speedKmh = gpsSpeed * 3.6; // m/s → km/h
      print(
        '[RTACalculator] 🚗 GPS hızı kullanıldı: ${speedKmh.toStringAsFixed(2)} km/h',
      );
      return speedKmh;
    }

    print(
      '[RTACalculator] ⚠️ GPS hızı geçersiz (${gpsSpeed ?? 0}), konum geçmişinden hesaplayacağım...',
    );

    // 2. Konum geçmişine ekle
    _positionHistory.add({
      'location': currentLocation,
      'timestamp': currentTimestamp,
    });

    // Geçmişi sınırla
    while (_positionHistory.length > maxHistoryCount) {
      _positionHistory.removeAt(0);
    }

    // 3. En az 2 veri noktası gerekli
    if (_positionHistory.length < 2) {
      print(
        '[RTACalculator] ⏳ Henüz yeterli konum verisi yok (${_positionHistory.length}/${maxHistoryCount})',
      );
      return 60.0; // Varsayılan hız
    }

    // 4. En eski ve en yeni arasında hız hesapla
    final oldestEntry = _positionHistory.first;
    final newestEntry = _positionHistory.last;

    final distanceKm = haversineDistance(
      oldestEntry['location'] as LatLng,
      newestEntry['location'] as LatLng,
    );

    final timeDiffSeconds = newestEntry['timestamp']
        .difference(oldestEntry['timestamp'] as DateTime)
        .inSeconds;

    print(
      '[RTACalculator] 📊 Konum geçmişi: ${_positionHistory.length} kayıt, zaman farkı: ${timeDiffSeconds}s, mesafe: ${distanceKm.toStringAsFixed(3)}km',
    );

    if (timeDiffSeconds <= 0) {
      print(
        '[RTACalculator] ⚠️ Zaman farkı sıfır, varsayılan hız kullanılıyor',
      );
      return 60.0;
    }

    // Ortalama hız = mesafe (km) / zaman (saat)
    final averageSpeedKmh = (distanceKm / timeDiffSeconds) * 3600;

    // Mantıksız hızları filtrele (0-150 km/h arası makul)
    if (averageSpeedKmh < 0 || averageSpeedKmh > 150) {
      print(
        '[RTACalculator] ❌ Hesaplanan hız mantıksız: ${averageSpeedKmh.toStringAsFixed(2)} km/h',
      );
      return 60.0;
    }

    print(
      '[RTACalculator] 🚗 Hesaplanan ortalama hız: ${averageSpeedKmh.toStringAsFixed(2)} km/h',
    );
    return averageSpeedKmh;
  }

  /// ETA (Estimated Time of Arrival) hesaplar
  /// Döndürür: {minutes: int, seconds: int, totalSeconds: int, formatted: String}
  Map<String, dynamic> calculateETA(
    double remainingDistanceKm,
    double averageSpeedKmh,
  ) {
    // Validasyon
    if (remainingDistanceKm < 0 || averageSpeedKmh <= 0) {
      print(
        '[RTACalculator] ❌ ETA hesaplanamıyor: distance=${remainingDistanceKm.toStringAsFixed(2)}km, speed=${averageSpeedKmh.toStringAsFixed(2)}km/h',
      );
      return {
        'minutes': 0,
        'seconds': 0,
        'totalSeconds': 0,
        'formatted': '0d 0s',
      };
    }

    // Kalan süre (saat) = mesafe / hız
    final remainingTimeHours = remainingDistanceKm / averageSpeedKmh;

    // Saati saniyeye çevir
    final totalSeconds = (remainingTimeHours * 3600).toInt();

    // Dakika ve saniyeye ayır
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;

    final formatted = '${minutes}d ${seconds}s';

    print(
      '[RTACalculator] ⏱️  ETA HESAPLANDI: $formatted (${totalSeconds}s toplam)',
    );

    return {
      'minutes': minutes,
      'seconds': seconds,
      'totalSeconds': totalSeconds,
      'formatted': formatted,
    };
  }

  /// Tüm ETA hesaplama işlemini bir fonksiyonda yapan entegre method
  /// Tüm validasyonları ve fallback'leri içerir
  Map<String, dynamic> calculateFullETA(
    LatLng currentLocation,
    DateTime currentTimestamp,
    List<LatLng> routePoints,
    LatLng passengerStop, {
    double? gpsSpeed,
  }) {
    print('\n[RTACalculator] ════════════════════════════════════════');
    print('[RTACalculator] 🔄 TOPLAM ETA HESAPLAMA BAŞLADI');
    print('[RTACalculator] ════════════════════════════════════════');

    // 1. En yakın route noktasını bul
    final nearestResult = getNearestPointOnRoute(currentLocation, routePoints);
    final nearestIndex = nearestResult['index'] as int;

    // 2. Kalan mesafeyi hesapla
    final remainingDistance = calculateRemainingDistance(
      nearestIndex,
      routePoints,
      passengerStop,
    );

    // 3. Ortalama hızı hesapla
    final averageSpeed = calculateAverageSpeed(
      currentLocation,
      currentTimestamp,
      gpsSpeed,
    );

    // 4. ETA hesapla
    final eta = calculateETA(remainingDistance, averageSpeed);

    print('[RTACalculator] ════════════════════════════════════════');
    print(
      '[RTACalculator] ✅ SONUÇ: ${eta['formatted']} (${averageSpeed.toStringAsFixed(2)}km/h)',
    );
    print('[RTACalculator] ════════════════════════════════════════\n');

    return {
      'eta': eta,
      'remainingDistance': remainingDistance,
      'averageSpeed': averageSpeed,
      'nearestPoint': nearestResult['point'] as LatLng,
      'nearestPointIndex': nearestIndex,
    };
  }

  /// Konum geçmişini temizle
  void clearPositionHistory() {
    print('[RTACalculator] 🧹 Konum geçmişi temizleniyor...');
    _positionHistory.clear();
  }

  /// Mevcut geçmiş bilgisini göster (debug için)
  void printHistoryStatus() {
    print(
      '[RTACalculator] 📋 Geçmiş durumu: ${_positionHistory.length}/$maxHistoryCount kayıt',
    );
    if (_positionHistory.isNotEmpty) {
      final first = _positionHistory.first;
      final last = _positionHistory.last;
      print(
        '[RTACalculator]    İlk: ${(first['location'] as LatLng).latitude.toStringAsFixed(4)}, ${(first['location'] as LatLng).longitude.toStringAsFixed(4)}',
      );
      print(
        '[RTACalculator]    Son: ${(last['location'] as LatLng).latitude.toStringAsFixed(4)}, ${(last['location'] as LatLng).longitude.toStringAsFixed(4)}',
      );
    }
  }
}

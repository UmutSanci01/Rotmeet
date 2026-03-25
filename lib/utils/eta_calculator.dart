import 'package:latlong2/latlong.dart';
import 'dart:math' as math;

/// Gerçek zamanlı ETA hesaplaması için helper sınıfı
class ETACalculator {
  /// Dünya yarıçapı (km cinsinden)
  static const double earthRadiusKm = 6371.0;

  /// Son hız ölçümlerini tutmak için liste (zaman damgası ve konum)
  final List<Map<String, dynamic>> _speedHistory = [];

  /// Ortalama hız hesaplama için tutulacak maksimum geçmiş sayısı (30-60 saniye)
  static const int maxSpeedHistoryCount = 10;

  /// Haversine formülü kullanarak iki koordinat arasındaki mesafeyi km cinsinden hesaplar
  static double haversineDistance(LatLng from, LatLng to) {
    final lat1Rad = from.latitude * math.pi / 180.0;
    final lat2Rad = to.latitude * math.pi / 180.0;
    final deltaLatRad = (to.latitude - from.latitude) * math.pi / 180.0;
    final deltaLonRad = (to.longitude - from.longitude) * math.pi / 180.0;

    // Haversine formülü: a = sin²(Δlat/2) + cos(lat1) * cos(lat2) * sin²(Δlon/2)
    final a =
        math.sin(deltaLatRad / 2) * math.sin(deltaLatRad / 2) +
        math.cos(lat1Rad) *
            math.cos(lat2Rad) *
            math.sin(deltaLonRad / 2) *
            math.sin(deltaLonRad / 2);

    // c = 2 * atan2(√a, √(1−a))
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

    // mesafe = R * c
    return earthRadiusKm * c;
  }

  /// Route polyline üzerinde, sürücünün mevcut konumuna en yakın noktayı bulur
  ///
  /// [driverLocation]: Sürücünün mevcut konumu
  /// [routePoints]: Route noktaları (sıralı LatLng listesi)
  ///
  /// Döndürür: {
  ///   'point': LatLng (en yakın point),
  ///   'index': int (polyline'daki indeks),
  ///   'distance': double (km cinsinde)
  /// }
  Map<String, dynamic> getNearestPointOnRoute(
    LatLng driverLocation,
    List<LatLng> routePoints,
  ) {
    if (routePoints.isEmpty) {
      throw Exception('Route points boş olamaz');
    }

    double minDistance = double.infinity;
    int nearestIndex = 0;
    LatLng nearestPoint = routePoints[0];

    // Tüm route noktalarından en yakın olanını bul
    for (int i = 0; i < routePoints.length; i++) {
      final distance = haversineDistance(driverLocation, routePoints[i]);
      if (distance < minDistance) {
        minDistance = distance;
        nearestIndex = i;
        nearestPoint = routePoints[i];
      }
    }

    return {
      'point': nearestPoint,
      'index': nearestIndex,
      'distance': minDistance,
    };
  }

  /// En yakın route noktasından yolcu durağına kadar, route boyunca kalan mesafeyi hesaplar
  ///
  /// [startIndex]: Başlangıç noktasının route'taki indeksi
  /// [routePoints]: Route noktaları (sıralı LatLng listesi)
  /// [passengerStop]: Yolcu durağının konumu
  ///
  /// Döndürür: Kalan toplam mesafe (km cinsinde)
  double calculateRemainingDistance(
    int startIndex,
    List<LatLng> routePoints,
    LatLng passengerStop,
  ) {
    if (routePoints.isEmpty ||
        startIndex < 0 ||
        startIndex >= routePoints.length) {
      return 0.0;
    }

    double remainingDistance = 0.0;

    // startIndex'ten son noktaya kadar route boyunca mesafe ekle
    for (int i = startIndex; i < routePoints.length - 1; i++) {
      remainingDistance += haversineDistance(
        routePoints[i],
        routePoints[i + 1],
      );
    }

    // Son route noktasından yolcu durağına mesafe ekle
    if (routePoints.isNotEmpty) {
      final lastRoutePoint = routePoints.last;
      remainingDistance += haversineDistance(lastRoutePoint, passengerStop);
    }

    return remainingDistance;
  }

  /// Sürücünün mevcut hızını hesaplar (GPS hızı veya son konumlardan türetilmiş)
  ///
  /// [currentLocation]: Sürücünün mevcut konumu
  /// [currentTimestamp]: Mevcut zaman (DateTime)
  /// [gpsSpeed]: GPS'ten alınan hız (m/s), null ise hesaplanır
  ///
  /// Döndürür: Ortalama hız (km/h cinsinde)
  double calculateAverageSpeed(
    LatLng currentLocation,
    DateTime currentTimestamp,
    double? gpsSpeed,
  ) {
    // Eğer GPS hızı verilmişse, bunu km/h'ye çevir
    if (gpsSpeed != null && gpsSpeed > 0) {
      return gpsSpeed * 3.6; // m/s → km/h dönüşümü (×3.6)
    }

    // GPS hızı yoksa, son konumlardan ortalama hız hesapla
    _speedHistory.add({
      'location': currentLocation,
      'timestamp': currentTimestamp,
    });

    // Geçmiş listesini maksimum boyuta koru (son 10 kayıt)
    while (_speedHistory.length > maxSpeedHistoryCount) {
      _speedHistory.removeAt(0);
    }

    // En az 2 veri noktası gerekli
    if (_speedHistory.length < 2) {
      return 60.0; // Varsayılan hız: 60 km/h
    }

    // En eski ve en yeni konum arasında ortalama hız hesapla
    final oldestEntry = _speedHistory.first;
    final newestEntry = _speedHistory.last;

    final distanceKm = haversineDistance(
      oldestEntry['location'] as LatLng,
      newestEntry['location'] as LatLng,
    );

    final timeDiffSeconds = newestEntry['timestamp']
        .difference(oldestEntry['timestamp'] as DateTime)
        .inSeconds;

    // Zaman farkı 0'dan büyük olmalı
    if (timeDiffSeconds <= 0) {
      return 60.0; // Varsayılan hız
    }

    // Ortalama hız = mesafe (km) / zaman (saat)
    final averageSpeedKmh = (distanceKm / timeDiffSeconds) * 3600;

    // Mantıksız hızları filtrele (0-200 km/h arası)
    if (averageSpeedKmh < 0 || averageSpeedKmh > 200) {
      return 60.0; // Varsayılan hız
    }

    return averageSpeedKmh;
  }

  /// ETA (Estimated Time of Arrival) hesaplar
  ///
  /// [remainingDistanceKm]: Kalan mesafe (km cinsinde)
  /// [averageSpeedKmh]: Ortalama hız (km/h cinsinde)
  ///
  /// Döndürür: {
  ///   'minutes': int (dakika),
  ///   'seconds': int (saniye),
  ///   'totalSeconds': int (toplam saniye),
  ///   'formatted': String (biçimlendirilmiş: "5d 30s" gibi)
  /// }
  Map<String, dynamic> calculateETA(
    double remainingDistanceKm,
    double averageSpeedKmh,
  ) {
    if (remainingDistanceKm < 0 || averageSpeedKmh <= 0) {
      return {
        'minutes': 0,
        'seconds': 0,
        'totalSeconds': 0,
        'formatted': '0d 0s',
      };
    }

    // Kalan süre (saat) = mesafe (km) / hız (km/h)
    double remainingTimeHours = remainingDistanceKm / averageSpeedKmh;

    // --- TRAFİK ÇARPANI (RUSH HOUR LOGIC) ---
    // Sabah: 07:00 - 10:00 -> %30 ekle
    // Akşam: 17:00 - 20:00 -> %30 ekle
    final now = DateTime.now();
    final hour = now.hour;
    double trafficMultiplier = 1.0;

    if ((hour >= 7 && hour < 10) || (hour >= 17 && hour < 20)) {
      trafficMultiplier = 1.3; // %30 artış
    }

    remainingTimeHours *= trafficMultiplier;
    // -----------------------------------------

    // Saati saniyeye çevir
    final totalSeconds = (remainingTimeHours * 3600).toInt();

    // Dakika ve saniye'ye ayır
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;

    // İnsan tarafından okunabilir format
    final formatted = '${minutes}d ${seconds}s';

    return {
      'minutes': minutes,
      'seconds': seconds,
      'totalSeconds': totalSeconds,
      'formatted': formatted,
    };
  }

  /// Tüm ETA hesaplama işlemini tek bir fonksiyonda yapan entegre method
  ///
  /// [driverLocation]: Sürücünün mevcut konumu
  /// [currentTimestamp]: Mevcut zaman
  /// [routePoints]: Route noktaları
  /// [passengerStop]: Yolcu durağı konumu
  /// [gpsSpeed]: GPS hızı (opsiyonel, m/s cinsinden)
  ///
  /// Döndürür: {
  ///   'eta': Map (ETA bilgileri),
  ///   'remainingDistance': double (km),
  ///   'averageSpeed': double (km/h),
  ///   'nearestPoint': LatLng,
  ///   'nearestPointIndex': int
  /// }
  Map<String, dynamic> calculateFullETA(
    LatLng driverLocation,
    DateTime currentTimestamp,
    List<LatLng> routePoints,
    LatLng passengerStop, {
    double? gpsSpeed,
  }) {
    // 1. En yakın route noktasını bul
    final nearestResult = getNearestPointOnRoute(driverLocation, routePoints);
    final nearestIndex = nearestResult['index'] as int;

    // 2. Kalan mesafeyi hesapla
    final remainingDistance = calculateRemainingDistance(
      nearestIndex,
      routePoints,
      passengerStop,
    );

    // 3. Ortalama hızı hesapla
    final averageSpeed = calculateAverageSpeed(
      driverLocation,
      currentTimestamp,
      gpsSpeed,
    );

    // 4. ETA hesapla
    final eta = calculateETA(remainingDistance, averageSpeed);

    return {
      'eta': eta,
      'remainingDistance': remainingDistance,
      'averageSpeed': averageSpeed,
      'nearestPoint': nearestResult['point'] as LatLng,
      'nearestPointIndex': nearestIndex,
    };
  }

  /// Hız geçmişini temizle (gerekirse manuel olarak çağrılabilir)
  void clearSpeedHistory() {
    _speedHistory.clear();
  }
}

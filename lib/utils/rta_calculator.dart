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
      return {'point': currentLocation, 'index': 0, 'distance': 0.0};
    }

    if (routePoints.length == 1) {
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

    return {
      'point': nearestPoint,
      'index': nearestIndex,
      'distance': minDistance,
    };
  }

  /// En yakın route noktasından yolcu durağına kadar route boyunca kalan mesafeyi hesapla
  /// Döndürür: Kalan toplam mesafe (km)
  double calculateRemainingDistance(
    int startIndex,
    int endIndex,
    List<LatLng> routePoints,
    LatLng passengerStop,
  ) {
    // Validasyon
    if (routePoints.isEmpty) {
      return 0.0;
    }

    if (startIndex < 0 || startIndex >= routePoints.length) {
      return 0.0;
    }
    
    // Eğer araç durağı geçmişse (startIndex > endIndex) mesafe 0 kabul et
    if (startIndex > endIndex) {
       print('[RTACalculator] ⚠️ Araç durağı geçmiş (start=$startIndex > end=$endIndex)');
       return 0.0;
    }
    
    // Eğer aynı segmenttelerse, direkt mesafeyi al
    if (startIndex == endIndex) {
       return haversineDistance(routePoints[startIndex], passengerStop);
    }

    double remainingDistance = 0.0;

    // startIndex'ten endIndex'e kadar olan noktaları topla
    for (int i = startIndex; i < endIndex; i++) {
      final segmentDistance = haversineDistance(
        routePoints[i],
        routePoints[i + 1],
      );
      remainingDistance += segmentDistance;
    }

    // Son route noktasından (endIndex'teki nokta) yolcu durağına mesafe ekle
    // (Opsiyonel: durağın tam olarak route üzerinde olup olmamasına bağlı, 
    // ama genellikle durağa yürüme/varış mesafesi olarak eklenir)
    final lastSegmentDistance = haversineDistance(
      routePoints[endIndex],
      passengerStop,
    );
    remainingDistance += lastSegmentDistance;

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
      return speedKmh;
    }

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

    if (timeDiffSeconds <= 0) {
      return 60.0;
    }

    // Ortalama hız = mesafe (km) / zaman (saat)
    final averageSpeedKmh = (distanceKm / timeDiffSeconds) * 3600;

    // Mantıksız hızları filtrele (0-150 km/h arası makul)
    if (averageSpeedKmh < 0 || averageSpeedKmh > 150) {
      return 60.0;
    }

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
    // 1. En yakın route noktasını bul (ARAÇ için)
    final vehicleNearest = getNearestPointOnRoute(currentLocation, routePoints);
    final vehicleIndex = vehicleNearest['index'] as int;

    // 1.1 En yakın route noktasını bul (DURAK için)
    // Böylece sadece aradaki yolu hesaplarız, yolun sonuna gitmeyiz
    final stopNearest = getNearestPointOnRoute(passengerStop, routePoints);
    final stopIndex = stopNearest['index'] as int;

    // 2. Kalan mesafeyi hesapla
    final remainingDistance = calculateRemainingDistance(
      vehicleIndex,
      stopIndex,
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
    // 4. ETA hesapla (artık sadece return ediyoruz, print yok)
    final eta = calculateETA(remainingDistance, averageSpeed);

    return {
      'eta': eta,
      'remainingDistance': remainingDistance,
      'averageSpeed': averageSpeed,
      'nearestPoint': vehicleNearest['point'] as LatLng,
      'nearestPointIndex': vehicleIndex,
    };
  }

  /// Konum geçmişini temizle
  void clearPositionHistory() {
    _positionHistory.clear();
  }
}

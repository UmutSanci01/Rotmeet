// ignore_for_file: unused_field

import 'package:latlong2/latlong.dart';
import 'dart:math' as math;

/// 🚗 Çoklu Yolcu İçin Performanslı ETA Hesaplama Sistemi
/// 
/// Özellikler:
/// - Tek stream ile driver konumu dinleme
/// - Threshold tabanlı filtreleme (5-10m)
/// - Bellekte cache mekanizması
/// - History'den hız hesaplaması
/// - Çoklu stop için optimized zincirleme ETA
/// - Firestore cost optimization
class MultiStopETACalculator {
  /// Harita sabitleri
  static const double earthRadiusKm = 6371.0;
  static const double minSpeedThreshold = 0.5; // m/s
  static const double distanceChangeThreshold = 0.01; // km (10 metre)
  
  /// Hız history'si (son 30-60 sn)
  final List<Map<String, dynamic>> _speedHistory = [];
  static const int maxHistoryEntries = 12; // ~30-60 sn @ 5s intervals
  
  /// Cache mekanizması
  late LatLng _lastDriverPosition;
  late DateTime _lastUpdateTime;
  double _lastCalculatedAverageSpeed = 0.0;
  bool _hasValidCache = false;
  
  /// Debug logging
  static const bool enableDebugLogging = true;
  
  void _log(String message) {
    if (enableDebugLogging) {
      print('[MultiStopETA] $message');
    }
  }

  /// 📍 Haversine formülü ile iki nokta arasındaki mesafeyi hesapla
  /// Returns: Mesafe (km)
  static double calculateHaversineDistance(LatLng from, LatLng to) {
    final lat1Rad = from.latitude * math.pi / 180.0;
    final lat2Rad = to.latitude * math.pi / 180.0;
    final deltaLatRad = (to.latitude - from.latitude) * math.pi / 180.0;
    final deltaLonRad = (to.longitude - from.longitude) * math.pi / 180.0;

    final a = math.sin(deltaLatRad / 2) * math.sin(deltaLatRad / 2) +
        math.cos(lat1Rad) *
            math.cos(lat2Rad) *
            math.sin(deltaLonRad / 2) *
            math.sin(deltaLonRad / 2);

    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  /// 🚗 Route üzerinde sürücünün en yakın noktasının index'ini bul
  /// 
  /// Parameters:
  ///   - driverPosition: Driver'ın mevcut koordinatı
  ///   - routePoints: Sıralı rota noktaları
  /// 
  /// Returns: Driver'ın route üzerindeki index (başlangıçtan en yakın nokta)
  int getDriverIndexOnRoute(LatLng driverPosition, List<LatLng> routePoints) {
    if (routePoints.isEmpty) {
      _log('❌ Route points boş');
      return 0;
    }

    double minDistance = double.infinity;
    int nearestIndex = 0;

    for (int i = 0; i < routePoints.length; i++) {
      final distance = calculateHaversineDistance(driverPosition, routePoints[i]);
      if (distance < minDistance) {
        minDistance = distance;
        nearestIndex = i;
      }
    }

    _log('🔍 Driver route index: $nearestIndex (mesafe: ${minDistance.toStringAsFixed(3)}km)');
    return nearestIndex;
  }

  /// 📋 Sürücünün konumundan sonra kalan stop'ları filtrele
  /// 
  /// Parameters:
  ///   - driverIndex: Driver'ın route index'i
  ///   - allStops: Tüm stop'lar (stopId, userId, lat, lon, order)
  ///   - routePoints: Sıralı rota noktaları
  /// 
  /// Returns: Kalan (geçilmemiş) stop'lar, order'a göre sıralı
  List<Map<String, dynamic>> getActiveStops(
    int driverIndex,
    List<Map<String, dynamic>> allStops,
    List<LatLng> routePoints,
  ) {
    if (allStops.isEmpty) {
      _log('⚠️ Stop listesi boş');
      return [];
    }

    final List<Map<String, dynamic>> activeStops = [];

    for (int i = 0; i < allStops.length; i++) {
      final stop = allStops[i];
      final stopLat = stop['latitude'] as double?;
      final stopLon = stop['longitude'] as double?;
      final stopOrder = stop['order'] as int? ?? i;

      if (stopLat == null || stopLon == null) {
        _log('⚠️ Stop $i koordinatları eksik');
        continue;
      }

      final stopPosition = LatLng(stopLat, stopLon);
      
      // Stop'un route üzerinde kaçıncı index'te olduğunu bul
      int stopIndexOnRoute = 0;
      double minDistToStop = double.infinity;
      
      for (int j = 0; j < routePoints.length; j++) {
        final distToStop = calculateHaversineDistance(stopPosition, routePoints[j]);
        if (distToStop < minDistToStop) {
          minDistToStop = distToStop;
          stopIndexOnRoute = j;
        }
      }

      // Stop'un sürücü konumundan SONRAKI noktalar arasında olması gerekir
      if (stopIndexOnRoute >= driverIndex) {
        activeStops.add({
          ...stop,
          'stopIndexOnRoute': stopIndexOnRoute,
        });
      }
    }

    // Order'a göre sırala
    activeStops.sort((a, b) {
      final orderA = a['order'] as int? ?? 999;
      final orderB = b['order'] as int? ?? 999;
      return orderA.compareTo(orderB);
    });

    _log('✅ Active stops: ${activeStops.length} / ${allStops.length}');
    return activeStops;
  }

  /// 📏 Sürücüden belirli bir stop'a kalan mesafeyi hesapla
  /// 
  /// Parameters:
  ///   - driverIndex: Driver'ın route index'i
  ///   - routePoints: Sıralı rota noktaları
  ///   - stopPosition: Stop'ın koordinatı
  ///   - stopIndexOnRoute: Stop'ın route üzerindeki index'i
  /// 
  /// Returns: Kalan mesafe (km)
  double calculateRemainingDistanceToStop(
    int driverIndex,
    List<LatLng> routePoints,
    LatLng stopPosition,
    int stopIndexOnRoute,
  ) {
    if (routePoints.isEmpty || driverIndex >= routePoints.length) {
      _log('❌ Invalid route state');
      return 0.0;
    }

    double remainingDistance = 0.0;

    // Driver'ın konumundan stop'a kadar rota segmentlerini topla
    for (int i = driverIndex; i < stopIndexOnRoute; i++) {
      if (i < routePoints.length - 1) {
        final segmentDist = calculateHaversineDistance(
          routePoints[i],
          routePoints[i + 1],
        );
        remainingDistance += segmentDist;
      }
    }

    // Son segment: stopIndexOnRoute noktasından stop'a
    if (stopIndexOnRoute < routePoints.length) {
      final lastSegment = calculateHaversineDistance(
        routePoints[stopIndexOnRoute],
        stopPosition,
      );
      remainingDistance += lastSegment;
    }

    return remainingDistance;
  }

  /// 🚄 Hız history'sini güncelle ve ortalama hızı hesapla
  /// 
  /// Parameters:
  ///   - currentPosition: Mevcut driver konumu
  ///   - currentTimestamp: Mevcut saat
  ///   - gpsSpeed: Firestore'dan gelen hız (opsiyonel, m/s)
  /// 
  /// Returns: Ortalama hız (km/h)
  double calculateAverageSpeed(
    LatLng currentPosition,
    DateTime currentTimestamp,
    double? gpsSpeed,
  ) {
    // Önce GPS hızını kontrol et
    if (gpsSpeed != null && gpsSpeed > minSpeedThreshold) {
      final speedKmh = gpsSpeed * 3.6; // m/s → km/h
      _log('📊 GPS hız kullanıldı: ${speedKmh.toStringAsFixed(1)} km/h');
      _lastCalculatedAverageSpeed = speedKmh;
      return speedKmh;
    }

    // History'ye yeni konum ekle
    _speedHistory.add({
      'position': currentPosition,
      'timestamp': currentTimestamp,
    });

    // Maksimum history boyutunu koru
    if (_speedHistory.length > maxHistoryEntries) {
      _speedHistory.removeAt(0);
    }

    // Yeterli history verisi varsa hız hesapla
    if (_speedHistory.length >= 2) {
      final oldestEntry = _speedHistory.first;
      final newestEntry = _speedHistory.last;
      
      final oldestPos = oldestEntry['position'] as LatLng;
      final oldestTime = oldestEntry['timestamp'] as DateTime;
      
      final distance = calculateHaversineDistance(oldestPos, currentPosition);
      final timeDiffSeconds = currentTimestamp.difference(oldestTime).inSeconds;

      if (timeDiffSeconds > 0) {
        final calculatedSpeedKmh = (distance / (timeDiffSeconds / 3600.0));
        
        // Gerçekçi hız aralığında olup olmadığını kontrol et (0-150 km/h)
        if (calculatedSpeedKmh >= 0 && calculatedSpeedKmh <= 150) {
          _log('📊 History hızı: ${calculatedSpeedKmh.toStringAsFixed(1)} km/h (${_speedHistory.length} entries)');
          _lastCalculatedAverageSpeed = calculatedSpeedKmh;
          return calculatedSpeedKmh;
        }
      }
    }

    // Fallback: son hesaplanan hız veya default 60 km/h
    if (_lastCalculatedAverageSpeed > 0) {
      _log('📊 Cache hız kullanıldı: ${_lastCalculatedAverageSpeed.toStringAsFixed(1)} km/h');
      return _lastCalculatedAverageSpeed;
    }

    _log('⚠️ Hız hesaplanamadı, default 60 km/h kullanılıyor');
    return 60.0;
  }

  /// ⏱️ Kalan mesafe ve hızdan ETA hesapla
  /// 
  /// Parameters:
  ///   - remainingDistanceKm: Mesafe (km)
  ///   - averageSpeedKmh: Hız (km/h)
  /// 
  /// Returns: {minutes: int, seconds: int, formatted: String}
  Map<String, dynamic> calculateETA(
    double remainingDistanceKm,
    double averageSpeedKmh,
  ) {
    if (remainingDistanceKm <= 0 || averageSpeedKmh <= 0) {
      return {
        'minutes': 0,
        'seconds': 0,
        'formatted': '0d 0s',
      };
    }

    final timeHours = remainingDistanceKm / averageSpeedKmh;
    final timeMinutes = timeHours * 60;
    
    final minutes = timeMinutes.toInt();
    final seconds = ((timeMinutes - minutes) * 60).toInt();

    return {
      'minutes': minutes,
      'seconds': seconds,
      'formatted': '${minutes}d ${seconds}s',
    };
  }

  /// 🎯 Birden fazla stop için ETA'ları zincirleme hesapla
  /// 
  /// Parameters:
  ///   - driverPosition: Driver'ın mevcut konumu
  ///   - driverIndex: Driver'ın route index'i
  ///   - activeStops: Kalan stop'lar (getActiveStops() sonucu)
  ///   - routePoints: Sıralı rota noktaları
  ///   - averageSpeedKmh: Hesaplanan ortalama hız
  /// 
  /// Returns: 
  ///   [{
  ///     stopId, userId, order,
  ///     remainingDistance, eta, etaFormatted,
  ///     arrivalTime (DateTime)
  ///   }]
  List<Map<String, dynamic>> calculateETAForMultipleStops(
    LatLng driverPosition,
    int driverIndex,
    List<Map<String, dynamic>> activeStops,
    List<LatLng> routePoints,
    double averageSpeedKmh,
  ) {
    if (activeStops.isEmpty) {
      _log('⚠️ Active stops boş, ETA hesaplanamıyor');
      return [];
    }

    final List<Map<String, dynamic>> results = [];
    DateTime currentArrivalTime = DateTime.now();
    double accumulatedDistanceKm = 0.0;

    for (int i = 0; i < activeStops.length; i++) {
      final stop = activeStops[i];
      final stopId = stop['stopId'] as String?;
      final userId = stop['userId'] as String?;
      final order = stop['order'] as int?;
      final stopIndexOnRoute = stop['stopIndexOnRoute'] as int? ?? 0;
      final stopLat = stop['latitude'] as double?;
      final stopLon = stop['longitude'] as double?;

      if (stopLat == null || stopLon == null) {
        _log('⚠️ Stop $i koordinatları eksik, atlanıyor');
        continue;
      }

      final stopPosition = LatLng(stopLat, stopLon);

      // Bu stop'a kalan mesafeyi hesapla
      final distanceToThisStop = calculateRemainingDistanceToStop(
        driverIndex,
        routePoints,
        stopPosition,
        stopIndexOnRoute,
      );

      // İlk stop değilse, önceki stop'un mesafesini çıkar
      double distanceFromLastStop = 0.0;
      if (i == 0) {
        distanceFromLastStop = distanceToThisStop;
        accumulatedDistanceKm = distanceToThisStop;
      } else {
        distanceFromLastStop = distanceToThisStop - accumulatedDistanceKm;
        accumulatedDistanceKm = distanceToThisStop;
      }

      // ETA hesapla
      final etaMap = calculateETA(distanceFromLastStop, averageSpeedKmh);
      
      // Arrival time'ı güncelle
      final minutesToAdd = etaMap['minutes'] as int;
      final secondsToAdd = etaMap['seconds'] as int;
      currentArrivalTime = currentArrivalTime
          .add(Duration(minutes: minutesToAdd, seconds: secondsToAdd));

      _log(
        '🎯 Stop $order: '
        '${distanceFromLastStop.toStringAsFixed(2)}km, '
        'ETA: ${etaMap['formatted']}, '
        'Arrival: ${currentArrivalTime.hour}:${currentArrivalTime.minute.toString().padLeft(2, '0')}'
      );

      results.add({
        'stopId': stopId,
        'userId': userId,
        'order': order,
        'remainingDistance': distanceToThisStop,
        'distanceFromLastStop': distanceFromLastStop,
        'eta': etaMap['minutes'],
        'etaSeconds': etaMap['seconds'],
        'etaFormatted': etaMap['formatted'],
        'arrivalTime': currentArrivalTime,
      });
    }

    _log('✅ ${results.length} stop için ETA hesaplandı');
    return results;
  }

  /// 🔄 Driver konumunun anlamlı değişip değişmediğini kontrol et
  /// (Threshold tabanlı filtreleme)
  /// 
  /// Returns: true eğer hesaplama yapılmalıysa
  bool shouldRecalculate(LatLng newPosition, DateTime newTimestamp) {
    if (!_hasValidCache) {
      _log("📊 İlk hesaplama, tüm veriler cache'leniyor");
      _lastDriverPosition = newPosition;
      _lastUpdateTime = newTimestamp;
      _hasValidCache = true;
      return true;
    }

    final distanceChange = calculateHaversineDistance(
      _lastDriverPosition,
      newPosition,
    );

    if (distanceChange >= distanceChangeThreshold) {
      _log('📊 Konum ${(distanceChange * 1000).toStringAsFixed(0)}m değişti, recalculate gerekli');
      _lastDriverPosition = newPosition;
      _lastUpdateTime = newTimestamp;
      return true;
    }

    _log('📊 Konum ${(distanceChange * 1000).toStringAsFixed(0)}m değişti (threshold: ${distanceChangeThreshold * 1000}m), skip');
    return false;
  }

  /// 🧹 History'yi temizle (route değiştirme durumunda)
  void clearHistory() {
    _speedHistory.clear();
    _hasValidCache = false;
    _lastCalculatedAverageSpeed = 0.0;
    _log('🧹 Cache ve history temizlendi');
  }
}

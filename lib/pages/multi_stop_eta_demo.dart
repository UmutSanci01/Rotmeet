// ignore_for_file: avoid_print, unused_field

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'package:rotmeet/utils/multi_stop_eta_calculator.dart';
import 'dart:math' as math;

/// 🎯 Çoklu Yolcu ETA Sistemi - UI Örneği
///
/// Kullanım senaryosu:
/// - Tek sürücü, çoklu yolcu durağı
/// - Firestore'dan driver konumu tek stream'le dinlenir
/// - Her yolcu SADECE kendi stop ETA'sını görür
/// - Performans optimizasyonları uygulanmış
class MultiStopETADemo extends StatefulWidget {
  final String routeId;
  final String userId; // Yolcunun ID'si (her yolcu sadece kendisini görür)

  const MultiStopETADemo({super.key, required this.routeId, required this.userId});

  @override
  State<MultiStopETADemo> createState() => _MultiStopETADemoState();
}

class _MultiStopETADemoState extends State<MultiStopETADemo> {
  // 📊 State variables
  late MultiStopETACalculator _etaCalculator;

  // Firestore
  FirebaseFirestore firestore = FirebaseFirestore.instance;

  // Cache
  List<LatLng> _cachedRoutePoints = [];
  List<Map<String, dynamic>> _cachedAllStops = [];
  String _cachedRouteId = '';

  // UI State
  LatLng? _driverPosition;
  Map<String, dynamic>? _myStopETA;
  List<Map<String, dynamic>> _allStopsETA = [];
  bool _isCalculating = false;
  String _statusMessage = 'ETA hesaplanıyor…';

  // Stream
  late Stream<DocumentSnapshot> _driverLocationStream;

  @override
  void initState() {
    super.initState();
    _etaCalculator = MultiStopETACalculator();

    _log(
      '🟢 MultiStopETADemo başlatıldı (route: ${widget.routeId}, user: ${widget.userId})',
    );

    // Route data'sını ilk kez yükle
    _loadRouteData();

    // Driver konumunu dinle (tek stream)
    _setupDriverLocationStream();
  }

  void _log(String msg) {
    print('[MultiStopETADemo] $msg');
  }

  /// 📍 Route data'sını bellekten yükle (bir kez)
  Future<void> _loadRouteData() async {
    try {
      _log('📥 Route data yükleniyor...');

      final doc = await firestore
          .collection('routes')
          .doc(widget.routeId)
          .get();

      if (!doc.exists) {
        _log('❌ Route bulunamadı');
        setState(() => _statusMessage = 'Route bulunamadı');
        return;
      }

      final data = doc.data() as Map<String, dynamic>;

      // Points (polyline) parse et
      final pointsList = data['points'] as List?;
      if (pointsList != null) {
        _cachedRoutePoints = pointsList
            .map((p) {
              if (p is Map) {
                final lat = (p['latitude'] ?? p['lat']) as double?;
                final lon = (p['longitude'] ?? p['lon']) as double?;
                if (lat != null && lon != null) {
                  return LatLng(lat, lon);
                }
              }
              return null;
            })
            .whereType<LatLng>()
            .toList();
      }

      // Stops parse et
      final stopsList = data['stops'] as List?;
      if (stopsList != null) {
        _cachedAllStops = stopsList.cast<Map<String, dynamic>>();
      }

      _cachedRouteId = widget.routeId;

      _log(
        '✅ Route loaded: ${_cachedRoutePoints.length} points, ${_cachedAllStops.length} stops',
      );
    } catch (e) {
      _log('❌ Route yükleme hatası: $e');
      setState(() => _statusMessage = 'Route yükleme başarısız');
    }
  }

  /// 🚗 Driver konumunu Firestore'dan dinle (tek stream)
  void _setupDriverLocationStream() {
    _log('👂 Driver location stream dinlemesi başlatılıyor...');

    // Firestore'da driver konumunun nerede tutulduğuna göre düzenle
    // Örnek: collection('drivers').doc(driverId)
    // Ya da: collection('routes').doc(routeId).collection('liveDriver')

    _driverLocationStream = firestore
        .collection('drivers')
        .where('routeId', isEqualTo: widget.routeId)
        .limit(1)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isEmpty) {
            _log('❌ Driver not found for route');
            return null;
          }
          return snapshot.docs.first;
        })
        .where((doc) => doc != null)
        .cast<DocumentSnapshot>();

    // Stream'i listen et
    _driverLocationStream.listen(
      (doc) => _onDriverLocationUpdate(doc),
      onError: (error) {
        _log('❌ Driver location stream hatası: $error');
        setState(() => _statusMessage = 'Stream bağlantı hatası');
      },
    );
  }

  /// 🔄 Driver konumu güncellendiğinde çağrılan callback
  void _onDriverLocationUpdate(DocumentSnapshot doc) {
    if (!mounted) return;

    try {
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) return;

      final lat = data['latitude'] as double?;
      final lon = data['longitude'] as double?;
      final gpsSpeed = data['speed'] as double?;
      final timestamp = data['timestamp'] as Timestamp?;

      if (lat == null || lon == null) {
        _log('⚠️ Driver konumu eksik');
        return;
      }

      final newPosition = LatLng(lat, lon);
      final newTimestamp = timestamp?.toDate() ?? DateTime.now();

      // Threshold kontrolü (10m)
      if (!_etaCalculator.shouldRecalculate(newPosition, newTimestamp)) {
        _log('⏭️ Threshold altında, ETA hesaplama skip');
        return;
      }

      // ETA hesapla
      _calculateETAs(newPosition, gpsSpeed, newTimestamp);
    } catch (e) {
      _log('❌ Driver update hatası: $e');
      setState(() => _statusMessage = 'Hesaplama hatası: $e');
    }
  }

  /// ⏱️ ETA'ları hesapla
  void _calculateETAs(
    LatLng driverPosition,
    double? gpsSpeed,
    DateTime timestamp,
  ) {
    if (_cachedRoutePoints.isEmpty || _cachedAllStops.isEmpty) {
      _log('⚠️ Route data yüklenmedi');
      return;
    }

    setState(() => _isCalculating = true);

    try {
      // 1️⃣ Driver'ın route üzerinde index'ini bul (TEK KEZ)
      final driverIndex = _etaCalculator.getDriverIndexOnRoute(
        driverPosition,
        _cachedRoutePoints,
      );

      // 2️⃣ Geçilmemiş stop'ları filtrele
      final activeStops = _etaCalculator.getActiveStops(
        driverIndex,
        _cachedAllStops,
        _cachedRoutePoints,
      );

      // 3️⃣ Hızı hesapla (GPS ya da history'den)
      final averageSpeed = _etaCalculator.calculateAverageSpeed(
        driverPosition,
        timestamp,
        gpsSpeed,
      );

      // 4️⃣ Tüm active stop'lar için ETA'ları hesapla (zincirleme)
      final allETAs = _etaCalculator.calculateETAForMultipleStops(
        driverPosition,
        driverIndex,
        activeStops,
        _cachedRoutePoints,
        averageSpeed,
      );

      // 5️⃣ Yolcunun kendi stop ETA'sını bul
      final myStopETA = allETAs.firstWhere(
        (stop) => stop['userId'] == widget.userId,
        orElse: () => {},
      );

      // 6️⃣ UI'ı güncelle
      setState(() {
        _driverPosition = driverPosition;
        _myStopETA = myStopETA;
        _allStopsETA = allETAs;
        _isCalculating = false;

        if (myStopETA.isEmpty) {
          _statusMessage = 'Stop geçilmiş veya bulunamadı';
        } else {
          _statusMessage = 'ETA güncellendi';
        }
      });

      _log('✅ ETA hesaplama tamamlandı (stops: ${allETAs.length})');
    } catch (e) {
      _log('❌ ETA hesaplama hatası: $e');
      setState(() {
        _isCalculating = false;
        _statusMessage = 'Hesaplama hatası';
      });
    }
  }

  @override
  void dispose() {
    // Stream cleanup yapılır automatik olarak
    // Ek kaynakların temizlenmesi gerekirse:
    _etaCalculator.clearHistory();
    _log('🧹 Resources cleaned up');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ETA - Çoklu Yolcu'),
        backgroundColor: Colors.blue,
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Status
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  border: Border.all(color: Colors.blue),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Durum: $_statusMessage',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Route: ${widget.routeId.substring(0, math.min(8, widget.routeId.length))}... | '
                      'Durağınız: ${_myStopETA?['order'] ?? '?'}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // 🎯 Yolcunun Kendi Stop ETA'sı (Büyük gösterim)
              if (_myStopETA != null && _myStopETA!.isNotEmpty) ...[
                const Text(
                  '📍 Sizin Durağınıza Kalan Süre',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    border: Border.all(color: Colors.green, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        _myStopETA!['etaFormatted'] ?? 'N/A',
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Mesafe: ${(_myStopETA!['distanceFromLastStop'] as double?)?.toStringAsFixed(2) ?? '?'} km',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Varış: ${_formatTime(_myStopETA!['arrivalTime'] as DateTime?)}',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ] else if (!_isCalculating) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    '⏳ ETA hesaplanıyor…',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                ),
                const SizedBox(height: 24),
              ],

              // 📋 Tüm Durağın ETA'sı (Debug - Opsiyonel, üretimde kaldırılabilir)
              if (_allStopsETA.isNotEmpty) ...[
                const Text(
                  '📋 Tüm Duraklar (Debug)',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 8),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _allStopsETA.length,
                  itemBuilder: (context, index) {
                    final stop = _allStopsETA[index];
                    final isMyStop = stop['userId'] == widget.userId;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isMyStop
                            ? Colors.yellow.shade50
                            : Colors.grey.shade50,
                        border: Border.all(
                          color: isMyStop
                              ? Colors.orange
                              : Colors.grey.shade300,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Durak ${stop['order']}'
                                  '${isMyStop ? ' (SİZİN)' : ''}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isMyStop
                                        ? Colors.orange
                                        : Colors.black,
                                  ),
                                ),
                                Text(
                                  '${(stop['distanceFromLastStop'] as double?)?.toStringAsFixed(2) ?? '?'} km',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            stop['etaFormatted'] ?? '?',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isMyStop ? Colors.orange : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              const SizedBox(height: 20),

              // 🔍 Debug Info (develop modunda yararlı)
              if (_driverPosition != null) ...[
                ExpansionTile(
                  title: const Text('🔍 Debug Info'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _debugRow(
                            'Driver Lat',
                            _driverPosition!.latitude.toStringAsFixed(6),
                          ),
                          _debugRow(
                            'Driver Lon',
                            _driverPosition!.longitude.toStringAsFixed(6),
                          ),
                          _debugRow(
                            'Route Points',
                            '${_cachedRoutePoints.length}',
                          ),
                          _debugRow('All Stops', '${_cachedAllStops.length}'),
                          _debugRow('Active Stops', '${_allStopsETA.length}'),
                          _debugRow(
                            'Is Calculating',
                            _isCalculating ? 'Yes' : 'No',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _debugRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          Text(
            value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '?';
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}

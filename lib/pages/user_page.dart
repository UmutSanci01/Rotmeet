import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../widgets/shared_map.dart';
import '../widgets/chat_panel.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'login_page.dart';
import 'loc.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:math' as math;
import 'dart:async';
import '../utils/rta_calculator.dart';

class UserPage extends StatefulWidget {
  const UserPage({super.key});

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  LatLng? _myLocation;
  bool _loadingLocation = true;
  String? _selectedRouteId;
  List<dynamic> _selectedStops = [];
  List<dynamic> _routePoints = [];
  // Live vehicle ETA state
  LatLng? _currentLiveVehiclePos;
  Timer? _etaTimer;
  double? _etaDistanceKm;
  double? _etaMinutes;
  // RTA calculator (Realtime ETA)
  late RTACalculator _rtaCalculator;
  DateTime? _lastLocationTimestamp;
  // Stream subscription for live location updates
  StreamSubscription<QuerySnapshot>? _liveLocationSubscription;
  // Chat state
  String? _selectedDriverId;
  String? _selectedDriverName;
  String? _currentUserName;
  bool _showChat = false;
  // Cache for preventing rebuild flicker
  List<LatLng> _cachedPolylinePoints = [];
  List<LatLng> _cachedInitialPoints = [];

  @override
  void initState() {
    super.initState();
    _rtaCalculator = RTACalculator();
    print('[UserPage] 🚀 initState: UserPage başlatıldı');
    _loadMyLocation();
    _loadCurrentUserName();
  }

  Future<void> _loadCurrentUserName() async {
    try {
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      if (currentUserId == null) return;

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUserId)
          .get();

      if (userDoc.exists) {
        final userData = userDoc.data() as Map<String, dynamic>?;
        if (mounted) {
          setState(() {
            _currentUserName = userData?['name'] ?? 'Yolcu';
          });
        }
      }
    } catch (e) {
      print('[UserPage] Current user name load error: $e');
    }
  }

  Future<void> _loadMyLocation() async {
    print('[UserPage] 🔍 [STEP 1/7] _loadMyLocation() BAŞLADI');

    // Try to get device location first
    print('[UserPage] 🔍 [STEP 2/7] LocationService çağrılıyor...');
    try {
      final pos = await LocationService().getLocation();
      print('[UserPage] 🔍 [STEP 3/7] LocationService döndü: $pos');

      if (!mounted) {
        print('[UserPage] ⚠️ [STEP 3.1/7] Widget unmounted, çıkılıyor');
        return;
      }

      if (pos != null) {
        setState(() {
          _myLocation = LatLng(pos.latitude, pos.longitude);
          _loadingLocation = false;
        });
        print(
          '[UserPage] ✅ [STEP 4/7] Device location BAŞARILI: ${pos.latitude}, ${pos.longitude}',
        );
        print('[UserPage] ✅ _myLocation artık: $_myLocation');
        return;
      }

      print('[UserPage] ⚠️ [STEP 3.2/7] LocationService null döndü');
    } catch (e, stackTrace) {
      print('[UserPage] ❌ [STEP 3/7] LocationService exception: $e');
      print('[UserPage] 📋 Stack trace: $stackTrace');
      print('[UserPage] 🔄 [STEP 5/7] Firestore fallback deneniyor...');
    }

    // Fallback: Get user's stop location from Firestore
    print('[UserPage] 🔍 [STEP 6/7] Firestore fallback başladı');
    try {
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      print('[UserPage] 🔍 [STEP 6.1/7] Current user ID: $currentUserId');

      if (currentUserId == null) {
        print('[UserPage] ❌ [STEP 6.2/7] User ID null, çıkılıyor');
        setState(() => _loadingLocation = false);
        return;
      }

      // Get user's document to find their stop location
      print('[UserPage] 🔍 [STEP 6.3/7] User document getiriliyor...');
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUserId)
          .get();

      if (!mounted) {
        print('[UserPage] ⚠️ [STEP 6.4/7] Widget unmounted, çıkılıyor');
        return;
      }

      print('[UserPage] 🔍 [STEP 6.5/7] User doc exists: ${userDoc.exists}');

      if (userDoc.exists) {
        final userData = userDoc.data() as Map<String, dynamic>?;
        final routeIds = (userData?['routeIds'] as List?)?.cast<String>() ?? [];
        print('[UserPage] 🔍 [STEP 6.6/7] RouteIds: $routeIds');

        // Try to find user's stop in any route
        for (final routeId in routeIds) {
          print('[UserPage] 🔍 [STEP 6.7/7] Route kontrol ediliyor: $routeId');
          final routeDoc = await FirebaseFirestore.instance
              .collection('routes')
              .doc(routeId)
              .get();

          if (routeDoc.exists) {
            final routeData = routeDoc.data() as Map<String, dynamic>?;
            final stops =
                (routeData?['stops'] as List?)?.cast<Map<String, dynamic>>() ??
                [];
            print(
              '[UserPage] 🔍 [STEP 6.8/7] Route\'da ${stops.length} durak var',
            );

            // Find user's stop
            final userStop = stops.firstWhere(
              (stop) => stop['id'] == currentUserId,
              orElse: () => {},
            );

            if (userStop.isNotEmpty) {
              final position = userStop['position'];
              print(
                '[UserPage] 🔍 [STEP 6.9/7] User stop bulundu, position: $position',
              );

              if (position is GeoPoint) {
                setState(() {
                  _myLocation = LatLng(position.latitude, position.longitude);
                  _loadingLocation = false;
                });
                print(
                  '[UserPage] ✅ [STEP 7/7] Firestore location BAŞARILI: ${position.latitude}, ${position.longitude}',
                );
                print('[UserPage] ✅ _myLocation artık: $_myLocation');
                return;
              }
            }
          }
        }
      }

      print('[UserPage] ⚠️ [STEP 7/7] User stop bulunamadı');
      setState(() => _loadingLocation = false);
    } catch (e, stackTrace) {
      print('[UserPage] ❌ [STEP 7/7] Firestore fallback exception: $e');
      print('[UserPage] 📋 Stack trace: $stackTrace');
      if (mounted) {
        setState(() => _loadingLocation = false);
      }
    }
  }

  void _selectRoute(
    String routeId,
    List<dynamic>? stops,
    List<dynamic>? points,
    String? driverId,
  ) {
    setState(() {
      _selectedRouteId = routeId;
      _selectedStops = stops ?? [];
      _routePoints = points ?? [];
      _selectedDriverId = driverId;
      _showChat = false;
    });

    // Load driver name
    if (driverId != null) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(driverId)
          .get()
          .then((doc) {
            if (doc.exists) {
              final data = doc.data() as Map<String, dynamic>?;
              if (mounted) {
                setState(() {
                  _selectedDriverName = data?['name'] ?? 'Sürücü';
                });
              }
            }
          })
          .catchError((e) {
            print('[UserPage] Driver adı alma hatası: $e');
          });
    }

    // Check if user has a stop in this route
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    final hasUserStop = _selectedStops.whereType<Map<String, dynamic>>().any(
      (stop) => stop['id'] == currentUserId,
    );

    if (!hasUserStop && _selectedStops.isNotEmpty) {
      // Show info message that user doesn't have a stop in this route
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Bu rotada size ait bir durak bulunmuyor.'),
              duration: Duration(seconds: 3),
              backgroundColor: Colors.orange,
            ),
          );
        }
      });
    }

    // Start periodic ETA updates when a route is selected
    _startEtaTimer();
  }

  /// Calculate distance in km between two LatLng points using Haversine formula
  double _calculateDistance(LatLng from, LatLng to) {
    const R = 6371.0; // Earth's radius in km
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final deltaLat = (to.latitude - from.latitude) * math.pi / 180;
    final deltaLon = (to.longitude - from.longitude) * math.pi / 180;

    final a =
        math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(deltaLon / 2) *
            math.sin(deltaLon / 2);
    final c = 2 * math.asin(math.sqrt(a));

    return R * c;
  }

  /// Try to resolve the target location for ETA calculations.
  /// Prefers device location, but falls back to the user's own stop on the selected route.
  LatLng? _resolveTargetLocation() {
    if (_myLocation != null) return _myLocation;

    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserId == null) return null;

    try {
      final userStop = _selectedStops
          .whereType<Map<String, dynamic>>()
          .firstWhere(
            (stop) => stop['id'] == currentUserId,
            orElse: () => <String, dynamic>{},
          );

      if (userStop.isEmpty) return null;

      final pos = userStop['position'];
      if (pos != null && pos is GeoPoint) {
        _myLocation = LatLng(pos.latitude, pos.longitude);
        return _myLocation;
      }

      final lat = userStop['lat'];
      final lon = userStop['lon'];
      if (lat != null && lon != null) {
        _myLocation = LatLng((lat as num).toDouble(), (lon as num).toDouble());
        return _myLocation;
      }
    } catch (_) {}

    return null;
  }

  /// Show arrival time dialog with live vehicle position if available
  Future<void> _showArrivalTime(BuildContext context) async {
    if (_myLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Konum bilgisi bulunamadı.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    if (_selectedRouteId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen bir rota seçin.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    // Try to get live vehicle position from Firebase
    LatLng? targetLocation;
    String locationSource = 'Durağım';

    try {
      final liveLocationSnap = await FirebaseFirestore.instance
          .collection('live_locations')
          .where('routeId', isEqualTo: _selectedRouteId)
          .limit(1)
          .get();

      if (liveLocationSnap.docs.isNotEmpty) {
        final data = liveLocationSnap.docs.first.data();
        final pos = data['position'];
        if (pos != null && pos is GeoPoint) {
          targetLocation = LatLng(pos.latitude, pos.longitude);
          locationSource = 'Araç Konumu';
        }
      }
    } catch (_) {}

    // If no live vehicle, use user's own stop
    if (targetLocation == null && _selectedStops.isNotEmpty) {
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      try {
        // Find the stop that belongs to the current user
        final userStop = _selectedStops
            .whereType<Map<String, dynamic>>()
            .firstWhere(
              (stop) => stop['id'] == currentUserId,
              orElse: () => <String, dynamic>{},
            );

        if (userStop.isNotEmpty) {
          final pos = userStop['position'];
          if (pos != null && pos is GeoPoint) {
            targetLocation = LatLng(pos.latitude, pos.longitude);
          } else {
            final lat = userStop['lat'];
            final lon = userStop['lon'];
            if (lat != null && lon != null) {
              targetLocation = LatLng(
                (lat as num).toDouble(),
                (lon as num).toDouble(),
              );
            }
          }
        }
      } catch (_) {}
    }

    if (targetLocation == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bu rotada size ait bir durak bulunamadı.'),
          duration: Duration(seconds: 2),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Build list of all stops with their calculated arrival times
    const averageSpeed = 60.0;
    final stopsList = _selectedStops.whereType<Map<String, dynamic>>().toList();
    final sourceLocation =
        targetLocation; // Use the target location as departure point

    final stopsWithTimes = <Map<String, dynamic>>[];
    for (final stop in stopsList) {
      try {
        late LatLng stopLocation;
        final pos = stop['position'];
        if (pos != null && pos is GeoPoint) {
          stopLocation = LatLng(pos.latitude, pos.longitude);
        } else {
          final lat = stop['lat'];
          final lon = stop['lon'];
          if (lat != null && lon != null) {
            stopLocation = LatLng(
              (lat as num).toDouble(),
              (lon as num).toDouble(),
            );
          }
        }

        final distKm = _calculateDistance(sourceLocation, stopLocation);
        final minutes = distKm / averageSpeed * 60.0;
        final arrTime = DateTime.now().add(Duration(minutes: minutes.toInt()));
        final arrTimeStr =
            '${arrTime.hour.toString().padLeft(2, '0')}:${arrTime.minute.toString().padLeft(2, '0')}';

        stopsWithTimes.add({
          'name': stop['name'] ?? 'Durak',
          'id': stop['id'] ?? '',
          'distance': distKm,
          'minutes': minutes,
          'arrivalTime': arrTimeStr,
        });
      } catch (_) {}
    }

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Varış Süresi'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Location source indicator
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: locationSource == 'Araç Konumu'
                      ? Colors.green.shade50
                      : Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      locationSource == 'Araç Konumu'
                          ? Icons.directions_bus
                          : Icons.location_on,
                      color: locationSource == 'Araç Konumu'
                          ? Colors.green
                          : Colors.blue,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      locationSource,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: locationSource == 'Araç Konumu'
                            ? Colors.green.shade700
                            : Colors.blue.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Stops list
              Text(
                'Rota Durakları',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final stopData in stopsWithTimes)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: Colors.blue.shade300,
                                  width: 3,
                                ),
                              ),
                              color: Colors.grey.shade50,
                            ),
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stopData['name'] as String,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${(stopData['distance'] as double).toStringAsFixed(2)} km',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                    Text(
                                      '${(stopData['minutes'] as double).toStringAsFixed(0)} dk',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.blue,
                                      ),
                                    ),
                                    Text(
                                      stopData['arrivalTime'] as String,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '(Ortalama 60 km/h hız üzerinden hesaplanmıştır)',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  // --- Gerçek zamanlı ETA (every 3-5s) from live vehicle to user's current location ---
  void _startEtaTimer() {
    print('[UserPage] 📌 _startEtaTimer() çağrıldı');
    _etaTimer?.cancel();
    _liveLocationSubscription?.cancel();
    _rtaCalculator.clearPositionHistory();

    // Hemen ilk ETA hesapla
    print('[UserPage] ⏱️  İLK ETA hesaplaması yapılıyor...');
    _updateEta();

    // Live location değişikliklerini dinle ve hemen ETA güncelle
    print(
      '[UserPage] 👂 Live location streamı dinleniyor... (routeId: $_selectedRouteId)',
    );
    _liveLocationSubscription = FirebaseFirestore.instance
        .collection('live_locations')
        .where('routeId', isEqualTo: _selectedRouteId)
        .snapshots()
        .listen(
          (snapshot) {
            print(
              '[UserPage] 📡 Live location snapshot geldi (${snapshot.docs.length} doc)',
            );
            if (snapshot.docs.isNotEmpty) {
              final data = snapshot.docs.first.data();
              final pos = data['position'];
              print('[UserPage] ✅ Position data alındı: $pos');
              if (pos != null && pos is GeoPoint) {
                final newPos = LatLng(pos.latitude, pos.longitude);
                final isNewPosition =
                    _currentLiveVehiclePos == null ||
                    (_currentLiveVehiclePos != newPos);

                setState(() {
                  _currentLiveVehiclePos = newPos;
                });

                if (isNewPosition) {
                  print(
                    '[UserPage] 🚗 Yeni araç konumu: ${newPos.latitude.toStringAsFixed(4)}, ${newPos.longitude.toStringAsFixed(4)}',
                  );
                  _updateEta();
                }
              } else {
                print('[UserPage] ❌ Position null veya GeoPoint değil: $pos');
              }
            }
          },
          onError: (error) {
            print('[UserPage] ❌ Live location subscription hatası: $error');
          },
        );

    // Periyodik güncelleme (fallback, 3 saniyede bir)
    print('[UserPage] ⏲️  Periyodik ETA güncellemesi başlatılıyor (3s aralık)');
    _etaTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _rtaCalculator.printHistoryStatus();
      _updateEta();
    });
  }

  void _stopEtaTimer() {
    _etaTimer?.cancel();
    _etaTimer = null;
    _liveLocationSubscription?.cancel();
    _liveLocationSubscription = null;
  }

  void _updateEta() {
    print('[UserPage] 🔄 _updateEta() başladı');

    LatLng? targetLocation = _resolveTargetLocation();

    // Validation: Check all required inputs
    if (targetLocation == null) {
      print('[UserPage] ⚠️  Target location (konum) null, ETA hesaplanamıyor');
      setState(() {
        _etaDistanceKm = null;
        _etaMinutes = null;
      });
      return;
    }

    if (_currentLiveVehiclePos == null) {
      print('[UserPage] ⚠️  _currentLiveVehiclePos null, ETA hesaplanamıyor');
      setState(() {
        _etaDistanceKm = null;
        _etaMinutes = null;
      });
      return;
    }

    double _setSimpleEta() {
      final dKm = _calculateDistance(_currentLiveVehiclePos!, targetLocation!);
      const averageSpeed = 60.0; // 60 km/h
      final minutes = dKm / averageSpeed * 60.0;

      setState(() {
        _etaDistanceKm = dKm;
        _etaMinutes = minutes;
      });

      print(
        '[UserPage] ✅ Basit ETA kullanıldı: ${minutes.toStringAsFixed(1)} dk, ${dKm.toStringAsFixed(2)} km',
      );
      return minutes;
    }

    if (_routePoints.isEmpty) {
      print('[UserPage] ⚠️  _routePoints boş, basit ETA hesaplanacak');
      _setSimpleEta();
      return;
    }

    try {
      // Step 1: Convert route points from Map to LatLng
      print(
        '[UserPage] 📍 Route points dönüştürülüyor (${_routePoints.length} item)...',
      );
      final routeLatLngPoints = <LatLng>[];
      for (int i = 0; i < _routePoints.length; i++) {
        final point = _routePoints[i];
        try {
          if (point is Map<String, dynamic>) {
            // Try 'position' (GeoPoint)
            final pos = point['position'];
            if (pos != null && pos is GeoPoint) {
              routeLatLngPoints.add(LatLng(pos.latitude, pos.longitude));
              continue;
            }

            // Try 'lat' and 'lon' fields
            final lat = point['lat'];
            final lon = point['lon'];
            if (lat != null && lon != null) {
              routeLatLngPoints.add(
                LatLng((lat as num).toDouble(), (lon as num).toDouble()),
              );
              continue;
            }
          }

          print('[UserPage] ❌ Route point [$i] dönüştürülemedi: $point');
        } catch (e) {
          print('[UserPage] ❌ Route point [$i] parse hatası: $e');
        }
      }

      if (routeLatLngPoints.isEmpty) {
        print('[UserPage] ❌ Geçerli route point yok (hepsi invalid)');
        setState(() {
          _etaDistanceKm = null;
          _etaMinutes = null;
        });
        return;
      }

      print(
        '[UserPage] ✅ ${routeLatLngPoints.length}/${_routePoints.length} route point dönüştürüldü',
      );

      // Step 2: Get user's stop location (should be _myLocation)
      print(
        '[UserPage] 🎯 Varış yeri: ${targetLocation.latitude.toStringAsFixed(4)}, ${targetLocation.longitude.toStringAsFixed(4)}',
      );

      // Step 3: Call RTACalculator's comprehensive method with debug logging
      print(
        '[UserPage] 📊 RTACalculator.calculateFullETA() çağrılıyor...\n   - Araç konumu: ${_currentLiveVehiclePos!.latitude.toStringAsFixed(4)}, ${_currentLiveVehiclePos!.longitude.toStringAsFixed(4)}\n   - Route points: ${routeLatLngPoints.length}\n   - Varış yeri: ${targetLocation.latitude.toStringAsFixed(4)}, ${targetLocation.longitude.toStringAsFixed(4)}',
      );

      final fullEta = _rtaCalculator.calculateFullETA(
        _currentLiveVehiclePos!,
        DateTime.now(),
        routeLatLngPoints,
        targetLocation,
      );

      print('[UserPage] ✅ RTACalculator sonuçlandı');
      print(
        '[UserPage] 📊 ETA Sonuçları: ${fullEta['eta']['formatted']} | Mesafe: ${(fullEta['remainingDistance'] as double).toStringAsFixed(2)} km | Hız: ${(fullEta['averageSpeed'] as double).toStringAsFixed(1)} km/h',
      );

      // Step 4: Update UI with results
      final etaMinutes =
          (fullEta['eta']['minutes'] as int) +
          ((fullEta['eta']['seconds'] as int) / 60.0);

      setState(() {
        _etaDistanceKm = fullEta['remainingDistance'] as double;
        _etaMinutes = etaMinutes;
      });

      print(
        '[UserPage] 🎉 UI güncellendi: $_etaMinutes dk, $_etaDistanceKm km',
      );
    } catch (e, stackTrace) {
      print('[UserPage] ❌ ETA hesaplama hatası: $e');
      print('[UserPage] 📋 Stack: $stackTrace');

      // Fallback: Simple distance calculation
      print('[UserPage] 🔧 Fallback: Simple mesafe hesaplaması yapılıyor...');
      try {
        _setSimpleEta();
      } catch (e2) {
        print('[UserPage] ❌ Fallback de başarısız: $e2');
        setState(() {
          _etaDistanceKm = null;
          _etaMinutes = null;
        });
      }
    }
  }

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (r) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kullanıcı Sayfası'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _signOut(context),
          ),
        ],
      ),

      // ✅ TEK SCROLL WİDGET - Tüm sayfa scroll edilir
      body: SingleChildScrollView(
        child: Column(
          children: [
            // 🟦 HARİTA — SABİT YÜKSEKLİKTE, SCROLL İLE KAYBOLUR
            SizedBox(
              height: 360, // ✅ Sabit yükseklik (harita scroll ile kaybolacak)
              child: Stack(
                children: [
                  ClipRect(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('live_locations')
                          .snapshots(),
                      builder: (context, liveSnap) {
                        // Collect live position only for the currently selected route
                        final livePositions = <LatLng>[];
                        LatLng? latestVehiclePos;
                        final selectedRoute = _selectedRouteId;
                        if (selectedRoute != null && liveSnap.hasData) {
                          for (final doc in liveSnap.data!.docs) {
                            final data = doc.data() as Map<String, dynamic>;
                            if (data['routeId'] != selectedRoute) continue;
                            final pos = data['position'];
                            if (pos != null && pos is GeoPoint) {
                              livePositions.add(
                                LatLng(pos.latitude, pos.longitude),
                              );
                              latestVehiclePos = LatLng(
                                pos.latitude,
                                pos.longitude,
                              );
                            }
                          }
                        }

                        // Update latest live vehicle position for ETA calculation
                        _currentLiveVehiclePos =
                            latestVehiclePos ?? _currentLiveVehiclePos;

                        // Convert route points to LatLng for the polyline (full route from DB)
                        // ✅ Cache to prevent rebuild flicker
                        if (_routePoints.isNotEmpty &&
                            _cachedPolylinePoints.isEmpty) {
                          _cachedPolylinePoints = _routePoints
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
                                    return LatLng(
                                      (lat as num).toDouble(),
                                      (lon as num).toDouble(),
                                    );
                                  }
                                } catch (_) {}
                                return null;
                              })
                              .whereType<LatLng>()
                              .toList();
                        }
                        final routePolylinePoints = _cachedPolylinePoints;

                        // Get all stops including start and end
                        final allStops = _selectedStops
                            .whereType<Map<String, dynamic>>()
                            .map((stop) {
                              try {
                                final pos = stop['position'];
                                if (pos != null && pos is GeoPoint) {
                                  return LatLng(pos.latitude, pos.longitude);
                                }
                                final lat = stop['lat'];
                                final lon = stop['lon'];
                                if (lat != null && lon != null) {
                                  return LatLng(
                                    (lat as num).toDouble(),
                                    (lon as num).toDouble(),
                                  );
                                }
                              } catch (_) {}
                              return null;
                            })
                            .whereType<LatLng>()
                            .toList();

                        // Convert selected stops to LatLng - only show user's own stop
                        final currentUserId =
                            FirebaseAuth.instance.currentUser?.uid;
                        final userStops = _selectedStops
                            .whereType<Map<String, dynamic>>()
                            .where((stop) {
                              // Filter: only include stops where id matches current user's ID
                              final stopUserId = stop['id'];
                              return stopUserId != null &&
                                  stopUserId == currentUserId;
                            })
                            .map((stop) {
                              try {
                                // Try old format: position as GeoPoint
                                final pos = stop['position'];
                                if (pos != null && pos is GeoPoint) {
                                  return LatLng(pos.latitude, pos.longitude);
                                }
                                // Try new format: lat and lon as direct fields
                                final lat = stop['lat'];
                                final lon = stop['lon'];
                                if (lat != null && lon != null) {
                                  return LatLng(
                                    (lat as num).toDouble(),
                                    (lon as num).toDouble(),
                                  );
                                }
                              } catch (_) {}
                              return null;
                            })
                            .whereType<LatLng>()
                            .toList();

                        // Use full saved polyline from routes.points
                        final usedPolylinePoints = routePolylinePoints;

                        // Combine: start + user's stop + end
                        // ✅ Cache to prevent rebuild flicker
                        if (_selectedStops.isNotEmpty &&
                            _cachedInitialPoints.isEmpty) {
                          _cachedInitialPoints = <LatLng>[
                            if (allStops.isNotEmpty)
                              allStops.first, // başlangıç
                            ...userStops, // kullanıcının durağı
                            if (allStops.length > 1) allStops.last, // bitiş
                          ].toSet().toList(); // Remove duplicates
                        }
                        final initialPoints = _cachedInitialPoints;

                        LatLng? mapCenter;
                        // If user has their own stop, center on it
                        if (initialPoints.isNotEmpty) {
                          mapCenter = initialPoints.first;
                        } else if (_myLocation != null) {
                          mapCenter = _myLocation;
                        } else {
                          mapCenter = const LatLng(41.0082, 28.9784);
                        }

                        return SharedMap(
                          editable: false,
                          initialCenter: mapCenter,
                          initialZoom: 15,
                          initialPoints: initialPoints,
                          initialPolylinePoints: usedPolylinePoints.isNotEmpty
                              ? usedPolylinePoints
                              : null,
                          livePositions: livePositions.isNotEmpty
                              ? livePositions
                              : null,
                        );
                      },
                    ),
                  ),
                  // ETA overlay updated every 10 seconds
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer,
                            color: Colors.white,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _etaMinutes != null && _etaDistanceKm != null
                                ? 'Araç → Size: ${_etaMinutes!.toStringAsFixed(0)} dk · ${_etaDistanceKm!.toStringAsFixed(2)} km'
                                : _currentLiveVehiclePos == null
                                ? '🔄 Araç konumu yükleniyor...'
                                : '⏱️ ETA hesaplanıyor...',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Chat button - if driver is selected
                  if (_selectedDriverId != null)
                    Positioned(
                      bottom: 16,
                      left: 16,
                      child: FloatingActionButton.extended(
                        onPressed: () {
                          setState(() {
                            _showChat = !_showChat;
                          });
                        },
                        icon: const Icon(Icons.chat),
                        label: Text(_showChat ? 'Chat Kapat' : 'Chat Aç'),
                        backgroundColor: _showChat
                            ? Colors.orange
                            : Colors.green,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  // Arrival time button - floating button at bottom right of map
                  Positioned(
                    bottom: 16,
                    right: 16,
                    child: FloatingActionButton.extended(
                      onPressed: () => _showArrivalTime(context),
                      icon: const Icon(Icons.schedule),
                      label: const Text('Varış Süresi'),
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),

            // 🟦 CHAT PANEL (if driver selected and chat is open)
            if (_showChat && _selectedDriverId != null)
              SizedBox(
                height: 250,
                child: ChatPanel(
                  routeId: _selectedRouteId ?? '',
                  otherUserId: _selectedDriverId ?? '',
                  otherUserName: _selectedDriverName ?? 'Sürücü',
                  currentUserRole: 'user',
                  currentUserName: _currentUserName,
                ),
              ),

            // 🟦 ROTA LİSTESİ VE KULLANICI BİLGİSİ
            // ✅ Expanded YOK - Column içinde normal widget
            FutureBuilder<DocumentSnapshot>(
              future: FirebaseFirestore.instance
                  .collection('users')
                  .doc(FirebaseAuth.instance.currentUser!.uid)
                  .get(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (!snapshot.hasData || !snapshot.data!.exists) {
                  return const Center(
                    child: Text('Kullanıcı verisi bulunamadı.'),
                  );
                }

                final data = snapshot.data!.data() as Map<String, dynamic>;
                final name = data['name'] ?? '';
                final role = data['role'] ?? 'user';
                final routeIds = data['routeIds'] as List<dynamic>? ?? [];

                return Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // User info card
                      Card(
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            children: [
                              const Icon(Icons.person, color: Colors.blue),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Rol: $role',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.logout),
                                onPressed: () => _signOut(context),
                              ),
                              // DEBUG BUTTON
                              IconButton(
                                icon: const Icon(
                                  Icons.bug_report,
                                  color: Colors.orange,
                                ),
                                tooltip: 'Debug: Location yükle',
                                onPressed: () async {
                                  print(
                                    '[DEBUG] 🐛 Manual location load button tapped',
                                  );
                                  print(
                                    '[DEBUG] 🐛 _myLocation önce: $_myLocation',
                                  );
                                  await _loadMyLocation();
                                  print(
                                    '[DEBUG] 🐛 _myLocation sonra: $_myLocation',
                                  );
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          _myLocation != null
                                              ? 'Location: ${_myLocation!.latitude.toStringAsFixed(4)}, ${_myLocation!.longitude.toStringAsFixed(4)}'
                                              : 'Location yüklenemedi - Console logları kontrol edin',
                                        ),
                                        duration: const Duration(seconds: 3),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Routes heading
                      Text(
                        'Atanmış Rotalar (${routeIds.length})',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Route list
                      // ✅ shrinkWrap + NeverScrollableScrollPhysics - Ana scroll'a izin ver
                      routeIds.isEmpty
                          ? const Center(
                              child: Text(
                                'Henüz rota atanmamış.',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            )
                          : StreamBuilder<QuerySnapshot>(
                              stream: _buildUserRoutesStream(
                                routeIds.whereType<String>().toList(),
                              ),
                              builder: (context, routeSnap) {
                                if (routeSnap.connectionState ==
                                    ConnectionState.waiting) {
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                }

                                final routes = routeSnap.data?.docs ?? [];
                                routes.sort((a, b) {
                                  final aData =
                                      a.data() as Map<String, dynamic>;
                                  final bData =
                                      b.data() as Map<String, dynamic>;
                                  final aCreatedAt =
                                      aData['createdAt'] as Timestamp?;
                                  final bCreatedAt =
                                      bData['createdAt'] as Timestamp?;
                                  if (aCreatedAt == null &&
                                      bCreatedAt == null) {
                                    return 0;
                                  }
                                  if (aCreatedAt == null) return 1;
                                  if (bCreatedAt == null) return -1;
                                  return bCreatedAt.compareTo(aCreatedAt);
                                });

                                // ✅ shrinkWrap: true, physics: NeverScrollable
                                return ListView.builder(
                                  shrinkWrap: true, // ✅ İçerik kadar yer kapla
                                  physics:
                                      const NeverScrollableScrollPhysics(), // ✅ Kendi scroll etme
                                  itemCount: routes.length,
                                  itemBuilder: (context, index) {
                                    final routeDoc = routes[index];
                                    final routeData =
                                        routeDoc.data() as Map<String, dynamic>;
                                    final routeId = routeDoc.id;
                                    final name =
                                        routeData['name'] ?? 'İsimsiz Rota';
                                    final stopsList =
                                        routeData['stops'] as List? ?? [];
                                    final stopsCount = stopsList.length;
                                    final isSelected =
                                        _selectedRouteId == routeId;

                                    return Card(
                                      elevation: isSelected ? 4 : 1,
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 4.0,
                                      ),
                                      color: isSelected
                                          ? Colors.blue.shade50
                                          : Colors.white,
                                      child: ExpansionTile(
                                        leading: Icon(
                                          Icons.route,
                                          color: Colors.blue.shade600,
                                          size: 18,
                                        ),
                                        title: Text(
                                          name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '$stopsCount durak',
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                        onExpansionChanged: (expanded) {
                                          if (expanded) {
                                            final pointsList =
                                                routeData['points'] as List? ??
                                                [];
                                            final driverId =
                                                routeData['driver_id']
                                                    as String?;
                                            _selectRoute(
                                              routeId,
                                              stopsList,
                                              pointsList,
                                              driverId,
                                            );
                                          }
                                        },
                                        children: [
                                          if (isSelected)
                                            Padding(
                                              padding: const EdgeInsets.all(
                                                12.0,
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  // Driver info card
                                                  if (_selectedDriverName !=
                                                      null)
                                                    Container(
                                                      margin:
                                                          const EdgeInsets.only(
                                                            bottom: 12,
                                                          ),
                                                      padding:
                                                          const EdgeInsets.all(
                                                            10,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors
                                                            .green
                                                            .shade50,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              8,
                                                            ),
                                                        border: Border.all(
                                                          color: Colors
                                                              .green
                                                              .shade200,
                                                        ),
                                                      ),
                                                      child: Row(
                                                        children: [
                                                          const Icon(
                                                            Icons
                                                                .local_shipping,
                                                            color: Colors.green,
                                                            size: 20,
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Expanded(
                                                            child: Column(
                                                              crossAxisAlignment:
                                                                  CrossAxisAlignment
                                                                      .start,
                                                              children: [
                                                                const Text(
                                                                  'Sürücü',
                                                                  style: TextStyle(
                                                                    fontSize:
                                                                        10,
                                                                    color: Colors
                                                                        .grey,
                                                                  ),
                                                                ),
                                                                Text(
                                                                  _selectedDriverName ??
                                                                      '',
                                                                  style: const TextStyle(
                                                                    fontSize:
                                                                        13,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .bold,
                                                                    color: Colors
                                                                        .green,
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                          if (_selectedDriverId !=
                                                              null)
                                                            IconButton(
                                                              icon: const Icon(
                                                                Icons.chat,
                                                                color: Colors
                                                                    .green,
                                                              ),
                                                              onPressed: () {
                                                                setState(() {
                                                                  _showChat =
                                                                      true;
                                                                });
                                                              },
                                                              tooltip:
                                                                  'Mesaj Gönder',
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                  // ETA info
                                                  if (_currentLiveVehiclePos !=
                                                          null &&
                                                      _routePoints.isNotEmpty)
                                                    Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          'Duraklar ve ETA',
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .titleSmall,
                                                        ),
                                                        const SizedBox(
                                                          height: 8,
                                                        ),
                                                        ..._buildStopsWithEta(
                                                          stopsList,
                                                        ),
                                                      ],
                                                    )
                                                  else
                                                    Text(
                                                      'Araç konumu yükleniyor...',
                                                      style: TextStyle(
                                                        color: Colors.grey[600],
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            )
                                          else
                                            Padding(
                                              padding: const EdgeInsets.all(
                                                12.0,
                                              ),
                                              child: Text(
                                                'Detayları görmek için genişletiniz',
                                                style: TextStyle(
                                                  color: Colors.grey[600],
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _stopEtaTimer();
    _rtaCalculator.clearPositionHistory();
    super.dispose();
  }

  /// Stream routes by their document IDs (from routeIds array)
  Stream<QuerySnapshot> _buildUserRoutesStream(List<String> routeIds) {
    if (routeIds.isEmpty) {
      return Stream.empty();
    }

    // Batch queries if >10 (Firestore whereIn limit)
    if (routeIds.length <= 10) {
      return FirebaseFirestore.instance
          .collection('routes')
          .where(FieldPath.documentId, whereIn: routeIds)
          .snapshots();
    }

    // For >10, fetch all and filter client-side
    return FirebaseFirestore.instance.collection('routes').snapshots().map((
      snapshot,
    ) {
      final routeIdSet = routeIds.toSet();
      return snapshot;
    });
  }

  /// Build stops list with ETA calculations from vehicle position
  List<Widget> _buildStopsWithEta(List<dynamic> stopsList) {
    if (_currentLiveVehiclePos == null || stopsList.isEmpty) {
      return [
        Text(
          'Durak bilgileri bulunamadı',
          style: TextStyle(color: Colors.grey[600], fontSize: 12),
        ),
      ];
    }

    const averageSpeed = 60.0; // 60 km/h
    final widgets = <Widget>[];

    // Araç konumundan itibaren her durağa olan ETA'sını hesapla
    for (int i = 0; i < stopsList.length; i++) {
      try {
        final stop = stopsList[i];
        if (stop is! Map<String, dynamic>) continue;

        final stopName = stop['name'] ?? 'Durak ${i + 1}';

        // Stop konumunu al
        late LatLng stopLocation;
        final pos = stop['position'];
        if (pos != null && pos is GeoPoint) {
          stopLocation = LatLng(pos.latitude, pos.longitude);
        } else {
          final lat = stop['lat'];
          final lon = stop['lon'];
          if (lat != null && lon != null) {
            stopLocation = LatLng(
              (lat as num).toDouble(),
              (lon as num).toDouble(),
            );
          } else {
            // Skip if no valid location
            continue;
          }
        }

        // Araç konumundan o durağa olan mesafeyi hesapla
        final distanceKm = _calculateDistance(
          _currentLiveVehiclePos!,
          stopLocation,
        );
        final minutes = distanceKm / averageSpeed * 60.0;
        final arrivalTime = DateTime.now().add(
          Duration(minutes: minutes.toInt()),
        );
        final arrivalTimeStr =
            '${arrivalTime.hour.toString().padLeft(2, '0')}:${arrivalTime.minute.toString().padLeft(2, '0')}';

        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: Colors.blue.shade300, width: 3),
                ),
                color: Colors.grey.shade50,
              ),
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stopName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${distanceKm.toStringAsFixed(2)} km',
                        style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                      ),
                      Text(
                        '${minutes.toStringAsFixed(0)} dk',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      ),
                      Text(
                        arrivalTimeStr,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      } catch (e) {
        // Skip stops that have invalid data
        debugPrint('Error building stop widget: $e');
      }
    }

    return widgets.isNotEmpty
        ? widgets
        : [
            Text(
              'Durak bilgileri bulunamadı',
              style: TextStyle(color: Colors.grey[600], fontSize: 12),
            ),
          ];
  }
}

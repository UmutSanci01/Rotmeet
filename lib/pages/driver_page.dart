import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/shared_map.dart';
import '../widgets/chat_panel.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'login_page.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../services/route_session_service.dart';
import '../services/driver_notification_service.dart';

class DriverPage extends StatefulWidget {
  const DriverPage({super.key});

  @override
  State<DriverPage> createState() => _DriverPageState();
}

class _DriverPageState extends State<DriverPage> {
  String? _selectedRouteId;
  String? _selectedRouteName;
  List<dynamic> _selectedStops = [];
  List<dynamic> _routePoints = [];
  final GlobalKey<SharedMapState> _mapKey = GlobalKey<SharedMapState>();

  // Cache user/streams to avoid unnecessary rebuild flicker
  late final String _uid;
  late final Future<DocumentSnapshot> _userDocFuture;
  late final Stream<QuerySnapshot> _routesStream;
  // Cache for preventing rebuild flicker
  List<LatLng> _cachedPolylinePoints = [];
  List<LatLng> _cachedInitialPoints = [];

  // Live vehicle position propagated to map without rebuilding whole page
  final ValueNotifier<LatLng?> _liveVehiclePos = ValueNotifier<LatLng?>(null);

  // Animation state
  bool _isAnimating = false;
  LatLng? _animatingPos;
  Timer? _animTimer;
  int _animIndex = 0;
  List<LatLng> _animPath = const [];
  int _pauseTicks = 0;
  int _firebaseUpdateCounter = 0; // Only update Firebase every N ticks
  // Chat state
  String? _selectedPassengerId;
  String? _selectedPassengerName;
  String? _currentDriverName;
  bool _showChat = false;
  final RouteSessionService _routeSessionService = RouteSessionService();
  final DriverNotificationService _driverNotificationService = DriverNotificationService();
  final Set<String> _notifiedStopPassengerIds = <String>{};
  bool _isArrivalCheckRunning = false;
  static const double _arrivalRadiusMeters = 100;
  String? _currentRouteOwnerId;
  List<String> _currentRouteUserIds = [];

  @override
  void dispose() {
    _animTimer?.cancel();
    _liveVehiclePos.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _uid = user?.uid ?? '';
    
    _userDocFuture = FirebaseFirestore.instance
        .collection('users')
        .doc(_uid)
        .get()
        .then((doc) {
          if (doc.exists) {
            debugPrint('[DriverPage] ✅ Kullanıcı dokümanı yüklendi: $_uid');
          } else {
            debugPrint('[DriverPage] ❌ Kullanıcı dokümanı bulunamadı: $_uid');
          }
          return doc;
        })
        .catchError((e) {
          debugPrint('[DriverPage] 🔴 Kullanıcı dokumentu yükleme hatası: $e');
          if (e is FirebaseException) {
            debugPrint('[DriverPage]    Kod: ${e.code}');
            debugPrint('[DriverPage]    Mesaj: ${e.message}');
            if (e.code == 'permission-denied') {
              debugPrint('[DriverPage]    💡 İpucu: users/$_uid yoluna erişim izni yok');
            }
          }
        });
    
    _routesStream = FirebaseFirestore.instance
        .collection('routes')
        .where('driver_id', isEqualTo: _uid)
        .snapshots()
        .handleError((e) {
          debugPrint('[DriverPage] 🔴 Rotalar Stream Hatası: $e');
          if (e is FirebaseException) {
            debugPrint('[DriverPage]    Kod: ${e.code}');
            debugPrint('[DriverPage]    Mesaj: ${e.message}');
            if (e.code == 'permission-denied') {
              debugPrint('[DriverPage]    💡 İpucu: routes koleksiyonuna erişim izni yok');
            }
          }
        });
    
    _loadCurrentDriverName();
  }

  Future<void> _loadCurrentDriverName() async {
    try {
      final driverDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .get();

      if (driverDoc.exists) {
        final data = driverDoc.data() as Map<String, dynamic>?;
        if (mounted) {
          setState(() {
            _currentDriverName = data?['name'] ?? 'Şoför';
          });
        }
      }
    } catch (e) {
      print('[DriverPage] Driver name load error: $e');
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

  void _selectRoute(
    String routeId,
    List<dynamic>? stops,
    List<dynamic>? points,
    String? routeName,
  ) {
    debugPrint('[DriverPage] 📍 Rota seçimi:');
    debugPrint('  Route ID: $routeId');
    debugPrint('  🛑 Stops: ${stops?.length ?? 0} adet');
    debugPrint('  🛣️ Points (kayıtlı rota): ${points?.length ?? 0} adet');
    
    if (stops != null && stops.isNotEmpty) {
      debugPrint('[DriverPage] First stop: ${stops.first}');
    }

    // ⚠️ Uyarı: Points boş ise
    if (points == null || (points as List).isEmpty) {
      debugPrint(
        '[DriverPage] ⚠️ Uyarı: Rota parametrelerinde points bulunamadı (Fallback: düz çizgiler)',
      );
    }

    // Prevent stopping animation if re-selecting the same route
    if (_selectedRouteId == routeId) {
      // Just update visible info but keep animation state
      setState(() {
        _selectedStops = stops ?? [];
        _routePoints = points ?? [];
      });
      return;
    }

    setState(() {
      _selectedRouteId = routeId;
      _selectedRouteName = routeName;
      _selectedStops = stops ?? [];
      _routePoints = points ?? [];
      _selectedPassengerId = null;
      _selectedPassengerName = null;
      _showChat = false;
      // Clear cache on route change
      _cachedPolylinePoints = [];
      _cachedInitialPoints = [];
      // Reset any running animation when a new route is selected
      _stopRouteAnimation();
    });

    // Load route owner ID for live_locations permission
    _loadRouteDetails(routeId);

    // Show passengers dialog
    if (stops != null && stops.isNotEmpty) {
      // Extract passenger stops (exclude driver)
      final passengerStops = stops.whereType<Map<String, dynamic>>().where(
        (stop) => stop['id'] != null && stop['id'] != _uid,
      ).toList();

      debugPrint('[DriverPage] Yolcu listesi: ${passengerStops.length} yolcu bulundu');

      if (passengerStops.isNotEmpty) {
        // Show dialog with passenger list
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Rota Yolcuları'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${passengerStops.length} yolcu bu rotada.',
                        style: const TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 16),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            children: passengerStops.map((stop) {
                              final passengerId = stop['id'] as String?;
                              final passengerName = stop['name'] as String? ?? 'Yolcu';

                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    backgroundColor: Colors.blue,
                                    radius: 16,
                                    child: const Icon(
                                      Icons.person,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                  title: Text(
                                    passengerName,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'ID: ${passengerId?.substring(0, passengerId.length.clamp(0, 8)) ?? 'N/A'}...',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.chat_bubble,
                                      color: Colors.green,
                                      size: 20,
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context); // Close dialog
                                      _selectPassenger(passengerId ?? '', passengerName);
                                    },
                                    tooltip: 'Mesaj Gönder',
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Kapat'),
                  ),
                ],
              ),
            );
          }
        });
      }
    }
  }

  Future<void> _loadRouteDetails(String routeId) async {
    try {
      
      final routeDoc = await FirebaseFirestore.instance
          .collection('routes')
          .doc(routeId)
          .get();
      
      if (routeDoc.exists) {
        
        final data = routeDoc.data() as Map<String, dynamic>?;
        
        setState(() {
          _currentRouteOwnerId = data?['owner_id'];
          _currentRouteUserIds = List<String>.from(data?['user_ids'] ?? []);
        });
      } else {
        debugPrint('[DriverPage] ❌ Rota bulunamadı (dokument yok): $routeId');
      }
    } on FirebaseException catch (e) {
      debugPrint('[DriverPage] 🔴 Firebase Permission Hatası: ${e.code}');
      debugPrint('[DriverPage]    Mesaj: ${e.message}');
      debugPrint('[DriverPage]    Detay: ${e.plugin}');
      if (e.code == 'permission-denied') {
        debugPrint('[DriverPage] ⚠️ İzin Reddedildi! Firestore kurallarını kontrol edin.');
        debugPrint('[DriverPage]    Dokument: routes/$routeId');
        debugPrint('[DriverPage]    Kullanıcı UID: $_uid');
      }
    } catch (e) {
      debugPrint('[DriverPage] ❌ Rota detayları yüklenirken hata: $e');
      debugPrint('[DriverPage]    Hata türü: ${e.runtimeType}');
    }
  }

  void _selectPassenger(String passengerId, String passengerName) {
    
    setState(() {
      _selectedPassengerId = passengerId;
      _selectedPassengerName = passengerName;
      _showChat = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$passengerName ile mesajlaşabilirsiniz'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // Convert Firestore stop objects to LatLngs (supports GeoPoint or lat/lon fields)
  List<LatLng> _stopsToLatLngs(List<dynamic> stops) {
    return stops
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
              return LatLng((lat as num).toDouble(), (lon as num).toDouble());
            }
          } catch (_) {}
          return null;
        })
        .whereType<LatLng>()
        .toList();
  }

  List<String> _extractPassengerIdsFromStops(List<dynamic> stops) {
    return stops
        .whereType<Map<String, dynamic>>()
        .map((stop) {
          final id = stop['id'] ?? stop['userId'] ?? stop['passengerId'] ?? '';
          return id.toString();
        })
        .where((id) => id.isNotEmpty && id != _uid)
        .toSet()
        .toList();
  }

  List<_PassengerStopInfo> _extractPassengerStops(List<dynamic> stops) {
    return stops
        .whereType<Map<String, dynamic>>()
        .map((stop) {
          final passengerId =
              (stop['id'] ?? stop['userId'] ?? stop['passengerId'] ?? '')
                  .toString();
          if (passengerId.isEmpty || passengerId == _uid) {
            return null;
          }

          LatLng? pos;
          final p = stop['position'];
          if (p is GeoPoint) {
            pos = LatLng(p.latitude, p.longitude);
          } else {
            final lat = stop['lat'];
            final lon = stop['lon'];
            if (lat != null && lon != null) {
              pos = LatLng((lat as num).toDouble(), (lon as num).toDouble());
            }
          }

          if (pos == null) {
            return null;
          }

          final stopName =
              (stop['stationName'] ??
                      stop['stopName'] ??
                      stop['durakName'] ??
                      stop['name'] ??
                      'Durak')
                  .toString();

          return _PassengerStopInfo(
            passengerId: passengerId,
            stopName: stopName,
            position: pos,
          );
        })
        .whereType<_PassengerStopInfo>()
        .toList();
  }

  Future<void> _checkStopArrivalNotifications(LatLng currentPos) async {
    if (_selectedRouteId == null || _isArrivalCheckRunning) {
      return;
    }

    _isArrivalCheckRunning = true;
    final distance = const Distance();

    try {
      final passengerStops = _extractPassengerStops(_selectedStops);
      for (final stop in passengerStops) {
        if (_notifiedStopPassengerIds.contains(stop.passengerId)) {
          continue;
        }

        final distMeters = distance(currentPos, stop.position);
        if (distMeters <= _arrivalRadiusMeters) {
          // 🔔 Haptic feedback tetikle
          await HapticFeedback.mediumImpact();

          await _routeSessionService.notifyPassengerStopArrived(
            routeId: _selectedRouteId!,
            passengerUserId: stop.passengerId,
            stopName: stop.stopName,
          );
          _notifiedStopPassengerIds.add(stop.passengerId);

          debugPrint('[DriverPage] ✅ Durak bildirim gönderildi: ${stop.stopName}');
        }
      }
    } catch (e) {
      debugPrint('[DriverPage] Stop arrival notification error: $e');
    } finally {
      _isArrivalCheckRunning = false;
    }
  }

  Future<void> _prepareAnimPath() async {
    // ✅ Kayıtlı rotayı tercih et (OSRM hesaplaması YOK)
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
        debugPrint(
          '[DriverPage] ✅ Kayıtlı rota kullanıldı: ${polylinePoints.length} nokta',
        );
        return;
      }
    }

    // Fallback: Stops arası düz çizgiler
    _animPath = _stopsToLatLngs(_selectedStops);
    debugPrint(
      '[DriverPage] ⚠️ Fallback: Stops arası düz çizgiler (${_selectedStops.length} stop)',
    );
  }

  void _startRouteAnimation() async {
    if (_isAnimating || _selectedStops.length < 2 || _selectedRouteId == null) {
      debugPrint('[DriverPage] ❌ Animasyon başlatılmadı:');
      debugPrint('   _isAnimating: $_isAnimating');
      debugPrint('   stops count: ${_selectedStops.length}');
      debugPrint('   selectedRouteId: $_selectedRouteId');
      return;
    }

    final passengerIds = _extractPassengerIdsFromStops(_selectedStops);
    _notifiedStopPassengerIds.clear();
    try {
      await _routeSessionService.startRoute(
        routeId: _selectedRouteId!,
        driverUid: _uid,
        passengerUserIds: passengerIds,
        routeName: _selectedRouteName ?? 'Servis',
      );
    } catch (e) {
      debugPrint('[DriverPage] Route session start notification error: $e');
    }

    await _prepareAnimPath();
    if (_animPath.length < 2) {
      debugPrint(
        '[DriverPage] ❌ Animasyon path yetersiz: ${_animPath.length} nokta',
      );
      return;
    }

    _animIndex = 0;
    setState(() {
      _isAnimating = true;
      _animatingPos = _animPath.first;
      _pauseTicks = 0;
    });
    
    // Debug: animasyon path'i
    debugPrint('[DriverPage] 🎬 Animasyon başladı:');
    debugPrint('   Path length: ${_animPath.length} nokta');
    debugPrint('   İlk nokta: ${_animPath.first}');
    debugPrint('   Son nokta: ${_animPath.last}');
    
    // push initial position to map immediately
    _liveVehiclePos.value = _animPath.first;

    // Create/update live_locations document in Firestore
    try {
      
      await FirebaseFirestore.instance
          .collection('live_locations')
          .doc(_uid)
          .set({
            'driver_id': _uid,
            'routeId': _selectedRouteId,
            'position': GeoPoint(
              _animPath.first.latitude,
              _animPath.first.longitude,
            ),
            'owner_id': _currentRouteOwnerId ?? _uid, // Use route owner, fallback to driver
            'user_ids': _currentRouteUserIds, // Add user IDs for permission
            'timestamp': FieldValue.serverTimestamp(),
          }).then((_) {
            debugPrint('[DriverPage] ✅ live_locations başarıyla oluşturuldu');
          }).catchError((e) {
            debugPrint('[DriverPage] 🔴 live_locations oluşturma hatası: $e');
            if (e is FirebaseException) {
              debugPrint('[DriverPage]    Kod: ${e.code}');
              debugPrint('[DriverPage]    Mesaj: ${e.message}');
              if (e.code == 'permission-denied') {
                debugPrint('[DriverPage]    💡 İpucu: live_locations/$_uid yazma izni yok');
                debugPrint('[DriverPage]    Firestore güvenlik kurallarını kontrol edin');
                debugPrint('[DriverPage]    Örnek kural:');
                debugPrint('[DriverPage]    allow write: if request.auth.uid == resource.id;');
              }
            }
          });
    } catch (e) {
      debugPrint('[DriverPage] ❌ live_locations oluşturma exception: $e');
    }

    final distance = const Distance();
    // Movement update interval and speed tuning for 60 km/h
    const tick = Duration(milliseconds: 400);
    const metersPerTick = 6.67; // 60 km/h = 16.67 m/s, 400ms tick = 6.67m

    _animTimer?.cancel();
    _animTimer = Timer.periodic(tick, (t) async {
      if (_animIndex >= _animPath.length - 1) {
        // Arrived at end
        _stopRouteAnimation(finished: true);
        return;
      }

      // If paused at a stop, count down ticks without moving
      if (_pauseTicks > 0) {
        _pauseTicks -= 1;
        // no full rebuild; map listens via ValueNotifier
        return;
      }

      final from = _animatingPos ?? _animPath[_animIndex];
      final to = _animPath[_animIndex + 1];
      final d = distance(from, to);
      if (d <= metersPerTick) {
        // Snap to next point
        _animIndex += 1;
        _animatingPos = to;
      } else {
        // Move towards next point by linear interpolation
        final frac = metersPerTick / d;
        final lat = from.latitude + (to.latitude - from.latitude) * frac;
        final lon = from.longitude + (to.longitude - from.longitude) * frac;
        _animatingPos = LatLng(lat, lon);
      }

      // If we're near a stop, simulate a brief dwell (even shorter)
      final stops = _stopsToLatLngs(_selectedStops);
      for (final s in stops) {
        if (distance(_animatingPos!, s) < 25) {
          // within 25m
          // Pause briefly (reduced further)
          _pauseTicks = 1;
          break;
        }
      }

      // Update map live marker without rebuilding rest of the page
      _liveVehiclePos.value = _animatingPos;

      if (_animatingPos != null) {
        await _checkStopArrivalNotifications(_animatingPos!);
      }

      // Update Firestore live_locations with current position (every 5 ticks = ~2 seconds)
      _firebaseUpdateCounter++;
      if (_animatingPos != null && _firebaseUpdateCounter >= 5) {
        _firebaseUpdateCounter = 0;
        try {
          
          FirebaseFirestore.instance
              .collection('live_locations')
              .doc(_uid)
              .update({
                'driver_id': _uid, // Ensure driver_id is always present
                'routeId': _selectedRouteId,
                'position': GeoPoint(
                  _animatingPos!.latitude,
                  _animatingPos!.longitude,
                ),
                'owner_id': _currentRouteOwnerId ?? _uid, // Use route owner, fallback to driver
                'user_ids': _currentRouteUserIds, // Add user IDs for permission
                'timestamp': FieldValue.serverTimestamp(),
              }).then((_) {
                debugPrint('[DriverPage] ✅ live_locations başarıyla güncellendi');
              }).catchError((e) {
                debugPrint('[DriverPage] 🔴 live_locations güncelleme hatası: $e');
                if (e is FirebaseException) {
                  debugPrint('[DriverPage]    Kod: ${e.code}');
                  debugPrint('[DriverPage]    Mesaj: ${e.message}');
                  if (e.code == 'permission-denied') {
                    debugPrint('[DriverPage]    💡 İpucu: live_locations/$_uid yazma izni yok');
                    debugPrint('[DriverPage]    Firestore kurallarını kontrol edin');
                  }
                }
              });
        } catch (e) {
          debugPrint('[DriverPage] ❌ live_locations güncelleme exception: $e');
        }
      }
    });
  }

  void _stopRouteAnimation({bool finished = false}) {
    _animTimer?.cancel();
    _animTimer = null;
    setState(() {
      _isAnimating = false;
      _animatingPos = null;
      _animIndex = 0;
      _animPath = const [];
    });
    _firebaseUpdateCounter = 0;

    // Remove live_locations document when animation stops
    try {
      debugPrint('[DriverPage] 🗑️ live_locations dokumentu siliniyor...');
      FirebaseFirestore.instance
          .collection('live_locations')
          .doc(_uid)
          .delete()
          .then((_) {
            debugPrint('[DriverPage] ✅ live_locations başarıyla silindi');
          })
          .catchError((e) {
            debugPrint('[DriverPage] 🔴 live_locations silme hatası: $e');
            if (e is FirebaseException) {
              debugPrint('[DriverPage]    Kod: ${e.code}');
              if (e.code == 'permission-denied') {
                debugPrint('[DriverPage]    💡 İpucu: live_locations/$_uid silme izni yok');
              }
            }
          });
    } catch (e) {
      debugPrint('[DriverPage] ❌ live_locations silme exception: $e');
    }

    if (finished) {
      // 🔔 Fabrika varışı için güçlü haptic feedback
      HapticFeedback.heavyImpact();

      if (_selectedRouteId != null) {
        unawaited(
          _routeSessionService.completeRoute(routeId: _selectedRouteId!),
        );
        final passengerIds = _extractPassengerIdsFromStops(_selectedStops);
        unawaited(
          _routeSessionService.notifyFactoryArrived(
            routeId: _selectedRouteId!,
            passengerUserIds: passengerIds,
            routeName: _selectedRouteName,
          ),
        );
        debugPrint('[DriverPage] 🏭 Fabrikaya ulaşıldı - tüm yolculara bildirim gönderildi');
      }
      // Automatically complete the route without dialog
      _completeRoute();
    }
  }

  Future<void> _showFinishRouteDialog() async {
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rota Tamamlandı'),
        content: const Text('Rota tamamlandı olarak işaretlensin mi?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hayır'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Evet, Tamamla'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _completeRoute();
    }
  }

  Future<void> _completeRoute() async {
    if (_selectedRouteId == null) return;

    try {
      // 1. Add to routes_finished
      await FirebaseFirestore.instance.collection('routes_finished').add({
        'routeId': _selectedRouteId,
        'driverId': _uid,
        'owner_id': _uid,
        'completedAt': FieldValue.serverTimestamp(),
      });

      // 2. Check original route for is_collection
      final routeDoc = await FirebaseFirestore.instance
          .collection('routes')
          .doc(_selectedRouteId)
          .get();
      if (routeDoc.exists) {
        final data = routeDoc.data();
        final isCollection = data?['is_collection'] == true; // Fixed field name

        if (isCollection) {
          // ✅ Dağıtım rotası sadece stops'ları ters çevir
          // OSRM hesaplaması YAPILMIYOR - admin optimize etmesi gerekir
          final stops = List.from(data?['stops'] ?? []);
          final reversedStops = stops.reversed.toList();

          // Firestore'da zaten varsa noktaları al, yoksa boş bırak
          List<Map<String, dynamic>> calculatedPoints = [];
          final points = data?['points'] as List? ?? [];
          if (points.isNotEmpty) {
            // Noktaları olduğu gibi kaydet
            calculatedPoints = (points as List)
                .whereType<Map<String, dynamic>>()
                .toList();
            debugPrint(
              '[DriverPage] ✅ Orijinal points kullanıldı: ${calculatedPoints.length} nokta',
            );
          } else {
            debugPrint(
              '[DriverPage] ⚠️ Orijinal points bulunamadı. Admin tarafından manuel optimize tavsiye edilir.',
            );
          }

          final newRouteData = {
            'name': '${data?['name']} (Dağıtım)',
            'owner_id': _uid,
            'driver_id': _uid,
            'stops': reversedStops, // Use OSRM-optimized stop order
            'passenger_ids': reversedStops
                .map((stop) => stop['id']?.toString())
                .whereType<String>()
                .toList(),
            'points': calculatedPoints, // Save the calculated optimal path
            'is_collection': false, // Avoid loop
            'createdAt': FieldValue.serverTimestamp(),
            'routeIds': data?['routeIds'],
          };

          await FirebaseFirestore.instance
              .collection('routes')
              .add(newRouteData);

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Dağıtım rotası oluşturuldu. (Admin tarafından optimize tavsiye edilir)',
                ),
              ),
            );
          }
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Rota tamamlandı.')));
      }
    } catch (e) {
      debugPrint('Route completion error: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Hata: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sürücü Sayfası'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _signOut(context),
          ),
        ],
      ),
      // ✅ TEK SCROLL WİDGET - Tüm sayfa scroll edilir
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF00C6FF), Color(0xFF0072FF)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            children: [
              // 🟦 HARİTA — SABİT YÜKSEKLİKTE, SCROLL İLE KAYBOLUR
              // Live location stream - listen for driver's vehicle location and pass
              // it to the map so the vehicle is shown in real time.
              SizedBox(
                height: 360, // ✅ Sabit yükseklik (harita scroll ile kaybolacak)
                child: StreamBuilder<QuerySnapshot>(
                  // ✅ Animasyon sırasında stream'i devre dışı bırak (maliyeti azalt)
                  stream: _isAnimating
                      ? Stream<QuerySnapshot>.empty()
                      : FirebaseFirestore.instance
                          .collection('live_locations')
                          .where('driver_id', isEqualTo: _uid)
                          .snapshots()
                          .handleError((e) {
                            debugPrint('[DriverPage] 🔴 live_locations Stream Hatası: $e');
                            if (e is FirebaseException) {
                              debugPrint('[DriverPage]    Kod: ${e.code}');
                              debugPrint('[DriverPage]    Mesaj: ${e.message}');
                              if (e.code == 'permission-denied') {
                                debugPrint('[DriverPage]    💡 İpucu: live_locations okuma izni yok');
                              }
                            }
                          }),
                  builder: (context, liveSnap) {
                    if (liveSnap.hasError) {
                      debugPrint('[DriverPage] 🔴 live_locations snapshot hatası: ${liveSnap.error}');
                    }
                    
                    LatLng? livePos;
                    if (liveSnap.hasData && liveSnap.data!.docs.isNotEmpty) {
                      final doc = liveSnap.data!.docs.first;
                      final data = doc.data() as Map<String, dynamic>;
                      final pos = data['position'];
                      if (pos != null && pos is GeoPoint) {
                        livePos = LatLng(pos.latitude, pos.longitude);
                      }
                    }

                    // Convert route points to LatLng for the polyline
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

                    // Safely compute initial points and map center to avoid
                    // calling `.first` on an empty iterable (which throws).
                    // Support both old format (position: GeoPoint) and new format (lat/lon).
                    // ✅ Cache to prevent rebuild flicker
                    if (_selectedStops.isNotEmpty &&
                        _cachedInitialPoints.isEmpty) {
                      _cachedInitialPoints = _selectedStops
                          .whereType<Map<String, dynamic>>()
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
                    }
                    final initialPoints = _cachedInitialPoints;

                    debugPrint(
                      '[DriverPage.SharedMap] initialPoints count: ${initialPoints.length}',
                    );

                    // ✅ Animasyon sırasında lokal konumu tercih et (Firestore'dan oku değil)
                    LatLng? computedCenter;
                    if (_isAnimating && _animatingPos != null) {
                      // Animasyon sırasında lokal animasyonu göster
                      computedCenter = _animatingPos;
                    } else if (livePos != null) {
                      // Hareketsiz: Firestore'dan okunan konumu göster
                      computedCenter = livePos;
                    } else if (initialPoints.isNotEmpty) {
                      // Fallback: İlk durağı göster
                      computedCenter = initialPoints.first;
                    } else {
                      computedCenter = null;
                    }

                    // If we are not animating, push Firestore live position
                    if (!_isAnimating) {
                      _liveVehiclePos.value = livePos;
                    }

                    return ValueListenableBuilder<LatLng?>(
                      valueListenable: _liveVehiclePos,
                      builder: (_, currentPos, __) {
                        return Stack(
                          children: [
                            SharedMap(
                              key: _mapKey,
                              initialPoints: initialPoints,
                              initialPolylinePoints:
                                  routePolylinePoints.isNotEmpty
                                  ? routePolylinePoints
                                  : null,
                              autoCalculateRoute:
                                  false, // ✅ OSRM hesaplamasını kapat - kayıtlı rotalar kullan
                              // Avoid recentering during animation to prevent flicker
                              initialCenter: _isAnimating
                                  ? null
                                  : computedCenter,
                              livePosition: currentPos,
                            ),
                            // Chat toggle button
                            if (_selectedPassengerId != null)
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
                                  label: Text(
                                    _showChat ? 'Chat Kapat' : 'Chat Aç',
                                  ),
                                  backgroundColor: _showChat
                                      ? Colors.orange
                                      : Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),

              // 🟦 ROTA LİSTESİ VE SÜRÜCÜ BİLGİSİ
              // ✅ Expanded YOK - Column içinde normal widget
              FutureBuilder<DocumentSnapshot>(
                future: _userDocFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  
                  if (snapshot.hasError) {
                    debugPrint('[DriverPage] 🔴 Kullanıcı Future hatası: ${snapshot.error}');
                    return Center(
                      child: Text(
                        'Hata: ${snapshot.error}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    );
                  }
                  
                  if (!snapshot.hasData || !snapshot.data!.exists) {
                    debugPrint('[DriverPage] ⚠️ Kullanıcı dokümanı bulunamadı: $_uid');
                    return const Center(
                      child: Text('Kullanıcı verisi bulunamadı.'),
                    );
                  }

                  final data = snapshot.data!.data() as Map<String, dynamic>;
                  final name = data['name'] ?? '';

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 12.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_selectedStops.length >= 2)
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: _isAnimating
                                      ? _stopRouteAnimation
                                      : _startRouteAnimation,
                                  icon: Icon(
                                    _isAnimating
                                        ? Icons.stop_circle
                                        : Icons.play_circle_fill,
                                  ),
                                  label: Text(
                                    _isAnimating ? 'Durdur' : 'Rota Başlat',
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _isAnimating
                                        ? Colors.redAccent
                                        : Colors.green,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        if (_selectedStops.length >= 2)
                          const SizedBox(height: 8),

                        // 🟦 Mesajlaşma Bölümü (seçili yolcu varsa) — Rota butonunun hemen altında
                        if (_showChat && _selectedPassengerId != null)
                          Card(
                            elevation: 3,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.chat_bubble,
                                        color: Colors.green,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _selectedPassengerName ?? 'Yolcu',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    height: 240,
                                    child: ChatPanel(
                                      routeId: _selectedRouteId ?? '',
                                      otherUserId: _selectedPassengerId ?? '',
                                      otherUserName:
                                          _selectedPassengerName ?? 'Yolcu',
                                      currentUserRole: 'driver',
                                      currentUserName: _currentDriverName,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        Card(
                          elevation: 4,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Row(
                              children: [
                                const Icon(Icons.person, color: Colors.blue),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Mevcut Rotalar',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // ✅ shrinkWrap + NeverScrollableScrollPhysics - Ana scroll'a izin ver
                        StreamBuilder<QuerySnapshot>(
                          stream: _routesStream.handleError((e) {
                            debugPrint('[DriverPage] 🔴 Rotalar Stream (builder) Hatası: $e');
                            if (e is FirebaseException) {
                              debugPrint('[DriverPage]    Kod: ${e.code}');
                              if (e.code == 'permission-denied') {
                                debugPrint('[DriverPage]    💡 İpucu: routes koleksiyonuna erişim izni yok');
                              }
                            }
                          }),
                          builder: (context, routeSnap) {
                            if (routeSnap.hasError) {
                              debugPrint('[DriverPage] 🔴 Rotalar snapshot hatası: ${routeSnap.error}');
                              return Center(
                                child: Text(
                                  'Hata: ${routeSnap.error}',
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              );
                            }
                            
                            if (routeSnap.connectionState ==
                                ConnectionState.waiting) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }

                            // Filter routes: driver_id == uid OR documentId in routeIds
                            final routeIdSet = <String>{};
                            final routeIds = data['routeIds'] as List<dynamic>?;
                            if (routeIds != null) {
                              routeIdSet.addAll(routeIds.whereType<String>());
                            }

                            final filteredDocs = (routeSnap.data?.docs ?? [])
                                .where((doc) {
                                  final docData =
                                      doc.data() as Map<String, dynamic>;
                                  final driverId =
                                      docData['driver_id'] as String?;
                                  final isDriver = driverId == _uid;
                                  final isInRouteIds = routeIdSet.contains(
                                    doc.id,
                                  );
                                  
                                  return isDriver || isInRouteIds;
                                })
                                .toList();

                            if (filteredDocs.isEmpty) {
                              return const Center(
                                child: Text(
                                  'Rota bulunamadı.',
                                  style: TextStyle(color: Colors.white70),
                                ),
                              );
                            }

                            final allRoutes = filteredDocs.toList();
                            allRoutes.sort((a, b) {
                              final aData = a.data() as Map<String, dynamic>;
                              final bData = b.data() as Map<String, dynamic>;
                              final aCreatedAt =
                                  aData['createdAt'] as Timestamp?;
                              final bCreatedAt =
                                  bData['createdAt'] as Timestamp?;

                              if (aCreatedAt == null && bCreatedAt == null) {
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
                              itemCount: allRoutes.length,
                              itemBuilder: (context, index) {
                                final routeDoc = allRoutes[index];
                                final routeData =
                                    routeDoc.data() as Map<String, dynamic>;
                                final routeId = routeDoc.id;

                                final name =
                                    routeData['name'] as String? ??
                                    'İsimsiz Rota';
                                final stopsList =
                                    routeData['stops'] as List? ?? [];
                                final stops = stopsList.length;
                                final isSelected = _selectedRouteId == routeId;

                                // Get passengers from stops
                                final passengerStops = (stopsList as List)
                                    .whereType<Map<String, dynamic>>()
                                    .where(
                                      (s) => s['id'] != null && s['id'] != _uid,
                                    )
                                    .toList();

                                return Card(
                                  elevation: isSelected ? 4 : 2,
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 6.0,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  color: isSelected
                                      ? Colors.blue.shade100
                                      : Colors.white,
                                  child: ExpansionTile(
                                    leading: Icon(
                                      Icons.route,
                                      color: Colors.blue.shade600,
                                      size: 20,
                                    ),
                                    title: Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: Row(
                                      children: [
                                        Icon(
                                          Icons.location_on,
                                          size: 12,
                                          color: Colors.orange.shade600,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${passengerStops.length} durak · ${passengerStops.length} yolcu',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                    onExpansionChanged: (expanded) {
                                      if (expanded) {
                                        final pointsList =
                                            routeData['points'] as List? ?? [];
                                        _selectRoute(
                                          routeId,
                                          stopsList,
                                          pointsList,
                                          name,
                                        );
                                      }
                                    },
                                    children: [
                                      if (isSelected &&
                                          passengerStops.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.all(12.0),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'Alınacak Yolcular',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              ...passengerStops.asMap().entries.map((
                                                entry,
                                              ) {
                                                final idx = entry.key;
                                                final stop = entry.value;

                                                // Exclude last stop if it's likely the destination (and we have multiple stops)
                                                // Assuming simple list: Start, Stop1, Stop2, End
                                                if (passengerStops.length > 1 &&
                                                    idx ==
                                                        passengerStops.length -
                                                            1) {
                                                  return const SizedBox.shrink();
                                                }

                                                final passengerId =
                                                    stop['id'] as String?;
                                                // final passengerName = stop['name'] ?? 'Yolcu';

                                                if (passengerId == null)
                                                  return const SizedBox.shrink();

                                                return FutureBuilder<
                                                  DocumentSnapshot
                                                >(
                                                  future: FirebaseFirestore
                                                      .instance
                                                      .collection('users')
                                                      .doc(passengerId)
                                                      .get(),
                                                  builder: (context, userSnap) {
                                                    String displayName =
                                                        'Yolcu';
                                                    final assignedStopName =
                                                        (stop['stationName'] ??
                                                                stop['stopName'] ??
                                                                stop['durakName'] ??
                                                                stop['name'] ??
                                                                'Belirtilmemiş durak')
                                                            .toString();

                                                    if (userSnap.hasData &&
                                                        userSnap.data!.exists) {
                                                      final uData =
                                                          userSnap.data!.data()
                                                              as Map<
                                                                String,
                                                                dynamic
                                                              >;
                                                      displayName =
                                                          uData['name'] ??
                                                          'Yolcu';
                                                    } else if (stop['passengerName'] !=
                                                        null) {
                                                      displayName =
                                                          stop['passengerName'];
                                                    }

                                                    return Card(
                                                      margin:
                                                          const EdgeInsets.only(
                                                            bottom: 8,
                                                          ),
                                                      child: ListTile(
                                                        dense: true,
                                                        leading: CircleAvatar(
                                                          backgroundColor:
                                                              Colors.blue,
                                                          radius: 16,
                                                          child: const Icon(
                                                            Icons.person,
                                                            size: 16,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                        title: Text(
                                                          displayName,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                        subtitle: Text(
                                                          '📍 $assignedStopName',
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .black87,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                              ),
                                                        ),
                                                        trailing: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            PopupMenuButton<String>(
                                                              icon: const Icon(
                                                                Icons.notifications_active,
                                                                color: Colors.orange,
                                                                size: 20,
                                                              ),
                                                              tooltip: 'Hızlı Mesaj Gönder',
                                                              onSelected: (value) async {
                                                                try {
                                                                  await _driverNotificationService.sendNotification(
                                                                    passengerId,
                                                                    value,
                                                                  );
                                                                  if (mounted) {
                                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                                      SnackBar(
                                                                        content: Text('$displayName\'a bildirim gönderildi'),
                                                                        duration: const Duration(seconds: 2),
                                                                      ),
                                                                    );
                                                                  }
                                                                } catch (e) {
                                                                  if (mounted) {
                                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                                      const SnackBar(
                                                                        content: Text('Bildirim gönderilemedi'),
                                                                        backgroundColor: Colors.red,
                                                                      ),
                                                                    );
                                                                  }
                                                                }
                                                              },
                                                              itemBuilder: (context) => [
                                                                const PopupMenuItem<String>(
                                                                  value: '🚗 Yaklaşıyorum',
                                                                  child: Text('🚗 Yaklaşıyorum'),
                                                                ),
                                                                const PopupMenuItem<String>(
                                                                  value: '📍 Durağa Geldim',
                                                                  child: Text('📍 Durağa Geldim'),
                                                                ),
                                                                const PopupMenuItem<String>(
                                                                  value: '⏰ Bekliyorum',
                                                                  child: Text('⏰ Bekliyorum'),
                                                                ),
                                                              ],
                                                            ),
                                                            IconButton(
                                                              icon: const Icon(
                                                                Icons.chat_bubble,
                                                                color: Colors.green,
                                                                size: 20,
                                                              ),
                                                              onPressed: () {
                                                                _selectPassenger(
                                                                  passengerId,
                                                                  displayName,
                                                                );
                                                                setState(() {
                                                                  _showChat = true;
                                                                });
                                                              },
                                                              tooltip:
                                                                  'Mesaj Gönder',
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                );
                                              }).toList(),
                                            ],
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
      ),
    );
  }

  /// Build a stream that combines routes where:
  /// 1. driver_id == uid (driver is assigned to the route)
  /// 2. OR the route ID is in user's routeIds array (route is assigned to user)
  Stream<QuerySnapshot> _buildRoutesStream(
    String uid,
    List<dynamic>? routeIds,
  ) {
    // Query routes where the driver is assigned.
    return FirebaseFirestore.instance
        .collection('routes')
        .where('driver_id', isEqualTo: uid)
        .snapshots();
  }
}

class _PassengerStopInfo {
  const _PassengerStopInfo({
    required this.passengerId,
    required this.stopName,
    required this.position,
  });

  final String passengerId;
  final String stopName;
  final LatLng position;
}

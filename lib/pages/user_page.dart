// ignore_for_file: use_build_context_synchronously, avoid_print, deprecated_member_use, unused_field, unused_element, unused_import, unused_local_variable

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../models/app_notification.dart';
import '../models/personalized_eta_state.dart';
import '../services/in_app_notification_service.dart';
import '../services/personalized_eta_service.dart';
import '../services/driver_notification_service.dart';
import '../models/driver_notification.dart';
import '../widgets/user/route_list_item.dart';
import '../widgets/user/driver_info_card.dart';
import '../widgets/user/stop_eta_list.dart';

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
  List<String> _cachedPointLabels = [];

  // ValueNotifiers for optimized updates
  final ValueNotifier<LatLng?> _vehiclePositionNotifier = ValueNotifier(null);
  final ValueNotifier<String> _etaTextNotifier = ValueNotifier(
    "Araç bekleniyor...",
  );
  final ValueNotifier<PersonalizedEtaState?> _etaStateNotifier = ValueNotifier(
    null,
  );
  final ValueNotifier<Set<String>> _activeRoutesNotifier = ValueNotifier({});
  late final PersonalizedEtaService _personalizedEtaService;
  final InAppNotificationService _notificationService =
      InAppNotificationService();
  final DriverNotificationService _driverNotificationService =
      DriverNotificationService();
  StreamSubscription<PersonalizedEtaState>? _personalizedEtaSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _notificationSubscription;
  final Set<String> _seenNotificationIds = <String>{};
  final ValueNotifier<List<AppNotification>> _notificationListNotifier =
      ValueNotifier(<AppNotification>[]);
  final ValueNotifier<int> _unreadCountNotifier = ValueNotifier(0);
  bool _usePersonalizedEta = false;

  // Fix: Cache Stream to prevent rebuild loops
  late Stream<DocumentSnapshot> _userDataStream;
  Stream<QuerySnapshot>? _userRoutesStream;

  @override
  void initState() {
    super.initState();
    _rtaCalculator = RTACalculator();
    _personalizedEtaService = PersonalizedEtaService(
      rtaCalculator: _rtaCalculator,
    );
    _loadMyLocation();
    _loadCurrentUserName();
    _startActiveRoutesListener();
    _startNotificationListener();

    // Initialize Stream
    _userDataStream = FirebaseFirestore.instance
        .collection('users')
        .doc(FirebaseAuth.instance.currentUser!.uid)
        .snapshots();
  }

  void _startNotificationListener() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _notificationSubscription?.cancel();
    _notificationSubscription = _notificationService.watchAll(uid).listen((
      snap,
    ) {
      final allNotifications =
          snap.docs.map(AppNotification.fromDoc).toList(growable: false)
            ..sort((a, b) {
              final aMs = a.createdAt?.millisecondsSinceEpoch ?? 0;
              final bMs = b.createdAt?.millisecondsSinceEpoch ?? 0;
              return bMs.compareTo(aMs);
            });
      _notificationListNotifier.value = allNotifications;
      _unreadCountNotifier.value = allNotifications
          .where((n) => !n.read)
          .length;

      for (final doc in snap.docs) {
        if (_seenNotificationIds.contains(doc.id)) {
          continue;
        }

        final data = doc.data();
        final isRead = data['read'] == true;
        if (isRead) {
          continue;
        }

        _seenNotificationIds.add(doc.id);
        final message = (data['message'] ?? 'Bildirim').toString();
        final type = (data['type'] ?? '').toString();

        // 🔔 Haptic feedback
        if (type == 'factory_arrived') {
          HapticFeedback.heavyImpact();
        } else if (type == 'my_stop_arrived') {
          HapticFeedback.mediumImpact();
        } else {
          HapticFeedback.lightImpact();
        }

        if (mounted) {
          final icon = type == 'factory_arrived'
              ? '🏭'
              : type == 'my_stop_arrived'
              ? '📍'
              : '🔔';

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$icon $message'),
              duration: const Duration(seconds: 3),
              backgroundColor: type == 'factory_arrived'
                  ? Colors.orange.shade700
                  : Colors.blue.shade600,
              action: SnackBarAction(
                label: 'Kapat',
                textColor: Colors.white,
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                },
              ),
            ),
          );
        }
      }
    });
  }

  void _startPersonalizedEta(String routeId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return;
    }

    _personalizedEtaSubscription?.cancel();
    _usePersonalizedEta = true;
    _etaStateNotifier.value = PersonalizedEtaState.waiting(
      'Rota verisi hazırlanıyor...',
    );

    _personalizedEtaSubscription = _personalizedEtaService
        .watch(routeId: routeId, userId: uid)
        .listen((state) {
          if (!mounted) return;

          _etaStateNotifier.value = state;
          _etaDistanceKm = state.distanceKm;
          _etaMinutes = state.etaMinutes;
          _etaTextNotifier.value = state.text;
        }, onError: (error) { /* ignore for now */ });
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
          final userData = userDoc.data();
          if (mounted) {
            setState(() {
              _currentUserName = userData?['name'] ?? 'Yolcu';
            });
          }
        }
    } catch (e) {
      // ignore errors silently
    }
  }

  Future<void> _loadMyLocation() async {
    // Try to get device location first
    try {
      final pos = await LocationService().getLocation();

      if (!mounted) return;

      if (pos != null) {
        setState(() {
          _myLocation = LatLng(pos.latitude, pos.longitude);
          _loadingLocation = false;
        });
        return;
      }
    } catch (e) {
      // debugPrint('LocationService error: $e');
    }

    // Fallback: Get user's stop location from Firestore
    try {
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      if (currentUserId == null) {
        setState(() => _loadingLocation = false);
        return;
      }

      // Get user's document to find their stop location
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUserId)
          .get();

      if (!mounted) return;

      if (userDoc.exists) {
        final userData = userDoc.data();
        final routeIds = (userData?['routeIds'] as List?)?.cast<String>() ?? [];

        // Try to find user's stop in any route
        for (final routeId in routeIds) {
          final routeDoc = await FirebaseFirestore.instance
              .collection('routes')
              .doc(routeId)
              .get();

          if (routeDoc.exists) {
            final routeData = routeDoc.data();
            final stops =
                (routeData?['stops'] as List?)?.cast<Map<String, dynamic>>() ??
                [];

            // Find user's stop
            final userStop = stops.firstWhere(
              (stop) => stop['id'] == currentUserId,
              orElse: () => {},
            );

            if (userStop.isNotEmpty) {
              final position = userStop['position'];

              if (position is GeoPoint) {
                setState(() {
                  _myLocation = LatLng(position.latitude, position.longitude);
                  _loadingLocation = false;
                });
                return;
              }
            }
          }
        }
      }

      setState(() => _loadingLocation = false);
    } catch (e) {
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
    // route selected (silent)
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
              final data = doc.data();
              if (mounted) {
                setState(() {
                  _selectedDriverName = data?['name'] ?? 'Sürücü';
                });
              }
            }
          })
          .catchError((e) { /* ignore */ });
    }

    // Cache initial points (Start + User Stop + End) to avoid rebuilds
    try {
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
                return LatLng((lat as num).toDouble(), (lon as num).toDouble());
              }
            } catch (_) {}
            return null;
          })
          .whereType<LatLng>()
          .toList();

      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      final userStops = _selectedStops
          .whereType<Map<String, dynamic>>()
          .where((stop) => stop['id'] == currentUserId)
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

      _cachedInitialPoints = <LatLng>{
        if (allStops.isNotEmpty) allStops.first,
        ...userStops,
        if (allStops.length > 1) allStops.last,
      }.toList();

      // Generate labels for the points
      _cachedPointLabels.clear();
      final startPos = allStops.isNotEmpty ? allStops.first : null;
      final endPos = allStops.length > 1 ? allStops.last : null;
      final userPos = userStops.isNotEmpty ? userStops.first : null;

      for (final p in _cachedInitialPoints) {
        if (userPos != null && p == userPos) {
          _cachedPointLabels.add('Durağım');
        } else if (startPos != null && p == startPos) {
          _cachedPointLabels.add('Başlangıç');
        } else if (endPos != null && p == endPos) {
          _cachedPointLabels.add('Bitiş');
        } else {
          _cachedPointLabels.add('Durak');
        }
      }
    } catch (e) {
      _cachedInitialPoints = [];
      _cachedPointLabels = [];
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

    // Pre-calculate polyline points to avoid doing it in build or StreamBuilder
    try {
      if (points != null && points.isNotEmpty) {
        _cachedPolylinePoints = points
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
      } else {
        _cachedPolylinePoints = [];
      }
    } catch (e) {
      _cachedPolylinePoints = [];
    }

    // Clear previous live state
    _vehiclePositionNotifier.value = null;
    _etaTextNotifier.value = "Hesaplanıyor...";

    // Start periodic ETA updates when a route is selected
    _startEtaTimer();
    _startPersonalizedEta(routeId);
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
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    // querying live_locations for arrival time

    try {
      final String uid = FirebaseAuth.instance.currentUser!.uid;
      final liveLocationSnap = await FirebaseFirestore.instance
          .collection('live_locations')
          .where('routeId', isEqualTo: _selectedRouteId)
          .where('user_ids', arrayContains: currentUserId)
          .limit(1)
          .get();

      // live_locations query finished
      if (liveLocationSnap.docs.isNotEmpty) {
        final data = liveLocationSnap.docs.first.data();
        final pos = data['position'];
        if (pos != null && pos is GeoPoint) {
          targetLocation = LatLng(pos.latitude, pos.longitude);
          locationSource = 'Araç Konumu';
          // live vehicle position found
        }
      }
    } catch (e) {
      // live_locations query error
    }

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
    // ETA timer started
    _etaTimer?.cancel();
    _liveLocationSubscription?.cancel();
    _rtaCalculator.clearPositionHistory();

    // Hemen ilk ETA hesapla
    _updateEta();

    // Live location değişikliklerini dinle ve hemen ETA güncelle
    final currentUserUid = FirebaseAuth.instance.currentUser?.uid;
    // suppress debug: current user and selected route
    if (currentUserUid == null) return;

    // opening live_locations stream
    _liveLocationSubscription = FirebaseFirestore.instance
        .collection('live_locations')
        .where('routeId', isEqualTo: _selectedRouteId)
        .where('user_ids', arrayContains: currentUserUid)
        .snapshots()
        .listen(
          (snapshot) {
            // live_locations snapshot received
            // print('[UserPage] 📡 Live location snapshot geldi (${snapshot.docs.length} doc)');
            if (snapshot.docs.isNotEmpty) {
              final data = snapshot.docs.first.data();
              final pos = data['position'];
              // print('[UserPage] ✅ Position data alındı: $pos');
              if (pos != null && pos is GeoPoint) {
                final newPos = LatLng(pos.latitude, pos.longitude);

                // Update notifier instead of setState
                // Check if changed to avoid unnecessary notifies (though ValueNotifier does this check mostly)
                if (_vehiclePositionNotifier.value != newPos) {
                  _vehiclePositionNotifier.value = newPos;
                  _currentLiveVehiclePos =
                      newPos; // Keep local sync for calculations

                  // Trigger ETA update
                  _updateEta();
                }
              }
            }
          },
          onError: (error) { /* live location stream error */ },
        );

    // Periyodik güncelleme (fallback, 3 saniyede bir)
    _etaTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _updateEta();
    });
  }

  void _stopEtaTimer() {
    _etaTimer?.cancel();
    _liveLocationSubscription?.cancel();
    _liveLocationSubscription = null;
    _vehiclePositionNotifier.value = null;
    _usePersonalizedEta = false;
    _etaStateNotifier.value = null;
    _personalizedEtaSubscription?.cancel();
    _personalizedEtaService.stop();
  }

  // --- Global Route Status Listener (Optimized) ---
  StreamSubscription<QuerySnapshot>? _activeRoutesSubscription;

  void _startActiveRoutesListener() {
    final currentUserUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserUid == null) return;

    _activeRoutesSubscription?.cancel();
    final String uid = FirebaseAuth.instance.currentUser!.uid;
    _activeRoutesSubscription = FirebaseFirestore.instance
      .collection('live_locations')
      .where('user_ids', arrayContains: currentUserUid)
      .snapshots()
      .listen((snapshot) {
          final newActiveIds = snapshot.docs
              .map(
                (d) =>
                    (d.data())['routeId'] as String? ??
                    '',
              )
              .where((id) => id.isNotEmpty)
              .toSet();

          // Only update valid notifier if changed
          if (_activeRoutesNotifier.value.length != newActiveIds.length ||
              !_activeRoutesNotifier.value.containsAll(newActiveIds)) {
            _activeRoutesNotifier.value = newActiveIds;
          }
        });
  }

  @override
  void dispose() {
    _stopEtaTimer();
    _notificationSubscription?.cancel();
    _activeRoutesSubscription?.cancel();
    _vehiclePositionNotifier.dispose();
    _etaTextNotifier.dispose();
    _etaStateNotifier.dispose();
    _activeRoutesNotifier.dispose();
    _notificationListNotifier.dispose();
    _unreadCountNotifier.dispose();
    _rtaCalculator.clearPositionHistory();
    _personalizedEtaService.dispose();
    super.dispose();
  }

  String _formatNotificationTime(DateTime? dt) {
    if (dt == null) {
      return '--:--';
    }
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d.$mo $h:$m';
  }

  Future<void> _markAllNotificationsRead() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final unreadIds = _notificationListNotifier.value
        .where((n) => !n.read)
        .map((n) => n.id)
        .toList(growable: false);

    await _notificationService.markAllRead(
      userId: uid,
      notificationIds: unreadIds,
    );
  }

  Future<void> _markAllDriverNotificationsRead(
    List<DriverNotification> notifications,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final unreadIds = notifications
        .where((n) => !n.isRead)
        .map((n) => n.id)
        .toList(growable: false);

    if (unreadIds.isEmpty) return;

    await _driverNotificationService.markNotificationsAsRead(uid, unreadIds);
  }

  void _openNotificationsCenter() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.65,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Bildirimler Merkezi',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      StreamBuilder<List<DriverNotification>>(
                        stream: _driverNotificationService.getUserNotifications(
                          uid,
                        ),
                        builder: (context, snapshot) {
                          final notifications = snapshot.data ?? [];
                          return TextButton(
                            onPressed: () {
                              _markAllDriverNotificationsRead(notifications);
                            },
                            child: const Text('Tümünü Okundu Yap'),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: StreamBuilder<List<DriverNotification>>(
                    stream: _driverNotificationService.getUserNotifications(
                      uid,
                    ),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }

                      if (snapshot.hasError) {
                        return Center(child: Text('Hata: ${snapshot.error}'));
                      }

                      final notifications = snapshot.data ?? [];

                      if (notifications.isEmpty) {
                        return const Center(
                          child: Text('Henüz bildiriminiz yok.'),
                        );
                      }

                      return ListView.separated(
                        itemCount: notifications.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final n = notifications[index];

                          return ListTile(
                            onTap: () {
                              if (!n.isRead) {
                                _driverNotificationService
                                    .markSingleNotificationAsRead(n.id);
                              }
                            },
                            leading: CircleAvatar(
                              backgroundColor: n.isRead
                                  ? Colors.grey.shade300
                                  : Colors.orange.shade600,
                              child: Icon(
                                Icons.drive_eta,
                                color: n.isRead
                                    ? Colors.grey.shade700
                                    : Colors.white,
                                size: 18,
                              ),
                            ),
                            title: Text(
                              'Şoför Bildirimi',
                              style: TextStyle(
                                fontWeight: n.isRead
                                    ? FontWeight.w500
                                    : FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  n.message,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4.0),
                                  child: Text(
                                    _formatNotificationTime(n.timestamp),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            isThreeLine: true,
                            trailing: n.isRead
                                ? null
                                : Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.orange.shade600,
                                    ),
                                  ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _updateEta() {
    if (_usePersonalizedEta) {
      return;
    }

    LatLng? targetLocation = _resolveTargetLocation();

    // Validation: Check all required inputs
    if (targetLocation == null) {
      if (_etaDistanceKm != null || _etaMinutes != null) {
        setState(() {
          _etaDistanceKm = null;
          _etaMinutes = null;
        });
      }
      return;
    }

    if (_currentLiveVehiclePos == null) {
      if (_etaDistanceKm != null || _etaMinutes != null) {
        setState(() {
          _etaDistanceKm = null;
          _etaMinutes = null;
        });
      }
      return;
    }

    void updateSimpleEtaText(double dKm, double minutes) {
      final text =
          'Araç → Size: ${minutes.toStringAsFixed(0)} dk · ${dKm.toStringAsFixed(2)} km';
      if (_etaTextNotifier.value != text) {
        _etaTextNotifier.value = text;
      }
      // Update stats for dialog if needed (optional, keeping it simple)
      _etaDistanceKm = dKm;
      _etaMinutes = minutes;
    }

    if (_routePoints.isEmpty) {
      // print('[UserPage] ⚠️  _routePoints boş, basit ETA hesaplanacak');
      final dKm = _calculateDistance(_currentLiveVehiclePos!, targetLocation);
      const averageSpeed = 60.0;
      final minutes = dKm / averageSpeed * 60.0;
      updateSimpleEtaText(dKm, minutes);
      return;
    }

    try {
      // Use cached points if available to avoid re-parsing
      final routeLatLngPoints = _cachedPolylinePoints.isNotEmpty
          ? _cachedPolylinePoints
          : <LatLng>[];

      if (routeLatLngPoints.isEmpty) {
        // Fallback parse if cache empty (shouldn't happen due to _selectRoute change)
        // ... (omitted for brevity, relying on cache)
        final dKm = _calculateDistance(
          _currentLiveVehiclePos!,
          targetLocation,
        );
        updateSimpleEtaText(dKm, dKm / 60.0 * 60.0);
        return;
      }

      // Step 3: Call RTACalculator
      final fullEta = _rtaCalculator.calculateFullETA(
        _currentLiveVehiclePos!,
        DateTime.now(),
        routeLatLngPoints,
        targetLocation,
      );

      // Step 4: Update UI with results
      final etaMinutes =
          (fullEta['eta']['minutes'] as int) +
          ((fullEta['eta']['seconds'] as int) / 60.0);

      final dist = fullEta['remainingDistance'] as double;

      updateSimpleEtaText(dist, etaMinutes);
    } catch (e) {
      // Fallback
      final dKm = _calculateDistance(_currentLiveVehiclePos!, targetLocation);
      updateSimpleEtaText(dKm, dKm / 60.0 * 60.0);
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
          ValueListenableBuilder<int>(
            valueListenable: _unreadCountNotifier,
            builder: (context, unreadCount, _) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.notifications),
                    onPressed: _openNotificationsCenter,
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(minWidth: 18),
                        child: Text(
                          unreadCount > 99 ? '99+' : unreadCount.toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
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
                    child: SharedMap(
                      editable: false,
                      initialCenter:
                          _resolveTargetLocation() ??
                          const LatLng(41.0082, 28.9784),
                      initialZoom: 15,
                      initialPoints: _cachedInitialPoints,
                      pointLabels: _cachedPointLabels,
                      initialPolylinePoints: _cachedPolylinePoints.isNotEmpty
                          ? _cachedPolylinePoints
                          : null,
                      livePositionNotifier: _vehiclePositionNotifier,
                      autoCalculateRoute: false, // ✅ Saved route only
                    ),
                  ),
                  // ETA overlay updated via ValueNotifier
                  Positioned(
                    top: 12,
                    left: 12,
                    child: ValueListenableBuilder<PersonalizedEtaState?>(
                      valueListenable: _etaStateNotifier,
                      builder: (context, etaState, _) {
                        return ValueListenableBuilder<String>(
                          valueListenable: _etaTextNotifier,
                          builder: (context, etaText, _) {
                            final phaseText = etaState == null
                                ? 'Bekleniyor'
                                : etaState.phase == EtaPhase.toMyStop
                                ? 'Hedef: Durağınız'
                                : etaState.phase == EtaPhase.toFactory
                                ? 'Hedef: Fabrika'
                                : 'Bekleniyor';

                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.timer,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        etaText,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    phaseText,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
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
            StreamBuilder<DocumentSnapshot>(
              stream: _userDataStream,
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
                final routeIds =
                    (data['routeIds'] as List?)?.cast<String>() ?? [];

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
                      _buildRoutesList(routeIds.whereType<String>().toList()),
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

  Widget _buildRoutesList(List<String> routeIds) {
    if (routeIds.isEmpty) {
      return const Center(
        child: Text(
          'Henüz rota atanmamış.',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _buildUserRoutesStream(routeIds),
      builder: (context, routeSnap) {
        if (routeSnap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (routeSnap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red),
                  const SizedBox(height: 8),
                  Text(
                    'Rotalar yüklenirken hata: ${routeSnap.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                ],
              ),
            ),
          );
        }

        final routes = routeSnap.data?.docs ?? [];
        routes.sort((a, b) {
          final aData = a.data() as Map<String, dynamic>;
          final bData = b.data() as Map<String, dynamic>;
          final aCreatedAt = aData['createdAt'] as Timestamp?;
          final bCreatedAt = bData['createdAt'] as Timestamp?;
          if (aCreatedAt == null && bCreatedAt == null) return 0;
          if (aCreatedAt == null) return 1;
          if (bCreatedAt == null) return -1;
          return bCreatedAt.compareTo(aCreatedAt);
        });

        // ✅ shrinkWrap: true, physics: NeverScrollable
        return ListView.builder(
          shrinkWrap: true, // ✅ İçerik kadar yer kapla
          physics: const NeverScrollableScrollPhysics(), // ✅ Kendi scroll etme
          itemCount: routes.length,
          itemBuilder: (context, index) {
            final routeDoc = routes[index];
            final routeData = routeDoc.data() as Map<String, dynamic>;
            final routeId = routeDoc.id;
            final name = routeData['name'] ?? 'İsimsiz Rota';
            final stopsList = routeData['stops'] as List? ?? [];
            final stopsCount = stopsList.length;
            final isSelected = _selectedRouteId == routeId;

            return ValueListenableBuilder<Set<String>>(
              valueListenable: _activeRoutesNotifier,
              builder: (context, activeRouteIds, _) {
                final isActive = activeRouteIds.contains(routeId);
                return RouteListItem(
                  name: name,
                  stopsCount: stopsCount,
                  isActive: isActive,
                  isSelected: isSelected,
                  onExpansionChanged: (expanded) {
                    if (expanded) {
                      final pointsList = routeData['points'] as List? ?? [];
                      final driverId = routeData['driver_id'] as String?;
                      _selectRoute(routeId, stopsList, pointsList, driverId);
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Driver info card
                      if (_selectedDriverName != null)
                        DriverInfoCard(
                          driverName: _selectedDriverName,
                          driverId: _selectedDriverId,
                          onChatPressed: () {
                            setState(() {
                              _showChat = true;
                            });
                          },
                        ),
                      // ETA info
                      if (_currentLiveVehiclePos != null &&
                          _routePoints.isNotEmpty)
                        StopEtaList(
                          stopsList: stopsList,
                          currentVehiclePos: _currentLiveVehiclePos,
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                            'Araç konumu yükleniyor...',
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
        );
      },
    );
  }

  /// Stream routes by their document IDs (from routeIds array)
  Stream<QuerySnapshot> _buildUserRoutesStream(List<String> routeIds) {
    final currentUserUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserUid == null) return Stream.empty();
    // Use owner-based permission for passenger route display.
    return FirebaseFirestore.instance
        .collection('routes')
        .where('user_ids', arrayContains: currentUserUid)
        .snapshots()
        .handleError((error) { /* ignore */ });
  }
}

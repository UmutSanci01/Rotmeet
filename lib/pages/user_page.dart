import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'login_page.dart';
import 'loc.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:math' as math;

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

  @override
  void initState() {
    super.initState();
    _loadMyLocation();
  }

  Future<void> _loadMyLocation() async {
    final pos = await LocationService().getLocation();
    if (!mounted) return;

    setState(() {
      if (pos != null) {
        _myLocation = LatLng(pos.latitude, pos.longitude);
      }
      _loadingLocation = false;
    });
  }

  void _selectRoute(
    String routeId,
    List<dynamic>? stops,
    List<dynamic>? points,
  ) {
    setState(() {
      _selectedRouteId = routeId;
      _selectedStops = stops ?? [];
      _routePoints = points ?? [];
    });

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

    // Calculate distance in km
    final distanceKm = _calculateDistance(_myLocation!, targetLocation);

    // Estimate arrival time: assuming average speed of 40 km/h in city
    const averageSpeed = 40.0; // km/h
    final estimatedMinutes = (distanceKm / averageSpeed * 60).toStringAsFixed(
      0,
    );
    final arrivalDateTime = DateTime.now().add(
      Duration(minutes: int.parse(estimatedMinutes)),
    );
    final arrivalTimeStr =
        '${arrivalDateTime.hour.toString().padLeft(2, '0')}:${arrivalDateTime.minute.toString().padLeft(2, '0')}';

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Varış Süresi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
            RichText(
              text: TextSpan(
                children: [
                  const TextSpan(
                    text: 'Mesafe: ',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  TextSpan(
                    text: '${distanceKm.toStringAsFixed(2)} km',
                    style: const TextStyle(fontSize: 16, color: Colors.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            RichText(
              text: TextSpan(
                children: [
                  const TextSpan(
                    text: 'Tahmini Süre: ',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  TextSpan(
                    text: '$estimatedMinutes dakika',
                    style: const TextStyle(fontSize: 16, color: Colors.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            RichText(
              text: TextSpan(
                children: [
                  const TextSpan(
                    text: 'Tahmini Varış Saati: ',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                  TextSpan(
                    text: arrivalTimeStr,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.green,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '(Ortalama 40 km/h hız üzerinden hesaplanmıştır)',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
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

      body: Column(
        children: [
          // 🟦 HARİTA — seçilen rotanın durakları ile
          Expanded(
            flex: 2,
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
                          }
                        }
                      }

                      // Convert route points to LatLng for the polyline (full route from DB)
                      final routePolylinePoints = _routePoints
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
                      final initialPoints = <LatLng>[
                        if (allStops.isNotEmpty) allStops.first, // başlangıç
                        ...userStops, // kullanıcının durağı
                        if (allStops.length > 1) allStops.last, // bitiş
                      ].toSet().toList(); // Remove duplicates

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

          // 🟦 ROTA LİSTESİ VE KULLANICI BİLGİSİ
          Expanded(
            flex: 3,
            child: FutureBuilder<DocumentSnapshot>(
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
                      Expanded(
                        child: routeIds.isEmpty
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

                                  return ListView.builder(
                                    itemCount: routes.length,
                                    itemBuilder: (context, index) {
                                      final routeDoc = routes[index];
                                      final routeData =
                                          routeDoc.data()
                                              as Map<String, dynamic>;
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
                                        child: ListTile(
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
                                            style: const TextStyle(
                                              fontSize: 10,
                                            ),
                                          ),
                                          trailing: Icon(
                                            Icons.arrow_forward_ios,
                                            size: 12,
                                            color: Colors.grey.shade400,
                                          ),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 8.0,
                                                vertical: 2.0,
                                              ),
                                          onTap: () {
                                            final pointsList =
                                                routeData['points'] as List? ??
                                                [];
                                            _selectRoute(
                                              routeId,
                                              stopsList,
                                              pointsList,
                                            );
                                          },
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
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
}

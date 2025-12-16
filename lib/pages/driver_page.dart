import 'package:flutter/material.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'login_page.dart';

class DriverPage extends StatefulWidget {
  const DriverPage({super.key});

  @override
  State<DriverPage> createState() => _DriverPageState();
}

class _DriverPageState extends State<DriverPage> {
  String? _selectedRouteId;
  List<dynamic> _selectedStops = [];

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (r) => false,
    );
  }

  void _selectRoute(String routeId, List<dynamic>? stops) {
    debugPrint(
      '[DriverPage] Selected route: $routeId, stops count: ${stops?.length ?? 0}',
    );
    if (stops != null && stops.isNotEmpty) {
      debugPrint('[DriverPage] First stop: ${stops.first}');
    }
    setState(() {
      _selectedRouteId = routeId;
      _selectedStops = stops ?? [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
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
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF00C6FF), Color(0xFF0072FF)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            // Live location stream - listen for driver's vehicle location and pass
            // it to the map so the vehicle is shown in real time.
            Expanded(
              flex: 3,
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('live_locations')
                    .where('driverUid', isEqualTo: user!.uid)
                    .snapshots(),
                builder: (context, liveSnap) {
                  LatLng? livePos;
                  if (liveSnap.hasData && liveSnap.data!.docs.isNotEmpty) {
                    final doc = liveSnap.data!.docs.first;
                    final data = doc.data() as Map<String, dynamic>;
                    final pos = data['position'];
                    if (pos != null && pos is GeoPoint) {
                      livePos = LatLng(pos.latitude, pos.longitude);
                    }
                  }

                  // Safely compute initial points and map center to avoid
                  // calling `.first` on an empty iterable (which throws).
                  // Support both old format (position: GeoPoint) and new format (lat/lon).
                  final initialPoints = _selectedStops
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

                  debugPrint(
                    '[DriverPage.SharedMap] initialPoints count: ${initialPoints.length}',
                  );

                  LatLng? computedCenter;
                  if (livePos != null) {
                    computedCenter = livePos;
                  } else if (initialPoints.isNotEmpty) {
                    computedCenter = initialPoints.first;
                  } else {
                    computedCenter = null;
                  }

                  return SharedMap(
                    initialPoints: initialPoints,
                    initialCenter: computedCenter,
                    livePosition: livePos,
                  );
                },
              ),
            ),
            Expanded(
              flex: 2,
              child: FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .doc(user.uid)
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

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 12.0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                        Expanded(
                          child: StreamBuilder<QuerySnapshot>(
                            stream: _buildRoutesStream(
                              user.uid,
                              data['routeIds'] as List<dynamic>?,
                            ),
                            builder: (context, routeSnap) {
                              if (routeSnap.connectionState ==
                                  ConnectionState.waiting) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }
                              if (routeSnap.hasError) {
                                return Center(
                                  child: Text(
                                    'Hata: ${routeSnap.error}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                    ),
                                  ),
                                );
                              }

                              // Filter routes: driver_id == uid OR documentId in routeIds
                              final routeIdSet = <String>{};
                              final routeIds =
                                  data['routeIds'] as List<dynamic>?;
                              if (routeIds != null) {
                                routeIdSet.addAll(routeIds.whereType<String>());
                              }

                              debugPrint(
                                '[DriverPage] User routeIds: $routeIds, set: $routeIdSet',
                              );

                              final filteredDocs = (routeSnap.data?.docs ?? [])
                                  .where((doc) {
                                    final docData =
                                        doc.data() as Map<String, dynamic>;
                                    final driverId =
                                        docData['driver_id'] as String?;
                                    final isDriver = driverId == user.uid;
                                    final isInRouteIds = routeIdSet.contains(
                                      doc.id,
                                    );
                                    debugPrint(
                                      '[DriverPage] Route ${doc.id}: driverId=$driverId, isDriver=$isDriver, isInRouteIds=$isInRouteIds',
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

                              return ListView.builder(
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
                                  final isSelected =
                                      _selectedRouteId == routeId;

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
                                    child: ListTile(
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
                                            '$stops durak',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      trailing: Icon(
                                        Icons.arrow_forward_ios,
                                        size: 14,
                                        color: Colors.grey.shade400,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 12.0,
                                            vertical: 4.0,
                                          ),
                                      onTap: () {
                                        _selectRoute(routeId, stopsList);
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
    // Query all routes — filtering will be done in the builder
    return FirebaseFirestore.instance.collection('routes').snapshots();
  }
}

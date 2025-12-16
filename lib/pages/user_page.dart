import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'login_page.dart';
import 'loc.dart';
import 'package:geolocator/geolocator.dart';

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

  void _selectRoute(String routeId, List<dynamic>? stops) {
    setState(() {
      _selectedRouteId = routeId;
      _selectedStops = stops ?? [];
    });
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
        elevation: 0,
        title: const Text('Kullanıcı Sayfası'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _signOut(context),
          ),
        ],
      ),

      body: SingleChildScrollView(
        child: SafeArea(
          child: Column(
            children: [
              // 🟦 HARİTA — sabit yükseklik, rota durakları göster
              Container(
                height: 200,
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('live_locations')
                      .snapshots(),
                  builder: (context, liveSnap) {
                    // Collect all live positions for vehicles
                    final livePositions = <LatLng>[];
                    if (liveSnap.hasData) {
                      for (final doc in liveSnap.data!.docs) {
                        final data = doc.data() as Map<String, dynamic>;
                        final pos = data['position'];
                        if (pos != null && pos is GeoPoint) {
                          livePositions.add(
                            LatLng(pos.latitude, pos.longitude),
                          );
                        }
                      }
                    }

                    // Convert selected stops to LatLng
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

                    LatLng? mapCenter;
                    if (_myLocation != null) {
                      mapCenter = _myLocation;
                    } else if (initialPoints.isNotEmpty) {
                      mapCenter = initialPoints.first;
                    } else {
                      mapCenter = const LatLng(41.0082, 28.9784);
                    }

                    return SharedMap(
                      editable: false,
                      initialCenter: mapCenter,
                      initialZoom: 15,
                      initialPoints: initialPoints,
                      livePositions: livePositions.isNotEmpty
                          ? livePositions
                          : null,
                    );
                  },
                ),
              ),

              // 🟦 ROTA LİSTESİ VE KULLANICI BİLGİSİ
              SizedBox(
                height: 350,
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
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                          Text(
                            'Atanmış Rotalar (${routeIds.length})',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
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
                                          final routeName =
                                              routeData['name'] ??
                                              'İsimsiz Rota';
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
                                                routeName,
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
                                                _selectRoute(
                                                  routeId,
                                                  stopsList,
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
        ),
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

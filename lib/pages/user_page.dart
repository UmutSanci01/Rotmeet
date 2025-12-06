import 'package:flutter/material.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'login_page.dart';

class UserPage extends StatefulWidget {
  const UserPage({super.key});

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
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
    setState(() {
      _selectedRouteId = routeId;
      _selectedStops = stops ?? [];
    });
  }

  Future<void> _editDescription(
    BuildContext context,
    String routeId,
    String current,
  ) async {
    final controller = TextEditingController(text: current);
    final res = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rota açıklamasını düzenle'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Açıklama'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('İptal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (res == true) {
      final newDesc = controller.text.trim();
      try {
        await FirebaseFirestore.instance
            .collection('routes')
            .doc(routeId)
            .update({'description': newDesc});
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Açıklama kaydedildi')));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Hata: $e')));
      }
    }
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
            Expanded(
              flex: 2,
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('live_locations')
                    .snapshots(),
                builder: (context, liveSnap) {
                  if (liveSnap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  // Build a list of live vehicle positions to show on the map
                  final livePositions = <LatLng>[];
                  if (liveSnap.hasData) {
                    for (final doc in liveSnap.data!.docs) {
                      final data = doc.data() as Map<String, dynamic>;
                      final pos = data['position'];
                      if (pos != null && pos is GeoPoint) {
                        livePositions.add(LatLng(pos.latitude, pos.longitude));
                      }
                    }
                  }

                  // Determine initial center: prefer the first live position, otherwise first selected stop
                  LatLng? center;
                  if (livePositions.isNotEmpty) {
                    center = livePositions.first;
                  } else if (_selectedStops.isNotEmpty) {
                    center = _selectedStops
                        .whereType<Map<String, dynamic>>()
                        .map((stop) {
                          final pos = stop['position'];
                          if (pos != null && pos is GeoPoint) {
                            return LatLng(pos.latitude, pos.longitude);
                          }
                          return null;
                        })
                        .whereType<LatLng>()
                        .first;
                  }

                  return SharedMap(
                    initialPoints: _selectedStops
                        .whereType<Map<String, dynamic>>()
                        .map((stop) {
                          try {
                            final pos = stop['position'];
                            if (pos != null && pos is GeoPoint) {
                              return LatLng(pos.latitude, pos.longitude);
                            }
                          } catch (e) {
                            // ignore mapping errors
                          }
                          return null;
                        })
                        .whereType<LatLng>()
                        .toList(),
                    initialCenter: center,
                    livePositions: livePositions, initialPolylinePoints: [],
                  );
                },
              ),
            ),
            Expanded(
              flex: 3,
              child: FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .doc(user!.uid)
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
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      role,
                                      style: const TextStyle(
                                        color: Colors.black54,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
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
                            stream: FirebaseFirestore.instance
                                .collection('routes')
                                .snapshots(),
                            builder: (context, routeSnap) {
                              if (routeSnap.connectionState ==
                                  ConnectionState.waiting) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }
                              if (routeSnap.hasError) {
                                debugPrint(
                                  '❌ Firestore Error: ${routeSnap.error}',
                                );
                                return Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.error_outline,
                                        color: Colors.red,
                                        size: 48,
                                      ),
                                      const SizedBox(height: 16),
                                      const Text(
                                        'Firestore Bağlantı Hatası',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 16.0,
                                        ),
                                        child: Text(
                                          '${routeSnap.error}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12,
                                          ),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }

                              if (!routeSnap.hasData ||
                                  routeSnap.data!.docs.isEmpty) {
                                return Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: const [
                                      Icon(
                                        Icons.warning_amber_rounded,
                                        color: Colors.white70,
                                        size: 48,
                                      ),
                                      SizedBox(height: 16),
                                      Text(
                                        'Rota bulunamadı.',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 16,
                                        ),
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        'Firestore bağlantısı kontrol edin.',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }

                              final allRoutes = routeSnap.data!.docs.toList();
                              debugPrint(
                                '📍 Total routes from Firestore: ${allRoutes.length}',
                              );
                              debugPrint('📍 Current user UID: ${user.uid}');

                              // Sort by createdAt (newest first) - client side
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

                              // For now show all routes (you can strict-filter by createdBy if desired)
                              final routes = allRoutes.toList();

                              if (routes.isEmpty) {
                                return const Center(
                                  child: Text(
                                    'Henüz rota oluşturulmamıştır.',
                                    style: TextStyle(color: Colors.white70),
                                  ),
                                );
                              }

                              return ListView.builder(
                                itemCount: routes.length,
                                itemBuilder: (context, index) {
                                  final routeDoc = routes[index];
                                  final routeData =
                                      routeDoc.data() as Map<String, dynamic>;
                                  final routeId = routeDoc.id;

                                  final name =
                                      routeData['name'] as String? ??
                                      'İsimsiz Rota';
                                  final description =
                                      routeData['description'] as String? ?? '';
                                  final stopsList =
                                      routeData['stops'] as List? ?? [];
                                  final stops = stopsList.length;
                                  final isSelected =
                                      _selectedRouteId == routeId;

                                  return Card(
                                    elevation: isSelected ? 4 : 2,
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 8.0,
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
                                      ),
                                      title: Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const SizedBox(height: 4),
                                          if (description.isNotEmpty)
                                            Text(
                                              description,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.black54,
                                              ),
                                            ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                Icons.location_on,
                                                size: 14,
                                                color: Colors.orange.shade600,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '$stops durak',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(
                                              Icons.edit,
                                              size: 18,
                                            ),
                                            onPressed: () => _editDescription(
                                              context,
                                              routeId,
                                              description,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.arrow_forward_ios,
                                            size: 16,
                                            color: Colors.grey.shade400,
                                          ),
                                        ],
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
}

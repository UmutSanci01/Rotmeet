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
          IconButton(icon: const Icon(Icons.logout), onPressed: () => _signOut(context))
        ],
      ),

      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(user!.uid).snapshots(),
        builder: (context, userSnap) {
          if (userSnap.hasError) return Center(child: Text("Hata: ${userSnap.error}"));
          if (!userSnap.hasData) return const Center(child: CircularProgressIndicator());

          final userData = userSnap.data!.data() as Map<String, dynamic>?;
          final routeIds = userData?['routeIds'] as List?;
          final String? assignedRouteId = (routeIds != null && routeIds.isNotEmpty)
              ? routeIds.first.toString()
              : null;

          return Column(
            children: [
              // 🟦 MAP SECTION
              Expanded(
                flex: 5,
                child: assignedRouteId == null
                    ? SharedMap(
                        editable: false,
                        initialCenter: _myLocation ?? const LatLng(41.0082, 28.9784),
                        initialZoom: 15,
                        initialPoints: _myLocation == null ? [] : [_myLocation!],
                      )
                    : StreamBuilder<DocumentSnapshot>(
                        stream: FirebaseFirestore.instance.collection('routes').doc(assignedRouteId).snapshots(),
                        builder: (context, routeSnap) {
                          if (!routeSnap.hasData) return const Center(child: CircularProgressIndicator());
                          
                          final routeData = routeSnap.data!.data() as Map<String, dynamic>?;
                          if (routeData == null) {
                            return const Center(child: Text("Rota verisi bulunamadı"));
                          }

                          // 1. Get Route Polyline
                          final List<LatLng> routePolyline = [];
                          if (routeData['points'] != null) {
                            for (var p in routeData['points']) {
                              routePolyline.add(LatLng(p['lat'], p['lon']));
                            }
                          }

                          // 2. Get Driver ID for Live Location
                          final driverId = routeData['driver_id'];

                          return StreamBuilder<QuerySnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('live_locations')
                                .where('driverUid', isEqualTo: driverId)
                                .snapshots(),
                            builder: (context, liveSnap) {
                              LatLng? busLocation;
                              if (liveSnap.hasData && liveSnap.data!.docs.isNotEmpty) {
                                final pos = liveSnap.data!.docs.first['position'] as GeoPoint?;
                                if (pos != null) {
                                  busLocation = LatLng(pos.latitude, pos.longitude);
                                }
                              }

                              return Stack(
                                children: [
                                  SharedMap(
                                    editable: false,
                                    initialCenter: busLocation ?? _myLocation ?? (routePolyline.isNotEmpty ? routePolyline.first : const LatLng(41.0082, 28.9784)),
                                    initialZoom: 13,
                                    initialPoints: _myLocation == null ? [] : [_myLocation!],
                                    initialPolylinePoints: routePolyline,
                                    livePosition: busLocation,
                                  ),
                                  // Info overlay
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    right: 10,
                                    child: Card(
                                      color: Colors.white.withOpacity(0.9),
                                      child: Padding(
                                        padding: const EdgeInsets.all(8.0),
                                        child: Column(
                                          children: [
                                            Text(
                                              routeData['name'] ?? "Rota",
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                            ),
                                            if (busLocation != null)
                                              const Text("Şoför Yolda 🚌", style: TextStyle(color: Colors.green)),
                                            if (busLocation == null)
                                               const Text("Şoför Konumu Bekleniyor...", style: TextStyle(color: Colors.orange)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      ),
              ),

              // 🟨 PROFILE INFO SECTION
              Expanded(
                flex: 2,
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                         Text('İsim: ${userData?['name'] ?? ''}', style: const TextStyle(fontSize: 16)),
                        const SizedBox(height: 8),
                        Text('Rol: ${userData?['role'] ?? 'user'}'),
                        const SizedBox(height: 8),
                        
                        // Permission & Location Debug
                        FutureBuilder(
                          future: Geolocator.checkPermission(),
                          builder: (_, snap) => Text("Perm: ${snap.data}", style: const TextStyle(color: Colors.grey, fontSize: 12)),
                        ),
                        if (_loadingLocation)
                          const Text('Konum yükleniyor...')
                        else if (_myLocation == null)
                          const Text('Konum alınamadı.')
                        else
                          Text('Konum: Lat ${_myLocation!.latitude.toStringAsFixed(4)}, Lon ${_myLocation!.longitude.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'login_page.dart';
import '../widgets/shared_map.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _routeNameController = TextEditingController();
  String _selectedRole = 'user';
  bool _loading = false;
  List<LatLng> _routePoints = [];
  List<LatLng> _routePolyline = [];
  
  // Tab state
  String _selectedTab = 'routes'; // 'routes' or 'users'
  final _menuOpen = false;
  
  // Live location test state
  final _liveVehicleController = TextEditingController(text: 'veh_test_1');
  String? _liveSelectedRouteId;
  final MapController _liveMapController = MapController();
  LatLng? _lastLiveTap;

  void _show(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _createAccount() async {
    final email = _emailController.text.trim();
    final name = _nameController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || name.isEmpty || password.isEmpty) {
      _show('Email, İsim ve Şifre gerekli');
      return;
    }
    if (password.length < 6) {
      _show('Şifre en az 6 karakter olmalı');
      return;
    }

    setState(() => _loading = true);
    try {
      // Create Auth user with admin-provided password (handled securely by Firebase Auth).
      final userCred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final uid = userCred.user!.uid;

      // Write only metadata to Firestore (NO password stored).
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'name': name,
        'role': _selectedRole,
        'email': email,
        'createdAt': FieldValue.serverTimestamp(),
      });

      // TODO: Password reset email can be sent here if needed in future.
      // await FirebaseAuth.instance.sendPasswordResetEmail(email: email);

      _show('Kullanıcı oluşturuldu: $email');
      _emailController.clear();
      _nameController.clear();
      _passwordController.clear();
      setState(() => _selectedRole = 'user');
    } on FirebaseAuthException catch (e) {
      _show('Auth hatası: ${e.message}');
    } catch (e) {
      _show('Hata: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveRoute(List<LatLng> points) async {
    final routeName = _routeNameController.text.trim();
    if (routeName.isEmpty) {
      _show('Rota adı gerekli');
      return;
    }
    if (points.isEmpty) {
      _show('En az bir nokta ekleyin');
      return;
    }

    setState(() => _loading = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        _show('Kullanıcı oturum açmamış');
        return;
      }

      // Convert LatLng points to GeoPoints with stop information
      final stops = <Map<String, dynamic>>[];
      for (int i = 0; i < points.length; i++) {
        stops.add({
          'stopId': 'stop_${DateTime.now().millisecondsSinceEpoch}_$i',
          'name': 'Durak ${i + 1}',
          'position': GeoPoint(points[i].latitude, points[i].longitude),
          'order': i,
          'radiusMeters': 50,
          'notifyOnApproach': i > 0, // İlk durakta bildirim yok
        });
      }

      // Try to fetch OSRM polyline for nicer route geometry. If it fails, continue without it.
      List<LatLng> polylinePoints = [];
      try {
        polylinePoints = await _fetchRouteFromOSRM(points);
      } catch (e) {
        // ignore, we'll save without polyline
      }

      // Create route document in Firestore
      await FirebaseFirestore.instance.collection('routes').add({
        'name': routeName,
        'description': '',
        'createdBy': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'stops': stops,
        'polyline': polylinePoints
            .map((p) => {'latitude': p.latitude, 'longitude': p.longitude}).toList(),
      });

      _show('Rota kaydedildi: $routeName (${points.length} durak)');
      _routeNameController.clear();
      setState(() {
        _routePoints = [];
        _routePolyline = polylinePoints;
      });
    } catch (e) {
      _show('Rota kaydedilemedi: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginPage()), (r) => false);
  }

  Future<void> _deleteRoute(String routeId) async {
    try {
      await FirebaseFirestore.instance.collection('routes').doc(routeId).delete();
      _show('Rota silindi');
    } catch (e) {
      _show('Silme hatası: $e');
    }
  }

  /// Call public OSRM service to compute a driving route polyline for given stop points.
  /// Returns a list of LatLng points representing the route geometry (or empty if failed).
  Future<List<LatLng>> _fetchRouteFromOSRM(List<LatLng> stops) async {
    if (stops.length < 2) return [];
    // OSRM expects lon,lat pairs separated by ';'
    final coords = stops.map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.parse('https://router.project-osrm.org/route/v1/driving/$coords?overview=full&geometries=geojson');
    try {
      final resp = await http.get(url).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return [];
      final body = json.decode(resp.body) as Map<String, dynamic>;
      if (body['code'] != 'Ok' || body['routes'] == null) return [];
      final geometry = (body['routes'] as List).first['geometry'] as Map<String, dynamic>?;
      if (geometry == null) return [];
      final coordsList = (geometry['coordinates'] as List).cast<List<dynamic>>();
      final poly = coordsList.map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble())).toList();
      return poly;
    } catch (e) {
      return [];
    }
  }

  Future<void> _updateRouteName(String routeId, String newName) async {
    try {
      await FirebaseFirestore.instance.collection('routes').doc(routeId).update({
        'name': newName,
      });
      _show('Rota adı güncellendi');
    } catch (e) {
      _show('Güncelleme hatası: $e');
    }
  }

  void _showUpdateDialog(String routeId, String currentName) {
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rota Adını Güncelle'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Yeni Rota Adı'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          TextButton(
            onPressed: () {
              _updateRouteName(routeId, controller.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Güncelle'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    _routeNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Yönetici Sayfası'), actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _signOut)]),
      body: Row(
        children: [
          // Left sidebar menu
          Container(
            width: 200,
            color: Colors.grey[100],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                _buildMenuButton('Rotaları Yönet', 'routes', Icons.map),
                _buildMenuButton('Kullanıcı Oluştur', 'users', Icons.person_add),
                _buildMenuButton('Canlı Konum Test', 'live_test', Icons.gps_fixed),
              ],
            ),
          ),
          // Divider
          const VerticalDivider(width: 1),
          // Right content area
            Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: _selectedTab == 'routes' ? _buildRoutesTab() : (_selectedTab == 'users' ? _buildUsersTab() : _buildLiveTestTab()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuButton(String label, String tabId, IconData icon) {
    final isActive = _selectedTab == tabId;
    return Container(
      decoration: BoxDecoration(
        color: isActive ? Colors.blue[50] : Colors.transparent,
        border: isActive ? Border(left: BorderSide(color: Colors.blue[500]!, width: 4)) : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _selectedTab = tabId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Icon(icon, color: isActive ? Colors.blue[500] : Colors.grey[600]),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                      color: isActive ? Colors.blue[500] : Colors.grey[700],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoutesTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Rota Oluştur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        TextField(
          controller: _routeNameController,
          decoration: const InputDecoration(labelText: 'Rota Adı', hintText: 'örn. İstanbul - Kadıköy'),
        ),
        const SizedBox(height: 16),
        SharedMap(
          editable: true,
          initialPoints: _routePoints,
          initialPolylinePoints: _routePolyline,
          onRouteSaved: (points) {
            setState(() => _routePoints = points);
            _saveRoute(points);
          },
        ),
        const SizedBox(height: 32),
        const Text('Kayıtlı Rotalar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('routes').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(16.0),
                child: Text('Henüz rota kaydı yok'),
              );
            }

            final routes = snapshot.data!.docs;
            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: routes.length,
              itemBuilder: (context, index) {
                final route = routes[index];
                final routeId = route.id;
                final data = route.data() as Map<String, dynamic>;
                final name = data['name'] ?? 'Bilinmeyen';
                final stopCount = (data['stops'] as List<dynamic>?)?.length ?? 0;
                final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
                final formattedDate = createdAt != null 
                    ? '${createdAt.day}/${createdAt.month}/${createdAt.year}'
                    : 'N/A';

                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text('Durak Sayısı: $stopCount', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        Text('Tarih: $formattedDate', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            ElevatedButton.icon(
                              onPressed: () => _showUpdateDialog(routeId, name),
                              icon: const Icon(Icons.edit),
                              label: const Text('Düzenle'),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Rotayı Sil'),
                                    content: Text('\'$name\' rotasını silmek istediğinize emin misiniz?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
                                      TextButton(
                                        onPressed: () {
                                          _deleteRoute(routeId);
                                          Navigator.pop(ctx);
                                        },
                                        child: const Text('Sil', style: TextStyle(color: Colors.red)),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              icon: const Icon(Icons.delete),
                              label: const Text('Sil'),
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () {
                                final stops = (data['stops'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
                                final polyRaw = (data['polyline'] as List<dynamic>?)?.cast<Map<String, dynamic>>();
                                final poly = polyRaw != null
                                    ? polyRaw.map((p) => LatLng((p['latitude'] as num).toDouble(), (p['longitude'] as num).toDouble())).toList()
                                    : <LatLng>[];
                                final stopsPoints = stops.map((stop) {
                                  final position = stop['position'] as GeoPoint;
                                  return LatLng(position.latitude, position.longitude);
                                }).toList();
                                setState(() {
                                  _routePoints = stopsPoints;
                                  _routePolyline = poly;
                                });
                              },
                              icon: const Icon(Icons.remove_red_eye),
                              label: const Text('Göster'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildUsersTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Yeni Hesap Oluştur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        SizedBox(
          width: 300,
          child: Column(
            children: [
              TextField(controller: _emailController, decoration: const InputDecoration(labelText: 'Email')),
              const SizedBox(height: 12),
              TextField(controller: _nameController, decoration: const InputDecoration(labelText: 'İsim')),
              const SizedBox(height: 12),
              TextField(controller: _passwordController, decoration: const InputDecoration(labelText: 'Şifre'), obscureText: true),
              const SizedBox(height: 12),
              DropdownButton<String>(value: _selectedRole, items: const [
                DropdownMenuItem(value: 'user', child: Text('User')),
                DropdownMenuItem(value: 'driver', child: Text('Driver')),
                DropdownMenuItem(value: 'admin', child: Text('Admin')),
              ], onChanged: (v) => setState(() => _selectedRole = v ?? 'user')),
              const SizedBox(height: 16),
              _loading 
                ? const CircularProgressIndicator() 
                : ElevatedButton(onPressed: _createAccount, child: const Text('Hesap Oluştur')),
            ],
          ),
        ),
      ],
    );
  }

  /// Writes a live location document for testing.
  Future<void> _writeLiveLocationToFirestore(String vehicleId, LatLng position, {String? routeId}) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final docRef = FirebaseFirestore.instance.collection('live_locations').doc(vehicleId);
      await docRef.set({
        'vehicleId': vehicleId,
        'driverUid': user?.uid,
        'routeId': routeId,
        'position': GeoPoint(position.latitude, position.longitude),
        'updatedAt': FieldValue.serverTimestamp(),
        'status': 'enroute',
      }, SetOptions(merge: true));
      _show('Live location güncellendi: $vehicleId');
    } catch (e) {
      _show('Live location yazılamadı: $e');
    }
  }

  Widget _buildLiveTestTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Canlı Konum Test', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 240,
              child: TextField(controller: _liveVehicleController, decoration: const InputDecoration(labelText: 'Vehicle ID')),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 240,
              child: TextField(
                decoration: const InputDecoration(labelText: 'Route ID (optional)'),
                onChanged: (v) => setState(() => _liveSelectedRouteId = v.isNotEmpty ? v : null),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              onPressed: () {
                // clear vehicle id
                _liveVehicleController.clear();
              },
              child: const Text('Temizle'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          height: 360,
          decoration: BoxDecoration(border: Border.all(color: Colors.grey[300]!)),
            child: FlutterMap(
            mapController: _liveMapController,
            options: MapOptions(
              initialCenter: LatLng(41.0082, 28.9784),
              initialZoom: 13.0,
              onTap: (_, latlng) async {
                final vehicleId = _liveVehicleController.text.trim();
                if (vehicleId.isEmpty) {
                  _show('Lütfen Vehicle ID girin');
                  return;
                }
                setState(() {
                  _lastLiveTap = latlng;
                });
                await _writeLiveLocationToFirestore(vehicleId, latlng, routeId: _liveSelectedRouteId);
              },
            ),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.example.rotmeet'),
              if (_lastLiveTap != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _lastLiveTap!,
                      width: 40,
                      height: 40,
                      child: const Icon(Icons.location_on, color: Colors.red, size: 36),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('Haritaya tıkladığınızda `live_locations/{vehicleId}` dokümanı güncellenecektir. (position GeoPoint, routeId, updatedAt)')
      ],
    );
  }
}

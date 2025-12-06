import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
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

      body: Column(
        children: [
          // 🟦 HARİTA — sabit, sadece initialPoints ile marker ekleniyor
          SharedMap(
            editable: false,
            initialCenter: _myLocation ?? const LatLng(41.0082, 28.9784),
            initialZoom: 15,
            initialPoints: _myLocation == null ? [] : [_myLocation!],
          ),

          Expanded(
            child: FutureBuilder<DocumentSnapshot>(
              future: FirebaseFirestore.instance.collection('users').doc(user!.uid).get(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (!snapshot.hasData || !snapshot.data!.exists) {
                  return const Center(child: Text('Kullanıcı verisi bulunamadı.'));
                }

                final data = snapshot.data!.data() as Map<String, dynamic>;
                final name = data['name'] ?? '';
                final role = data['role'] ?? 'user';

                return Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('İsim: $name'),
                      const SizedBox(height: 8),
                      Text('Rol: $role'),

                      // 🔹 Permission text
                      FutureBuilder(
                        future: Geolocator.checkPermission(),
                        builder: (_, snap) {
                          return Text("Perm: ${snap.data}");
                        },
                      ),

                      // 🔹 Konum texti
                      if (_loadingLocation)
                        const Text('Konum yükleniyor...')
                      else if (_myLocation == null)
                        const Text('Konum alınamadı.')
                      else
                        Text('Konum: Lat ${_myLocation!.latitude}, Lon ${_myLocation!.longitude}'),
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
}

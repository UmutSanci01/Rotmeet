import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';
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

      // Create route document in Firestore
      await FirebaseFirestore.instance.collection('routes').add({
        'name': routeName,
        'description': '',
        'createdBy': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'stops': stops,
      });

      _show('Rota kaydedildi: $routeName (${points.length} durak)');
      _routeNameController.clear();
      setState(() => _routePoints = []);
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
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Rota Oluştur Section
            const Text('Rota Oluştur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: _routeNameController,
              decoration: const InputDecoration(labelText: 'Rota Adı', hintText: 'örn. İstanbul - Kadıköy'),
            ),
            const SizedBox(height: 8),
            SharedMap(
              editable: true,
              onRouteSaved: (points) {
                setState(() => _routePoints = points);
                _saveRoute(points);
              },
            ),
            const Divider(height: 32),
            // Rotaları Yönet Section
            const Text('Kayıtlı Rotalar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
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
            const Divider(height: 32),
            const Text('Yeni Hesap Oluştur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(controller: _emailController, decoration: const InputDecoration(labelText: 'Email')),
            const SizedBox(height: 8),
            TextField(controller: _nameController, decoration: const InputDecoration(labelText: 'İsim')),
            const SizedBox(height: 8),
            TextField(controller: _passwordController, decoration: const InputDecoration(labelText: 'Şifre'), obscureText: true),
            const SizedBox(height: 8),
            DropdownButton<String>(value: _selectedRole, items: const [
              DropdownMenuItem(value: 'user', child: Text('User')),
              DropdownMenuItem(value: 'driver', child: Text('Driver')),
              DropdownMenuItem(value: 'admin', child: Text('Admin')),
            ], onChanged: (v) => setState(() => _selectedRole = v ?? 'user')),
            const SizedBox(height: 16),
            _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _createAccount, child: const Text('Hesap Oluştur')),
          ],
        ),
      ),
    );
  }
}

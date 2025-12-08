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

  bool _loading = false;
  String _selectedRole = 'user';

  LatLng? _selectedLocation;   // ✔ Konum burada tutuluyor

  void _show(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _createAccount() async {
    final email = _emailController.text.trim();
    final name = _nameController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || name.isEmpty || password.isEmpty) {
      _show("Email, isim ve şifre gerekli");
      return;
    }

    if (_selectedLocation == null) {
      _show("Lütfen bir konum seçin");
      return;
    }

    setState(() => _loading = true);

    try {
      final cred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(email: email, password: password);

      final uid = cred.user!.uid;

      await FirebaseFirestore.instance.collection("users").doc(uid).set({
        "email": email,
        "name": name,
        "role": _selectedRole,
        "homeLocation": {
          "lat": _selectedLocation!.latitude,
          "lon": _selectedLocation!.longitude,
        },
        "createdAt": FieldValue.serverTimestamp(),
      });

      _show("Kullanıcı oluşturuldu.");

      _emailController.clear();
      _nameController.clear();
      _passwordController.clear();
      setState(() {
        _selectedLocation = null;
        _selectedRole = 'user';
      });
    } catch (e) {
      _show("Hata: $e");
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Admin"),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (!mounted) return;
              Navigator.pushReplacement(
                  context, MaterialPageRoute(builder: (_) => const LoginPage()));
            },
          )
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ✔ Map bölümü
            SizedBox(
              height: 250,
              child: SharedMap(
                editable: true,
                initialPolylinePoints: [],
                selectedMarker: _selectedLocation,
                onTap: (pos) {
                  setState(() {
                    _selectedLocation = pos;
                  });
                },
              ),
            ),

            if (_selectedLocation != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  "Seçilen Konum → "
                  "Lat: ${_selectedLocation!.latitude.toStringAsFixed(5)}, "
                  "Lon: ${_selectedLocation!.longitude.toStringAsFixed(5)}",
                ),
              ),

            const SizedBox(height: 16),
            const Text('Yeni Hesap Oluştur', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 8),

            TextField(controller: _emailController, decoration: const InputDecoration(labelText: "Email")),
            const SizedBox(height: 8),
            TextField(controller: _nameController, decoration: const InputDecoration(labelText: "İsim")),
            const SizedBox(height: 8),
            TextField(controller: _passwordController, obscureText: true, decoration: const InputDecoration(labelText: "Şifre")),

            const SizedBox(height: 12),
            DropdownButton<String>(
              value: _selectedRole,
              items: const [
                DropdownMenuItem(value: 'user', child: Text("User")),
                DropdownMenuItem(value: 'driver', child: Text("Driver")),
                DropdownMenuItem(value: 'admin', child: Text("Admin")),
              ],
              onChanged: (v) => setState(() => _selectedRole = v!),
            ),

            const SizedBox(height: 20),
            _loading
                ? const CircularProgressIndicator()
                : ElevatedButton(
                    onPressed: _createAccount,
                    child: const Text("Hesap Oluştur"),
                  ),
          ],
        ),
      ),
    );
  }
}

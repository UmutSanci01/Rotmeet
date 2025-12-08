//admin_tab_users.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../../widgets/shared_map.dart';

class AdminTabUsers extends StatefulWidget {
  const AdminTabUsers({super.key});

  @override
  State<AdminTabUsers> createState() => _AdminTabUsersState();
}

class _AdminTabUsersState extends State<AdminTabUsers> {
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _stationNameController = TextEditingController();
  LatLng? _stationLocation;


  String _selectedRole = "user";
  bool _loading = false;

  LatLng? _selectedLocation;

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
      _show("Lütfen konum seçin");
      return;
    }

    setState(() => _loading = true);

    try {
      // Auth
      final cred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(email: email, password: password);

      final uid = cred.user!.uid;

      // User metadata
      await FirebaseFirestore.instance.collection("users").doc(uid).set({
        "email": email,
        "name": name,
        "role": _selectedRole,
        "createdAt": FieldValue.serverTimestamp(),
      });

      // --- ROLÜNE GÖRE KONUM KAYDI ---
      final loc = {
        "uid": uid,
        "lat": _selectedLocation!.latitude,
        "lon": _selectedLocation!.longitude,
        "createdAt": FieldValue.serverTimestamp(),
      };

      if (_selectedRole == "user") {
        await FirebaseFirestore.instance
            .collection("user_locations")
            .doc(uid)
            .set(loc);
      } else if (_selectedRole == "driver") {
        await FirebaseFirestore.instance
            .collection("driver_locations")
            .doc(uid)
            .set(loc);
      }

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


  Future<void> _createStation() async {
    if (_stationLocation == null) {
      _show("İstasyon için haritadan konum seçmelisin");
      return;
    }

    final name = _stationNameController.text.trim();
    if (name.isEmpty) {
      _show("İstasyon adı boş olamaz");
      return;
    }

    try {
      await FirebaseFirestore.instance.collection("station_locations").add({
        "name": name,
        "lat": _stationLocation!.latitude,
        "lon": _stationLocation!.longitude,
        "createdAt": FieldValue.serverTimestamp(),
      });


      _show("İstasyon oluşturuldu");

      setState(() {
        _stationLocation = null;
      });
      _stationNameController.clear();
    } catch (e) {
      _show("Hata: $e");
    }
  }


  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 250,
            child: SharedMap(
              editable: true,
              selectedMarker: _selectedLocation,
              initialPolylinePoints: [],
              onTap: (pos) => setState(() => _selectedLocation = pos),
            ),
          ),

          if (_selectedLocation != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                "Lat: ${_selectedLocation!.latitude}, "
                "Lon: ${_selectedLocation!.longitude}",
              ),
            ),

          const SizedBox(height: 12),
          const Text("Yeni Hesap Oluştur",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),

          TextField(
              controller: _emailController,
              decoration: const InputDecoration(labelText: "Email")),
          const SizedBox(height: 8),

          TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: "İsim")),
          const SizedBox(height: 8),

          TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: "Şifre")),

          const SizedBox(height: 8),
          DropdownButton<String>(
            value: _selectedRole,
            items: const [
              DropdownMenuItem(value: "user", child: Text("User")),
              DropdownMenuItem(value: "driver", child: Text("Driver")),
              DropdownMenuItem(value: "admin", child: Text("Admin")),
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
          const SizedBox(height: 32),
          const Text("İstasyon Oluştur",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          SizedBox(height: 12),

          TextField(
            controller: _stationNameController,
            decoration: const InputDecoration(labelText: "İstasyon Adı"),
          ),

          const SizedBox(height: 12),

          SizedBox(
            height: 230,
            child: SharedMap(
              editable: true,
              selectedMarker: _stationLocation,
              initialPolylinePoints: const [],
              onTap: (pos) => setState(() => _stationLocation = pos),
            ),
          ),

          if (_stationLocation != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "İstasyon Konumu → Lat: ${_stationLocation!.latitude}, "
                "Lon: ${_stationLocation!.longitude}",
              ),
            ),

          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _createStation,
            icon: const Icon(Icons.location_on),
            label: const Text("İstasyon Oluştur"),
          ),

        ],
      ),
    );
  }
}

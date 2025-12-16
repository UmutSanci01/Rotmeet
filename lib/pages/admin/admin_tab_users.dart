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


  bool _isEditing = false;
  String? _editingUserId;

  String _selectedRole = "user";
  bool _loading = false;
  LatLng? _selectedLocation;

  void _show(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _resetForm() {
    _emailController.clear();
    _nameController.clear();
    _passwordController.clear();
    setState(() {
      _selectedLocation = null;
      _selectedRole = 'user';
      _isEditing = false;
      _editingUserId = null;
    });
  }

  void _loadUserForEditing(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final uid = doc.id;

    setState(() {
      _isEditing = true;
      _editingUserId = uid;
      _emailController.text = data['email'] ?? '';
      _nameController.text = data['name'] ?? '';
      _passwordController.text = ''; // Password update optional
      _selectedRole = data['role'] ?? 'user';
    });

    // Load location
    final collection =
        _selectedRole == 'driver' ? 'driver_locations' : 'user_locations';

    FirebaseFirestore.instance
        .collection(collection)
        .doc(uid)
        .get()
        .then((locSnap) {
      if (locSnap.exists) {
        final locData = locSnap.data();
        if (locData != null && locData['lat'] != null) {
          setState(() {
            _selectedLocation =
                LatLng(locData['lat'], locData['lon']);
          });
        }
      } else {
        setState(() => _selectedLocation = null);
      }
    });

    // Scroll to top
    // (Optional: use ScrollController)
  }

  Future<void> _submitAccount() async {
    final email = _emailController.text.trim();
    final name = _nameController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || name.isEmpty) {
      _show("Email ve isim gerekli");
      return;
    }
    if (!_isEditing && password.isEmpty) {
      _show("Yeni kullanıcı için şifre gerekli");
      return;
    }

    if (_selectedLocation == null) {
      _show("Lütfen konum seçin");
      return;
    }

    setState(() => _loading = true);

    try {
      String uid;

      if (_isEditing && _editingUserId != null) {
        // --- UPDATE ---
        uid = _editingUserId!;
        
        // Update Firestore
        await FirebaseFirestore.instance.collection("users").doc(uid).update({
          "email": email,
          "name": name,
          "role": _selectedRole,
        });

        // Update Password if provided (Requires Admin SDK or Cloud Function usually, 
        // but here we might just re-auth. For simplicity, we skip Auth password update 
        // or assume we only update DB data. Real auth update requires user re-login).
        if (password.isNotEmpty) {
             _show("Not: Şifre güncelleme admin panelinden desteklenmiyor (güvenlik)");
        }

      } else {
        // --- CREATE ---
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
        uid = cred.user!.uid;

        // User metadata
        await FirebaseFirestore.instance.collection("users").doc(uid).set({
          "email": email,
          "name": name,
          "role": _selectedRole,
          "routeIds": [], // Initialize empty route list
          "createdAt": FieldValue.serverTimestamp(),
        });
      }

      // --- ROLÜNE GÖRE KONUM KAYDI ---
      final loc = {
        "uid": uid,
        "lat": _selectedLocation!.latitude,
        "lon": _selectedLocation!.longitude,
        "updatedAt": FieldValue.serverTimestamp(),
      };

      if (_selectedRole == "user") {
        await FirebaseFirestore.instance
            .collection("user_locations")
            .doc(uid)
            .set(loc, SetOptions(merge: true));
         // Clean up old if needed (not implemented)
      } else if (_selectedRole == "driver") {
        await FirebaseFirestore.instance
            .collection("driver_locations")
            .doc(uid)
            .set(loc, SetOptions(merge: true));
      }

      _show(_isEditing ? "Kullanıcı güncellendi" : "Kullanıcı oluşturuldu.");
      _resetForm();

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
           // --- MAP ---
           SizedBox(
            height: 250,
            child: SharedMap(
              editable: true,
              showControls: false,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(_isEditing ? "Kullanıcıyı Düzenle" : "Yeni Hesap Oluştur",
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
               if (_isEditing)
                 TextButton(onPressed: _resetForm, child: const Text("İptal"))
            ],
          ),
          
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
              decoration: InputDecoration(
                  labelText: _isEditing ? "Şifre (Değiştirilemez)" : "Şifre",
                  enabled: !_isEditing
              )),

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
                  onPressed: _submitAccount,
                  child: Text(_isEditing ? "Güncelle" : "Hesap Oluştur"),
                ),
          
          const Divider(height: 40, thickness: 2),

          // --- USER LIST ---
          const Text("Mevcut Kullanıcılar",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          
          StreamBuilder<QuerySnapshot>(
             stream: FirebaseFirestore.instance.collection('users').orderBy('createdAt', descending: true).snapshots(),
             builder: (context, snapshot) {
                if (!snapshot.hasData) return const CircularProgressIndicator();
                final docs = snapshot.data!.docs;
                
                return Container(
                  height: 200, // Fixed height list
                  decoration: BoxDecoration(border: Border.all(color: Colors.grey)),
                  child: ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data() as Map<String, dynamic>;
                      return ListTile(
                        leading: const Icon(Icons.person),
                        title: Text(data['name'] ?? 'No Name'),
                        subtitle: Text("${data['email']} (${data['role']})"),
                        trailing: const Icon(Icons.edit, color: Colors.blue),
                        onTap: () => _loadUserForEditing(doc),
                      );
                    },
                  ),
                );
             },
          ),


          const Divider(height: 40, thickness: 2),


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
              showControls: false,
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

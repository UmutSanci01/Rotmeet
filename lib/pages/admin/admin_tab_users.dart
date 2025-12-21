//admin_tab_users.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import 'admin_map_controller.dart';

class AdminTabUsers extends StatefulWidget {
  final AdminMapController mapController;
  final TabController tabController;
  final int tabIndex;

  const AdminTabUsers({
    super.key, 
    required this.mapController,
    required this.tabController,
    required this.tabIndex,
  });

  @override
  State<AdminTabUsers> createState() => _AdminTabUsersState();
}

class _AdminTabUsersState extends State<AdminTabUsers> {
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _stationNameController = TextEditingController();
  
  // Locations
  LatLng? _stationLocation;
  LatLng? _selectedLocation; // User/Driver location

  // Editing state
  bool _isEditing = false;
  String? _editingUserId;
  String _selectedRole = "user";
  bool _loading = false;
  
  // Separate variable to track if we are creating a *station* or a *user*
  // If true -> map tap sets station location
  // If false -> map tap sets user location
  bool _isCreatingStation = false;


  @override
  void initState() {
    super.initState();
    // Listen to tab changes to gain control of the map
    widget.tabController.addListener(_handleTabSelection);
    
    // Initial Sync if we started on this tab
    if (widget.tabController.index == widget.tabIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pushMapState());
    }
  }

  @override
  void dispose() {
    widget.tabController.removeListener(_handleTabSelection);
    _emailController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    _stationNameController.dispose();
    super.dispose();
  }

  void _handleTabSelection() {
    if (widget.tabController.index == widget.tabIndex) {
       // We became active!
       _pushMapState();
    }
  }

  void _pushMapState() {
    // 1. Determine what points to show
    List<LatLng> markers = [];
    if (_isCreatingStation && _stationLocation != null) {
      markers.add(_stationLocation!);
    } else if (!_isCreatingStation && _selectedLocation != null) {
      markers.add(_selectedLocation!);
    }

    // 2. Determine tap behavior
    widget.mapController.setOnTap?.call((pos) {
      if (!mounted) return;
      setState(() {
        if (_isCreatingStation) {
          _stationLocation = pos;
        } else {
          _selectedLocation = pos;
        }
      });
      // Refresh markers on map immediately
      _pushMapState(); 
    });

    // 3. Update Markers & Labels & Clear Polyline
    widget.mapController.setMarkers?.call(markers);
    widget.mapController.setPolyline?.call([]); // Clear route lines from other tab
  }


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
      _isCreatingStation = false; // Reset mode
    });
    _pushMapState();
  }

  void _loadUserForEditing(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final uid = doc.id;

    setState(() {
      _isEditing = true;
      _isCreatingStation = false;
      _editingUserId = uid;
      _emailController.text = data['email'] ?? '';
      _nameController.text = data['name'] ?? '';
      _passwordController.text = ''; 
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
            _selectedLocation = LatLng(locData['lat'], locData['lon']);
          });
          
          WidgetsBinding.instance.addPostFrameCallback((_) {
             if (mounted && _selectedLocation != null) {
                widget.mapController.fitBounds?.call([_selectedLocation!]);
             }
          });
        }
      } else {
        setState(() => _selectedLocation = null);
      }
      _pushMapState(); // Push after loading
    });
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
      _show("Lütfen haritadan konum seçin");
      return;
    }

    setState(() => _loading = true);

    try {
      String uid;
      
      if (_isEditing && _editingUserId != null) {
        uid = _editingUserId!;
        await FirebaseFirestore.instance.collection("users").doc(uid).update({
          "email": email,
          "name": name,
          "role": _selectedRole,
        });
      } else {
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);
        uid = cred.user!.uid;

        await FirebaseFirestore.instance.collection("users").doc(uid).set({
          "email": email,
          "name": name,
          "role": _selectedRole,
          "routeIds": [],
          "createdAt": FieldValue.serverTimestamp(),
        });
      }

      final loc = {
        "uid": uid,
        "lat": _selectedLocation!.latitude,
        "lon": _selectedLocation!.longitude,
        "updatedAt": FieldValue.serverTimestamp(),
      };

      if (_selectedRole == "user") {
        await FirebaseFirestore.instance.collection("user_locations").doc(uid).set(loc, SetOptions(merge: true));
      } else if (_selectedRole == "driver") {
        await FirebaseFirestore.instance.collection("driver_locations").doc(uid).set(loc, SetOptions(merge: true));
      }

      _show(_isEditing ? "Kullanıcı güncellendi" : "Kullanıcı oluşturuldu.");
      _resetForm();

    } catch (e) {
      _show("Hata: $e");
    } finally {
      if (mounted) setState(() => _loading = false);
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
        _stationNameController.clear();
        _isCreatingStation = false;
      });
      _pushMapState();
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(_isEditing ? "Kullanıcıyı Düzenle" : "Yeni Hesap Oluştur",
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
               if (_isEditing)
                 TextButton(onPressed: _resetForm, child: const Text("İptal"))
            ],
          ),
          
          if (!_isEditing && !_isCreatingStation)
            const Text("Haritaya dokunarak konum seçebilirsiniz", style: TextStyle(color: Colors.grey, fontSize: 12)),
          
          if (_selectedLocation != null && !_isCreatingStation)
             Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                "Seçilen Konum: ${_selectedLocation!.latitude.toStringAsFixed(4)}, ${_selectedLocation!.longitude.toStringAsFixed(4)}",
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
              ),
            ),


          const SizedBox(height: 12),

          TextField(
              controller: _emailController,
              decoration: const InputDecoration(labelText: "Email"),
              // When focusing on user fields, switch to user mode (disable station mode)
              onTap: () {
                if (_isCreatingStation) {
                   setState(() => _isCreatingStation = false);
                   _pushMapState();
                }
              },
          ),
          const SizedBox(height: 8),

          TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: "İsim")
          ),
          const SizedBox(height: 8),

          TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: _isEditing ? "Şifre (Değiştirilemez)" : "Şifre",
                  enabled: !_isEditing
              )
          ),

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
                  height: 200, 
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

          const Text("İstasyon Oluştur", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          SizedBox(height: 12),
          const Text("Aşağıdaki alana odaklanınca harita istasyon seçim moduna geçer.", style: TextStyle(color: Colors.grey, fontSize: 12)),

          TextField(
            controller: _stationNameController,
            decoration: const InputDecoration(labelText: "İstasyon Adı", border: OutlineInputBorder()),
            onTap: () {
               if (!_isCreatingStation) {
                  setState(() => _isCreatingStation = true);
                  _pushMapState(); // Switch map control to station marker
               }
            },
          ),
          
           if (_stationLocation != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "İstasyon Konumu: ${_stationLocation!.latitude.toStringAsFixed(4)}, ${_stationLocation!.longitude.toStringAsFixed(4)}",
                 style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
              ),
            ),

          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () {
                // Ensure we are in station mode before creating just in case
                if (!_isCreatingStation) {
                   setState(() => _isCreatingStation = true);
                   _pushMapState();
                }
                _createStation();
            },
            icon: const Icon(Icons.location_on),
            label: const Text("İstasyon Oluştur"),
             style: ElevatedButton.styleFrom(
               backgroundColor: _isCreatingStation ? Colors.green.shade100 : null
             ),
          ),
          
          const SizedBox(height: 50),
        ],
      ),
    );
  }
}

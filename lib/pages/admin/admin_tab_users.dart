//admin_tab_users.dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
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

  // Linking state
  final Set<String> _selectedStudentIds = {};
  Map<String, String> _allStudents = {}; // uid -> name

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
    _fetchStudents();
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
    widget.mapController.setPolyline?.call([]); // Clear route lines
    widget.mapController.setPointLabels?.call([]); // Clear labels from other tabs
    widget.mapController.setSelectedMarker?.call(null); // Clear selected marker from other tabs
    widget.mapController.setAutoCalculateRoute?.call(false); // Ensure defaults
    widget.mapController.setOnMarkerTap?.call((index, point) {}); // Clear marker tap logic
  }


  // Fetch students for the parent linking dropdown
  Future<void> _fetchStudents() async {
    final String currentUid = FirebaseAuth.instance.currentUser!.uid; // Adminin ID'si

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'student')
          .where('owner_id', isEqualTo: currentUid) // İŞTE EKSİK OLAN İZOLASYON KİLİDİ
          .get();
    
      final map = <String, String>{};
      for (var doc in snap.docs) {
        map[doc.id] = (doc.data()['name'] ?? 'No Name') as String;
      }
      
      setState(() {
        _allStudents = map;
      });
    } catch (e) {
      print("Öğrencileri çekerken hata: $e"); // Olası bir index hatasını konsolda görmek için
    }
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
      _selectedStudentIds.clear();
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
      
      _selectedStudentIds.clear();
      final sIds = data['studentIds'] as List?;
      if (sIds != null) {
        for (var s in sIds) {
          _selectedStudentIds.add(s.toString());
        }
      }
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
    String emailOrUsername = _emailController.text.trim();
    final name = _nameController.text.trim();
    final password = _passwordController.text;

    if (emailOrUsername.isEmpty || name.isEmpty) {
      _show("Email/Kullanıcı Adı ve isim gerekli");
      return;
    }
    // Location is mandatory for everyone except students (who inherit from parent)
    if (_selectedRole != 'student' && _selectedLocation == null) {
      _show("Lütfen haritadan konum seçin");
      return;
    }
    if (!_isEditing && password.isEmpty) {
      _show("Yeni kullanıcı için şifre gerekli");
      return;
    }

    // For students, convert username to email if needed
    String finalEmail = emailOrUsername;
    if (_selectedRole == 'student' && !finalEmail.contains('@')) {
      finalEmail = "$finalEmail@student.rotmeet.com";
    }

    // Check for duplicate username (if creating new student and logic permits, currently Firebase handles duplicate email error)
    
    // Validate student selection for parents
    // Allowed to be empty if just creating parent first

    setState(() => _loading = true);

    try {
      String uid;
      
      // Admin UID'sini başlangıçta al (hem edit hem create için gerekli)
      final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentAdminUid == null) {
        throw Exception("Admin oturumu bulunamadı, kullanıcı oluşturulamaz.");
      }
      
      if (_isEditing && _editingUserId != null) {
        uid = _editingUserId!;
        // Note: Email update might require re-auth in Firebase Auth, usually admin SDK is detailed. 
        // Here we just update Firestore for simplicity or assume Auth email matches.
        // Changing Auth email from client side requires recent login. 
        // Admin creates users, so editing email/password might fail if not logged in as that user.
        // Let's focus on Firestore updates for now. Password update for OTHER users from client SDK is restricted.
        
        await FirebaseFirestore.instance.collection("users").doc(uid).update({
          "email": finalEmail,
          "name": name,
          "role": _selectedRole,
          "studentIds": _selectedRole == 'parent' ? _selectedStudentIds.toList() : [],
        });
      } else {
        // Secondary Firebase App kullanarak admin oturumunun üzerine yazmadan yeni kullanıcı oluştur.
        const secondaryAppName = 'tempAuthApp';
        FirebaseApp secondaryApp;
        bool shouldDeleteSecondaryApp = false;

        try {
          secondaryApp = Firebase.app(secondaryAppName);
        } catch (e) {
          secondaryApp = await Firebase.initializeApp(
            name: secondaryAppName,
            options: Firebase.app().options,
          );
          shouldDeleteSecondaryApp = true;
        }

        try {
          final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
          
          final tempCred = await secondaryAuth
              .createUserWithEmailAndPassword(email: finalEmail, password: password);
          uid = tempCred.user!.uid;
        } finally {
          if (shouldDeleteSecondaryApp) {
            // Mutlaka temp app kapat ve singleton leak'ini önle.
            await secondaryApp.delete();
          }
        }

        await FirebaseFirestore.instance.collection("users").doc(uid).set({
          "email": finalEmail,
          "username": _selectedRole == 'student' ? emailOrUsername : null,
          "name": name,
          "role": _selectedRole,
          "routeIds": [],
          "studentIds": _selectedRole == 'parent' ? _selectedStudentIds.toList() : [],
          "owner_id": currentAdminUid,
          "createdAt": FieldValue.serverTimestamp(),
        });
      }

      // Refresh student list if we just added a student
      if (_selectedRole == 'student') {
        _fetchStudents();
      }

      // Save/Update Location (If selected)
      if (_selectedLocation != null) {
        final loc = {
          "uid": uid,
          "lat": _selectedLocation!.latitude,
          "lon": _selectedLocation!.longitude,
          "owner_id": currentAdminUid,
          "updatedAt": FieldValue.serverTimestamp(),
        };

        if (_selectedRole == "driver") {
          await FirebaseFirestore.instance.collection("driver_locations").doc(uid).set(loc, SetOptions(merge: true));
        } else {
          await FirebaseFirestore.instance.collection("user_locations").doc(uid).set(loc, SetOptions(merge: true));
        }

        // --- INHERITANCE LOGIC ---
        // If this is a Parent, update all linked students with this location
        if (_selectedRole == 'parent' && _selectedStudentIds.isNotEmpty) {
          for (var sid in _selectedStudentIds) {
             final studentLoc = {
              "uid": sid,
              "lat": _selectedLocation!.latitude,
              "lon": _selectedLocation!.longitude,
              "owner_id": currentAdminUid,
              "updatedAt": FieldValue.serverTimestamp(),
            };
            await FirebaseFirestore.instance.collection("user_locations").doc(sid).set(studentLoc, SetOptions(merge: true));
          }
        }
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
      // Get current admin's UID
      final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentAdminUid == null) {
        _show("Hata: Kullanıcı oturumu bulunamadı");
        return;
      }
      
      await FirebaseFirestore.instance.collection("station_locations").add({
        "name": name,
        "lat": _stationLocation!.latitude,
        "lon": _stationLocation!.longitude,
        "createdAt": FieldValue.serverTimestamp(),
        "owner_id": currentAdminUid, // Data ownership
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
              decoration: InputDecoration(
                labelText: _selectedRole == 'student' ? "Kullanıcı Adı (Örn: ali.yilmaz)" : "Email",
                helperText: _selectedRole == 'student' ? "Gerçek email gerekmez. Giriş için kullanılır." : null,
              ),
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
              DropdownMenuItem(value: "user", child: Text("Kullanıcı (Standart)")),
              DropdownMenuItem(value: "driver", child: Text("Sürücü")),
              DropdownMenuItem(value: "student", child: Text("Öğrenci")),
              DropdownMenuItem(value: "parent", child: Text("Veli")),
              DropdownMenuItem(value: "admin", child: Text("Admin")),
            ],
            onChanged: (v) {
              setState(() => _selectedRole = v!);
              if (v == 'parent') {
                _fetchStudents();
              }
            },
          ),
          
          if (_selectedRole == 'parent') ...[
            const SizedBox(height: 12),
            const Text("Bağlı Öğrenciler", style: TextStyle(fontWeight: FontWeight.bold)),
            Container(
              height: 150,
              decoration: BoxDecoration(border: Border.all(color: Colors.grey)),
              child: ListView(
                children: _allStudents.entries.map((e) {
                  return CheckboxListTile(
                    title: Text(e.value),
                    subtitle: Text(e.key), // uid/username hint
                    value: _selectedStudentIds.contains(e.key),
                    onChanged: (val) {
                      setState(() {
                         if (val == true) _selectedStudentIds.add(e.key);
                         else _selectedStudentIds.remove(e.key);
                      });
                    },
                  );
                }).toList(),
              ),
            ),
          ],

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
             stream: () {
               final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
               if (currentAdminUid == null) return Stream<QuerySnapshot>.empty();
               return FirebaseFirestore.instance
                   .collection('users')
                   .where('owner_id', isEqualTo: currentAdminUid)
                   .orderBy('createdAt', descending: true)
                   .snapshots();
             }(),
             builder: (context, snapshot) {
                // 1. Hata kontrolü
                if (snapshot.hasError) {
                  return Center(
                    child: SelectableText(
                      "Firebase Hatası: ${snapshot.error}",
                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                    ),
                  );
                }

                // 2. Bağlantı/yükleme durumu kontrolü
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                // 3. Veri boş mu kontrolü
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text("Henüz kayıtlı veri bulunmuyor."));
                }

                // 4. Başarıyla geçen durumlarda render et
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

          // const Text("İstasyon Oluştur", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          // SizedBox(height: 12),
          // const Text("Aşağıdaki alana odaklanınca harita istasyon seçim moduna geçer.", style: TextStyle(color: Colors.grey, fontSize: 12)),

          // TextField(
          //   controller: _stationNameController,
          //   decoration: const InputDecoration(labelText: "İstasyon Adı", border: OutlineInputBorder()),
          //   onTap: () {
          //      if (!_isCreatingStation) {
          //         setState(() => _isCreatingStation = true);
          //         _pushMapState(); // Switch map control to station marker
          //      }
          //   },
          // ),
          
          //  if (_stationLocation != null)
          //   Padding(
          //     padding: const EdgeInsets.symmetric(vertical: 8),
          //     child: Text(
          //       "İstasyon Konumu: ${_stationLocation!.latitude.toStringAsFixed(4)}, ${_stationLocation!.longitude.toStringAsFixed(4)}",
          //        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
          //     ),
          //   ),

          // const SizedBox(height: 12),
          // ElevatedButton.icon(
          //   onPressed: () {
          //       // Ensure we are in station mode before creating just in case
          //       if (!_isCreatingStation) {
          //          setState(() => _isCreatingStation = true);
          //          _pushMapState();
          //       }
          //       _createStation();
          //   },
          //   icon: const Icon(Icons.location_on),
          //   label: const Text("İstasyon Oluştur"),
          //    style: ElevatedButton.styleFrom(
          //      backgroundColor: _isCreatingStation ? Colors.green.shade100 : null
          //    ),
          // ),
          
          // const SizedBox(height: 50),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import '../../widgets/shared_map.dart';

class AdminTabRoutes extends StatefulWidget {
  const AdminTabRoutes({super.key});

  @override
  State<AdminTabRoutes> createState() => _AdminTabRoutesState();
}

class _AdminTabRoutesState extends State<AdminTabRoutes> {
  // Key to access SharedMap state (e.g. for triggering route calculation)
  final GlobalKey<SharedMapState> _mapKey = GlobalKey<SharedMapState>();

  // Input
  final _routeNameController = TextEditingController();

  // Selections
  String? _selectedDriverId;
  String? _selectedStationId;
  final Set<String> _selectedUserIds = {};

  // Data caches (id -> name/location)
  Map<String, String> _driverNames = {};
  Map<String, LatLng> _driverLocations = {};

  Map<String, String> _userNames = {};
  Map<String, LatLng> _userLocations = {};

  Map<String, String> _stationNames = {};
  Map<String, LatLng> _stationLocations = {};

  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final fs = FirebaseFirestore.instance;

      // 1. Fetch Users & Drivers (from 'users' collection)
      final usersSnap = await fs.collection('users').get();
      for (var doc in usersSnap.docs) {
        final d = doc.data();
        final role = d['role'];
        final name = d['name'] ?? 'No Name';
        final uid = doc.id;

        if (role == 'driver') {
          _driverNames[uid] = name;
        } else if (role == 'user') {
          _userNames[uid] = name;
        }
      }

      // 2. Fetch Driver Locations
      final driverLocsSnap = await fs.collection('driver_locations').get();
      for (var doc in driverLocsSnap.docs) {
        final d = doc.data();
        final lat = d['lat'];
        final lon = d['lon'];
        if (lat != null && lon != null) {
          _driverLocations[doc.id] = LatLng(lat, lon);
        }
      }

      // 3. Fetch User Locations
      final userLocsSnap = await fs.collection('user_locations').get();
      for (var doc in userLocsSnap.docs) {
        final d = doc.data();
        final lat = d['lat'];
        final lon = d['lon'];
        if (lat != null && lon != null) {
          _userLocations[doc.id] = LatLng(lat, lon);
        }
      }

      // 4. Fetch Stations
      final stationsSnap = await fs.collection('station_locations').get();
      for (var doc in stationsSnap.docs) {
        final d = doc.data();
        final name = d['name'] ?? 'Station';
        final lat = d['lat'];
        final lon = d['lon'];
        if (lat != null && lon != null) {
          _stationNames[doc.id] = name;
          _stationLocations[doc.id] = LatLng(lat, lon);
        }
      }
    } catch (e) {
      debugPrint("Error fetching data: $e");
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text("Veri hatası: $e")));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Combine selected locations into a list: Start(Driver) -> Stops(Users) -> End(Station)
  List<LatLng> get _currentPoints {
    final points = <LatLng>[];

    // 1. Driver (Start)
    if (_selectedDriverId != null &&
        _driverLocations.containsKey(_selectedDriverId)) {
      points.add(_driverLocations[_selectedDriverId]!);
    }

    // 2. Users (Stops)
    // We add them in the order they are in the underlying map keys (stable-ish) 
    // or just iteration order. If specific order is needed, UI needs drag-drop. 
    // For now, we iterate through _userLocations and check if selected.
    // Better: iterate _selectedUserIds to respect selection somewhat, 
    // but Set doesn't guarantee order. 
    // Let's iterate keys of _userNames to keep a consistent list order effectively.
    for (var uid in _userNames.keys) {
      if (_selectedUserIds.contains(uid)) {
        if (_userLocations.containsKey(uid)) {
          points.add(_userLocations[uid]!);
        }
      }
    }

    // 3. Station (End)
    if (_selectedStationId != null &&
        _stationLocations.containsKey(_selectedStationId)) {
      points.add(_stationLocations[_selectedStationId]!);
    }

    return points;
  }

  Future<void> _saveRoute() async {
    // Collect the *calculated* points from the map state if possible, 
    // or at least safe-guard that we have points.
    // The SharedMap holds the official 'points' list and 'routePoints' (polyline).
    // But here we are driving the points via props. 
    
    // Actually, we want to save the result of the OSRM calculation if available.
    // _mapKey.currentState?._routePoints could be accessed if we expose it,
    // but for now let's just save the marker points and let the viewer recalculate 
    // OR ideally we save the polyline geometry.
    //
    // The requirement says: "sürücü... kullanıcılar... istasyon... seçildiğinde... 
    // rotayı kaydet dediğimde... başlangıç, duraklar ve bitiş noktaları güzergah/polyline ile beraber bir paket olarak kaydedilecek"
    
    // We'll grab the route points (polyline) from the map state if computed.
    final routePolyline = _mapKey.currentState?.routePoints ?? [];
    
    // Also the stop markers
    final markerPoints = _currentPoints;

    if (markerPoints.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("En az 2 nokta (Sürücü+İstasyon vs) gerekli")),
      );
      return;
    }

    if (_selectedDriverId == null || _selectedStationId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Sürücü ve İstasyon seçilmeli")),
      );
      return;
    }

    final String defaultName = "${_driverNames[_selectedDriverId]} Rota";
    final String routeName = _routeNameController.text.trim().isNotEmpty 
        ? _routeNameController.text.trim() 
        : defaultName;

    try {
      await FirebaseFirestore.instance.collection("routes").add({
        "name": routeName,
        "driver_id": _selectedDriverId,
        "user_ids": _selectedUserIds.toList(),
        "end_station_id": _selectedStationId,
        "points": routePolyline.isNotEmpty 
            ? routePolyline.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList()
            : markerPoints.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList(), // Fallback to straight lines if no route calc
        "stops": markerPoints.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList(),
        "createdAt": FieldValue.serverTimestamp(),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Rota başarıyla kaydedildi")),
      );
      
      // Reset selection
      setState(() {
        _selectedDriverId = null;
        _selectedUserIds.clear();
        _selectedStationId = null;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Kaydetme hatası: $e")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final points = _currentPoints;

    return Column(
      children: [
        // Map Section
        SizedBox(
          height: 300,
          child: SharedMap(
            key: _mapKey,
            editable: true,
            initialPoints: points, // Pass constructed points
            initialPolylinePoints: [], // Will be populated by SharedMap calculation
            onRouteSaved: (pts) {}, // Not using internal save
          ),
        ),
        
        // Controls Section
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 0. Route Name
                TextField(
                  controller: _routeNameController,
                  decoration: const InputDecoration(
                    labelText: "Rota Adı (İsteğe Bağlı)",
                    hintText: "Örn: Sabah Servisi",
                  ),
                ),
                const SizedBox(height: 16),

                // 1. Driver Selection
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: "Sürücü Seç (Başlangıç)"),
                  value: _selectedDriverId,
                  items: _driverNames.entries.map((e) {
                    final hasLoc = _driverLocations.containsKey(e.key);
                    return DropdownMenuItem(
                      value: e.key,
                      enabled: hasLoc,
                      child: Text("${e.value} ${hasLoc ? '' : '(Konum Yok)'}"),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _selectedDriverId = val),
                ),
                const SizedBox(height: 16),

                // 2. Station Selection
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: "İstasyon Seç (Varış)"),
                  value: _selectedStationId,
                  items: _stationNames.entries.map((e) {
                     final hasLoc = _stationLocations.containsKey(e.key);
                    return DropdownMenuItem(
                      value: e.key,
                      enabled: hasLoc,
                      child: Text("${e.value} ${hasLoc ? '' : '(Konum Yok)'}"),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _selectedStationId = val),
                ),
                const SizedBox(height: 16),
                
                // 3. Users Selection
                const Text("Yolcular (Duraklar)", style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Container(
                  height: 200,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListView(
                    children: _userNames.entries.map((e) {
                      final hasLoc = _userLocations.containsKey(e.key);
                      return CheckboxListTile(
                        title: Text("${e.value} ${hasLoc ? '' : '(Konum Yok)'}"),
                        value: _selectedUserIds.contains(e.key),
                        onChanged: hasLoc ? (bool? selected) {
                          setState(() {
                            if (selected == true) {
                              _selectedUserIds.add(e.key);
                            } else {
                              _selectedUserIds.remove(e.key);
                            }
                          });
                        } : null, // Disable if no location
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),

                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        // Access SharedMap state to trigger route calculation
                        onPressed: points.length > 1 ? () {
                          _mapKey.currentState?.calculateRoute();
                        } : null,
                        icon: const Icon(Icons.route),
                        label: const Text("Rotayı Hesapla"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange, 
                          foregroundColor: Colors.white
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _saveRoute,
                        icon: const Icon(Icons.save),
                        label: const Text("Kaydet"),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green, 
                          foregroundColor: Colors.white),
                      ),
                    ),
                  ],
                )
              ],
            ),
          ),
        ),
      ],
    );
  }
}


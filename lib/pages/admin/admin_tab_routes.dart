// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import 'admin_map_controller.dart';
import '../../utils/arterial_routing_service.dart';

class AdminTabRoutes extends StatefulWidget {
  final AdminMapController mapController;
  final TabController tabController;
  final int tabIndex;

  const AdminTabRoutes({
    super.key,
    required this.mapController,
    required this.tabController,
    required this.tabIndex,
  });

  @override
  State<AdminTabRoutes> createState() => _AdminTabRoutesState();
}

class _AdminTabRoutesState extends State<AdminTabRoutes> {
  // Input
  final _routeNameController = TextEditingController();
  bool _isCollection = false;

  // Selections
  String? _selectedDriverId;
  String? _selectedStationId;
  final Set<String> _selectedUserIds = {};

  // Edit Mode
  String? _editingRouteId;
  List<LatLng> _editingRoutePolyline = []; // To restore polyline on map when editing

  // Data caches (id -> name/location)
  final Map<String, String> _driverNames = {};
  final Map<String, LatLng> _driverLocations = {};

  final Map<String, String> _userNames = {};
  final Map<String, LatLng> _userLocations = {};

  final Map<String, String> _stationNames = {};
  final Map<String, LatLng> _stationLocations = {};

  bool _loading = true;
  bool _calculating = false;

  // Routing results
  final ArterialRoutingService _arterialRoutingService = ArterialRoutingService();
  List<MeetingPoint> _meetingPoints = [];
  List<List<LatLng>> _walkingLines = [];
  List<List<LatLng>> _routeSegments = [];

  // Route stats for the overlay panel.
  String _totalDistance = '0.0 km';
  String _estimatedTime = '0 dk';

  // Notifiers that drive the glass panel inside SharedMap with zero FlutterMap rebuilds.
  // _maxPullNotifier is read by the Slider; writing to it never touches setState.
  // _statsNotifier holds the computed distance/ETA string shown in the stats row.
  final ValueNotifier<double> _maxPullNotifier = ValueNotifier<double>(100.0);
  final ValueNotifier<String> _statsNotifier = ValueNotifier<String>('0.0 km • 0 dk');

  // Convenience getter so routing code can read the current pull value.
  double get _maxPullMeters => _maxPullNotifier.value;

  // Recalculate and publish stats whenever route segments change.
  // Uses latlong2's Distance (Haversine) — already a dependency, always correct.
  void _updateStats(List<List<LatLng>> segments) {
    if (segments.isEmpty) {
      _totalDistance = '0.0 km';
      _estimatedTime = '0 dk';
      _statsNotifier.value = '$_totalDistance • $_estimatedTime';
      return;
    }

    const distCalc = Distance(); // latlong2 Haversine calculator
    double totalMeters = 0.0;

    for (final seg in segments) {
      for (int i = 0; i < seg.length - 1; i++) {
        totalMeters += distCalc.as(LengthUnit.Meter, seg[i], seg[i + 1]);
      }
    }

    final int totalMinutes = (totalMeters / 8.33 / 60).round();
    _totalDistance = '${(totalMeters / 1000.0).toStringAsFixed(2)} km';
    _estimatedTime = '$totalMinutes dk';
    _statsNotifier.value = '$_totalDistance • $_estimatedTime';
  }


  @override
  void initState() {
    super.initState();
    _fetchData();
    widget.tabController.addListener(_handleTabSelection);

    // ALL controller-setter calls that trigger setState in the parent AdminPage
    // must be deferred. AdminPage is still building its TabBarView when initState
    // runs, so calling them synchronously causes "setState during build".
    // One addPostFrameCallback covers every call so they execute in a single safe
    // frame — after the current build pass has fully completed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Wire ValueNotifiers once. SharedMap subscribes to them; the panel
      // rebuilds itself internally with no further setState chain.
      widget.mapController.setPullNotifier?.call(_maxPullNotifier);
      widget.mapController.setStatsNotifier?.call(_statsNotifier);

      // Wire action callbacks the glass panel buttons use.
      widget.mapController.setCalculateRouting?.call(_calculateRouting);
      widget.mapController.setSaveRoute?.call(_saveRoute);

      // Wire state-getter lambdas so the panel can read live state.
      widget.mapController.setIsCalculating?.call(() => _calculating);
      widget.mapController.setHasPoints?.call(() => _currentPoints.length > 1);
      widget.mapController.setEditingRouteId?.call(() => _editingRouteId);

      // Push full map state if this tab is already active at startup.
      if (widget.tabController.index == widget.tabIndex) {
        _pushMapState();
      }
    });
  }

  @override
  void dispose() {
    widget.tabController.removeListener(_handleTabSelection);
    _routeNameController.dispose();
    _maxPullNotifier.dispose();
    _statsNotifier.dispose();
    super.dispose();
  }


  void _handleTabSelection() {
    if (widget.tabController.index == widget.tabIndex) {
      _pushMapState();
    }
  }

  void _pushMapState() {
     if (!mounted) return;
     final points = _currentPoints;
     widget.mapController.setMarkers?.call(points);
     widget.mapController.setRouteSegments?.call(
         _editingRoutePolyline.isNotEmpty ? [_editingRoutePolyline] : _routeSegments);
     widget.mapController.setOnTap?.call((_) {});
     widget.mapController.setSelectedMarker?.call(null);
     widget.mapController.setAutoCalculateRoute?.call(_editingRouteId == null);
     widget.mapController.setPointLabels?.call([]);
     widget.mapController.setOnMarkerTap?.call((i, p) {});
     widget.mapController.setMeetingPoints?.call(
         _meetingPoints.map((m) => m.location).toList());
     widget.mapController.setWalkingLines?.call(_walkingLines);
     // Refresh button-state notifiers so the panel redraws button enabled-state.
     widget.mapController.setIsCalculating?.call(() => _calculating);
     widget.mapController.setHasPoints?.call(() => _currentPoints.length > 1);
     widget.mapController.setEditingRouteId?.call(() => _editingRouteId);

    if (_meetingPoints.isNotEmpty) {
      widget.mapController.fitBounds?.call(
          _meetingPoints.map((m) => m.location).toList());
    } else if (points.isNotEmpty) {
      widget.mapController.fitBounds?.call(points);
    }
  }

  Future<void> _calculateRouting() async {
    if (_selectedUserIds.isEmpty || _selectedStationId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Yolcular ve istasyon seçilmeli")),
      );
      return;
    }

    setState(() => _calculating = true);

    try {
      // Convert selected users to Passenger list
      final passengers = <Passenger>[];
      for (final uid in _selectedUserIds) {
        if (_userLocations.containsKey(uid)) {
          final loc = _userLocations[uid]!;
          passengers.add(Passenger(
            id: uid,
            lat: loc.latitude,
            lng: loc.longitude,
          ));
        }
      }

      final stationLoc = _stationLocations[_selectedStationId];
      if (stationLoc == null) {
        throw Exception("İstasyon konumu bulunamadı");
      }
      final destination = LatLng(stationLoc.latitude, stationLoc.longitude);

      final startLocation = _driverLocations[_selectedDriverId!];
      if (startLocation == null) {
        throw Exception('Sürücü konumu alınamadı');
      }

      final macroCenters = _arterialRoutingService.calculateMacroCenters(
        passengers,
        startLocation,
        destination,
        maxPullMeters: _maxPullMeters,
      );
      if (macroCenters.isNotEmpty) {
        final deltaLat = destination.latitude - startLocation.latitude;
        final deltaLng = destination.longitude - startLocation.longitude;
        macroCenters.sort((a, b) {
          final aKey = (a.latitude - startLocation.latitude) * deltaLat +
              (a.longitude - startLocation.longitude) * deltaLng;
          final bKey = (b.latitude - startLocation.latitude) * deltaLat +
              (b.longitude - startLocation.longitude) * deltaLng;
          return aKey.compareTo(bKey);
        });
      }

      final baselineRoute = await _arterialRoutingService.fetchBaselineRoute(startLocation, destination, macroCenters);
      if (baselineRoute.isEmpty) {
        setState(() => _calculating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Main artery routing failed. OSRM Demo server might be busy. Please try again in 10 seconds.'),
          ),
        );
        return;
      }
      final projectedPoints = _arterialRoutingService.projectPassengersToRoute(passengers, baselineRoute);
      final meetingPoints = _arterialRoutingService.clusterProjectedPoints(projectedPoints, baselineRoute);

      final walkingLines = <List<LatLng>>[];
      for (final meetingPoint in meetingPoints) {
        for (final passengerId in meetingPoint.passengerIds) {
          final passengerLoc = _userLocations[passengerId];
          if (passengerLoc != null) {
            walkingLines.add([passengerLoc, meetingPoint.location]);
          }
        }
      }

      // Split baseline route into colored segments for visualization
      final routeSegments = _arterialRoutingService.splitRouteByStops(baselineRoute, meetingPoints);

      setState(() {
        _meetingPoints = meetingPoints;
        _walkingLines = walkingLines;
        _routeSegments = routeSegments;
        _calculating = false;
      });

      // Update stats notifier — the panel rebuilds itself via ValueListenableBuilder,
      // FlutterMap is NOT touched.
      _updateStats(routeSegments);

      widget.mapController.setMeetingPoints?.call(
          meetingPoints.map((m) => m.location).toList());
      widget.mapController.setWalkingLines?.call(walkingLines);
      widget.mapController.setRouteSegments?.call(routeSegments);

      if (meetingPoints.isNotEmpty) {
        widget.mapController.fitBounds?.call(
            meetingPoints.map((m) => m.location).toList());
      }

    } catch (e) {
      setState(() => _calculating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Hesaplama hatası: $e")),
      );
    }
  }


  Future<void> _fetchData() async {
    final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentAdminUid == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Hata: Kullanıcı oturumu bulunamadı")),
        );
      }
      setState(() => _loading = false);
      return;
    }

    try {
      final fs = FirebaseFirestore.instance;

      // 1. Fetch Users & Drivers (from 'users' collection)
      final usersSnap = await fs.collection('users')
        .where('owner_id', isEqualTo: currentAdminUid)
        .get();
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
      final driverLocsSnap = await fs.collection('driver_locations')
        .where('owner_id', isEqualTo: currentAdminUid)
        .get();
      for (var doc in driverLocsSnap.docs) {
        final d = doc.data();
        final lat = d['lat'];
        final lon = d['lon'];
        if (lat != null && lon != null) {
          _driverLocations[doc.id] = LatLng(lat, lon);
        }
      }

      // 3. Fetch User Locations
      final userLocsSnap = await fs.collection('user_locations')
        .where('owner_id', isEqualTo: currentAdminUid)
        .get();
      for (var doc in userLocsSnap.docs) {
        final d = doc.data();
        final lat = d['lat'];
        final lon = d['lon'];
        if (lat != null && lon != null) {
          _userLocations[doc.id] = LatLng(lat, lon);
        }
      }

      // 4. Fetch Stations
      final stationsSnap = await fs.collection('station_locations')
        .where('owner_id', isEqualTo: currentAdminUid)
        .get();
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

  // Combine selected locations into a list with metadata: Start(Driver) -> Stops(Users) -> End(Station)
  List<Map<String, dynamic>> get _currentStopsWithIds {
    final stops = <Map<String, dynamic>>[];

    // 1. Driver (Start)
    if (_selectedDriverId != null &&
        _driverLocations.containsKey(_selectedDriverId)) {
      final loc = _driverLocations[_selectedDriverId]!;
      stops.add({
        "id": _selectedDriverId,
        "type": "driver",
        "lat": loc.latitude,
        "lon": loc.longitude,
      });
    }

    // 2. Users (Stops)
    for (var uid in _userNames.keys) {
      if (_selectedUserIds.contains(uid)) {
        if (_userLocations.containsKey(uid)) {
          final loc = _userLocations[uid]!;
          stops.add({
            "id": uid,
            "lat": loc.latitude,
            "lon": loc.longitude,
          });
        }
      }
    }

    // 3. Station (End)
    if (_selectedStationId != null &&
        _stationLocations.containsKey(_selectedStationId)) {
      final loc = _stationLocations[_selectedStationId]!;
      stops.add({
        "id": _selectedStationId,
        "type": "station",
        "lat": loc.latitude,
        "lon": loc.longitude,
      });
    }

    return stops;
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

  void _resetForm() {
    setState(() {
      _selectedDriverId = null;
      _selectedUserIds.clear();
      _selectedStationId = null;
      _routeNameController.clear();
      _editingRouteId = null;
      _editingRouteId = null;
      _editingRoutePolyline = [];
      _routeSegments = [];
      _isCollection = false;
    });
    _updateStats([]);
    _pushMapState();
  }

  void _loadForEditing(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    setState(() {
      _editingRouteId = doc.id;
      _routeNameController.text = data['name'] ?? '';
      _isCollection = data['is_collection'] ?? false;
      _selectedDriverId = data['driver_id'];
      _selectedStationId = data['end_station_id'];
      
      _selectedUserIds.clear();
      final users = data['user_ids'] as List?;
      if (users != null) {
        for (var u in users) {
          _selectedUserIds.add(u.toString());
        }
      }

      // Restore stored polyline so map looks correct immediately
      _editingRoutePolyline = [];
      final pts = data['points'] as List?;
      if (pts != null) {
        for (var p in pts) {
          final lat = p['lat'];
          final lon = p['lon'];
          if (lat != null && lon != null) {
            _editingRoutePolyline.add(LatLng(lat, lon));
          }
        }
      }
      
      _routeSegments = _editingRoutePolyline.isNotEmpty
          ? [_editingRoutePolyline]
          : [];
    });
    // Update stats for the saved route immediately.
    _updateStats(_routeSegments);
    _pushMapState();
  }

  Future<void> _deleteRoute(DocumentSnapshot doc) async {
    final data = doc.data() as Map<String, dynamic>;
    final driverId = data['driver_id'] as String?;
    final userIds = List<String>.from((data['user_ids'] as List? ?? []).map((e) => e.toString()));
    final routeId = doc.id;

    try {
      // 1. Delete from routes
      await FirebaseFirestore.instance.collection('routes').doc(routeId).delete();

      // 2. Remove from driver
      if (driverId != null) {
        await FirebaseFirestore.instance.collection('users').doc(driverId).update({
          'routeIds': FieldValue.arrayRemove([routeId]),
        });
      }

      // 3. Remove from passengers
      for (var uid in userIds) {
         await FirebaseFirestore.instance.collection('users').doc(uid).update({
          'routeIds': FieldValue.arrayRemove([routeId]),
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Rota silindi")),
      );
      
      if (_editingRouteId == routeId) {
        _resetForm();
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Silme hatası: $e")),
      );
    }
  }

  Future<void> _saveRoute() async {
    // Collect the *calculated* points from the map state if possible
    final routePolyline = widget.mapController.getRoutePolyline?.call() ?? [];
    
    // Also the stop markers
    final markerPoints = _currentPoints;
    final stopsWithIds = _currentStopsWithIds;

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

    // Get current admin's UID
    final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentAdminUid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Hata: Kullanıcı oturumu bulunamadı")),
      );
      return;
    }

    // Data to save
    final Map<String, dynamic> routeData = {
      "name": routeName,
      "is_collection": _isCollection,
      "driver_id": _selectedDriverId,
      "user_ids": _selectedUserIds.toList(),
      "end_station_id": _selectedStationId,
      // Use calculated polyline if available, otherwise fallback to existing editing one or markers
      "points": routePolyline.isNotEmpty 
          ? routePolyline.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList()
          : (_editingRoutePolyline.isNotEmpty 
              ? _editingRoutePolyline.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList()
              : markerPoints.map((p) => {"lat": p.latitude, "lon": p.longitude}).toList()),
      "stops": stopsWithIds,
      "createdAt": FieldValue.serverTimestamp(),
      "owner_id": currentAdminUid, // Data ownership
    };

    try {
      if (_editingRouteId == null) {
        // --- CREATE NEW ---
        final docRef = await FirebaseFirestore.instance.collection("routes").add(routeData);

        // Update Driver
        await FirebaseFirestore.instance.collection("users").doc(_selectedDriverId).update({
          "routeIds": FieldValue.arrayUnion([docRef.id]),
        });

        // Update Passengers
        for (var uid in _selectedUserIds) {
          await FirebaseFirestore.instance.collection("users").doc(uid).update({
            "routeIds": FieldValue.arrayUnion([docRef.id]),
          });
        }

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Rota oluşturuldu")),
        );
      } else {
        // --- UPDATE EXISTING ---
        // Fetch old data to handle driver/user changes
        final oldDoc = await FirebaseFirestore.instance.collection("routes").doc(_editingRouteId).get();
        final oldData = oldDoc.data() as Map<String, dynamic>;
        final oldDriverId = oldData['driver_id'] as String?;
        final oldUserIds = List<String>.from((oldData['user_ids'] as List? ?? []).map((e) => e.toString()));

        // Remove owner_id from update data (immutable field - set only once on create)
        final updateData = Map<String, dynamic>.from(routeData);
        updateData.remove('owner_id');

        await FirebaseFirestore.instance.collection("routes").doc(_editingRouteId).update(updateData);

        // 1. Handle Driver Change
        if (oldDriverId != null && oldDriverId != _selectedDriverId) {
          await FirebaseFirestore.instance.collection("users").doc(oldDriverId).update({
            "routeIds": FieldValue.arrayRemove([_editingRouteId]),
          });
          await FirebaseFirestore.instance.collection("users").doc(_selectedDriverId).update({
            "routeIds": FieldValue.arrayUnion([_editingRouteId]),
          });
        } 
        else if (_selectedDriverId != null) {
           await FirebaseFirestore.instance.collection("users").doc(_selectedDriverId).update({
            "routeIds": FieldValue.arrayUnion([_editingRouteId]),
          });
        }

        // 2. Handle Passenger Changes
        // Users removed from route
        final removedUsers = oldUserIds.where((uid) => !_selectedUserIds.contains(uid)).toList();
        for (var uid in removedUsers) {
           await FirebaseFirestore.instance.collection("users").doc(uid).update({
            "routeIds": FieldValue.arrayRemove([_editingRouteId]),
          });
        }

        // Users added to route
        final addedUsers = _selectedUserIds.where((uid) => !oldUserIds.contains(uid)).toList();
        for (var uid in addedUsers) {
           await FirebaseFirestore.instance.collection("users").doc(uid).update({
            "routeIds": FieldValue.arrayUnion([_editingRouteId]),
          });
        }

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Rota güncellendi")),
        );
      }
      
      _resetForm();

    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Kaydetme hatası: $e")),
      );
    }
  }

  // _buildMapOverlay() removed — the panel is now owned by SharedMap and driven
  // purely by ValueNotifier<double> / ValueNotifier<String> to avoid FlutterMap rebuilds.

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Form Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
               Text(
                _editingRouteId == null ? "Yeni Rota Oluştur" : "Rotayı Düzenle", 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)
              ),
              if (_editingRouteId != null)
                TextButton.icon(
                  onPressed: _resetForm,
                  icon: const Icon(Icons.cancel, size: 16),
                  label: const Text("İptal"),
                )
            ],
          ),
          const SizedBox(height: 16),

          // 0. Route Name
          TextField(
            controller: _routeNameController,
            decoration: const InputDecoration(
              labelText: "Rota Adı (İsteğe Bağlı)",
              hintText: "Örn: Sabah Servisi",
            ),
          ),

          // 0.1 Collection Route Checkbox
          CheckboxListTile(
            title: const Text("Toplama Rotası"),
            subtitle: const Text("İşaretlenirse rota bitiminde dönüş rotası oluşur"),
            value: _isCollection,
            onChanged: (val) => setState(() => _isCollection = val ?? false),
          ),
          const SizedBox(height: 16),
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
            onChanged: (val) {
               setState(() {
                 _selectedDriverId = val;
                 _editingRoutePolyline = [];
               });
               _pushMapState();
            }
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
            onChanged: (val) {
               setState(() {
                 _selectedStationId = val;
                 _editingRoutePolyline = [];
               });
               _pushMapState();
            }
          ),
          const SizedBox(height: 16),
          
          // 3. Users Selection
          const Text("Yolcular (Duraklar)", style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Container(
            height: 150,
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
                      _editingRoutePolyline = []; // Clear static polyline
                    });
                    _pushMapState();
                  } : null, 
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          const Divider(height: 32, thickness: 1),
          
          // Existing Routes List
          const Text("Mevcut Rotalar", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot>(
            stream: () {
              final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
              if (currentAdminUid == null) {
                return Stream<QuerySnapshot>.empty();
              }
              return FirebaseFirestore.instance
                .collection('routes')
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

              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data() as Map<String, dynamic>;
                  final name = data['name'] ?? 'İsimsiz Rota';
                  final driverId = data['driver_id'];
                  final driverName = _driverNames[driverId] ?? 'Bilinmeyen Sürücü';
                  
                  // Ownership check: Allow edit/delete if:
                  // 1. Current user is the owner (owner_id matches current admin)
                  // 2. Data is old (owner_id is null)
                  final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
                  final dataOwnerId = data['owner_id'] as String?;
                  final isOwner = dataOwnerId == null || dataOwnerId == currentAdminUid;

                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      title: Text(name),
                      subtitle: Text("Sürücü: $driverName"),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit, color: Colors.blue),
                            onPressed: isOwner ? () => _loadForEditing(doc) : null,
                            tooltip: isOwner ? 'Düzenle' : 'Sadece sahibi düzenleyebilir',
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: isOwner ? () => _deleteRoute(doc) : null,
                            tooltip: isOwner ? 'Sil' : 'Sadece sahibi silebilir',
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 50), 
        ],
      ),
    );
  }
}



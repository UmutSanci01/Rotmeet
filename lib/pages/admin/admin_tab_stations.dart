// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import 'admin_map_controller.dart';

class AdminTabStations extends StatefulWidget {
  final AdminMapController mapController;
  final TabController tabController;
  final int tabIndex;

  const AdminTabStations({
    super.key,
    required this.mapController,
    required this.tabController,
    required this.tabIndex,
  });

  @override
  State<AdminTabStations> createState() => _AdminTabStationsState();
}

class _AdminTabStationsState extends State<AdminTabStations> {
  // Input
  final _nameController = TextEditingController();
  final _latController = TextEditingController();
  final _lonController = TextEditingController();

  // State
  bool _loading = true;
  String? _editingStationId;
  
  // Data caches
  Map<String, Map<String, dynamic>> _stations = {}; // id -> data
  // Reverse map for finding ID by location (rough approximation)
  // Since we have exact coordinates from our local list, exact match should work.
  
  @override
  void initState() {
    super.initState();
    _fetchStations();
    
    widget.tabController.addListener(_handleTabSelection);
    if (widget.tabController.index == widget.tabIndex) {
       WidgetsBinding.instance.addPostFrameCallback((_) => _pushMapState());
    }
  }
  
  @override
  void dispose() {
    widget.tabController.removeListener(_handleTabSelection);
    _nameController.dispose();
    _latController.dispose();
    _lonController.dispose();
    super.dispose();
  }

  void _handleTabSelection() {
    if (widget.tabController.index == widget.tabIndex) {
      _setupMapInteractions();
      _pushMapState();
    }
  }

  void _setupMapInteractions() {
     // 1. Map Tap: Pick coordinate for form
     widget.mapController.setOnTap?.call((latlng) {
        setState(() {
          _latController.text = latlng.latitude.toString();
          _lonController.text = latlng.longitude.toString();
        });
        // Visual feedback: Show the selected marker
        widget.mapController.setSelectedMarker?.call(latlng);
     });

     // 2. Marker Tap: Select station
     widget.mapController.setOnMarkerTap?.call((index, point) {
        // Find which station this is
        // We know the index corresponds to the list we pushed.
        // But map controller is just a bridge. SharedMap's _points list matches what we sent.
        // We sent _stations values converted to points.
        // Let's rely on finding by coordinate or maintaining order.
        // The order in _pushMapState is iteration order of _stations. 
        // Dart map iteration order is insertion order usually, but let's be safe.
        // We can just iterate to find the matching lat/lon.
        
        String? foundId;
        _stations.forEach((id, data) {
          final lat = data['lat'];
          final lon = data['lon'];
          if (lat == point.latitude && lon == point.longitude) {
            foundId = id;
          }
        });

        if (foundId != null) {
          _loadForEditing(foundId!, _stations[foundId]!);
        }
     });

     // 3. Disable Auto Route
     widget.mapController.setAutoCalculateRoute?.call(false);
  }

  void _pushMapState() {
     if (!mounted) return;
     
     // Ensure interactions are set up if we are active
     if (widget.tabController.index == widget.tabIndex) {
        // We call this again to be sure, mostly for setAutoCalculateRoute persistence if map rebuilt
        // But better to do it in _setupMapInteractions which we call on tab switch.
        // However, if we just fetched data, we might want to refresh.
        widget.mapController.setAutoCalculateRoute?.call(false);
     }

     final points = <LatLng>[];
     final labels = <String>[];
     
     _stations.forEach((id, data) {
       final lat = data['lat'];
       final lon = data['lon'];
       final name = data['name'] ?? 'Station';
       if (lat != null && lon != null) {
         points.add(LatLng(lat, lon));
         labels.add(name);
       }
     });

     widget.mapController.setMarkers?.call(points);
     widget.mapController.setPointLabels?.call(labels);
     widget.mapController.setPolyline?.call([]); 
     
     // Restore selected marker visual if we are editing
     if (_editingStationId != null && _latController.text.isNotEmpty && _lonController.text.isNotEmpty) {
        final lat = double.tryParse(_latController.text);
        final lon = double.tryParse(_lonController.text);
        if (lat != null && lon != null) {
           widget.mapController.setSelectedMarker?.call(LatLng(lat, lon));
        }
     } else {
        widget.mapController.setSelectedMarker?.call(null);
     } 
     
     if (points.isNotEmpty) {
       widget.mapController.fitBounds?.call(points);
     }
  }

  Future<void> _fetchStations() async {
    try {
      final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentAdminUid == null) {
        debugPrint("Error: No current user found");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Hata: Kullanıcı oturumu bulunamadı")),
          );
        }
        return;
      }
      
      final snap = await FirebaseFirestore.instance
        .collection('station_locations')
        .where(
          Filter.or(
            Filter('owner_id', isEqualTo: currentAdminUid),
            Filter('owner_id', isNull: true),
          ),
        )
        .get();
        
      final newStations = <String, Map<String, dynamic>>{};
      
      for (var doc in snap.docs) {
        newStations[doc.id] = doc.data();
      }

      if (mounted) {
        setState(() {
          _stations = newStations;
          _loading = false;
        });
        if (widget.tabController.index == widget.tabIndex) {
          _pushMapState();
        }
      }
    } catch (e) {
      debugPrint("Error fetching stations: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Hata: $e")));
      }
    }
  }

  void _resetForm() {
    setState(() {
      _editingStationId = null;
      _nameController.clear();
      _latController.clear();
      _lonController.clear();
    });
    // Clear selected marker visual
    widget.mapController.setSelectedMarker?.call(null);
  }

  void _loadForEditing(String id, Map<String, dynamic> data) {
    setState(() {
      _editingStationId = id;
      _nameController.text = data['name'] ?? '';
      _latController.text = data['lat']?.toString() ?? '';
      _lonController.text = data['lon']?.toString() ?? '';
    });
    // Show visual marker
    final lat = data['lat'];
    final lon = data['lon'];
    if (lat != null && lon != null) {
      widget.mapController.setSelectedMarker?.call(LatLng(lat, lon));
    }
  }

  Future<void> _saveStation() async {
    final name = _nameController.text.trim();
    final latStr = _latController.text.trim();
    final lonStr = _lonController.text.trim();

    if (name.isEmpty || latStr.isEmpty || lonStr.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Lütfen tüm alanları doldurun")),
      );
      return;
    }

    final lat = double.tryParse(latStr);
    final lon = double.tryParse(lonStr);

    if (lat == null || lon == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Geçersiz koordinat")),
      );
      return;
    }

    final data = {
      'name': name,
      'lat': lat,
      'lon': lon,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      if (_editingStationId == null) {
        // Get current admin's UID
        final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
        if (currentAdminUid == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Hata: Kullanıcı oturumu bulunamadı")),
          );
          return;
        }
        
        // Add owner_id for new stations
        data['owner_id'] = currentAdminUid;
        
        // Create
        await FirebaseFirestore.instance.collection('station_locations').add(data);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("İstasyon eklendi")),
        );
      } else {
        // Update - remove owner_id to preserve the original owner (immutable field)
        final updateData = Map<String, dynamic>.from(data);
        updateData.remove('owner_id');
        await FirebaseFirestore.instance.collection('station_locations').doc(_editingStationId).update(updateData);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("İstasyon güncellendi")),
        );
      }
      
      _resetForm();
      _fetchStations(); // Refresh list

    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Kaydetme hatası: $e")),
      );
    }
  }

  Future<void> _deleteStation(String id) async {
    try {
      await FirebaseFirestore.instance.collection('station_locations').doc(id).delete();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("İstasyon silindi")),
      );
      _fetchStations();
      if (_editingStationId == id) {
        _resetForm();
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Silme hatası: $e")),
      );
    }
  }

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
                _editingStationId == null ? "Yeni İstasyon Ekle" : "İstasyonu Düzenle", 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)
              ),
              if (_editingStationId != null)
                TextButton.icon(
                  onPressed: _resetForm,
                  icon: const Icon(Icons.cancel, size: 16),
                  label: const Text("İptal"),
                )
            ],
          ),
          const SizedBox(height: 16),
          
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: "İstasyon Adı",
              hintText: "Örn: Ana Durak",
            ),
          ),
          const SizedBox(height: 12),
          
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _latController,
                  decoration: const InputDecoration(labelText: "Enlem (Lat)"),
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _lonController,
                  decoration: const InputDecoration(labelText: "Boylam (Lon)"),
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: Text("Not: Haritaya tıklayarak konum seçebilirsiniz. İşaretlenen konum kırmızı raptiye ile gösterilir.", style: TextStyle(fontSize: 12, color: Colors.grey)),
          ),

          ElevatedButton.icon(
            onPressed: _saveStation,
            icon: const Icon(Icons.save),
            label: Text(_editingStationId == null ? "Ekle" : "Güncelle"),
            style: ElevatedButton.styleFrom(
              backgroundColor: _editingStationId == null ? Colors.blue : Colors.green,
              foregroundColor: Colors.white,
            ),
          ),
          
          const Divider(height: 32, thickness: 1),
          
          const Text("Mevcut İstasyonlar", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),

          _stations.isEmpty 
          ? const Text("Kayıtlı istasyon yok.")
          : ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _stations.length,
              itemBuilder: (context, index) {
                final id = _stations.keys.elementAt(index);
                final data = _stations[id]!;
                final name = data['name'] ?? 'İsimsiz';
                final lat = data['lat'];
                final lon = data['lon'];
                final isEditing = id == _editingStationId;
                
                // Ownership check: Allow edit/delete if:
                // 1. Current user is the owner (owner_id matches current admin)
                // 2. Data is old (owner_id is null)
                final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;
                final dataOwnerId = data['owner_id'] as String?;
                final isOwner = dataOwnerId == null || dataOwnerId == currentAdminUid;

                return Card(
                  color: isEditing ? Colors.blue.shade50 : null,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    title: Text(name, style: TextStyle(fontWeight: isEditing ? FontWeight.bold : FontWeight.normal)),
                    subtitle: Text("$lat, $lon"),
                    onTap: isOwner ? () => _loadForEditing(id, data) : null, // Allow list tap to edit too (only if owner)
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.blue),
                          onPressed: isOwner ? () => _loadForEditing(id, data) : null,
                          tooltip: isOwner ? 'Düzenle' : 'Sadece sahibi düzenleyebilir',
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: isOwner ? () => _deleteStation(id) : null,
                          tooltip: isOwner ? 'Sil' : 'Sadece sahibi silebilir',
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
             const SizedBox(height: 50), 
        ],
      ),
    );
  }
}

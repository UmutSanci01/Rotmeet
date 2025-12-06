import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
// optional: install flutter_map_cancellable_tile_provider and import here to improve web tile performance
// import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';

/// Ortak harita bileşeni. flutter_map + OpenStreetMap kullanıyor.
/// Editable: true -> harita etkileşimli (sürükleme, zoom)
/// Editable: false -> sadece görüntüleme modu
class SharedMap extends StatefulWidget {
  final bool editable;
  final List<LatLng>? initialPoints;
  final List<LatLng>? initialPolylinePoints;
  final void Function(List<LatLng> points)? onRouteSaved;
  final LatLng? initialCenter;
  final double initialZoom;

  const SharedMap({
    super.key,
    this.editable = false,
    this.initialPoints,
    this.initialPolylinePoints,
    this.onRouteSaved,
    this.initialCenter,
    this.initialZoom = 13.0,
  });

  @override
  State<SharedMap> createState() => _SharedMapState();

  static void addUserMarker(String uid, LatLng latLng) {

  }
}

class _SharedMapState extends State<SharedMap> {
  late MapController _mapController;
  List<LatLng> _points = [];
  List<LatLng> _polylinePoints = [];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _points = widget.initialPoints ?? [];
    _polylinePoints = widget.initialPolylinePoints ?? [];
  }

  @override
  void didUpdateWidget(covariant SharedMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If parent provided new points (e.g. loaded from Firestore), update internal state
    if (widget.initialPoints != oldWidget.initialPoints) {
      setState(() {
        _points = widget.initialPoints ?? [];
      });
      // Auto-fit map bounds to all points if points were loaded
      if (_points.isNotEmpty) {
        _fitBounds();
      }
    }
    if (widget.initialPolylinePoints != oldWidget.initialPolylinePoints) {
      setState(() {
        _polylinePoints = widget.initialPolylinePoints ?? [];
      });
    }
  }

  void _fitBounds() {
    if (_points.isEmpty) return;
    
    // Compute bounding box from all points
    double minLat = _points.first.latitude;
    double maxLat = _points.first.latitude;
    double minLng = _points.first.longitude;
    double maxLng = _points.first.longitude;

    for (final point in _points) {
      minLat = minLat > point.latitude ? point.latitude : minLat;
      maxLat = maxLat < point.latitude ? point.latitude : maxLat;
      minLng = minLng > point.longitude ? point.longitude : minLng;
      maxLng = maxLng < point.longitude ? point.longitude : maxLng;
    }

    // Center and compute zoom to fit bounds with padding
    final center = LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2);
    final distance = const Distance().distance(
      LatLng(minLat, minLng),
      LatLng(maxLat, maxLng),
    );

    // Compute zoom level based on distance (rough estimate)
    final zoom = _computeZoomForDistance(distance);

    // Use mapController to animate to the new center and zoom
    _mapController.move(center, zoom);
  }

  double _computeZoomForDistance(double distanceMeters) {
    // Rough formula: 360 / (2^(zoom+8)) * metersPerPixel ≈ distanceMeters
    // For a typical screen width ~400px, this gives us a reasonable zoom
    if (distanceMeters < 500) return 15.0;
    if (distanceMeters < 2000) return 13.0;
    if (distanceMeters < 10000) return 11.0;
    if (distanceMeters < 50000) return 9.0;
    return 7.0;
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _tryAddPoint(LatLng point) async {
    // Check if point is on land using Nominatim reverse geocoding
    final onLand = await _isOnLand(point);
    if (!onLand) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Seçilen nokta kara değil — lütfen başka bir nokta seçin.')));
      return;
    }

    // Point passed validation, add it to the route
    setState(() {
      _points.add(point);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Nokta eklendi (${_points.length} toplam)')),
    );
  }

  Future<bool> _isOnLand(LatLng point) async {
    try {
      final url = Uri.parse('https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${point.latitude}&lon=${point.longitude}&zoom=18');
      final resp = await http.get(
        url, 
        headers: {'User-Agent': 'RotmeetApp/1.0 (+https://example.com)'}
      ).timeout(const Duration(seconds: 5));
      
      if (resp.statusCode != 200) return false;
      
      final jsonBody = json.decode(resp.body) as Map<String, dynamic>;
      
      // Check for error responses
      if (jsonBody.containsKey('error')) return false;
      
      // Get address classification (e.g., "water", "forest", "building", "road", etc.)
      final addressClass = jsonBody['address_type'] as String?;
      final displayName = jsonBody['display_name'] as String?;
      
      // Reject water bodies, natural features, parks (unless they have a specific address)
      if (addressClass != null) {
        final landExcludeList = ['water', 'waterway', 'bay', 'sea', 'lake', 'river', 'ocean', 'wetland', 'glacier'];
        if (landExcludeList.contains(addressClass.toLowerCase())) {
          return false;
        }
      }
      
      // If display_name exists and doesn't just say "water" or similar, consider it land
      if (displayName != null && displayName.isNotEmpty && !displayName.toLowerCase().contains('water')) {
        return true;
      }
      
      // If address exists (building, street, city, etc.), it's land
      final address = jsonBody['address'] as Map<String, dynamic>?;
      if (address != null && address.isNotEmpty) {
        return true;
      }
      
      return false;
    } catch (e) {
      // On timeout or network error, allow point (don't block admin workflows)
      return true;
    }
  }

  void _clearPoints() {
    setState(() {
      _points.clear();
    });
  }

  void _saveRoute() {
    widget.onRouteSaved?.call(_points);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Rota kaydedildi: ${_points.length} nokta')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final center = widget.initialCenter ?? const LatLng(41.0082, 28.9784); // İstanbul default

    return Column(
      children: [
        Container(
          height: 300,
          margin: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[400]!, width: 2),
          ),
          child: FlutterMap(
            mapController: _mapController,
              options: MapOptions(
              initialCenter: center,
              initialZoom: widget.initialZoom,
              onTap: widget.editable ? (_, latlng) => _tryAddPoint(latlng) : null,
              interactionOptions: InteractionOptions(
                flags: ~InteractiveFlag.doubleTapZoom,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.rotmeet',
              ),
              MarkerLayer(
                markers: [
                  for (int i = 0; i < _points.length; i++)
                    Marker(
                      point: _points[i],
                      width: 50,
                      height: 50,
                      child: GestureDetector(
                        onLongPress: widget.editable
                            ? () {
                                setState(() => _points.removeAt(i));
                              }
                            : null,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(
                              Icons.location_on,
                              color: Colors.red,
                              size: 32,
                            ),
                            Positioned(
                              top: 0,
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: Colors.blue,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Center(
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (_polylinePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [Polyline(points: _polylinePoints, color: Colors.blue, strokeWidth: 4.0)],
                ),
            ],
          ),
        ),
        if (widget.editable)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                  onPressed: _clearPoints,
                  icon: const Icon(Icons.delete),
                  label: const Text('Temizle'),
                ),
                ElevatedButton.icon(
                  onPressed: _points.isNotEmpty ? _saveRoute : null,
                  icon: const Icon(Icons.save),
                  label: const Text('Kaydet'),
                ),
                Text(
                  'Noktalar: ${_points.length}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

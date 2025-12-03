import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Ortak harita bileşeni. flutter_map + OpenStreetMap kullanıyor.
/// Editable: true -> harita etkileşimli (sürükleme, zoom)
/// Editable: false -> sadece görüntüleme modu
class SharedMap extends StatefulWidget {
  final bool editable;
  final List<LatLng>? initialPoints;
  final void Function(List<LatLng> points)? onRouteSaved;
  final LatLng? initialCenter;
  final double initialZoom;

  const SharedMap({
    Key? key,
    this.editable = false,
    this.initialPoints,
    this.onRouteSaved,
    this.initialCenter,
    this.initialZoom = 13.0,
  }) : super(key: key);

  @override
  State<SharedMap> createState() => _SharedMapState();
}

class _SharedMapState extends State<SharedMap> {
  late MapController _mapController;
  List<LatLng> _points = [];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _points = widget.initialPoints ?? [];
  }

  @override
  void didUpdateWidget(covariant SharedMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If parent passes new points, update internal points list so markers refresh
    final newPoints = widget.initialPoints ?? [];
    if (newPoints != oldWidget.initialPoints) {
      setState(() {
        _points = newPoints;
      });
      if (_points.isNotEmpty) {
        try {
          _mapController.move(_points.first, widget.initialZoom);
        } catch (_) {}
      }
    }
    // If initial center changed, move map
    if (widget.initialCenter != null &&
        widget.initialCenter != oldWidget.initialCenter) {
      try {
        _mapController.move(widget.initialCenter!, widget.initialZoom);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _addPoint(LatLng point) {
    setState(() {
      _points.add(point);
    });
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
    final center =
        widget.initialCenter ??
        const LatLng(41.0082, 28.9784); // İstanbul default

    return Column(
      children: [
        Container(
          height: 180,
          margin: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[400]!, width: 2),
          ),
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: widget.initialZoom,
              onTap: widget.editable ? (_, latlng) => _addPoint(latlng) : null,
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
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onLongPress: widget.editable
                            ? () {
                                setState(() => _points.removeAt(i));
                              }
                            : null,
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.blue,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.location_on,
                              color: Colors.red,
                              size: 24,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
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
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

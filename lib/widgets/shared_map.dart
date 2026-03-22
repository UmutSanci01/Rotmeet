import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart'; // for listEquals
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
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
  final LatLng? livePosition;
  final List<LatLng>? livePositions;
  final double initialZoom;
  final void Function(LatLng point)? onTap;
  final LatLng? selectedMarker;
  final bool showControls;

  const SharedMap({
    super.key,
    this.editable = false,
    this.initialPoints,
    this.onRouteSaved,
    this.initialCenter,
    this.livePosition,
    this.livePositions,
    this.initialZoom = 13.0,
    this.initialPolylinePoints,
    this.onTap,
    this.selectedMarker,
    this.showControls = true,
    this.hideMapTiles = false,
    this.pointLabels,
    this.markerBuilder,
    this.autoCenter = true,
    this.livePositionNotifier,
    this.onMarkerTap,
    this.autoCalculateRoute = true,
  });

  final bool autoCalculateRoute;
  final void Function(int index, LatLng point)? onMarkerTap;

  final bool autoCenter;

  final bool hideMapTiles;
  final List<String>? pointLabels;
  /// Custom builder for markers. If provided, overrides default marker rendering.
  /// Returns the widget to be displayed inside the Marker.
  final Widget Function(BuildContext context, int index, LatLng point)? markerBuilder;
  
  /// Notifier for real-time single vehicle position updates without rebuilding the map
  final ValueListenable<LatLng?>? livePositionNotifier;

  @override
  State<SharedMap> createState() => SharedMapState();

  static void addUserMarker(String uid, LatLng latLng) {}
}

class SharedMapState extends State<SharedMap> {
  late MapController _mapController;
  List<LatLng> _points = [];
  List<LatLng> _routePoints = []; // points interpolated along roads (OSRM)

  List<LatLng> get routePoints => _routePoints;


  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _points = widget.initialPoints ?? [];
    // initialize route polyline from provided initialPolylinePoints if present
    _routePoints = widget.initialPolylinePoints ?? [];

    // if no initial polyline provided but we have >1 points, attempt OSRM
    if (_routePoints.isEmpty && _points.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => calculateRoute());
    }
  }

  @override
  void didUpdateWidget(covariant SharedMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If parent passes new points, update internal points list so markers refresh
    final newPoints = widget.initialPoints ?? [];
    // Use listEquals to avoid resetting if the content is the same
    if (!listEquals(newPoints, oldWidget.initialPoints)) {
      setState(() {
        _points = List.from(newPoints);
      });
      // when points change, try to fetch a road-following route
      if (_points.length > 1) {
        calculateRoute();
      } else {
        setState(() {
          _routePoints = [];
        });
      }
      if (widget.autoCenter && _points.isNotEmpty) {
        try {
          _mapController.move(_points.first, widget.initialZoom);
        } catch (_) {}
      }
    }
    // If parent provided/updated a precomputed polyline, sync it
    if (widget.initialPolylinePoints != oldWidget.initialPolylinePoints) {
      setState(() {
        _routePoints = widget.initialPolylinePoints ?? [];
      });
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
      _routePoints.clear();
    });
  }

  void _saveRoute() {
    widget.onRouteSaved?.call(_points);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Rota kaydedildi: ${_points.length} nokta')),
    );
  }

  Future<void> calculateRoute() async {
    // Disable route calculation if explicitly non-editable and initial points provided,
    // or if the user requested to strictly use points array.
    // For now, if we have initialPolylinePoints, we assume the route is already set and shouldn't be recalculated.
    // Disable route calculation only if autoCalculateRoute is false.
    // We ignore initialPolylinePoints here because if calculateRoute is called explicitly (or via auto-calc),
    // it implies we want to overwrite the initial/static route.
    if (!widget.autoCalculateRoute) return;
    
    if (_points.length < 2) return;
    try {
      // OSRM expects lon,lat pairs
      final coords = _points
          .map((p) => '${p.longitude},${p.latitude}')
          .join(';');
      
      // Create radiuses parameter: 50 metres for each point to allow snapping to nearby roads
      final radiuses = List.filled(_points.length, 50).join(';');
      
      // Use /trip endpoint for TSP (Traveling Salesman Problem) optimization
      // source=first&destination=last locks the start and end points
      final url = Uri.parse(
        'https://router.project-osrm.org/trip/v1/driving/$coords?overview=full&geometries=geojson&radiuses=$radiuses&source=first&destination=last&roundtrip=false',
      );
      
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = json.decode(res.body) as Map<String, dynamic>;
        // /trip endpoint returns 'trips' array instead of 'routes'
        if (body.containsKey('trips') && (body['trips'] as List).isNotEmpty) {
          final geo = body['trips'][0]['geometry'];
          if (geo != null && geo is Map && geo['coordinates'] is List) {
            final coordsList = geo['coordinates'] as List;
            final List<LatLng> roadPoints = coordsList.map<LatLng>((c) {
              // OSRM geojson coords are [lon, lat]
              final lon = (c[0] as num).toDouble();
              final lat = (c[1] as num).toDouble();
              return LatLng(lat, lon);
            }).toList();
            
            // ✅ Remove closed-loop: if last point snaps back to first point
            if (roadPoints.length > 2) {
              final firstPoint = roadPoints.first;
              final lastPoint = roadPoints.last;
              final distance = const Distance()
                  .as(LengthUnit.Meter, firstPoint, lastPoint);
              
              // If first and last are within 50m (snap tolerance), remove the closing segment
              if (distance < 50) {
                roadPoints.removeLast();
                debugPrint('[SharedMap] 🔄 Closed-loop segment removed: first-last distance = ${distance.toStringAsFixed(1)}m');
              }
            }
            
            setState(() {
              _routePoints = roadPoints;
            });
            
            // Optional: Log the optimized waypoint order from the response
            if (body.containsKey('waypoints') && body['waypoints'] is List) {
              final waypoints = body['waypoints'] as List;
              debugPrint('🛣️ OSRM Optimized waypoint order: ${waypoints.map((w) => w['waypoint_index']).toList()}');
            }
            return;
          }
        }
      }
    } catch (e) {
      // ignore and fallthrough to clearing route
      debugPrint("❌ Route calculation error: $e");
    }
  // if anything fails, clear routePoints so UI falls back to direct lines
    // if (mounted) setState(() => _routePoints = []); // Optional: keep direct lines if failed
  }

  void fitBounds(List<LatLng> points) {
    if (points.isEmpty) return;
    try {
      if (points.length == 1) {
        _mapController.move(points.first, 16.0); // Closer zoom for single point
      } else {
        final bounds = LatLngBounds.fromPoints(points);
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.all(50),
          ),
        );
      }
    } catch (e) {
      debugPrint("FitBounds error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final center =
        widget.initialCenter ??
        const LatLng(41.0082, 28.9784); // İstanbul default

    return Column(
      children: [
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey[300]!, width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: 14.0,
                      minZoom: 10.0,
                      maxZoom: 18.0,
                      onTap: widget.editable
                          ? (_, latlng) {
                              if (widget.onTap != null) {
                                widget.onTap!(latlng); // AdminPage konumu alır
                              } else {
                                _addPoint(latlng); // Normal rota çizimi
                              }
                            }
                          : null,
                      interactionOptions: InteractionOptions(
                        flags: ~InteractiveFlag.doubleTapZoom,
                      ),
                    ),
                    children: [
                      if (!widget.hideMapTiles)
                        TileLayer(
                          tileProvider: CancellableNetworkTileProvider(),
                          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.example.rotmeet',
                        ),
                      // If we've fetched a road-following route, draw it. Otherwise
                      // draw a straight polyline between the points (useful in edit mode).
                      if (_routePoints.isNotEmpty)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _routePoints,
                              color: Colors.blueAccent,
                              strokeWidth: 6.0,
                              borderStrokeWidth: 2.0,
                              borderColor: Colors.black,
                            ),
                          ],
                        )
                      else if (_points.length > 1)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _points,
                              color: Colors.blue,
                              strokeWidth: 2.5,
                            ),
                          ],
                        ),
                      if (widget.selectedMarker != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: widget.selectedMarker!,
                              width: 40,
                              height: 40,
                              child: const Icon(
                                Icons.location_pin,
                                color: Colors.red,
                                size: 40,
                              ),
                            ),
                          ],
                        ),

                      // Markers for stops
                      MarkerLayer(
                        markers: [
                          for (int i = 0; i < _points.length; i++)
                            Marker(
                              point: _points[i],
                              width: 60,
                              height: 60,
                                child: GestureDetector(
                                    onTap: () {
                                      widget.onMarkerTap?.call(i, _points[i]);
                                    },
                                    onLongPress: widget.editable
                                        ? () {
                                            setState(() => _points.removeAt(i));
                                          }
                                        : null,
                                child: widget.markerBuilder != null
                                    ? widget.markerBuilder!(context, i, _points[i])
                                    : Column(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: (_points.length == 1) 
                                                  ? Colors.red 
                                                  : (i == 0
                                                      ? Colors.green
                                                      : (i == _points.length - 1
                                                          ? Colors.red
                                                          : Colors.purple)),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              (widget.pointLabels != null && i < widget.pointLabels!.length)
                                                  ? widget.pointLabels![i]
                                                  : (_points.length == 1 
                                                      ? 'Konum' 
                                                      : (i == 0
                                                          ? 'Başlangıç'
                                                          : (i == _points.length - 1
                                                              ? 'Bitiş'
                                                              : '${i}'))), 
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            (widget.pointLabels != null && i < widget.pointLabels!.length)
                                                ? Icons.location_on
                                                : (_points.length == 1
                                                    ? Icons.location_pin
                                                    : (i == 0
                                                        ? Icons.play_circle_filled
                                                        : (i == _points.length - 1
                                                            ? Icons.flag
                                                            : Icons.location_on))),
                                            color: (_points.length == 1)
                                                ? Colors.red
                                                : (i == 0
                                                    ? Colors.green
                                                    : (i == _points.length - 1
                                                        ? Colors.red
                                                        : Colors.orange)),
                                            size: 30,
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                        ],
                      ),

                      // live vehicle markers: prefer `livePositions` (multiple),
                      // otherwise check `livePositionNotifier`, finally `livePosition`.
                      if ((widget.livePositions?.isNotEmpty ?? false))
                        MarkerLayer(
                          markers: widget.livePositions!
                              .map(
                                (p) => Marker(
                                  point: p,
                                  width: 44,
                                  height: 44,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.black,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(color: Colors.black26, blurRadius: 4),
                                      ],
                                    ),
                                    padding: const EdgeInsets.all(6),
                                    child: const Icon(
                                      Icons.directions_car,
                                      color: Colors.yellow,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        )
                      else if (widget.livePositionNotifier != null)
                         ValueListenableBuilder<LatLng?>(
                           valueListenable: widget.livePositionNotifier!,
                           builder: (context, pos, child) {
                             if (pos == null) return const SizedBox.shrink();
                             return MarkerLayer(
                               markers: [
                                 Marker(
                                   point: pos,
                                   width: 48,
                                   height: 48,
                                   child: Container(
                                     decoration: BoxDecoration(
                                       color: Colors.black,
                                       shape: BoxShape.circle,
                                       boxShadow: const [
                                         BoxShadow(color: Colors.black26, blurRadius: 4),
                                       ],
                                     ),
                                     padding: const EdgeInsets.all(6),
                                     child: const Icon(
                                       Icons.directions_car,
                                       color: Colors.yellow,
                                       size: 18,
                                     ),
                                   ),
                                 ),
                               ],
                             );
                           },
                         )
                      else if (widget.livePosition != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: widget.livePosition!,
                              width: 48,
                              height: 48,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(color: Colors.black26, blurRadius: 4),
                                  ],
                                ),
                                padding: const EdgeInsets.all(6),
                                child: const Icon(
                                  Icons.directions_car,
                                  color: Colors.yellow,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Column(
                      children: [
                        FloatingActionButton.small(
                          heroTag: "zoomIn",
                          backgroundColor: Colors.white,
                          child: const Icon(Icons.add, color: Colors.blueAccent),
                          onPressed: () {
                              final zoom = _mapController.camera.zoom + 1;
                              _mapController.move(_mapController.camera.center, zoom);
                          },
                        ),
                        const SizedBox(height: 8),
                        FloatingActionButton.small(
                          heroTag: "zoomOut",
                          backgroundColor: Colors.white,
                          child: const Icon(Icons.remove, color: Colors.blueAccent),
                          onPressed: () {
                              final zoom = _mapController.camera.zoom - 1;
                              _mapController.move(_mapController.camera.center, zoom);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.editable && widget.showControls)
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
                  onPressed: _points.length > 1 ? calculateRoute : null,
                  icon: const Icon(Icons.route),
                  label: const Text('Rota'),
                ),
                ElevatedButton.icon(
                  onPressed: _points.isNotEmpty ? _saveRoute : null,
                  icon: const Icon(Icons.save),
                  label: const Text('Kaydet'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

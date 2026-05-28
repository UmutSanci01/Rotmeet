// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'dart:convert';
import 'dart:ui';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart'; // for listEquals
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
// optional: install flutter_map_cancellable_tile_provider and import here to improve web tile performance
// import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';

/// Ortak harita bileşeni. flutter_map + OpenStreetMap kullanıyor.
/// Bu widget, hem düzenleme modu hem de koridor merkezli rota gösterimi için kullanılabilir.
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
  final Widget? mapOverlay;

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
    this.mapOverlay,
    this.pullNotifier,
    this.statsNotifier,
    this.onCalculateRouting,
    this.onSaveRoute,
    this.isCalculatingGetter,
    this.hasPointsGetter,
    this.editingRouteIdGetter,
    this.hideMapTiles = false,
    this.pointLabels,
    this.meetingPoints,
    this.routeSegments,
    this.walkingLines,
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
  /// Arterial meeting points (corridor stop locations) placed directly on the main route.
  final List<LatLng>? meetingPoints;
  /// Route segments with alternating colors for visualization between stops.
  final List<List<LatLng>>? routeSegments;
  /// Walking corridors from passenger origin to the arterial meeting point.
  final List<List<LatLng>>? walkingLines;
  // --- Notifier-based glass panel (routes tab only) ---
  /// When provided, SharedMap renders the floating Glassmorphism Info Panel
  /// using ValueListenableBuilder. The panel rebuilds itself; FlutterMap is untouched.
  final ValueNotifier<double>? pullNotifier;
  final ValueNotifier<String>? statsNotifier;
  final Future<void> Function()? onCalculateRouting;
  final Future<void> Function()? onSaveRoute;
  final bool Function()? isCalculatingGetter;
  final bool Function()? hasPointsGetter;
  final String? Function()? editingRouteIdGetter;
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
  List<Polyline> _routePolylines = []; // Corridor-centric route polylines for road-following baseline geometry

  List<Color> legColors = [Colors.blue, Colors.red, Colors.green, Colors.orange, Colors.purple, Colors.teal, Colors.pink];

  List<LatLng> get routePoints {
    if (_routePolylines.isNotEmpty) {
      final allPoints = <LatLng>[];
      for (final poly in _routePolylines) {
        allPoints.addAll(poly.points);
      }
      return allPoints;
    }
    return _points;
  }

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _points = widget.initialPoints ?? [];
    // initialize route polylines from provided initialPolylinePoints if present
    if (widget.initialPolylinePoints != null && widget.initialPolylinePoints!.isNotEmpty) {
      _routePolylines = [Polyline(points: widget.initialPolylinePoints!, color: Colors.blueAccent, strokeWidth: 5.0)];
    } else {
      _routePolylines = [];
    }

    // if no initial polyline provided but we have >1 points, attempt OSRM
    if (_routePolylines.isEmpty && _points.length > 1) {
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
          _routePolylines = [];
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
        if (widget.initialPolylinePoints != null && widget.initialPolylinePoints!.isNotEmpty) {
          _routePolylines = [Polyline(points: widget.initialPolylinePoints!, color: Colors.blueAccent, strokeWidth: 5.0)];
        } else {
          _routePolylines = [];
        }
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
      _routePolylines.clear();
    });
  }

  void _saveRoute() {
    widget.onRouteSaved?.call(_points);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Rota kaydedildi: ${_points.length} nokta')),
    );
  }

  Future<void> calculateRoute({bool isManual = false}) async {
    // Disable route calculation if explicitly non-editable and initial points provided,
    // or if the user requested to strictly use points array.
    // For now, if we have initialPolylinePoints, we assume the route is already set and shouldn't be recalculated.
    // Disable route calculation only if autoCalculateRoute is false and not triggered manually.
    // We ignore initialPolylinePoints here because if calculateRoute is called explicitly (or via auto-calc),
    // it implies we want to overwrite the initial/static route.
    if (!widget.autoCalculateRoute && !isManual) return;
    
    if (_points.length < 2) return;
    try {
      // OSRM expects lon,lat pairs
      final coords = _points
          .map((p) => '${p.longitude},${p.latitude}')
          .join(';');
      
      // Create radiuses parameter: 50 metres for each point to allow snapping to nearby roads
      final radiuses = List.filled(_points.length, 50).join(';');
      
      // Use OSRM /trip as a legacy route builder for interactive edit mode.
      // In corridor-centric flow, the arterial baseline route is supplied externally
      // by the service layer and does not rely on this internal helper.
      final url = Uri.parse(
        'https://router.project-osrm.org/trip/v1/driving/$coords?overview=full&geometries=geojson&radiuses=$radiuses&source=first&destination=last&roundtrip=false&steps=true',
      );
      
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = json.decode(res.body) as Map<String, dynamic>;
        // Parse legs for multi-colored polylines
        final List<Polyline> routePolylines = [];
        if (body.containsKey('trips') && (body['trips'] as List).isNotEmpty) {
          final trip = body['trips'][0] as Map<String, dynamic>;
          if (trip.containsKey('legs') && trip['legs'] is List) {
            final legs = trip['legs'] as List;
            for (int i = 0; i < legs.length; i++) {
              final leg = legs[i] as Map<String, dynamic>;
              if (leg.containsKey('steps') && leg['steps'] is List) {
                final steps = leg['steps'] as List;
                final List<LatLng> legPoints = [];
                for (final step in steps) {
                  if (step is Map && step.containsKey('geometry') && step['geometry'] is Map) {
                    final geometry = step['geometry'] as Map;
                    if (geometry.containsKey('coordinates') && geometry['coordinates'] is List) {
                      final coords = geometry['coordinates'] as List;
                      for (final coord in coords) {
                        if (coord is List && coord.length >= 2) {
                          final lon = (coord[0] as num).toDouble();
                          final lat = (coord[1] as num).toDouble();
                          legPoints.add(LatLng(lat, lon));
                        }
                      }
                    }
                  }
                }
                if (legPoints.isNotEmpty) {
                  routePolylines.add(Polyline(
                    points: legPoints,
                    color: legColors[i % legColors.length],
                    strokeWidth: 5.0,
                  ));
                }
              }
            }
          }
        }
        
        setState(() {
          _routePolylines = routePolylines;
        });
        
        // Optional: Log the optimized waypoint order from the response
        if (body.containsKey('waypoints') && body['waypoints'] is List) {
          final waypoints = body['waypoints'] as List;
          debugPrint('🛣️ OSRM Optimized waypoint order: ${waypoints.map((w) => w['waypoint_index']).toList()}');
        }
        return;
      }
    } catch (e) {
      // ignore and fallthrough to clearing route
      debugPrint("❌ Route calculation error: $e");
    }
  // if anything fails, clear routePolylines so UI falls back to direct lines
    // if (mounted) setState(() => _routePolylines = []); // Optional: keep direct lines if failed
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
                          userAgentPackageName: 'dev.rotmeet.admin.app',
                        ),
                      // Passenger walk corridors to arterial meeting points.
                      // Draw these as thin, distinct polylines below the corridor-centric route.
                      if (widget.walkingLines != null && widget.walkingLines!.isNotEmpty)
                        PolylineLayer(
                          polylines: widget.walkingLines!
                              .map((line) => Polyline(
                                    points: line,
                                    color: Colors.orange.withOpacity(0.9),
                                    strokeWidth: 2.0,
                                  ))
                              .toList(),
                        ),
                      // If we've fetched a road-following route with segments, draw them with alternating colors.
                      if (widget.routeSegments != null && widget.routeSegments!.isNotEmpty)
                        PolylineLayer(
                          polylines: [
                            for (int i = 0; i < widget.routeSegments!.length; i++)
                              Polyline(
                                points: widget.routeSegments![i],
                                color: legColors[i % legColors.length],
                                strokeWidth: 4.0,
                              ),
                          ],
                        )
                      else if (_routePolylines.isNotEmpty)
                        PolylineLayer(
                          polylines: _routePolylines,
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
                                                              : '$i'))), 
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

                      // Arterial meeting points (pink) rendered above base stop markers for visibility
                      if (widget.meetingPoints != null && widget.meetingPoints!.isNotEmpty)
                        MarkerLayer(
                          markers: widget.meetingPoints!
                              .map((p) => Marker(
                                    point: p,
                                    width: 48,
                                    height: 48,
                                    child: Column(
                                      children: [
                                        Container(
                                          decoration: BoxDecoration(
                                            color: Colors.pink,
                                            shape: BoxShape.circle,
                                            boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
                                          ),
                                          padding: const EdgeInsets.all(6),
                                          child: const Icon(Icons.place, color: Colors.white, size: 18),
                                        ),
                                      ],
                                    ),
                                  ))
                              .toList(),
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
                  // Static overlay for non-routes tabs (e.g. plain widget passed in).
                  if (widget.mapOverlay != null && widget.pullNotifier == null)
                    Positioned(
                      top: 16.0,
                      left: 16.0,
                      child: widget.mapOverlay!,
                    ),

                  // Glassmorphism Info Panel — built locally with ValueListenableBuilder
                  // so dragging the slider NEVER triggers a FlutterMap rebuild.
                  if (widget.pullNotifier != null && widget.statsNotifier != null)
                    Positioned(
                      top: 16.0,
                      left: 16.0,
                      child: ValueListenableBuilder<String>(
                        valueListenable: widget.statsNotifier!,
                        builder: (context, statsText, _) {
                          final parts = statsText.split('•');
                          final distanceText = parts.isNotEmpty ? parts[0].trim() : '0.0 km';
                          final etaText = parts.length > 1 ? parts[1].trim() : '0 dk';
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0),
                              child: Container(
                                width: 280,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.70),
                                  borderRadius: BorderRadius.circular(18),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.12),
                                      blurRadius: 18,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'Route Overview',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        const Icon(Icons.map, size: 18, color: Colors.blueGrey),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            distanceText,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        const Icon(Icons.schedule, size: 18, color: Colors.blueGrey),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            etaText,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    const Divider(height: 1.5, thickness: 0.5),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Arterial Gravity Threshold',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.blueGrey,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ValueListenableBuilder<double>(
                                      valueListenable: widget.pullNotifier!,
                                      builder: (context, pull, _) {
                                        return Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Slider(
                                              value: pull,
                                              min: 0,
                                              max: 500,
                                              divisions: 50,
                                              label: '${pull.round()} m',
                                              onChanged: (v) {
                                                widget.pullNotifier!.value = v;
                                              },
                                              activeColor: Colors.blueAccent,
                                              inactiveColor: Colors.blueGrey.withOpacity(0.25),
                                            ),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: Text(
                                                '${pull.round()} m',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.black87,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: (widget.hasPointsGetter?.call() == true &&
                                                    widget.isCalculatingGetter?.call() == false)
                                                ? () => widget.onCalculateRouting?.call()
                                                : null,
                                            icon: widget.isCalculatingGetter?.call() == true
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : const Icon(Icons.alt_route, size: 16),
                                            label: const Text('Hesapla',
                                                style: TextStyle(fontSize: 13)),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF1565C0),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 0, vertical: 10),
                                              elevation: 0,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: ElevatedButton.icon(
                                            onPressed: () => widget.onSaveRoute?.call(),
                                            icon: const Icon(Icons.save, size: 16),
                                            label: Text(
                                              widget.editingRouteIdGetter?.call() == null
                                                  ? 'Kaydet'
                                                  : 'Güncelle',
                                              style: const TextStyle(fontSize: 13),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF2E7D32),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 0, vertical: 10),
                                              elevation: 0,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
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
                  onPressed: _points.length > 1 ? () => calculateRoute(isManual: true) : null,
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

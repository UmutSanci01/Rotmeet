import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

class AdminMapController {
  // --- Notifier-based panel wiring (set once in initState, never rebuilt) ---
  Function(ValueNotifier<double> notifier)? setPullNotifier;
  Function(ValueNotifier<String> notifier)? setStatsNotifier;
  // Callbacks for button actions inside the glass panel
  Function(Future<void> Function() fn)? setCalculateRouting;
  Function(Future<void> Function() fn)? setSaveRoute;
  // Getters so the panel can check live state without rebuilding SharedMap
  Function(bool Function() getter)? setIsCalculating;
  Function(bool Function() getter)? setHasPoints;
  Function(String? Function() getter)? setEditingRouteId;

  // --- Existing map-state setters ---
  Function(Widget? overlay)? setMapOverlay; // kept for other tabs; not used by routes tab
  Function(List<LatLng> markers)? setMarkers;
  Function(List<LatLng> polyline)? setPolyline;
  Function(List<List<LatLng>> routeSegments)? setRouteSegments;
  Function(List<LatLng> meetingPoints)? setMeetingPoints;
  Function(List<List<LatLng>> walkingLines)? setWalkingLines;
  Function(Function(LatLng) onTap)? setOnTap;
  Function(List<LatLng> points)? fitBounds;
  Function(List<String> labels)? setPointLabels;
  Future<void> Function()? calculateRoute;
  List<LatLng> Function()? getRoutePolyline;
  Function(bool)? setAutoCalculateRoute;
  Function(Function(int index, LatLng point))? setOnMarkerTap;
  Function(LatLng?)? setSelectedMarker;
}

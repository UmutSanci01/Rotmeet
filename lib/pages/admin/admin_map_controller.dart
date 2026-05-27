import 'package:latlong2/latlong.dart';

class AdminMapController {
  Function(List<LatLng> markers)? setMarkers;
  Function(List<LatLng> polyline)? setPolyline;
  Function(List<List<LatLng>> routeSegments)? setRouteSegments;
  // Meeting point specific setter (pink markers)
  Function(List<LatLng> meetingPoints)? setMeetingPoints;
  // Walking lines between passengers and meeting points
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

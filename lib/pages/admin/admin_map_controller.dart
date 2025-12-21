import 'package:latlong2/latlong.dart';

class AdminMapController {
  Function(List<LatLng> markers)? setMarkers;
  Function(List<LatLng> polyline)? setPolyline;
  Function(Function(LatLng) onTap)? setOnTap;
  Future<void> Function()? calculateRoute;
  List<LatLng> Function()? getRoutePolyline;
}

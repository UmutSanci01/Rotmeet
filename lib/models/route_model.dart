import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

class RouteStop {
  final String id;
  final String name;
  final LatLng position;
  final int? order;

  const RouteStop({
    required this.id,
    required this.name,
    required this.position,
    this.order,
  });

  factory RouteStop.fromMap(Map<String, dynamic> map) {
    final pos = map['position'];
    if (pos is GeoPoint) {
      return RouteStop(
        id: (map['id'] ?? '').toString(),
        name: (map['name'] ?? 'Durak').toString(),
        position: LatLng(pos.latitude, pos.longitude),
        order: map['order'] as int?,
      );
    }

    final lat = (map['lat'] as num?)?.toDouble();
    final lon = (map['lon'] as num?)?.toDouble();
    return RouteStop(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? 'Durak').toString(),
      position: LatLng(lat ?? 0.0, lon ?? 0.0),
      order: map['order'] as int?,
    );
  }
}

class AppRoute {
  final String id;
  final String name;
  final String? driverId;
  final bool isCollection;
  final List<RouteStop> stops;
  final List<LatLng> points;

  const AppRoute({
    required this.id,
    required this.name,
    required this.driverId,
    required this.isCollection,
    required this.stops,
    required this.points,
  });

  RouteStop? get factoryStop => stops.isNotEmpty ? stops.last : null;

  factory AppRoute.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};

    final stopsRaw = (data['stops'] as List? ?? [])
        .whereType<Map<String, dynamic>>();
    final pointsRaw = (data['points'] as List? ?? [])
        .whereType<Map<String, dynamic>>();

    final parsedPoints = pointsRaw
        .map((p) {
          final pos = p['position'];
          if (pos is GeoPoint) return LatLng(pos.latitude, pos.longitude);
          final lat = (p['lat'] as num?)?.toDouble();
          final lon = (p['lon'] as num?)?.toDouble();
          if (lat != null && lon != null) return LatLng(lat, lon);
          return null;
        })
        .whereType<LatLng>()
        .toList();

    return AppRoute(
      id: doc.id,
      name: (data['name'] ?? 'İsimsiz Rota').toString(),
      driverId: data['driver_id']?.toString(),
      isCollection: data['is_collection'] == true,
      stops: stopsRaw.map(RouteStop.fromMap).toList(),
      points: parsedPoints,
    );
  }
}

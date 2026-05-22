import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// A passenger with a fixed pickup coordinate.
class Passenger {
  final String id;
  final double lat;
  final double lng;

  Passenger({required this.id, required this.lat, required this.lng});

  LatLng get position => LatLng(lat, lng);
}

/// A meeting point that groups one or more passengers.
class MeetingPoint {
  final double lat;
  final double lng;
  final List<Passenger> assignedPassengers;

  MeetingPoint({
    required this.lat,
    required this.lng,
    required this.assignedPassengers,
  });

  LatLng get position => LatLng(lat, lng);
}

/// A final shuttle destination/station.
class Station {
  final String id;
  final double lat;
  final double lng;

  Station({required this.id, required this.lat, required this.lng});

  LatLng get position => LatLng(lat, lng);
}

/// Returns the Haversine distance between two coordinates in meters.
/// This is the direct great-circle distance, suitable for clustering and walk-line visualization.
double haversineDistanceMeters(LatLng a, LatLng b) {
  const earthRadiusMeters = 6371000.0;
  final lat1 = a.latitude * math.pi / 180.0;
  final lat2 = b.latitude * math.pi / 180.0;
  final deltaLat = (b.latitude - a.latitude) * math.pi / 180.0;
  final deltaLon = (b.longitude - a.longitude) * math.pi / 180.0;

  final sinDeltaLat = math.sin(deltaLat / 2);
  final sinDeltaLon = math.sin(deltaLon / 2);

  final h = sinDeltaLat * sinDeltaLat +
      math.cos(lat1) * math.cos(lat2) * sinDeltaLon * sinDeltaLon;
  final c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));

  return earthRadiusMeters * c;
}

/// Group passengers who are within [maxWalkDistance] meters of each other.
///
/// This algorithm builds transitive clusters: if A is close to B and B is close
/// to C, then A, B, and C are grouped together.
List<List<Passenger>> clusterPassengers(
  List<Passenger> passengers,
  double maxWalkDistance,
) {
  final clusters = <List<Passenger>>[];
  final remaining = List<Passenger>.from(passengers);

  while (remaining.isNotEmpty) {
    final seed = remaining.removeAt(0);
    final cluster = <Passenger>[seed];
    final queue = <Passenger>[seed];

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      final closePassengers = remaining.where((candidate) {
        return haversineDistanceMeters(current.position, candidate.position) <=
            maxWalkDistance;
      }).toList();

      for (final passenger in closePassengers) {
        remaining.remove(passenger);
        cluster.add(passenger);
        queue.add(passenger);
      }
    }

    clusters.add(cluster);
  }

  return clusters;
}

/// Calculate the centroid of a passenger cluster.
///
/// The centroid is simply the average latitude and longitude.
LatLng calculateCentroid(List<Passenger> cluster) {
  if (cluster.isEmpty) {
    throw ArgumentError('Cluster must contain at least one passenger.');
  }

  final totalLat = cluster.fold<double>(0.0, (sum, p) => sum + p.lat);
  final totalLng = cluster.fold<double>(0.0, (sum, p) => sum + p.lng);
  return LatLng(totalLat / cluster.length, totalLng / cluster.length);
}

/// Placeholder for OSRM Nearest API.
/// Currently returns the input coordinate unchanged, but preserves the async signature.
Future<LatLng> snapToNearestRoad(double lat, double lng) async {
  // Simulate network latency and preserve the public API contract.
  await Future.delayed(const Duration(milliseconds: 50));
  return LatLng(lat, lng);
}

/// Generate straight walking visualization lines.
/// Each returned pair is [passengerPosition, meetingPointPosition].
List<List<LatLng>> generateWalkingLines(List<MeetingPoint> meetingPoints) {
  final lines = <List<LatLng>>[];
  for (final meetingPoint in meetingPoints) {
    for (final passenger in meetingPoint.assignedPassengers) {
      lines.add([passenger.position, meetingPoint.position]);
    }
  }
  return lines;
}

/// Placeholder for OSRM Trip optimization.
/// This simulates a TSP-style optimized shuttle route ending at the final station.
Future<List<LatLng>> calculateOptimizedTrip(
  List<MeetingPoint> points,
  Station finalStation,
) async {
  await Future.delayed(const Duration(milliseconds: 100));

  if (points.isEmpty) {
    return [finalStation.position];
  }

  final remaining = List<MeetingPoint>.from(points);
  final route = <LatLng>[];

  // Start from the first meeting point and then greedily visit the nearest remaining one.
  var current = remaining.removeAt(0);
  route.add(current.position);

  while (remaining.isNotEmpty) {
    remaining.sort((a, b) {
      final da = haversineDistanceMeters(current.position, a.position);
      final db = haversineDistanceMeters(current.position, b.position);
      return da.compareTo(db);
    });
    current = remaining.removeAt(0);
    route.add(current.position);
  }

  route.add(finalStation.position);
  return route;
}

/// Orchestrates the full routing data creation with rate-limiting for OSRM calls.
///
/// The sequence is:
/// 1. Cluster passengers by walking distance.
/// 2. Calculate meeting point centroids.
/// 3. Snap each meeting point sequentially to the nearest road with a delay.
/// 4. Generate straight walking visualization lines.
/// 5. Return optimized shuttle route including the final station.
Future<Map<String, dynamic>> generateFullRoutingData(
  List<Passenger> passengers,
  Station destination, {
  double maxWalkDistance = 150.0,
}) async {
  final clusters = clusterPassengers(passengers, maxWalkDistance);

  final tentativeMeetingPoints = clusters.map((cluster) {
    final centroid = calculateCentroid(cluster);
    return MeetingPoint(
      lat: centroid.latitude,
      lng: centroid.longitude,
      assignedPassengers: cluster,
    );
  }).toList();

  final snappedMeetingPoints = <MeetingPoint>[];
  for (final meetingPoint in tentativeMeetingPoints) {
    final snapped = await snapToNearestRoad(meetingPoint.lat, meetingPoint.lng);
    snappedMeetingPoints.add(MeetingPoint(
      lat: snapped.latitude,
      lng: snapped.longitude,
      assignedPassengers: meetingPoint.assignedPassengers,
    ));

    // Respect OSRM public API rate limits and avoid HTTP 429.
    await Future.delayed(const Duration(milliseconds: 300));
  }

  final walkingLines = generateWalkingLines(snappedMeetingPoints);
  final optimizedTripRoute =
      await calculateOptimizedTrip(snappedMeetingPoints, destination);

  // --- OSRM Route API integration ---
  // After we have the ordered sparse itinerary (Start -> medoids -> End)
  // request the OSRM Route API to receive a dense geometry that follows the road network.
  List<LatLng> denseRoute = List<LatLng>.from(optimizedTripRoute);
  try {
    // Build coordinate string in OSRM format: lon,lat;lon,lat;...
    final coords = optimizedTripRoute.map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.parse('http://router.project-osrm.org/route/v1/driving/$coords?overview=full&geometries=geojson');

    final resp = await http.get(url).timeout(const Duration(seconds: 8));
    if (resp.statusCode == 200) {
      final j = json.decode(resp.body) as Map<String, dynamic>;
      if (j['code'] == 'Ok' && (j['routes'] as List).isNotEmpty) {
        final geom = (j['routes'] as List).first['geometry'] as Map<String, dynamic>?;
        if (geom != null && geom['coordinates'] is List) {
          final coordsList = (geom['coordinates'] as List).cast<List<dynamic>>();
          denseRoute = coordsList
              .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
              .toList();
        }
      }
    } else {
      // Non-200 from OSRM - fall back to sparse itinerary
      // (Do not throw to keep the pipeline resilient.)
    }
  } catch (e) {
    // Network/timeout/formatting errors: fall back to the sparse optimizedTripRoute.
    // This ensures the caller still receives a valid route even if OSRM fails.
  }

  return {
    'meetingPoints': snappedMeetingPoints,
    'walkingLines': walkingLines,
    // Return the dense (road-following) geometry as the optimized trip route.
    'optimizedTripRoute': denseRoute,
    'clusters': clusters,
  };
}

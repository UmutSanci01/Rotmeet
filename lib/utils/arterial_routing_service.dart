// ArterialRoutingService
// Implements Phase 1 and Phase 2 of the Corridor-Centric routing approach:
// 1) fetchBaselineRoute: calls OSRM to obtain the dense driving route polyline
// 2) projectPassengersToRoute: projects passengers onto the baseline route
//
// Dependencies (conceptual): latlong2, http, dart:math

import 'dart:convert';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;

/// Simple Passenger DTO for the projection function.
class Passenger {
  final String id;
  final double lat;
  final double lng;

  Passenger({required this.id, required this.lat, required this.lng});
}

/// Result for a single passenger projection onto the baseline route.
class ProjectedPoint {
  final String passengerId;
  final LatLng pointOnRoute;
  final double distanceToRouteMeters; // perpendicular distance from passenger to projected point
  final int segmentIndex; // index of segment start (A->B) on which projection lies
  final double alongTrackMeters; // distance from segment start A to projected point along great-circle

  ProjectedPoint({
    required this.passengerId,
    required this.pointOnRoute,
    required this.distanceToRouteMeters,
    required this.segmentIndex,
    required this.alongTrackMeters,
  });
}

/// Output object from Phase 1+2.
class ArterialRoutingResult {
  final List<LatLng> baselineRoute;
  final List<ProjectedPoint> projections;

  ArterialRoutingResult({required this.baselineRoute, required this.projections});
}

/// Final meeting point produced by linear clustering.
class MeetingPoint {
  final LatLng location;
  final List<String> passengerIds;
  final double alongMeters; // distance from route start to this meeting point

  MeetingPoint({required this.location, required this.passengerIds, required this.alongMeters});
}

// Internal helper used during clustering
class _ProjWithAlong {
  final ProjectedPoint proj;
  final double along;
  _ProjWithAlong(this.proj, this.along);
}

class _Cluster {
  final List<_ProjWithAlong> items = [];
}

class ArterialRoutingService {
  // Earth radius in meters (mean radius)
  static const double R = 6371000.0;

  final http.Client _httpClient;

  ArterialRoutingService([http.Client? client]) : _httpClient = client ?? http.Client();

  /// Phase 0: Find a small number of passenger macro-centers so the arterial route
  /// can bend toward the general passenger neighborhoods. Centers are pulled elastically
  /// towards the baseline route if they drift too far (Distance-Capped Elastic Gravity).
  List<LatLng> calculateMacroCenters(
    List<Passenger> passengers,
    LatLng start,
    LatLng dest, {
    int maxCenters = 4,
    double maxPullMeters = 200.0,
  }) {
    if (passengers.isEmpty) return [];

    final points = passengers.map((p) => LatLng(p.lat, p.lng)).toList();
    final int k = math.min(maxCenters, math.max(1, (passengers.length / 2).ceil()));
    if (k == 1) {
      final double avgLat = points.map((p) => p.latitude).reduce((a, b) => a + b) / points.length;
      final double avgLng = points.map((p) => p.longitude).reduce((a, b) => a + b) / points.length;
      final centroid = LatLng(avgLat, avgLng);
      // Apply elastic gravity to single centroid
      final projection = _projectPointOntoLine(centroid, start, dest);
      final distToLine = _haversineDistanceMeters(centroid, projection);
      if (distToLine > 0.0) {
        final pullRatio = (distToLine < maxPullMeters) ? 0.5 : (maxPullMeters / distToLine);
        final newLat = centroid.latitude * (1 - pullRatio) + projection.latitude * pullRatio;
        final newLng = centroid.longitude * (1 - pullRatio) + projection.longitude * pullRatio;
        return [LatLng(newLat, newLng)];
      }
      return [centroid];
    }

    final centroids = <LatLng>[];
    final sorted = List<LatLng>.from(points)
      ..sort((a, b) {
        final latCompare = a.latitude.compareTo(b.latitude);
        return latCompare != 0 ? latCompare : a.longitude.compareTo(b.longitude);
      });

    for (int i = 0; i < k; i++) {
      final index = ((points.length - 1) * i / (k - 1)).round();
      centroids.add(sorted[index]);
    }

    for (int iter = 0; iter < 5; iter++) {
      final clusters = List<List<LatLng>>.generate(k, (_) => []);
      for (final point in points) {
        int bestIndex = 0;
        double bestDist = double.infinity;
        for (int i = 0; i < k; i++) {
          final dLat = point.latitude - centroids[i].latitude;
          final dLng = point.longitude - centroids[i].longitude;
          final dist = dLat * dLat + dLng * dLng;
          if (dist < bestDist) {
            bestDist = dist;
            bestIndex = i;
          }
        }
        clusters[bestIndex].add(point);
      }

      bool didMove = false;
      for (int i = 0; i < k; i++) {
        if (clusters[i].isEmpty) continue;
        final double avgLat = clusters[i].map((p) => p.latitude).reduce((a, b) => a + b) / clusters[i].length;
        final double avgLng = clusters[i].map((p) => p.longitude).reduce((a, b) => a + b) / clusters[i].length;
        final centroid = LatLng(avgLat, avgLng);
        if (centroid.latitude != centroids[i].latitude || centroid.longitude != centroids[i].longitude) {
          centroids[i] = centroid;
          didMove = true;
        }
      }

      if (!didMove) break;
    }

    // Apply elastic gravity: pull each centroid towards the baseline arterial route (start->dest)
    for (int i = 0; i < centroids.length; i++) {
      final centroid = centroids[i];
      final projection = _projectPointOntoLine(centroid, start, dest);
      final distToLine = _haversineDistanceMeters(centroid, projection);

      if (distToLine > 0.0) {
        final pullRatio = (distToLine < maxPullMeters) ? 0.5 : (maxPullMeters / distToLine);
        final newLat = centroid.latitude * (1 - pullRatio) + projection.latitude * pullRatio;
        final newLng = centroid.longitude * (1 - pullRatio) + projection.longitude * pullRatio;
        centroids[i] = LatLng(newLat, newLng);
      }
    }

    // Order macro-centers along the strongest spatial axis so OSRM visits them in a consistent sequence.
    final latMin = points.map((p) => p.latitude).reduce(math.min);
    final latMax = points.map((p) => p.latitude).reduce(math.max);
    final lngMin = points.map((p) => p.longitude).reduce(math.min);
    final lngMax = points.map((p) => p.longitude).reduce(math.max);
    if ((lngMax - lngMin) > (latMax - latMin)) {
      centroids.sort((a, b) => a.longitude.compareTo(b.longitude));
    } else {
      centroids.sort((a, b) => a.latitude.compareTo(b.latitude));
    }
    return centroids;
  }

  /// Phase 1: Fetch dense baseline route between start and destination using OSRM public API.
  ///
  /// - `viaPoints` are optional macro-centers that bend the baseline arterial path toward
  ///   passenger neighborhoods.
  Future<List<LatLng>> fetchBaselineRoute(
      LatLng start, LatLng destination, List<LatLng> viaPoints,
      {Duration timeout = const Duration(seconds: 8)}) async {
    final routePoints = <LatLng>[start, ...viaPoints, destination];
    final path = routePoints.map((pt) => '${pt.longitude},${pt.latitude}').join(';');

    final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$path?overview=full&geometries=geojson');

    try {
      final resp = await _httpClient.get(url).timeout(timeout);
      if (resp.statusCode != 200) {
        throw Exception('OSRM route request failed: ${resp.statusCode} ${resp.reasonPhrase}');
      }

      final Map<String, dynamic> body = jsonDecode(resp.body);
      if (body['code'] != 'Ok') {
        throw Exception('OSRM returned code: ${body['code']}');
      }
      if (body['routes'] == null || (body['routes'] as List).isEmpty) {
        throw Exception('OSRM returned no routes');
      }

      final route = body['routes'][0] as Map<String, dynamic>?;
      final geometry = route?['geometry'] as Map<String, dynamic>?;
      if (geometry == null || geometry['coordinates'] == null) {
        throw Exception('OSRM response missing geometry coordinates');
      }

      final coords = geometry['coordinates'] as List<dynamic>;
      final decoded = <LatLng>[];
      for (final coord in coords) {
        if (coord is List && coord.length >= 2) {
          final lon = (coord[0] as num).toDouble();
          final lat = (coord[1] as num).toDouble();
          decoded.add(LatLng(lat, lon));
        }
      }

      if (decoded.isEmpty) {
        throw Exception('OSRM response contained no valid route coordinates');
      }

      return decoded;
    } catch (_) {
      // In case of network failures, malformed OSRM response, rate limiting, or parsing errors,
      // return an empty baseline route instead of a sparse fallback line.
      return [];
    }
  }

  /// Phase 2: Project each passenger onto the dense baseline route.
  ///
  /// For each passenger we iterate route segments (A->B) and compute the perpendicular
  /// projection of the passenger onto the great-circle defined by A->B. The algorithm uses
  /// spherical geometry (angles in radians) and standard "cross-track" and "along-track"
  /// formulas to find the closest point on the segment. If the projection falls outside the
  /// segment, the nearest endpoint (A or B) is used instead.
  ///
  /// Returns a list of `ProjectedPoint` describing exact coordinates ON the baseline route
  /// where the passenger should walk to, plus distances (meters) to the route.
  List<ProjectedPoint> projectPassengersToRoute(
      List<Passenger> passengers, List<LatLng> baselineRoute) {
    final projections = <ProjectedPoint>[];

    if (baselineRoute.length < 2) {
      // Degenerate baseline: every projection is just the single point if exists, otherwise error
      if (baselineRoute.isEmpty) {
        throw Exception('Baseline route must contain at least one point');
      }
      final single = baselineRoute.first;
      for (final p in passengers) {
        final d = _haversineDistanceMeters(LatLng(p.lat, p.lng), single);
        projections.add(ProjectedPoint(
          passengerId: p.id,
          pointOnRoute: single,
          distanceToRouteMeters: d,
          segmentIndex: 0,
          alongTrackMeters: 0.0,
        ));
      }
      return projections;
    }

    for (final passenger in passengers) {
      final LatLng passengerPoint = LatLng(passenger.lat, passenger.lng);

      double bestDistance = double.infinity;
      LatLng bestPoint = baselineRoute.first;
      int bestSegment = 0;
      double bestAlongTrack = 0.0;

      // Iterate segments
      for (int i = 0; i < baselineRoute.length - 1; i++) {
        final a = baselineRoute[i];
        final b = baselineRoute[i + 1];

        // Skip degenerate segments
        if ((a.latitude == b.latitude) && (a.longitude == b.longitude)) continue;

        // Compute the closest point on the GREAT-CIRCLE segment A->B to point P.
        // Steps:
        // 1) Compute angular distance delta13 between A and P: delta13 = d(A,P)/R
        // 2) Compute initial bearings: theta13 = bearing(A->P), theta12 = bearing(A->B)
        // 3) Cross-track angular distance: delta_xt = asin( sin(delta13) * sin(theta13 - theta12) )
        //    cross-track distance = abs(delta_xt) * R
        // 4) Along-track angular distance: delta_at = acos( cos(delta13) / cos(delta_xt) )
        //    along-track distance = delta_at * R
        // 5) If along-track distance < 0 => closest is A. If along-track > d(A,B) => closest is B.
        //    Otherwise compute destination point from A by distance = along-track along bearing theta12.
        //
        // This method projects onto the infinite great-circle defined by A->B, then clamps to the
        // segment endpoints if the projection is outside the [A,B] range.

        final double distAP = _haversineDistanceMeters(a, passengerPoint);
        final double distAB = _haversineDistanceMeters(a, b);

        final double delta13 = distAP / R; // radians
        if (delta13 == 0.0) {
          // passenger exactly at A
          final d = 0.0;
          if (d < bestDistance) {
            bestDistance = d;
            bestPoint = a;
            bestSegment = i;
            bestAlongTrack = 0.0;
          }
          continue;
        }

        final double theta12 = _bearingRad(a, b);
        final double theta13 = _bearingRad(a, passengerPoint);

        // Cross-track angle (radians)
        final double deltaXt = math.asin(math.sin(delta13) * math.sin(theta13 - theta12));

        // Protect against numerical issues when cos(deltaXt) ~= 0
        final double cosDeltaXt = math.cos(deltaXt);
        double alongTrackMeters;
        if (cosDeltaXt.abs() < 1e-12) {
          // Cross-track nearly 90 deg: projection ill-defined; fall back to endpoints distances
          final double dToA = distAP;
          final double dToB = _haversineDistanceMeters(b, passengerPoint);
          if (dToA <= dToB) {
            alongTrackMeters = 0.0;
            if (dToA < bestDistance) {
              bestDistance = dToA;
              bestPoint = a;
              bestSegment = i;
              bestAlongTrack = 0.0;
            }
          } else {
            alongTrackMeters = distAB;
            if (dToB < bestDistance) {
              bestDistance = dToB;
              bestPoint = b;
              bestSegment = i;
              bestAlongTrack = distAB;
            }
          }
          continue;
        } else {
          final double deltaAt = math.acos((math.cos(delta13) / cosDeltaXt));
          alongTrackMeters = deltaAt * R;
        }

        // Clamp along-track to [0, distAB]
        if (alongTrackMeters <= 0) {
          final double dToA = distAP;
          if (dToA < bestDistance) {
            bestDistance = dToA;
            bestPoint = a;
            bestSegment = i;
            bestAlongTrack = 0.0;
          }
        } else if (alongTrackMeters >= distAB) {
          final double dToB = _haversineDistanceMeters(b, passengerPoint);
          if (dToB < bestDistance) {
            bestDistance = dToB;
            bestPoint = b;
            bestSegment = i;
            bestAlongTrack = distAB;
          }
        } else {
          // Projection lies on the segment: compute the destination point from A along bearing theta12
          final LatLng projected = _destinationPoint(a, theta12, alongTrackMeters);
          final double perpDist = _haversineDistanceMeters(projected, passengerPoint);
          if (perpDist < bestDistance) {
            bestDistance = perpDist;
            bestPoint = projected;
            bestSegment = i;
            bestAlongTrack = alongTrackMeters;
          }
        }
      }

      projections.add(ProjectedPoint(
        passengerId: passenger.id,
        pointOnRoute: bestPoint,
        distanceToRouteMeters: bestDistance,
        segmentIndex: bestSegment,
        alongTrackMeters: bestAlongTrack,
      ));
    }

    return projections;
  }

  /// Phase 3: Linear clustering along the baseline route.
  ///
  /// - `projections`: list of `ProjectedPoint` produced by `projectPassengersToRoute`.
  /// - `baselineRoute`: the dense route polyline used for computing along-route distances.
  /// - `maxStopDistanceMeters`: maximum along-route gap (meters) between consecutive projected
  ///    points to consider them one stop cluster.
  ///
  /// The algorithm computes absolute along-route distances for each projection, sorts them,
  /// groups consecutive points whose gap <= `maxStopDistanceMeters`, and produces a
  /// single `MeetingPoint` per cluster. The meeting point coordinate is computed by
  /// averaging the along-route positions and snapping that position back onto the route
  /// (interpolating within the corresponding segment using great-circle destination).
  List<MeetingPoint> clusterProjectedPoints(
      List<ProjectedPoint> projections, List<LatLng> baselineRoute,
      {double maxStopDistanceMeters = 30.0}) {
    if (projections.isEmpty) return [];
    if (baselineRoute.length < 2) {
      // If route is degenerate, place meeting points at projection coordinates directly
      return projections
          .map((p) => MeetingPoint(location: p.pointOnRoute, passengerIds: [p.passengerId], alongMeters: 0.0))
          .toList();
    }

    // Precompute segment lengths and prefix sums
    final segLen = <double>[];
    for (int i = 0; i < baselineRoute.length - 1; i++) {
      segLen.add(_haversineDistanceMeters(baselineRoute[i], baselineRoute[i + 1]));
    }
    final prefix = List<double>.filled(baselineRoute.length, 0.0);
    for (int i = 1; i < baselineRoute.length; i++) {
      prefix[i] = prefix[i - 1] + segLen[i - 1];
    }

    // Compute absolute along-route distance for each projection
    final items = projections.map((p) {
      final segIndex = p.segmentIndex.clamp(0, baselineRoute.length - 2);
      final absAlong = prefix[segIndex] + p.alongTrackMeters;
      return _ProjWithAlong(p, absAlong);
    }).toList();

    // Sort by along-route distance
    items.sort((a, b) => a.along.compareTo(b.along));

    final clusters = <_Cluster>[];
    _Cluster current = _Cluster();
    for (final it in items) {
      if (current.items.isEmpty) {
        current.items.add(it);
      } else {
        final lastAlong = current.items.last.along;
        if ((it.along - lastAlong) <= maxStopDistanceMeters) {
          current.items.add(it);
        } else {
          clusters.add(current);
          current = _Cluster();
          current.items.add(it);
        }
      }
    }
    if (current.items.isNotEmpty) clusters.add(current);

    // Create MeetingPoint for each cluster
    final meetingPoints = <MeetingPoint>[];
    for (final c in clusters) {
      final count = c.items.length;
      final sumAlong = c.items.fold<double>(0.0, (s, e) => s + e.along);
      final meanAlong = sumAlong / count;

      // Find segment where meanAlong falls
      int segIndex = 0;
      while (segIndex < prefix.length - 1 && meanAlong > prefix[segIndex + 1]) {
        segIndex++;
      }

      final double segStartAlong = prefix[segIndex];
      final double distIntoSeg = (meanAlong - segStartAlong).clamp(0.0, segLen[segIndex]);

      final LatLng a = baselineRoute[segIndex];
      final LatLng b = baselineRoute[segIndex + 1];
      final double bearing = _bearingRad(a, b);
      final LatLng snapped = _destinationPoint(a, bearing, distIntoSeg);

      meetingPoints.add(MeetingPoint(
        location: snapped,
        passengerIds: c.items.map((e) => e.proj.passengerId).toList(),
        alongMeters: meanAlong,
      ));
    }

    return meetingPoints;
  }

  /// Split the baseline route into segments, one for each stop.
  /// This function finds the closest baseline coordinate to each meeting point, sorts these
  /// indices, and returns a list of route sub-segments (Start->Stop1, Stop1->Stop2, etc.).
  List<List<LatLng>> splitRouteByStops(
      List<LatLng> baselineRoute, List<MeetingPoint> stops) {
    if (baselineRoute.isEmpty) return [];
    if (stops.isEmpty) return [baselineRoute];

    // Find closest coordinate index in baselineRoute for each stop
    final indices = <int>[];
    for (final stop in stops) {
      int closestIdx = 0;
      double closestDist = double.infinity;
      for (int i = 0; i < baselineRoute.length; i++) {
        final d = _haversineDistanceMeters(baselineRoute[i], stop.location);
        if (d < closestDist) {
          closestDist = d;
          closestIdx = i;
        }
      }
      indices.add(closestIdx);
    }

    // Sort indices and deduplicate
    indices.sort();
    final uniqueIndices = <int>[0];
    for (final idx in indices) {
      if (idx != uniqueIndices.last && idx > 0 && idx < baselineRoute.length) {
        uniqueIndices.add(idx);
      }
    }
    if (uniqueIndices.last != baselineRoute.length - 1) {
      uniqueIndices.add(baselineRoute.length - 1);
    }

    // Split route into segments
    final segments = <List<LatLng>>[];
    for (int i = 0; i < uniqueIndices.length - 1; i++) {
      final start = uniqueIndices[i];
      final end = uniqueIndices[i + 1];
      segments.add(baselineRoute.sublist(start, end + 1));
    }

    return segments.isNotEmpty ? segments : [baselineRoute];
  }

  // ----------------------- Helper functions -----------------------

  /// Haversine great-circle distance in meters between p1 and p2
  double _haversineDistanceMeters(LatLng p1, LatLng p2) {
    final double lat1 = _deg2rad(p1.latitude);
    final double lon1 = _deg2rad(p1.longitude);
    final double lat2 = _deg2rad(p2.latitude);
    final double lon2 = _deg2rad(p2.longitude);

    final double dLat = lat2 - lat1;
    final double dLon = lon2 - lon1;

    final double a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }

  /// Bearing in radians from `from` to `to` (initial/fwd bearing)
  double _bearingRad(LatLng from, LatLng to) {
    final double lat1 = _deg2rad(from.latitude);
    final double lat2 = _deg2rad(to.latitude);
    final double dLon = _deg2rad(to.longitude - from.longitude);

    final double y = math.sin(dLon) * math.cos(lat2);
    final double x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return math.atan2(y, x);
  }

  /// Destination point from `start` after moving `distanceMeters` at `bearingRad`.
  /// Returns LatLng in degrees.
  LatLng _destinationPoint(LatLng start, double bearingRad, double distanceMeters) {
    final double lat1 = _deg2rad(start.latitude);
    final double lon1 = _deg2rad(start.longitude);
    final double angularDist = distanceMeters / R; // central angle

    final double lat2 = math.asin(math.sin(lat1) * math.cos(angularDist) +
        math.cos(lat1) * math.sin(angularDist) * math.cos(bearingRad));

    final double lon2 = lon1 +
        math.atan2(
            math.sin(bearingRad) * math.sin(angularDist) * math.cos(lat1),
            math.cos(angularDist) - math.sin(lat1) * math.sin(lat2));

    return LatLng(_rad2deg(lat2), _rad2deg(lon2));
  }

  /// Project a point onto a great-circle line segment defined by lineStart and lineEnd.
  /// Returns the closest point on the segment (clamped to endpoints).
  LatLng _projectPointOntoLine(LatLng point, LatLng lineStart, LatLng lineEnd) {
    final distAB = _haversineDistanceMeters(lineStart, lineEnd);
    if (distAB == 0.0) return lineStart;

    final distAP = _haversineDistanceMeters(lineStart, point);
    if (distAP == 0.0) return lineStart;

    final bearingAB = _bearingRad(lineStart, lineEnd);
    final bearingAP = _bearingRad(lineStart, point);

    final delta13 = distAP / R;
    final crossTrack = math.asin(math.sin(delta13) * math.sin(bearingAP - bearingAB));

    if (math.cos(crossTrack).abs() < 1e-9) return lineStart;

    final alongTrack = math.acos(math.cos(delta13) / math.cos(crossTrack)) * R;
    final clampedAlong = alongTrack.clamp(0.0, distAB);

    return _destinationPoint(lineStart, bearingAB, clampedAlong);
  }

  double _deg2rad(double deg) => deg * (math.pi / 180.0);
  double _rad2deg(double rad) => rad * (180.0 / math.pi);
}

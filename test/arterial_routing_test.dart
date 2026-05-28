import 'package:flutter_test/flutter_test.dart';
import 'package:rotmeet/utils/arterial_routing_service.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final service = ArterialRoutingService();

  group('Projection math', () {
    test('projects to interior of segment', () {
      final baseline = [LatLng(10.0, 20.0), LatLng(10.0, 20.1)];
      final passengers = [Passenger(id: 'p1', lat: 10.0, lng: 20.05)];
      final res = service.projectPassengersToRoute(passengers, baseline);
      expect(res.length, 1);
      final p = res.first;
      expect(p.segmentIndex, 0);
      final dist = Distance().distance(p.pointOnRoute, LatLng(10.0, 20.05));
      expect(dist < 1.0, true);
      expect(p.distanceToRouteMeters < 1.0, true);
    });

    test('projection before start snaps to start vertex', () {
      final baseline = [LatLng(10.0, 20.0), LatLng(10.0, 20.1)];
      final passengers = [Passenger(id: 'p2', lat: 10.0, lng: 19.95)];
      final res = service.projectPassengersToRoute(passengers, baseline);
      expect(res.length, 1);
      final p = res.first;
      // Should be closer to the first vertex than to the end vertex
      final distStart = Distance().distance(p.pointOnRoute, LatLng(10.0, 20.0));
      final distEnd = Distance().distance(p.pointOnRoute, LatLng(10.0, 20.1));
      expect(distStart <= distEnd, true);
      expect(p.segmentIndex, 0);
    });

    test('projection after end snaps to end vertex', () {
      final baseline = [LatLng(10.0, 20.0), LatLng(10.0, 20.1)];
      final passengers = [Passenger(id: 'p3', lat: 10.0, lng: 20.15)];
      final res = service.projectPassengersToRoute(passengers, baseline);
      expect(res.length, 1);
      final p = res.first;
      // Should be closer to the end vertex than to the start vertex
      final distStart2 = Distance().distance(p.pointOnRoute, LatLng(10.0, 20.0));
      final distEnd2 = Distance().distance(p.pointOnRoute, LatLng(10.0, 20.1));
      expect(distEnd2 <= distStart2, true);
      expect(p.segmentIndex, 0);
    });
  });

  test('clusterProjectedPoints groups nearby projected points along route', () {
    final baseline = [LatLng(10.0, 20.0), LatLng(10.0, 20.05)];

    // Create passengers close together (0.0005 deg spacing ~55m at lat 10)
    final passengers = [
      Passenger(id: 'a', lat: 10.0, lng: 20.01),
      Passenger(id: 'b', lat: 10.0, lng: 20.0105),
      Passenger(id: 'c', lat: 10.0, lng: 20.011),
      Passenger(id: 'd', lat: 10.0, lng: 20.04), // distant
    ];

    final projections = service.projectPassengersToRoute(passengers, baseline);
    final clusters = service.clusterProjectedPoints(projections, baseline, maxStopDistanceMeters: 100.0);

    // Expect two meeting points: first clusters a,b,c; second is d alone
    expect(clusters.length, 2);
    final first = clusters[0];
    final second = clusters[1];

    // First cluster should contain a,b,c
    expect(first.passengerIds.toSet(), {'a', 'b', 'c'});
    // Second cluster should contain d
    expect(second.passengerIds, ['d']);
  });
}

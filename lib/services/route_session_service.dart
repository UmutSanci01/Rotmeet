import 'package:cloud_firestore/cloud_firestore.dart';

class RouteSessionService {
  RouteSessionService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<void> startRoute({
    required String routeId,
    required String driverUid,
    required List<String> passengerUserIds,
    String? routeName,
  }) async {
    final sessionRef = _firestore.collection('route_sessions').doc(routeId);

    final uniquePassengerIds = passengerUserIds
        .toSet()
        .where((e) => e.isNotEmpty)
        .toList();

    final verifiedPassengerIds = await _resolveVerifiedPassengerIds(
      routeId: routeId,
      candidateUserIds: uniquePassengerIds,
    );

    await sessionRef.set({
      'routeId': routeId,
      'driverUid': driverUid,
      'passengerUserIds': verifiedPassengerIds,
      'status': 'active',
      'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final batch = _firestore.batch();
    for (final uid in verifiedPassengerIds) {
      final notifRef = _firestore.collection('notifications').doc();
      batch.set(notifRef, {
        'userId': uid,
        'routeId': routeId,
        'type': 'route_started',
        'title': 'Servis Bilgisi',
        'message': '${routeName ?? "Servis"} rotaya başladı',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> notifyPassengerStopArrived({
    required String routeId,
    required String passengerUserId,
    required String stopName,
  }) async {
    final verifiedPassengerIds = await _resolveVerifiedPassengerIds(
      routeId: routeId,
      candidateUserIds: <String>[passengerUserId],
    );
    if (verifiedPassengerIds.isEmpty) {
      return;
    }

    final eventRef = _firestore
        .collection('route_arrival_events')
        .doc('${routeId}_stop_$passengerUserId');

    await _firestore.runTransaction((trx) async {
      final eventSnap = await trx.get(eventRef);
      if (eventSnap.exists) {
        return;
      }

      trx.set(eventRef, {
        'routeId': routeId,
        'userId': passengerUserId,
        'type': 'my_stop_arrived',
        'stopName': stopName,
        'createdAt': FieldValue.serverTimestamp(),
      });

      final notifRef = _firestore.collection('notifications').doc();
      trx.set(notifRef, {
        'userId': passengerUserId,
        'routeId': routeId,
        'type': 'my_stop_arrived',
        'title': 'Servis Bilgisi',
        'message': 'Servis durağınıza ulaştı: $stopName',
        'stopName': stopName,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> notifyFactoryArrived({
    required String routeId,
    required List<String> passengerUserIds,
    String? routeName,
  }) async {
    final verifiedPassengerIds = await _resolveVerifiedPassengerIds(
      routeId: routeId,
      candidateUserIds: passengerUserIds,
    );
    if (verifiedPassengerIds.isEmpty) {
      return;
    }

    final eventRef = _firestore
        .collection('route_arrival_events')
        .doc('${routeId}_factory');

    await _firestore.runTransaction((trx) async {
      final eventSnap = await trx.get(eventRef);
      if (eventSnap.exists) {
        return;
      }

      trx.set(eventRef, {
        'routeId': routeId,
        'type': 'factory_arrived',
        'userIds': verifiedPassengerIds,
        'createdAt': FieldValue.serverTimestamp(),
      });

      for (final uid in verifiedPassengerIds) {
        final notifRef = _firestore.collection('notifications').doc();
        trx.set(notifRef, {
          'userId': uid,
          'routeId': routeId,
          'type': 'factory_arrived',
          'title': 'Servis Bilgisi',
          'message': '${routeName ?? "Servis"} fabrikaya ulaştı',
          'read': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  Future<List<String>> _resolveVerifiedPassengerIds({
    required String routeId,
    required List<String> candidateUserIds,
  }) async {
    if (candidateUserIds.isEmpty) {
      return const <String>[];
    }

    final verified = <String>[];

    for (final uid in candidateUserIds) {
      try {
        final userDoc = await _firestore.collection('users').doc(uid).get();
        if (!userDoc.exists) continue;

        final data = userDoc.data();
        final role = (data?['role'] ?? '').toString();
        final routeIds =
            (data?['routeIds'] as List<dynamic>? ?? const <dynamic>[])
                .map((e) => e.toString())
                .toSet();

        // Only notify authenticated passenger accounts assigned to this route.
        if (role == 'user' && routeIds.contains(routeId)) {
          verified.add(uid);
        }
      } catch (_) {
        // Skip problematic user docs to avoid blocking route start.
      }
    }

    return verified;
  }

  Future<void> completeRoute({required String routeId}) async {
    await _firestore.collection('route_sessions').doc(routeId).set({
      'status': 'completed',
      'completedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
